begin;
-- CANDIDATE ONLY. Do not apply to production before full access audit, owner review and integration tests.
-- Existing project Auth and role permissions are reused. A company member is NOT a project member.

create table public.tuktuk_company_accounts (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.projects(id),
  name text not null check (length(btrim(name)) between 1 and 70),
  active boolean not null default true,
  current_version integer not null default 1 check (current_version > 0),
  created_at timestamptz not null default now(),
  unique (id, project_id)
);
create table public.tuktuk_company_memberships (
  company_id uuid not null,
  project_id uuid not null,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null default 'empresa' check (role = 'empresa'),
  active boolean not null default true,
  created_at timestamptz not null default now(),
  primary key(company_id,user_id),
  foreign key(company_id,project_id) references public.tuktuk_company_accounts(id,project_id)
);
create index tuktuk_company_member_actor_idx on public.tuktuk_company_memberships(user_id,company_id) where active;
create table app_private.tuktuk_company_contract_versions (
  company_id uuid not null references public.tuktuk_company_accounts(id),
  version integer not null check(version>0),
  company_name text not null check(length(btrim(company_name)) between 1 and 70),
  usd_cents_per_delivery integer not null check(usd_cents_per_delivery between 1 and 1000000),
  commission_bps integer not null check(commission_bps between 0 and 10000),
  helper_cup_cents bigint not null default 0 check(helper_cup_cents between 0 and 100000000),
  created_by uuid not null,
  created_at timestamptz not null default now(),
  primary key(company_id,version)
);
create table app_private.tuktuk_company_invitations (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.tuktuk_company_accounts(id),
  email_normalized text not null check(email_normalized=lower(btrim(email_normalized)) and length(email_normalized)<=320),
  created_by uuid not null,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  consumed_at timestamptz,
  consumed_by uuid,
  revoked_at timestamptz,
  check(expires_at>created_at),
  check((consumed_at is null) = (consumed_by is null))
);
create unique index tuktuk_company_one_pending_invite on app_private.tuktuk_company_invitations(company_id,email_normalized) where consumed_at is null and revoked_at is null;
create table app_private.tuktuk_company_access_audit (
  id uuid primary key default gen_random_uuid(), company_id uuid not null references public.tuktuk_company_accounts(id),
  actor uuid not null, event text not null, target_user uuid, contract_version integer, invitation_id uuid,
  happened_at timestamptz not null default now()
);

alter table public.tuktuk_company_accounts enable row level security;
alter table public.tuktuk_company_memberships enable row level security;
alter table app_private.tuktuk_company_contract_versions enable row level security;
alter table app_private.tuktuk_company_invitations enable row level security;
alter table app_private.tuktuk_company_access_audit enable row level security;
revoke all on public.tuktuk_company_accounts,public.tuktuk_company_memberships,app_private.tuktuk_company_contract_versions,app_private.tuktuk_company_invitations,app_private.tuktuk_company_access_audit from public,anon,authenticated;
grant select on public.tuktuk_company_accounts,public.tuktuk_company_memberships to authenticated;

create function app_private.tuktuk_company_actor() returns uuid language sql stable security definer set search_path='' as $$
  select u.id from auth.users u where u.id=auth.uid() and u.email_confirmed_at is not null and u.deleted_at is null
    and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=now()
$$;
create function app_private.tuktuk_company_manager(p_project uuid) returns boolean language sql stable security definer set search_path='' as $$
  select app_private.tuktuk_company_actor() is not null and exists(select 1 from public.projects p where p.id=p_project and p.slug='tuktuk-control')
   and coalesce(app_private.has_project_permission(p_project,'members.manage'),false)
$$;
create function app_private.tuktuk_company_member(p_company uuid,p_project uuid) returns boolean language sql stable security definer set search_path='' as $$
  select exists(select 1 from public.tuktuk_company_memberships m join public.tuktuk_company_accounts c on c.id=m.company_id and c.project_id=m.project_id
   where m.company_id=p_company and m.project_id=p_project and m.user_id=app_private.tuktuk_company_actor() and m.active and c.active)
$$;
create policy tuktuk_company_accounts_read on public.tuktuk_company_accounts for select to authenticated
  using (app_private.tuktuk_company_manager(project_id) or app_private.tuktuk_company_member(id,project_id));
create policy tuktuk_company_memberships_read on public.tuktuk_company_memberships for select to authenticated
  using (app_private.tuktuk_company_manager(project_id) or (user_id=app_private.tuktuk_company_actor() and app_private.tuktuk_company_member(company_id,project_id)));

create function app_private.tuktuk_company_save_contract(p_project uuid,p_company uuid,p_name text,p_usd_cents integer,p_commission_bps integer,p_helper_cup_cents bigint default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype; a uuid:=app_private.tuktuk_company_actor(); v integer; helper bigint;
begin
  if not app_private.tuktuk_company_manager(p_project) then raise exception 'COMPANY_FORBIDDEN' using errcode='42501'; end if;
  if p_name is null or length(btrim(p_name)) not between 1 and 70 or p_usd_cents is null or p_usd_cents not between 1 and 1000000 or p_commission_bps is null or p_commission_bps not between 0 and 10000 or p_helper_cup_cents is not null and p_helper_cup_cents not between 0 and 100000000 then raise exception 'INVALID_CONTRACT' using errcode='22023'; end if;
  if p_company is null then
    insert into public.tuktuk_company_accounts(project_id,name) values(p_project,btrim(p_name)) returning * into c;
    v:=1; helper:=coalesce(p_helper_cup_cents,0);
  else
    select * into c from public.tuktuk_company_accounts where id=p_company and project_id=p_project and active for update;
    if not found then raise exception 'COMPANY_FORBIDDEN' using errcode='42501'; end if;
    v:=c.current_version+1;
    select coalesce(p_helper_cup_cents,helper_cup_cents) into strict helper from app_private.tuktuk_company_contract_versions where company_id=c.id and version=c.current_version;
    update public.tuktuk_company_accounts set name=btrim(p_name),current_version=v where id=c.id;
  end if;
  insert into app_private.tuktuk_company_contract_versions(company_id,version,company_name,usd_cents_per_delivery,commission_bps,helper_cup_cents,created_by)
    values(c.id,v,btrim(p_name),p_usd_cents,p_commission_bps,helper,a);
  insert into app_private.tuktuk_company_access_audit(company_id,actor,event,contract_version) values(c.id,a,'contract_saved',v);
  return jsonb_build_object('company_id',c.id,'version',v);
end $$;
create function app_private.tuktuk_company_contract_history(p_company uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare p uuid;
begin
  select project_id into p from public.tuktuk_company_accounts where id=p_company;
  if p is null or not app_private.tuktuk_company_manager(p) then raise exception 'COMPANY_FORBIDDEN' using errcode='42501'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('version',v.version,'name',v.company_name,'usd_cents',v.usd_cents_per_delivery,'commission_bps',v.commission_bps,'helper_cup_cents',v.helper_cup_cents,'created_at',v.created_at) order by v.version desc),'[]'::jsonb) from app_private.tuktuk_company_contract_versions v where v.company_id=p_company);
end $$;
create function app_private.tuktuk_company_invite(p_company uuid,p_email text,p_hours integer default 48)
returns uuid language plpgsql security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype; e text:=lower(btrim(p_email)); i uuid; a uuid:=app_private.tuktuk_company_actor();
begin
  select * into c from public.tuktuk_company_accounts where id=p_company and active for update;
  if not found or not app_private.tuktuk_company_manager(c.project_id) then raise exception 'COMPANY_FORBIDDEN' using errcode='42501'; end if;
  if e is null or length(e)>320 or e !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$' or p_hours is null or p_hours not between 1 and 168 then raise exception 'INVALID_INVITATION' using errcode='22023'; end if;
  update app_private.tuktuk_company_invitations set revoked_at=now() where company_id=c.id and email_normalized=e and consumed_at is null and revoked_at is null;
  insert into app_private.tuktuk_company_invitations(company_id,email_normalized,created_by,expires_at) values(c.id,e,a,now()+make_interval(hours=>p_hours)) returning id into i;
  insert into app_private.tuktuk_company_access_audit(company_id,actor,event,invitation_id) values(c.id,a,'invite_created',i);
  return i;
end $$;
create function app_private.tuktuk_company_claim(p_invitation uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare a uuid:=app_private.tuktuk_company_actor(); e text; i app_private.tuktuk_company_invitations%rowtype; c public.tuktuk_company_accounts%rowtype;
begin
  if a is null then raise exception 'INVITATION_FORBIDDEN' using errcode='42501';end if;
  select lower(btrim(email)) into e from auth.users where id=a;
  select company_id into i.company_id from app_private.tuktuk_company_invitations where id=p_invitation;
  select * into c from public.tuktuk_company_accounts where id=i.company_id and active for update;
  if not found then raise exception 'INVITATION_FORBIDDEN' using errcode='42501'; end if;
  select * into i from app_private.tuktuk_company_invitations where id=p_invitation and company_id=c.id for update;
  if not found or e is null or i.email_normalized is distinct from e or i.revoked_at is not null or i.consumed_at is not null or i.expires_at<=now() then raise exception 'INVITATION_FORBIDDEN' using errcode='42501';end if;
  insert into public.tuktuk_company_memberships(company_id,project_id,user_id) values(c.id,c.project_id,a)
  on conflict(company_id,user_id) do update set active=true;
  update app_private.tuktuk_company_invitations set consumed_at=now(),consumed_by=a where id=i.id;
  insert into app_private.tuktuk_company_access_audit(company_id,actor,event,target_user,invitation_id) values(c.id,a,'invite_claimed',a,i.id);
  return c.id;
end $$;
create function app_private.tuktuk_company_revoke_member(p_company uuid,p_user uuid)
returns boolean language plpgsql security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype; a uuid:=app_private.tuktuk_company_actor(); e text;
begin
  select * into c from public.tuktuk_company_accounts where id=p_company for update;
  if not found or not app_private.tuktuk_company_manager(c.project_id) then raise exception 'COMPANY_FORBIDDEN' using errcode='42501'; end if;
  update public.tuktuk_company_memberships set active=false where company_id=c.id and user_id=p_user and active;
  if not found then return false; end if;
  select lower(btrim(email)) into e from auth.users where id=p_user;
  update app_private.tuktuk_company_invitations set revoked_at=now() where company_id=c.id and email_normalized=e and consumed_at is null and revoked_at is null;
  insert into app_private.tuktuk_company_access_audit(company_id,actor,event,target_user) values(c.id,a,'member_revoked',p_user);
  return true;
end $$;
create function app_private.tuktuk_company_revoke_invite(p_company uuid,p_invite uuid)
returns boolean language plpgsql security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype; a uuid:=app_private.tuktuk_company_actor();
begin
  select * into c from public.tuktuk_company_accounts where id=p_company for update;
  if not found or not app_private.tuktuk_company_manager(c.project_id) then raise exception 'COMPANY_FORBIDDEN' using errcode='42501';end if;
  update app_private.tuktuk_company_invitations set revoked_at=now() where id=p_invite and company_id=c.id and consumed_at is null and revoked_at is null;
  if not found then return false; end if;
  insert into app_private.tuktuk_company_access_audit(company_id,actor,event,invitation_id) values(c.id,a,'invite_revoked',p_invite);
  return true;
end $$;
-- Read-only estimator. This is not an order/quote submission and never reserves a driver or funds.
-- A future server-validated order submission must persist the returned contract version and exact rate atomically.
create function app_private.tuktuk_company_price_preview(p_company uuid,p_deliveries integer,p_routes integer default null)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype; v app_private.tuktuk_company_contract_versions%rowtype; r numeric; updated timestamptz; total bigint; delivery_gross bigint; helper_gross bigint; comm bigint; manager boolean; result jsonb;
begin
  select * into c from public.tuktuk_company_accounts where id=p_company and active;
  if not found then raise exception 'COMPANY_FORBIDDEN' using errcode='42501'; end if;
  manager:=app_private.tuktuk_company_manager(c.project_id);
  if not manager and not app_private.tuktuk_company_member(c.id,c.project_id) then raise exception 'COMPANY_FORBIDDEN' using errcode='42501';end if;
  if p_deliveries is null or p_deliveries not between 1 and 500 then raise exception 'INVALID_DELIVERIES' using errcode='22023'; end if;
  select * into strict v from app_private.tuktuk_company_contract_versions where company_id=c.id and version=c.current_version;
  if (v.helper_cup_cents>0 and p_routes is null) or (p_routes is not null and p_routes not between 1 and p_deliveries) then
     raise exception 'ROUTE_COUNT_REQUIRED_FOR_PREVIEW' using errcode='22023'; end if;
  select current_rate,rate_updated_at into r,updated from public.project_exchange_settings
    where project_id=c.project_id and base_currency='USD' and charge_currency='CUP' and auto_currency='USD' and auto_sync_enabled and rate_mode='automatic'
    and rate_source='elTOQUE' and last_auto_sync_status='ok' and current_rate>0 and current_rate<=100000
    and timezone('America/Havana',rate_updated_at)::date=timezone('America/Havana',now())::date;
  if r is null then raise exception 'ELTOQUE_RATE_UNAVAILABLE' using errcode='22023';end if;
  delivery_gross:=round(v.usd_cents_per_delivery*r)::bigint*p_deliveries;
  helper_gross:=v.helper_cup_cents*coalesce(p_routes,0);
  total:=delivery_gross+helper_gross;
  comm:=round(total::numeric*v.commission_bps/10000)::bigint;
  result:=jsonb_build_object('company_id',c.id,'company_name',v.company_name,'contract_version',v.version,'delivery_count',p_deliveries,'usd_cents',v.usd_cents_per_delivery::bigint*p_deliveries,'cup_cents',total,'delivery_cup_cents',delivery_gross,'helper_gross_cup_cents',helper_gross,'helper_cup_cents_per_route',v.helper_cup_cents,'route_count',p_routes,'exchange_rate',r,'exchange_updated_at',updated,'exchange_source','elTOQUE');
  if manager then result:=result||jsonb_build_object('commission_bps',v.commission_bps,'commission_cup_cents',comm,'driver_net_cup_cents',total-comm,'net_cup_cents',total-comm);end if;
  return result;
end $$;

-- Expose narrow invoker wrappers; no direct business writes. All implementation functions still authorize actor and target.
create function public.tuktuk_company_save_contract(p_project uuid,p_company uuid,p_name text,p_usd_cents integer,p_commission_bps integer,p_helper_cup_cents bigint default null) returns jsonb language sql security invoker set search_path='' as $$select app_private.tuktuk_company_save_contract($1,$2,$3,$4,$5,$6)$$;
create function public.tuktuk_company_contract_history(p_company uuid) returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_contract_history($1)$$;
create function public.tuktuk_company_invite(p_company uuid,p_email text,p_hours integer) returns uuid language sql security invoker set search_path='' as $$select app_private.tuktuk_company_invite($1,$2,$3)$$;
create function public.tuktuk_company_claim(p_invitation uuid) returns uuid language sql security invoker set search_path='' as $$select app_private.tuktuk_company_claim($1)$$;
create function public.tuktuk_company_revoke_member(p_company uuid,p_user uuid) returns boolean language sql security invoker set search_path='' as $$select app_private.tuktuk_company_revoke_member($1,$2)$$;
create function public.tuktuk_company_revoke_invite(p_company uuid,p_invite uuid) returns boolean language sql security invoker set search_path='' as $$select app_private.tuktuk_company_revoke_invite($1,$2)$$;
create function public.tuktuk_company_price_preview(p_company uuid,p_deliveries integer,p_routes integer default null) returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_price_preview($1,$2,$3)$$;
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as signature from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname in ('public','app_private') and p.proname in ('tuktuk_company_actor','tuktuk_company_manager','tuktuk_company_member','tuktuk_company_save_contract','tuktuk_company_contract_history','tuktuk_company_invite','tuktuk_company_claim','tuktuk_company_revoke_member','tuktuk_company_revoke_invite','tuktuk_company_price_preview')
  loop
    execute format('revoke all on function %s from public,anon,authenticated',f.signature);
    execute format('grant execute on function %s to authenticated',f.signature);
  end loop;
end $$;


-- CANDIDATE ONLY. Authenticated access pilot; depends ONLY on company-access candidate.
-- No orders/geometry/native jobs/payments/notifications, no user/role creation, no enabled seed.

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