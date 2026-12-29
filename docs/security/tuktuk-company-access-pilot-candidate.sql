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
$$;
create function public.tuktuk_company_access_pilot_context(p_company uuid)
returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_access_pilot_context($1)$$;
-- Invitation must already exist, exact company and intended manager. Existing baseline
-- claim verifies canonical Auth email/confirmation, one-time use, expiration and audit.
create function app_private.tuktuk_company_access_pilot_claim(p_company uuid,p_invitation uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare a app_private.tuktuk_company_access_pilots%rowtype; actor uuid:=app_private.tuktuk_company_actor(); claimed uuid;
begin
 if actor is null then raise exception 'PILOT_ACCESS_FORBIDDEN' using errcode='42501';end if;
 select * into a from app_private.tuktuk_company_access_pilots where company_id=p_company and enabled and manager_user_id=actor for share;
 if not found or not exists(select 1 from public.tuktuk_company_accounts c join public.projects p on p.id=c.project_id where c.id=a.company_id and c.project_id=a.project_id and c.active and p.slug='tuktuk-control')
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
commit;
