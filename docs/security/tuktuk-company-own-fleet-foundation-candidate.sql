-- SOURCE-ONLY CANDIDATE. NEVER apply to production as part of a preview release.
-- Separate enterprise logistics identity/entitlement; legacy transport contracts unchanged.
-- No orders, routes, GPS, driver offers, wallet, charges, public RPCs or activation grants.
begin;

create table app_private.tuktuk_logistics_orgs_v1(
 id uuid primary key default gen_random_uuid(),
 project_id uuid not null references public.projects(id),
 transport_company_id uuid,
 own_name text,
 active boolean not null default true,
 request_key uuid not null,
 created_by uuid not null references auth.users(id),
 created_at timestamptz not null default now(),
 unique(id,project_id),
 unique(project_id,request_key),
 unique(transport_company_id,project_id),
 foreign key(transport_company_id,project_id) references public.tuktuk_company_accounts(id,project_id),
 check((transport_company_id is null and own_name is not null and own_name=btrim(own_name) and length(own_name) between 1 and 70 and own_name !~ '[[:cntrl:]]')
    or (transport_company_id is not null and own_name is null))
);
-- Separate permission to use software. Do not create a transport tariff to provision it.
create table app_private.tuktuk_own_fleet_entitlements_v1(
 org_id uuid primary key,
 project_id uuid not null,
 enabled boolean not null default false,
 enabled_at timestamptz,
 enabled_by uuid references auth.users(id),
 created_at timestamptz not null default now(),
 foreign key(org_id,project_id) references app_private.tuktuk_logistics_orgs_v1(id,project_id),
 check((enabled and enabled_at is not null and enabled_by is not null) or (not enabled and enabled_at is null and enabled_by is null))
);
create table app_private.tuktuk_own_fleet_staff_v1(
 org_id uuid not null,
 project_id uuid not null,
 user_id uuid not null references auth.users(id) on delete restrict,
 role text not null check(role in ('manager','dispatcher','driver')),
 status text not null default 'prepared' check(status in ('prepared','active','revoked')),
 prepared_by uuid not null references auth.users(id),
 prepared_at timestamptz not null default now(),
 activated_at timestamptz,
 revoked_at timestamptz,
 primary key(org_id,user_id),
 foreign key(org_id,project_id) references app_private.tuktuk_logistics_orgs_v1(id,project_id),
 check((status='prepared' and activated_at is null and revoked_at is null) or
       (status='active' and activated_at is not null and revoked_at is null) or
       (status='revoked' and revoked_at is not null)),
 check(activated_at is null or activated_at>=prepared_at),
 check(revoked_at is null or revoked_at>=prepared_at)
);
create index tuktuk_own_fleet_staff_actor_v1 on app_private.tuktuk_own_fleet_staff_v1(user_id,project_id,org_id) where status='active';
create table app_private.tuktuk_own_fleet_vehicles_v1(
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null,
 project_id uuid not null,
 vehicle_code text not null check(vehicle_code=btrim(vehicle_code) and length(vehicle_code) between 1 and 40 and vehicle_code !~ '[[:cntrl:]]'),
 category text not null check(category in ('moto','bicitaxi','triciclo','auto','furgoneta','camion','otro')),
 max_weight_g bigint check(max_weight_g between 1 and 100000000),
 cargo_length_mm integer check(cargo_length_mm between 1 and 30000),
 cargo_width_mm integer check(cargo_width_mm between 1 and 30000),
 cargo_height_mm integer check(cargo_height_mm between 1 and 30000),
 status text not null default 'prepared' check(status in ('prepared','active','retired')),
 prepared_by uuid not null references auth.users(id),
 prepared_at timestamptz not null default now(),
 unique(id,org_id,project_id),
 foreign key(org_id,project_id) references app_private.tuktuk_logistics_orgs_v1(id,project_id)
);
create unique index tuktuk_own_fleet_vehicle_code_v1 on app_private.tuktuk_own_fleet_vehicles_v1(org_id,lower(vehicle_code));
create index tuktuk_own_fleet_vehicle_roster_v1 on app_private.tuktuk_own_fleet_vehicles_v1(org_id,project_id,status,id);
create index tuktuk_logistics_org_project_v1 on app_private.tuktuk_logistics_orgs_v1(project_id,active,id);
alter table app_private.tuktuk_logistics_orgs_v1 enable row level security;
alter table app_private.tuktuk_own_fleet_entitlements_v1 enable row level security;
alter table app_private.tuktuk_own_fleet_staff_v1 enable row level security;
alter table app_private.tuktuk_own_fleet_vehicles_v1 enable row level security;
revoke all on app_private.tuktuk_logistics_orgs_v1,app_private.tuktuk_own_fleet_entitlements_v1,
 app_private.tuktuk_own_fleet_staff_v1,app_private.tuktuk_own_fleet_vehicles_v1 from public,anon,authenticated,service_role;

-- Owner preparation only, not merely someone with generic project membership.
create function app_private.tuktuk_own_fleet_admin_v1(p_project uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select coalesce(app_private.tuktuk_company_actor() is not null
  and exists(select 1 from public.projects p where p.id=p_project and p.slug='tuktuk-control' and p.owner_id=app_private.tuktuk_company_actor())
  and app_private.tuktuk_company_manager(p_project)
  and app_private.has_project_permission(p_project,'marketplace.manage'),false)
$$;
-- One stable logistics organization identity; existing transport account is optional and linked
-- one-to-one only by an explicit owner decision. Never create/alter a legacy contract.
create function app_private.tuktuk_logistics_prepare_org_v1(p_project uuid,p_transport_company uuid,p_own_name text,p_key uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare org app_private.tuktuk_logistics_orgs_v1%rowtype; n text:=btrim(p_own_name); actor uuid:=app_private.tuktuk_company_actor();
begin
 if not app_private.tuktuk_own_fleet_admin_v1(p_project) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501'; end if;
 if p_key is null or (p_transport_company is null and (n is null or length(n) not between 1 and 70 or n ~ '[[:cntrl:]]')) or
    (p_transport_company is not null and p_own_name is not null) then raise exception 'OWN_FLEET_ORG_INVALID' using errcode='22023'; end if;
 perform 1 from public.projects where id=p_project and slug='tuktuk-control' and owner_id=actor for update;
 if not found or not app_private.tuktuk_own_fleet_admin_v1(p_project) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501'; end if;
 if p_transport_company is not null then
  perform 1 from public.tuktuk_company_accounts c where c.id=p_transport_company and c.project_id=p_project for share;
  if not found then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501'; end if;
 end if;
 select * into org from app_private.tuktuk_logistics_orgs_v1 where project_id=p_project and request_key=p_key for update;
 if found then
  if not org.active or org.transport_company_id is distinct from p_transport_company or org.own_name is distinct from n then raise exception 'OWN_FLEET_REQUEST_CONFLICT' using errcode='22023'; end if;
  return org.id;
 end if;
 if p_transport_company is not null then
  select * into org from app_private.tuktuk_logistics_orgs_v1 where project_id=p_project and transport_company_id=p_transport_company for update;
  if found then
   -- A new request key is not silently rebound to another historical action.
   raise exception 'OWN_FLEET_ORG_LINK_EXISTS' using errcode='23505';
  end if;
 end if;
 insert into app_private.tuktuk_logistics_orgs_v1(project_id,transport_company_id,own_name,request_key,created_by)
 values(p_project,p_transport_company,n,p_key,actor) returning * into org;
 insert into app_private.tuktuk_own_fleet_entitlements_v1(org_id,project_id) values(org.id,p_project);
 return org.id;
end $$;

-- Prepare a known, already-confirmed identity. Does not create Auth accounts, project
-- membership, transport conductor status, wallet, invitation, role claim or active access.
create function app_private.tuktuk_own_fleet_prepare_staff_v1(p_project uuid,p_org uuid,p_user uuid,p_role text)
returns uuid language plpgsql security definer set search_path='' as $$
declare org app_private.tuktuk_logistics_orgs_v1%rowtype; staff app_private.tuktuk_own_fleet_staff_v1%rowtype;
begin
 if not app_private.tuktuk_own_fleet_admin_v1(p_project) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501'; end if;
 if p_role is null or p_role not in ('manager','dispatcher','driver') or p_user is null then raise exception 'OWN_FLEET_STAFF_INVALID' using errcode='22023'; end if;
 select * into org from app_private.tuktuk_logistics_orgs_v1 where id=p_org and project_id=p_project and active for update;
 if not found or not exists(select 1 from app_private.tuktuk_own_fleet_entitlements_v1 where org_id=p_org and project_id=p_project)
 then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501'; end if;
 if not exists(select 1 from auth.users u where u.id=p_user and u.email_confirmed_at is not null and u.deleted_at is null
  and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=now())
  or exists(select 1 from public.project_members m where m.project_id=p_project and m.user_id=p_user)
  or exists(select 1 from public.projects p where p.id=p_project and p.owner_id=p_user)
 then raise exception 'OWN_FLEET_STAFF_IDENTITY_INVALID' using errcode='22023'; end if;
 select * into staff from app_private.tuktuk_own_fleet_staff_v1 where org_id=p_org and project_id=p_project and user_id=p_user for update;
 if found then
  if staff.role is distinct from p_role or staff.status<>'prepared' then raise exception 'OWN_FLEET_STAFF_CONFLICT' using errcode='22023'; end if;
  return staff.user_id;
 end if;
 insert into app_private.tuktuk_own_fleet_staff_v1(org_id,project_id,user_id,role,prepared_by)
 values(p_org,p_project,p_user,p_role,app_private.tuktuk_company_actor());
 return p_user;
end $$;

-- Capacity is not assumed; NULL remains unknown and future assignment must validate it.
create function app_private.tuktuk_own_fleet_prepare_vehicle_v1(p_project uuid,p_org uuid,p_code text,p_category text,
 p_weight_g bigint,p_length_mm integer,p_width_mm integer,p_height_mm integer)
returns uuid language plpgsql security definer set search_path='' as $$
declare org app_private.tuktuk_logistics_orgs_v1%rowtype; vehicle app_private.tuktuk_own_fleet_vehicles_v1%rowtype; code text:=btrim(p_code);
begin
 if not app_private.tuktuk_own_fleet_admin_v1(p_project) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501'; end if;
 if code is null or length(code) not between 1 and 40 or code ~ '[[:cntrl:]]' or p_category is null or p_category not in ('moto','bicitaxi','triciclo','auto','furgoneta','camion','otro')
  or (p_weight_g is not null and p_weight_g not between 1 and 100000000)
  or (p_length_mm is not null and p_length_mm not between 1 and 30000)
  or (p_width_mm is not null and p_width_mm not between 1 and 30000)
  or (p_height_mm is not null and p_height_mm not between 1 and 30000)
 then raise exception 'OWN_FLEET_VEHICLE_INVALID' using errcode='22023'; end if;
 select * into org from app_private.tuktuk_logistics_orgs_v1 where id=p_org and project_id=p_project and active for update;
 if not found or not exists(select 1 from app_private.tuktuk_own_fleet_entitlements_v1 where org_id=p_org and project_id=p_project)
 then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501'; end if;
 select * into vehicle from app_private.tuktuk_own_fleet_vehicles_v1 where org_id=p_org and project_id=p_project and lower(vehicle_code)=lower(code) for update;
 if found then
  if vehicle.status<>'prepared' or vehicle.category is distinct from p_category or vehicle.max_weight_g is distinct from p_weight_g or
    vehicle.cargo_length_mm is distinct from p_length_mm or vehicle.cargo_width_mm is distinct from p_width_mm or vehicle.cargo_height_mm is distinct from p_height_mm
  then raise exception 'OWN_FLEET_VEHICLE_CONFLICT' using errcode='22023'; end if;
  return vehicle.id;
 end if;
 insert into app_private.tuktuk_own_fleet_vehicles_v1(org_id,project_id,vehicle_code,category,max_weight_g,cargo_length_mm,cargo_width_mm,cargo_height_mm,prepared_by)
 values(p_org,p_project,code,p_category,p_weight_g,p_length_mm,p_width_mm,p_height_mm,app_private.tuktuk_company_actor())
 returning * into vehicle;
 return vehicle.id;
end $$;

-- Future read boundary. An activated tenant and active staff identity are both required.
-- Canonical Auth is checked every time; native roles, wallet and verification are not used.
-- A legacy transport deactivation cannot silently deactivate the separately authorized software.
-- General company suspension must explicitly deactivate this organization/entitlement as well.
create function app_private.tuktuk_own_fleet_context_v1(p_project uuid,p_org uuid)
returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('org_id',o.id,'project_id',o.project_id,'name',coalesce(c.name,o.own_name),'role',s.role,'service','own_fleet')
 from app_private.tuktuk_logistics_orgs_v1 o
 join public.projects p on p.id=o.project_id and p.slug='tuktuk-control'
 join app_private.tuktuk_own_fleet_entitlements_v1 e on e.org_id=o.id and e.project_id=o.project_id and e.enabled
 join app_private.tuktuk_own_fleet_staff_v1 s on s.org_id=o.id and s.project_id=o.project_id and s.status='active'
 left join public.tuktuk_company_accounts c on c.id=o.transport_company_id and c.project_id=o.project_id
 where o.id=p_org and o.project_id=p_project and o.active
 and s.user_id=app_private.tuktuk_company_actor() and s.user_id<>p.owner_id
 and not exists(select 1 from public.project_members m where m.project_id=o.project_id and m.user_id=s.user_id)
$$;
-- Manager/dispatcher can inspect their own active vehicles only. A driver cannot list
-- the fleet. Their assigned-only route read path is a separate future development.
create function app_private.tuktuk_own_fleet_roster_v1(p_project uuid,p_org uuid,p_limit integer default 100)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare context jsonb:=app_private.tuktuk_own_fleet_context_v1(p_project,p_org); r jsonb;
begin
 if context is null or context->>'role' not in ('manager','dispatcher') then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501'; end if;
 if p_limit is null or p_limit not between 1 and 200 then raise exception 'OWN_FLEET_LIMIT' using errcode='22023'; end if;
 select coalesce(jsonb_agg(to_jsonb(v) order by v.vehicle_code,v.id),'[]'::jsonb) into r from (
  select id,vehicle_code,category,max_weight_g,cargo_length_mm,cargo_width_mm,cargo_height_mm
  from app_private.tuktuk_own_fleet_vehicles_v1 where org_id=p_org and project_id=p_project and status='active'
  order by vehicle_code,id limit p_limit
 ) v;
 return r;
end $$;
-- Owner-only preparation summary to support a single company identity in a future Admin view.
-- Never return legacy transport tariff, balance, internal contact or staff PII here.
create function app_private.tuktuk_own_fleet_admin_orgs_v1(p_project uuid,p_limit integer default 100)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare r jsonb;
begin
 if not app_private.tuktuk_own_fleet_admin_v1(p_project) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501'; end if;
 if p_limit is null or p_limit not between 1 and 200 then raise exception 'OWN_FLEET_LIMIT' using errcode='22023'; end if;
 select coalesce(jsonb_agg(to_jsonb(v) order by v.name,v.org_id),'[]'::jsonb) into r from (
  select o.id as org_id,o.transport_company_id,coalesce(c.name,o.own_name) as name,o.active,e.enabled as own_fleet_enabled,
   (select count(*) from app_private.tuktuk_own_fleet_staff_v1 s where s.org_id=o.id and s.project_id=o.project_id and s.status='active') as staff_active,
   (select count(*) from app_private.tuktuk_own_fleet_vehicles_v1 s where s.org_id=o.id and s.project_id=o.project_id and s.status='active') as vehicles_active
  from app_private.tuktuk_logistics_orgs_v1 o
  join app_private.tuktuk_own_fleet_entitlements_v1 e on e.org_id=o.id and e.project_id=o.project_id
  left join public.tuktuk_company_accounts c on c.id=o.transport_company_id and c.project_id=o.project_id
  where o.project_id=p_project order by coalesce(c.name,o.own_name),o.id limit p_limit
 ) v;
 return r;
end $$;
revoke all on function app_private.tuktuk_own_fleet_admin_v1(uuid),
 app_private.tuktuk_logistics_prepare_org_v1(uuid,uuid,text,uuid),
 app_private.tuktuk_own_fleet_prepare_staff_v1(uuid,uuid,uuid,text),
 app_private.tuktuk_own_fleet_prepare_vehicle_v1(uuid,uuid,text,text,bigint,integer,integer,integer),
 app_private.tuktuk_own_fleet_context_v1(uuid,uuid),
 app_private.tuktuk_own_fleet_roster_v1(uuid,uuid,integer),
 app_private.tuktuk_own_fleet_admin_orgs_v1(uuid,integer)
 from public,anon,authenticated,service_role;
commit;
