-- SOURCE ONLY. Owner-scoped configuration; no grants, seed, activation, execution-policy or wallet operations.
begin;
create table app_private.tuktuk_own_fleet_configuration_events_v1(
 id uuid primary key default gen_random_uuid(),project_id uuid not null,org_id uuid not null,
 kind text not null check(kind in ('entitlement','staff','vehicle')),entity_id uuid not null,
 revision integer not null check(revision>0),request_key uuid not null,
 previous_state text not null,next_state text not null,reason text not null check(length(btrim(reason)) between 3 and 250 and reason !~ '[[:cntrl:]]'),
 actor uuid not null references auth.users(id),happened_at timestamptz not null default clock_timestamp(),
 foreign key(org_id,project_id) references app_private.tuktuk_logistics_orgs_v1(id,project_id),
 unique(org_id,kind,entity_id,revision),unique(org_id,request_key)
);
alter table app_private.tuktuk_own_fleet_configuration_events_v1 enable row level security;
revoke all on app_private.tuktuk_own_fleet_configuration_events_v1 from public,anon,authenticated,service_role;
create trigger own_fleet_configuration_event_immutable before update or delete on app_private.tuktuk_own_fleet_configuration_events_v1 for each row execute function app_private.tuktuk_own_fleet_immutable_v1();
create function app_private.tuktuk_own_fleet_config_revision_v1(p_org uuid,p_kind text,p_entity uuid) returns integer language sql stable security definer set search_path='' as $$
 select coalesce(max(e.revision),0) from app_private.tuktuk_own_fleet_configuration_events_v1 e where e.org_id=p_org and e.kind=p_kind and e.entity_id=p_entity
$$;
create function app_private.tuktuk_own_fleet_config_read_v1(p_project uuid,p_company uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare o app_private.tuktuk_logistics_orgs_v1%rowtype;result jsonb;
begin
 if not app_private.tuktuk_own_fleet_admin_v1(p_project) or not exists(select 1 from public.tuktuk_company_accounts where id=p_company and project_id=p_project and active) then raise exception 'OWN_FLEET_CONFIG_FORBIDDEN' using errcode='42501';end if;
 select * into o from app_private.tuktuk_logistics_orgs_v1 where project_id=p_project and transport_company_id=p_company and active;
 if not found then return jsonb_build_object('company_id',p_company,'org_id',null,'entitlement',null,'staff','[]'::jsonb,'vehicles','[]'::jsonb,'audit','[]'::jsonb);end if;
 select jsonb_build_object('company_id',p_company,'org_id',o.id,'entitlement',
  (select jsonb_build_object('state',case when e.enabled then 'enabled' else 'disabled' end,'revision',app_private.tuktuk_own_fleet_config_revision_v1(o.id,'entitlement',o.id)) from app_private.tuktuk_own_fleet_entitlements_v1 e where e.org_id=o.id and e.project_id=p_project),
  'staff',coalesce((select jsonb_agg(to_jsonb(x) order by x.role,x.email,x.id) from (select s.user_id id,u.email,s.role,s.status state,app_private.tuktuk_own_fleet_config_revision_v1(o.id,'staff',s.user_id) revision from app_private.tuktuk_own_fleet_staff_v1 s join auth.users u on u.id=s.user_id where s.org_id=o.id and s.project_id=p_project order by s.user_id limit 200)x),'[]'::jsonb),
  'vehicles',coalesce((select jsonb_agg(to_jsonb(x) order by x.code,x.id) from (select v.id,v.vehicle_code code,v.category,v.status state,app_private.tuktuk_own_fleet_config_revision_v1(o.id,'vehicle',v.id) revision,exists(select 1 from app_private.tuktuk_own_fleet_physical_identity_v1 i where i.org_id=o.id and i.project_id=p_project and i.vehicle_id=v.id) identity_recorded from app_private.tuktuk_own_fleet_vehicles_v1 v where v.org_id=o.id and v.project_id=p_project order by v.id limit 200)x),'[]'::jsonb),
  'audit',coalesce((select jsonb_agg(to_jsonb(x) order by x.happened_at desc,x.id) from (select e.id,e.kind,e.entity_id,e.revision,e.previous_state,e.next_state,e.reason,e.actor,e.happened_at from app_private.tuktuk_own_fleet_configuration_events_v1 e where e.org_id=o.id and e.project_id=p_project order by e.happened_at desc,e.id limit 20)x),'[]'::jsonb))
 into result;
 return result;
end $$;
-- Every transition is owner-only, exact organization/tenant, expected version and state.
-- All starts lock the same organization before taking entitlement/staff/vehicle locks.
-- For active custody, force a normal close first rather than strand occupancy or invent a completion.
create function app_private.tuktuk_own_fleet_config_change_v1(p_project uuid,p_company uuid,p_org uuid,p_kind text,p_entity uuid,p_expected integer,p_before text,p_after text,p_reason text,p_key uuid,p_confirmed boolean)
returns jsonb language plpgsql security definer set search_path='' as $$
declare a uuid:=app_private.tuktuk_company_actor();prior app_private.tuktuk_own_fleet_configuration_events_v1%rowtype;
 state text;current_revision integer;staff_role text;identity_id uuid;result uuid;why text:=btrim(p_reason);
begin
 if not app_private.tuktuk_own_fleet_admin_v1(p_project) or p_confirmed is distinct from true then raise exception 'OWN_FLEET_CONFIG_FORBIDDEN' using errcode='42501';end if;
 if p_key is null or p_entity is null or p_expected is null or p_expected<0 or p_kind is null or p_kind not in('entitlement','staff','vehicle') or p_before is null or p_after is null or p_before=p_after or why is null or length(why) not between 3 and 250 or why ~ '[[:cntrl:]]' then raise exception 'OWN_FLEET_CONFIG_INVALID' using errcode='22023';end if;
 perform 1 from public.projects where id=p_project and owner_id=a and slug='tuktuk-control' for update;
 if not found or not app_private.tuktuk_own_fleet_admin_v1(p_project) then raise exception 'OWN_FLEET_CONFIG_FORBIDDEN' using errcode='42501';end if;
 perform 1 from public.tuktuk_company_accounts where id=p_company and project_id=p_project and active for share;
 if not found then raise exception 'OWN_FLEET_CONFIG_FORBIDDEN' using errcode='42501';end if;
 perform 1 from app_private.tuktuk_logistics_orgs_v1 where id=p_org and project_id=p_project and transport_company_id=p_company and active for update;
 if not found then raise exception 'OWN_FLEET_CONFIG_FORBIDDEN' using errcode='42501';end if;
 select * into prior from app_private.tuktuk_own_fleet_configuration_events_v1 where org_id=p_org and request_key=p_key;
 if found then
  if prior.actor<>a or prior.kind<>p_kind or prior.entity_id<>p_entity or prior.revision<>p_expected+1 or prior.previous_state<>p_before or prior.next_state<>p_after or prior.reason<>why then raise exception 'OWN_FLEET_CONFIG_REQUEST_CONFLICT' using errcode='22023';end if;
  return jsonb_build_object('event_id',prior.id,'revision',prior.revision,'state',prior.next_state);
 end if;
 if p_kind='entitlement' then
  if p_entity<>p_org then raise exception 'OWN_FLEET_CONFIG_FORBIDDEN' using errcode='42501';end if;
  select case when enabled then 'enabled' else 'disabled' end into state from app_private.tuktuk_own_fleet_entitlements_v1 where org_id=p_org and project_id=p_project for update;
 elsif p_kind='staff' then
  select status,role into state,staff_role from app_private.tuktuk_own_fleet_staff_v1 where org_id=p_org and project_id=p_project and user_id=p_entity for update;
 else
  select status into state from app_private.tuktuk_own_fleet_vehicles_v1 where org_id=p_org and project_id=p_project and id=p_entity for update;
 end if;
 if state is null then raise exception 'OWN_FLEET_CONFIG_FORBIDDEN' using errcode='42501';end if;
 current_revision:=app_private.tuktuk_own_fleet_config_revision_v1(p_org,p_kind,p_entity);
 if current_revision<>p_expected or state<>p_before then raise exception 'OWN_FLEET_CONFIG_STALE' using errcode='40001';end if;
 if p_kind='entitlement' and ((p_before='disabled' and p_after='enabled') or (p_before='enabled' and p_after='disabled')) then
  if p_after='enabled' and not exists(select 1 from app_private.tuktuk_own_fleet_staff_v1 s join auth.users u on u.id=s.user_id where s.org_id=p_org and s.project_id=p_project and s.role='manager' and s.status='active' and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=now() and exists(select 1 from auth.identities i where i.user_id=u.id and i.provider='google') and not exists(select 1 from public.project_members m where m.project_id=p_project and m.user_id=u.id)) then raise exception 'OWN_FLEET_CONFIG_MANAGER_REQUIRED' using errcode='22023';end if;
  if p_after='disabled' and exists(select 1 from app_private.tuktuk_own_fleet_active_occupancies_v1 z where z.project_id=p_project and z.org_id=p_org and z.released_at is null) then raise exception 'OWN_FLEET_CONFIG_CLOSE_ACTIVE_DAY' using errcode='42501';end if;
  update app_private.tuktuk_own_fleet_entitlements_v1 set enabled=p_after='enabled',enabled_at=case when p_after='enabled' then clock_timestamp() end,enabled_by=case when p_after='enabled' then a end where org_id=p_org and project_id=p_project;
 elsif p_kind='staff' and ((p_before='prepared' and p_after in ('active','revoked')) or (p_before='active' and p_after='revoked')) then
  if p_after='active' and (not exists(select 1 from auth.users u where u.id=p_entity and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=now() and exists(select 1 from auth.identities i where i.user_id=u.id and i.provider='google')) or exists(select 1 from public.project_members m where m.project_id=p_project and m.user_id=p_entity) or p_entity=a) then raise exception 'OWN_FLEET_CONFIG_IDENTITY_INVALID' using errcode='22023';end if;
  if p_after='revoked' and staff_role='driver' and exists(select 1 from app_private.tuktuk_own_fleet_active_occupancies_v1 z where z.project_id=p_project and z.org_id=p_org and z.driver_id=p_entity and z.released_at is null) then raise exception 'OWN_FLEET_CONFIG_CLOSE_ACTIVE_DAY' using errcode='42501';end if;
  update app_private.tuktuk_own_fleet_staff_v1 set status=p_after,activated_at=case when p_after='active' then clock_timestamp() else activated_at end,revoked_at=case when p_after='revoked' then clock_timestamp() else null end where org_id=p_org and project_id=p_project and user_id=p_entity;
 elsif p_kind='vehicle' and ((p_before='prepared' and p_after in ('active','retired')) or (p_before='active' and p_after='retired')) then
  if p_after='retired' and exists(select 1 from app_private.tuktuk_own_fleet_active_occupancies_v1 z where z.project_id=p_project and z.org_id=p_org and z.vehicle_id=p_entity and z.released_at is null) then raise exception 'OWN_FLEET_CONFIG_CLOSE_ACTIVE_DAY' using errcode='42501';end if;
  update app_private.tuktuk_own_fleet_vehicles_v1 set status=p_after where org_id=p_org and project_id=p_project and id=p_entity;
  if p_after='active' then select id into identity_id from app_private.tuktuk_own_fleet_physical_identity_v1 where org_id=p_org and project_id=p_project and vehicle_id=p_entity; if identity_id is null or not app_private.tuktuk_own_fleet_physical_ready_v1(identity_id,p_project,p_org,p_entity) then raise exception 'OWN_FLEET_CONFIG_PHYSICAL_REQUIRED' using errcode='22023';end if;end if;
 else raise exception 'OWN_FLEET_CONFIG_TRANSITION_INVALID' using errcode='22023';end if;
 insert into app_private.tuktuk_own_fleet_configuration_events_v1(project_id,org_id,kind,entity_id,revision,request_key,previous_state,next_state,reason,actor)
 values(p_project,p_org,p_kind,p_entity,p_expected+1,p_key,p_before,p_after,why,a) returning id into result;
 return jsonb_build_object('event_id',result,'revision',p_expected+1,'state',p_after);
end $$;
create function public.tuktuk_fleet_config_read_v1(p_project uuid,p_company uuid) returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_config_read_v1($1,$2)$$;
create function public.tuktuk_fleet_config_change_v1(p_project uuid,p_company uuid,p_org uuid,p_kind text,p_entity uuid,p_expected integer,p_before text,p_after text,p_reason text,p_key uuid,p_confirmed boolean) returns jsonb language sql security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_config_change_v1($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11)$$;
revoke all on function app_private.tuktuk_own_fleet_config_revision_v1(uuid,text,uuid),app_private.tuktuk_own_fleet_config_read_v1(uuid,uuid),app_private.tuktuk_own_fleet_config_change_v1(uuid,uuid,uuid,text,uuid,integer,text,text,text,uuid,boolean),public.tuktuk_fleet_config_read_v1(uuid,uuid),public.tuktuk_fleet_config_change_v1(uuid,uuid,uuid,text,uuid,integer,text,text,text,uuid,boolean) from public,anon,authenticated,service_role;
commit;
