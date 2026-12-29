-- CANDIDATE ONLY. Authenticated access pilot; depends ONLY on company-access candidate.
-- No orders/geometry/native jobs/payments/notifications, no user/role creation, no enabled seed.
begin;
create table app_private.tuktuk_company_access_pilots(
 company_id uuid primary key, project_id uuid not null, manager_user_id uuid not null references auth.users(id) on delete restrict,
 enabled boolean not null default false, created_at timestamptz not null default now(),
 foreign key(company_id,project_id) references public.tuktuk_company_accounts(id,project_id)
);
alter table app_private.tuktuk_company_access_pilots enable row level security;
revoke all on app_private.tuktuk_company_access_pilots from public,anon,authenticated,service_role;
-- Management-only preparation for an already-confirmed existing Auth account.
-- No invitation, email, session or project role minted by these functions.
create function app_private.tuktuk_company_prepare_access_pilot(p_company uuid,p_manager_email text)
returns uuid language plpgsql security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype; a app_private.tuktuk_company_access_pilots%rowtype; uid uuid; n bigint;
begin
 select * into c from public.tuktuk_company_accounts where id=p_company and active for update;
 if not found or not app_private.tuktuk_company_manager(c.project_id) then raise exception 'PILOT_MANAGEMENT_FORBIDDEN' using errcode='42501';end if;
 select count(*), (array_agg(u.id))[1] into n,uid from auth.users u where p_manager_email is not null and lower(btrim(u.email))=lower(btrim(p_manager_email))
 and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=now();
 if n<>1 or exists(select 1 from public.project_members m where m.project_id=c.project_id and m.user_id=uid) then raise exception 'PILOT_MANAGER_IDENTITY_INVALID' using errcode='22023';end if;
 select * into a from app_private.tuktuk_company_access_pilots where company_id=c.id for update;
 if found then
   if a.manager_user_id<>uid or a.project_id<>c.project_id then raise exception 'PILOT_MANAGER_CHANGE_FORBIDDEN' using errcode='42501';end if;
   return c.id;
 end if;
 insert into app_private.tuktuk_company_access_pilots(company_id,project_id,manager_user_id) values(c.id,c.project_id,uid);
 insert into app_private.tuktuk_company_access_audit(company_id,actor,event,target_user) values(c.id,app_private.tuktuk_company_actor(),'pilot_prepared',uid);
 return c.id;
end $$;
create function public.tuktuk_company_prepare_access_pilot(p_company uuid,p_manager_email text)
returns uuid language sql security invoker set search_path='' as $$select app_private.tuktuk_company_prepare_access_pilot($1,$2)$$;

-- Explicit separate activation. A claimable pending invitation for the exact verified
-- manager or an already active own-company membership is required. No automatic invite.
create function app_private.tuktuk_company_set_access_pilot_enabled(p_company uuid,p_enabled boolean)
returns boolean language plpgsql security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype; a app_private.tuktuk_company_access_pilots%rowtype; mail text;
begin
 if p_enabled is null then raise exception 'PILOT_MANAGEMENT_FORBIDDEN' using errcode='42501';end if;
 select * into c from public.tuktuk_company_accounts where id=p_company for update;
 if not found or not app_private.tuktuk_company_manager(c.project_id) then raise exception 'PILOT_MANAGEMENT_FORBIDDEN' using errcode='42501';end if;
 select * into a from app_private.tuktuk_company_access_pilots where company_id=c.id and project_id=c.project_id for update;
 if not found then raise exception 'PILOT_MANAGEMENT_FORBIDDEN' using errcode='42501';end if;
 if p_enabled then
   select lower(btrim(u.email)) into mail from auth.users u where u.id=a.manager_user_id and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=now();
   if not c.active or mail is null
    or exists(select 1 from public.project_members m where m.project_id=c.project_id and m.user_id=a.manager_user_id)
    or not (exists(select 1 from public.tuktuk_company_memberships m where m.company_id=c.id and m.project_id=c.project_id and m.user_id=a.manager_user_id and m.active and m.role='empresa')
      or exists(select 1 from app_private.tuktuk_company_invitations i where i.company_id=c.id and i.email_normalized=mail and i.revoked_at is null and i.consumed_at is null and i.expires_at>now()))
    then raise exception 'PILOT_ACTIVATION_NOT_READY' using errcode='22023';end if;
 end if;
 if a.enabled is distinct from p_enabled then
 update app_private.tuktuk_company_access_pilots set enabled=p_enabled where company_id=c.id;
 insert into app_private.tuktuk_company_access_audit(company_id,actor,event,target_user) values(c.id,app_private.tuktuk_company_actor(),case when p_enabled then 'pilot_enabled' else 'pilot_disabled' end,a.manager_user_id);
 end if;
 return p_enabled;
end $$;
create function public.tuktuk_company_set_access_pilot_enabled(p_company uuid,p_enabled boolean)
returns boolean language sql security invoker set search_path='' as $$select app_private.tuktuk_company_set_access_pilot_enabled($1,$2)$$;
revoke all on function app_private.tuktuk_company_prepare_access_pilot(uuid,text),public.tuktuk_company_prepare_access_pilot(uuid,text),
 app_private.tuktuk_company_set_access_pilot_enabled(uuid,boolean),public.tuktuk_company_set_access_pilot_enabled(uuid,boolean) from public,anon,authenticated,service_role;
grant execute on function app_private.tuktuk_company_prepare_access_pilot(uuid,text),public.tuktuk_company_prepare_access_pilot(uuid,text),
 app_private.tuktuk_company_set_access_pilot_enabled(uuid,boolean),public.tuktuk_company_set_access_pilot_enabled(uuid,boolean) to authenticated;
-- Only one explicitly configured existing Auth identity and active company/member.
-- No generic admin bypass and no listing other companies, even for dual-role accounts.
create function app_private.tuktuk_company_access_pilot_context(p_company uuid)
returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('id',c.id,'project_id',c.project_id,'name',c.name)
 from app_private.tuktuk_company_access_pilots a
 join public.tuktuk_company_accounts c on c.id=a.company_id and c.project_id=a.project_id and c.active
 join public.projects p on p.id=c.project_id and p.slug='tuktuk-control'
 join public.tuktuk_company_memberships m on m.company_id=c.id and m.project_id=c.project_id and m.user_id=a.manager_user_id and m.active and m.role='empresa'
 where a.company_id=p_company and a.enabled and a.manager_user_id=app_private.tuktuk_company_actor()
 and not exists(select 1 from public.project_members pm where pm.project_id=a.project_id and pm.user_id=a.manager_user_id)
$$;
create function public.tuktuk_company_access_pilot_context(p_company uuid)
returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_access_pilot_context($1)$$;
-- Invitation must already exist, exact company and intended manager. Existing baseline
-- claim verifies canonical Auth email/confirmation, one-time use, expiration and audit.
create function app_private.tuktuk_company_access_pilot_claim(p_company uuid,p_invitation uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare a app_private.tuktuk_company_access_pilots%rowtype; c public.tuktuk_company_accounts%rowtype; actor uuid:=app_private.tuktuk_company_actor(); claimed uuid;
begin
 if actor is null then raise exception 'PILOT_ACCESS_FORBIDDEN' using errcode='42501';end if;
 -- Match baseline lock order: company first, then pilot and invitation.
 select * into c from public.tuktuk_company_accounts where id=p_company and active for update;
 if not found then raise exception 'PILOT_ACCESS_FORBIDDEN' using errcode='42501';end if;
 select * into a from app_private.tuktuk_company_access_pilots where company_id=p_company and project_id=c.project_id and enabled and manager_user_id=actor for share;
 if not found or not exists(select 1 from public.projects p where p.id=a.project_id and p.slug='tuktuk-control')
 or exists(select 1 from public.project_members pm where pm.project_id=a.project_id and pm.user_id=actor)
 or not exists(select 1 from app_private.tuktuk_company_invitations i where i.id=p_invitation and i.company_id=a.company_id)
 then raise exception 'PILOT_ACCESS_FORBIDDEN' using errcode='42501';end if;
 claimed:=app_private.tuktuk_company_claim(p_invitation);
 if claimed<>a.company_id then raise exception 'PILOT_ACCESS_FORBIDDEN' using errcode='42501';end if;
 return claimed;
end $$;
create function public.tuktuk_company_access_pilot_claim(p_company uuid,p_invitation uuid)
returns uuid language sql security invoker set search_path='' as $$select app_private.tuktuk_company_access_pilot_claim($1,$2)$$;
revoke all on function app_private.tuktuk_company_access_pilot_context(uuid),public.tuktuk_company_access_pilot_context(uuid),
 app_private.tuktuk_company_access_pilot_claim(uuid,uuid),public.tuktuk_company_access_pilot_claim(uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function app_private.tuktuk_company_access_pilot_context(uuid),public.tuktuk_company_access_pilot_context(uuid),
 app_private.tuktuk_company_access_pilot_claim(uuid,uuid),public.tuktuk_company_access_pilot_claim(uuid,uuid) to authenticated;
-- Access-only phase: suppress even the old standalone price preview because no
-- operational pricing or daily helper allocation is activated by this release.
revoke execute on function app_private.tuktuk_company_price_preview(uuid,integer,integer),
 public.tuktuk_company_price_preview(uuid,integer,integer) from authenticated,anon,public,service_role;
-- Privileged provisioning, exact Print Market only. Lock the project row to serialize
-- creation/reuse, reject duplicates/conflicting contract instead of overwriting.
create function app_private.tuktuk_company_prepare_print_market(p_project uuid,p_manager_email text)
returns uuid language plpgsql security definer set search_path='' as $$
declare c uuid; n bigint; good boolean;
begin
 if not app_private.tuktuk_company_manager(p_project) then raise exception 'PILOT_MANAGEMENT_FORBIDDEN' using errcode='42501';end if;
 perform 1 from public.projects where id=p_project and slug='tuktuk-control' for update;
 if not found then raise exception 'PILOT_MANAGEMENT_FORBIDDEN' using errcode='42501';end if;
 select count(*),(array_agg(id))[1] into n,c from public.tuktuk_company_accounts where project_id=p_project and lower(btrim(name))='print market';
 if n>1 then raise exception 'PILOT_CONTRACT_CONFLICT' using errcode='22023';end if;
 if n=0 then
  c:=(app_private.tuktuk_company_save_contract(p_project,null,'Print Market',250,1500,300000)->>'company_id')::uuid;
 else
  select true into good from public.tuktuk_company_accounts a join app_private.tuktuk_company_contract_versions v on v.company_id=a.id and v.version=a.current_version where a.id=c and a.active and v.usd_cents_per_delivery=250 and v.commission_bps=1500 and v.helper_cup_cents=300000 for update of a;
  if not coalesce(good,false) then raise exception 'PILOT_CONTRACT_CONFLICT' using errcode='22023';end if;
 end if;
 -- This resolves and locks the existing verified identity, not a new account or invite.
 return app_private.tuktuk_company_prepare_access_pilot(c,p_manager_email);
end $$;
create function public.tuktuk_company_prepare_print_market(p_project uuid,p_manager_email text)
returns uuid language sql security invoker set search_path='' as $$select app_private.tuktuk_company_prepare_print_market($1,$2)$$;
create function app_private.tuktuk_company_print_market_pilot_status(p_project uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare n bigint; c uuid; d jsonb;
begin
 if not app_private.tuktuk_company_manager(p_project) then raise exception 'PILOT_MANAGEMENT_FORBIDDEN' using errcode='42501';end if;
 select count(*),(array_agg(id))[1] into n,c from public.tuktuk_company_accounts where project_id=p_project and lower(btrim(name))='print market';
 if n>1 then raise exception 'PILOT_CONTRACT_CONFLICT' using errcode='22023';end if;
 if n=0 then return null;end if;
 select jsonb_build_object('company_id',a.id,'prepared',p.company_id is not null,'enabled',coalesce(p.enabled,false),
  'manager_email',u.email,'member_active',coalesce(m.active,false))
 into d from public.tuktuk_company_accounts a
 left join app_private.tuktuk_company_access_pilots p on p.company_id=a.id
 left join auth.users u on u.id=p.manager_user_id
 left join public.tuktuk_company_memberships m on m.company_id=a.id and m.user_id=p.manager_user_id
 where a.id=c and a.active;
 if d is null then raise exception 'PILOT_CONTRACT_CONFLICT' using errcode='22023';end if;
 return d;
end $$;
create function public.tuktuk_company_print_market_pilot_status(p_project uuid)
returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_print_market_pilot_status($1)$$;
create function app_private.tuktuk_company_issue_print_market_invite(p_company uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare a app_private.tuktuk_company_access_pilots%rowtype; c public.tuktuk_company_accounts%rowtype; mail text;
begin
 select * into c from public.tuktuk_company_accounts where id=p_company and active and lower(btrim(name))='print market' for update;
 if not found or not app_private.tuktuk_company_manager(c.project_id) then raise exception 'PILOT_MANAGEMENT_FORBIDDEN' using errcode='42501';end if;
 select * into a from app_private.tuktuk_company_access_pilots where company_id=c.id and project_id=c.project_id for update;
 if not found or exists(select 1 from public.tuktuk_company_memberships m where m.company_id=c.id and m.user_id=a.manager_user_id and m.active)
 or exists(select 1 from public.project_members m where m.project_id=c.project_id and m.user_id=a.manager_user_id)
 then raise exception 'PILOT_ACTIVATION_NOT_READY' using errcode='22023';end if;
 select lower(btrim(u.email)) into mail from auth.users u where u.id=a.manager_user_id and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=now();
 if mail is null then raise exception 'PILOT_MANAGER_IDENTITY_INVALID' using errcode='22023';end if;
 return app_private.tuktuk_company_invite(c.id,mail,48);
end $$;
create function public.tuktuk_company_issue_print_market_invite(p_company uuid)
returns uuid language sql security invoker set search_path='' as $$select app_private.tuktuk_company_issue_print_market_invite($1)$$;
revoke all on function app_private.tuktuk_company_prepare_print_market(uuid,text),public.tuktuk_company_prepare_print_market(uuid,text),app_private.tuktuk_company_print_market_pilot_status(uuid),public.tuktuk_company_print_market_pilot_status(uuid),app_private.tuktuk_company_issue_print_market_invite(uuid),public.tuktuk_company_issue_print_market_invite(uuid) from public,anon,authenticated,service_role;
grant execute on function app_private.tuktuk_company_prepare_print_market(uuid,text),public.tuktuk_company_prepare_print_market(uuid,text),app_private.tuktuk_company_print_market_pilot_status(uuid),public.tuktuk_company_print_market_pilot_status(uuid),app_private.tuktuk_company_issue_print_market_invite(uuid),public.tuktuk_company_issue_print_market_invite(uuid) to authenticated;
-- Access phase has no generic claim or direct REST table read that could bypass
-- the exact enabled pilot. Dedicated security-definer paths retain owner access.
revoke execute on function app_private.tuktuk_company_claim(uuid),public.tuktuk_company_claim(uuid) from authenticated,anon,public,service_role;
revoke select on public.tuktuk_company_accounts,public.tuktuk_company_memberships from authenticated,anon,public,service_role;
commit;
