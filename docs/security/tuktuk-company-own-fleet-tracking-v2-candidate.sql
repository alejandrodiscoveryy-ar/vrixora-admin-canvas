-- SOURCE ONLY. Requires the complete reviewed own-fleet execution/read chain.
-- No data, policy enablement, invitations, new account/contract, dispatch, wallet or grants.
-- Integrates with the existing private company tracking projection only after separate approval.
begin;
create table app_private.tuktuk_own_fleet_tracking_latest_v2(
 execution_id uuid primary key references app_private.tuktuk_own_fleet_execution_days_v1(id),
 driver_id uuid not null,shared_at timestamptz not null,
 revoked_at timestamptz check(revoked_at>=shared_at),
 latitude numeric check(latitude between 22.7 and 23.35),
 longitude numeric check(longitude between -82.75 and -81.95),
 accuracy_m numeric check(accuracy_m between 0 and 300),
 captured_at timestamptz,received_at timestamptz,
 check ((latitude is null and longitude is null and accuracy_m is null and captured_at is null and received_at is null)
 or (latitude is not null and longitude is not null and accuracy_m is not null and captured_at is not null and received_at>=captured_at))
);
alter table app_private.tuktuk_own_fleet_tracking_latest_v2 enable row level security;
revoke all on app_private.tuktuk_own_fleet_tracking_latest_v2 from public,anon,authenticated,service_role;

-- No native vehicle or wallet identity is inferred. Own staff and vehicle are independently authorized.
create function app_private.tuktuk_own_fleet_tracking_active_v2(p_execution uuid,p_driver uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(
  select 1 from app_private.tuktuk_own_fleet_execution_days_v1 d
  join app_private.tuktuk_logistics_orgs_v1 o on o.id=d.org_id and o.project_id=d.project_id and o.active
  join app_private.tuktuk_own_fleet_entitlements_v1 et on et.org_id=o.id and et.project_id=o.project_id and et.enabled
  join app_private.tuktuk_own_fleet_vehicles_v1 v on v.id=d.vehicle_id and v.org_id=d.org_id and v.project_id=d.project_id and v.status='active'
  join app_private.tuktuk_own_fleet_active_occupancies_v1 occ on occ.id=d.occupancy_id and occ.project_id=d.project_id and occ.org_id=d.org_id and occ.draft_id=d.draft_id and occ.preselection_id=d.preselection_id and occ.route_ordinal=d.route_ordinal and occ.vehicle_id=d.vehicle_id and occ.driver_id=d.driver_id and occ.released_at is null
  where d.id=p_execution and d.driver_id=p_driver
  and (d.started_at at time zone 'America/Havana')::date=(now() at time zone 'America/Havana')::date
  and app_private.tuktuk_own_fleet_active_driver_v1(d.project_id,d.org_id,d.driver_id)
  and not exists(select 1 from app_private.tuktuk_own_fleet_day_closures_v1 cl where cl.execution_id=d.id)
  -- Defense in depth: the own-fleet shared-occupancy interlock must be installed.
  and not exists(select 1 from app_private.tuktuk_company_route_occupancies_v3 dc where dc.project_id=d.project_id and dc.driver_id=d.driver_id and dc.released_at is null)
  and not exists(select 1 from app_private.tuktuk_company_manual_tracking_v1 mt join app_private.tuktuk_company_manual_journals_v1 mj on mj.id=mt.journal_id where mt.driver_id=d.driver_id and mt.revoked_at is null and mj.project_id=d.project_id and mj.service_date=(now() at time zone 'America/Havana')::date)
  and not exists(select 1 from public.job_assignments a join public.jobs j on j.id=a.job_id and j.project_id=a.project_id where a.project_id=d.project_id and a.driver_user_id=d.driver_id and a.completed_at is null and j.status in ('accepted','en_route','pickup','in_progress','incident'))
 );
$$;
create function app_private.tuktuk_own_fleet_tracking_scope_read_v2(p_project uuid,p_company uuid,p_org uuid,p_portal boolean)
returns boolean language sql stable security definer set search_path='' as $$
 select coalesce(exists(select 1 from app_private.tuktuk_logistics_orgs_v1 o
 join app_private.tuktuk_own_fleet_entitlements_v1 et on et.org_id=o.id and et.project_id=o.project_id and et.enabled
 join public.tuktuk_company_accounts c on c.id=o.transport_company_id and c.project_id=o.project_id and c.active
 where o.id=p_org and o.project_id=p_project and o.active and (p_company is null or c.id=p_company)
 and ((p_portal is true and p_company=c.id and app_private.tuktuk_company_access_pilot_context(c.id) is not null and app_private.tuktuk_own_fleet_planner_v1(p_project,o.id))
 or (p_portal is false and app_private.tuktuk_own_fleet_admin_v1(p_project)))),false)
$$;

-- Only confirmed executions today. Read the reviewed points and immutable outcome leaf,
-- not recipient contacts, order contents, notes, evidence/media URLs or private financial terms.
create function app_private.tuktuk_own_fleet_tracking_projection_v2(p_project uuid,p_company uuid,p_day date,p_portal boolean)
returns jsonb language sql stable security definer set search_path='' as $$
with eligible as (
 select d.*,o.transport_company_id company_id,c.name company_name,pf.display_name driver_name,v.vehicle_code,
  r.points,cl.closed_at,cl.not_performed,cl.incidents,occ.released_at
 from app_private.tuktuk_own_fleet_execution_days_v1 d
 join app_private.tuktuk_logistics_orgs_v1 o on o.id=d.org_id and o.project_id=d.project_id
 join public.tuktuk_company_accounts c on c.id=o.transport_company_id and c.project_id=d.project_id
 join app_private.tuktuk_own_fleet_vehicles_v1 v on v.id=d.vehicle_id and v.org_id=d.org_id and v.project_id=d.project_id
 join app_private.tuktuk_own_fleet_active_occupancies_v1 occ on occ.id=d.occupancy_id and occ.project_id=d.project_id and occ.org_id=d.org_id and occ.draft_id=d.draft_id and occ.preselection_id=d.preselection_id and occ.route_ordinal=d.route_ordinal and occ.vehicle_id=d.vehicle_id and occ.driver_id=d.driver_id
 join app_private.tuktuk_own_fleet_network_proofs_v1 proof on proof.id=d.proof_id and proof.draft_id=d.draft_id and proof.batch_id=d.batch_id and proof.org_id=d.org_id and proof.project_id=d.project_id
 join app_private.tuktuk_own_fleet_location_reviews_v1 r on r.id=proof.review_id and r.draft_id=d.draft_id and r.batch_id=d.batch_id and r.org_id=d.org_id and r.project_id=d.project_id
 join app_private.tuktuk_own_fleet_draft_revisions_v1 dr on dr.id=d.draft_id and dr.batch_id=d.batch_id and dr.org_id=d.org_id and dr.project_id=d.project_id
 left join public.profiles pf on pf.id=d.driver_id
 left join app_private.tuktuk_own_fleet_day_closures_v1 cl on cl.execution_id=d.id
 where d.project_id=p_project and (p_company is null or o.transport_company_id=p_company)
 and p_day=(now() at time zone 'America/Havana')::date
 and dr.depart_local::date=p_day and (d.started_at at time zone 'America/Havana')::date=p_day
 and app_private.tuktuk_own_fleet_tracking_scope_read_v2(p_project,p_company,d.org_id,p_portal)
 and app_private.tuktuk_own_fleet_point_ok_v1(r.points->'pickup')
 order by o.transport_company_id,d.started_at,d.id limit 101
), projected as (
 select d.*,st.stops,st.n,
  case when d.closed_at is not null then case when coalesce(d.not_performed,0)+coalesce(d.incidents,0)>0 then 'interrupted' else 'completed' end
  when app_private.tuktuk_own_fleet_tracking_active_v2(d.id,d.driver_id) then 'in_service' else 'interrupted' end state
 from eligible d
 cross join lateral (
  select count(*) n,jsonb_agg(jsonb_build_object('ordinal',x.stop_ordinal,'lat',(d.points->'parcels'->x.parcel_key)->'lat','lon',(d.points->'parcels'->x.parcel_key)->'lon','status',x.disposition) order by x.stop_ordinal) stops
  from app_private.tuktuk_own_fleet_day_outcomes_core_v1(d.id) x
  where app_private.tuktuk_own_fleet_point_ok_v1(d.points->'parcels'->x.parcel_key) and x.disposition in ('pending','delivered','incident','not_performed')
 )st
 where st.n=d.stop_count
)
select coalesce(jsonb_agg(jsonb_build_object('id',d.id,'company_id',d.company_id,'company_name',d.company_name,'mode','own','driver_name',coalesce(nullif(btrim(d.driver_name),''),'Conductor'), 'vehicle_name',d.vehicle_code,
 'route_ordinal',d.route_ordinal,'state',d.state,
 -- The own-fleet evidence records points/legs and metrics, not the road polyline. Never draw straight fake roads.
 'geometry','[]'::jsonb,'pickup',jsonb_build_object('lat',d.points->'pickup'->'lat','lon',d.points->'pickup'->'lon'),'stops',d.stops,
 'distance_m',d.planned_distance_m,'duration_s',d.planned_duration_s,
 'gps',case when d.state='in_service' and t.revoked_at is null and t.shared_at>=d.started_at and t.captured_at>=t.shared_at and t.captured_at between now()-interval '90 seconds' and now() and t.received_at between t.captured_at and now()
 then jsonb_build_object('lat',t.latitude,'lon',t.longitude,'accuracy_m',t.accuracy_m,'captured_at',t.captured_at) end) order by d.company_id,d.started_at,d.id),'[]'::jsonb)
from projected d left join app_private.tuktuk_own_fleet_tracking_latest_v2 t on t.execution_id=d.id and t.driver_id=d.driver_id;
$$;

create function app_private.tuktuk_own_fleet_tracking_position_v2(p_project uuid,p_company uuid,p_execution uuid,p_day date,p_portal boolean)
returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('execution_id',d.id,'company_id',o.transport_company_id,'gps',jsonb_build_object('lat',t.latitude,'lon',t.longitude,'accuracy_m',t.accuracy_m,'captured_at',t.captured_at))
 from app_private.tuktuk_own_fleet_execution_days_v1 d
 join app_private.tuktuk_logistics_orgs_v1 o on o.id=d.org_id and o.project_id=d.project_id
 join app_private.tuktuk_own_fleet_tracking_latest_v2 t on t.execution_id=d.id and t.driver_id=d.driver_id and t.revoked_at is null
 where d.id=p_execution and d.project_id=p_project and (p_company is null or o.transport_company_id=p_company)
 and p_day=(now() at time zone 'America/Havana')::date and (d.started_at at time zone 'America/Havana')::date=p_day
 and app_private.tuktuk_own_fleet_tracking_scope_read_v2(p_project,p_company,d.org_id,p_portal)
 and app_private.tuktuk_own_fleet_tracking_active_v2(d.id,d.driver_id)
 and t.shared_at>=d.started_at and t.captured_at>=t.shared_at and t.captured_at between now()-interval '90 seconds' and now() and t.received_at between t.captured_at and now()
$$;

-- Explicit, current-day, revocable own driver consent; not tied to a marketplace GPS row.
create function app_private.tuktuk_own_fleet_tracking_share_v2(p_execution uuid,p_share boolean)
returns boolean language plpgsql security definer set search_path='' as $$
declare a uuid:=app_private.tuktuk_company_actor();d app_private.tuktuk_own_fleet_execution_days_v1%rowtype;
begin
 if a is null or p_share is null then raise exception 'OWN_TRACKING_FORBIDDEN' using errcode='42501';end if;
 if not p_share then update app_private.tuktuk_own_fleet_tracking_latest_v2 set revoked_at=clock_timestamp(),latitude=null,longitude=null,accuracy_m=null,captured_at=null,received_at=null where execution_id=p_execution and driver_id=a and revoked_at is null;return false;end if;
 select * into d from app_private.tuktuk_own_fleet_execution_days_v1 where id=p_execution and driver_id=a for update;
 if not found then raise exception 'OWN_TRACKING_FORBIDDEN' using errcode='42501';end if;
 perform 1 from app_private.tuktuk_own_fleet_active_occupancies_v1 where id=d.occupancy_id and driver_id=a and released_at is null for update;
 if not found or not app_private.tuktuk_own_fleet_driver_day_allowed_v1(d.project_id,d.org_id,a) or not app_private.tuktuk_own_fleet_tracking_active_v2(d.id,a) then raise exception 'OWN_TRACKING_FORBIDDEN' using errcode='42501';end if;
 insert into app_private.tuktuk_own_fleet_tracking_latest_v2(execution_id,driver_id,shared_at) values(d.id,a,clock_timestamp())
 on conflict(execution_id) do update set shared_at=excluded.shared_at,revoked_at=null,latitude=null,longitude=null,accuracy_m=null,captured_at=null,received_at=null
 where tuktuk_own_fleet_tracking_latest_v2.driver_id=a and tuktuk_own_fleet_tracking_latest_v2.revoked_at is not null;
 return true;
end $$;
create function app_private.tuktuk_own_fleet_tracking_publish_v2(p_execution uuid,p_lat numeric,p_lon numeric,p_accuracy numeric,p_captured timestamptz)
returns boolean language plpgsql security definer set search_path='' as $$
declare a uuid:=app_private.tuktuk_company_actor();d app_private.tuktuk_own_fleet_execution_days_v1%rowtype;t app_private.tuktuk_own_fleet_tracking_latest_v2%rowtype;received timestamptz:=clock_timestamp();
begin
 if a is null then raise exception 'OWN_TRACKING_FORBIDDEN' using errcode='42501';end if;
 select * into d from app_private.tuktuk_own_fleet_execution_days_v1 where id=p_execution and driver_id=a for update;
 if not found then raise exception 'OWN_TRACKING_FORBIDDEN' using errcode='42501';end if;
 perform 1 from app_private.tuktuk_own_fleet_active_occupancies_v1 where id=d.occupancy_id and driver_id=a and released_at is null for update;
 if not found or not app_private.tuktuk_own_fleet_driver_day_allowed_v1(d.project_id,d.org_id,a) or not app_private.tuktuk_own_fleet_tracking_active_v2(d.id,a) then raise exception 'OWN_TRACKING_FORBIDDEN' using errcode='42501';end if;
 select * into t from app_private.tuktuk_own_fleet_tracking_latest_v2 where execution_id=d.id and driver_id=a and revoked_at is null for update;
 if not found or t.shared_at<d.started_at then raise exception 'OWN_TRACKING_FORBIDDEN' using errcode='42501';end if;
 if p_lat is null or p_lat not between 22.7 and 23.35 or p_lon is null or p_lon not between -82.75 and -81.95 or p_accuracy is null or p_accuracy not between 0 and 300 or p_captured is null or p_captured not between greatest(t.shared_at,received-interval '90 seconds') and received then raise exception 'OWN_TRACKING_INVALID_FIX' using errcode='22023';end if;
 if t.captured_at is not null then
  if t.captured_at=p_captured and (t.latitude,t.longitude,t.accuracy_m)=(p_lat,p_lon,p_accuracy) then return true;end if;
  if t.captured_at>=p_captured or t.received_at>received-interval '10 seconds' then return false;end if;
 end if;
 update app_private.tuktuk_own_fleet_tracking_latest_v2 set latitude=p_lat,longitude=p_lon,accuracy_m=p_accuracy,captured_at=p_captured,received_at=received where execution_id=d.id;
 return true;
end $$;
create function public.tuktuk_fleet_tracking_share_v2(p_execution uuid,p_share boolean) returns boolean language sql security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_tracking_share_v2($1,$2)$$;
create function public.tuktuk_fleet_tracking_publish_v2(p_execution uuid,p_lat numeric,p_lon numeric,p_accuracy numeric,p_captured timestamptz) returns boolean language sql security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_tracking_publish_v2($1,$2,$3,$4,$5)$$;

create function app_private.tuktuk_own_fleet_tracking_close_v2() returns trigger language plpgsql security definer set search_path='' as $$
begin
 update app_private.tuktuk_own_fleet_tracking_latest_v2 set revoked_at=clock_timestamp(),latitude=null,longitude=null,accuracy_m=null,captured_at=null,received_at=null where execution_id=new.execution_id and revoked_at is null;return new;
end $$;
create trigger own_fleet_tracking_close_v2 after insert on app_private.tuktuk_own_fleet_day_closures_v1 for each row execute function app_private.tuktuk_own_fleet_tracking_close_v2();
create function app_private.tuktuk_own_fleet_tracking_release_v2() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.released_at is not null and old.released_at is null then
  update app_private.tuktuk_own_fleet_tracking_latest_v2 t set revoked_at=clock_timestamp(),latitude=null,longitude=null,accuracy_m=null,captured_at=null,received_at=null from app_private.tuktuk_own_fleet_execution_days_v1 d where d.occupancy_id=new.id and d.id=t.execution_id and t.revoked_at is null;
 end if;return new;
end $$;
create trigger own_fleet_tracking_release_v2 after update of released_at on app_private.tuktuk_own_fleet_active_occupancies_v1 for each row execute function app_private.tuktuk_own_fleet_tracking_release_v2();

-- Revoked staff/entitlement loses visibility immediately and retained latest positions are removed.
create function app_private.tuktuk_own_fleet_tracking_staff_revoked_v2() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if old.status='active' and new.status<>'active' then
  update app_private.tuktuk_own_fleet_tracking_latest_v2 t set revoked_at=clock_timestamp(),latitude=null,longitude=null,accuracy_m=null,captured_at=null,received_at=null from app_private.tuktuk_own_fleet_execution_days_v1 d where d.org_id=new.org_id and d.project_id=new.project_id and d.driver_id=new.user_id and d.id=t.execution_id and t.revoked_at is null;
 end if;return new;
end $$;
create trigger own_fleet_tracking_staff_revoked_v2 after update of status on app_private.tuktuk_own_fleet_staff_v1 for each row execute function app_private.tuktuk_own_fleet_tracking_staff_revoked_v2();
create function app_private.tuktuk_own_fleet_tracking_entitlement_revoked_v2() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if old.enabled and not new.enabled then
  update app_private.tuktuk_own_fleet_tracking_latest_v2 t set revoked_at=clock_timestamp(),latitude=null,longitude=null,accuracy_m=null,captured_at=null,received_at=null from app_private.tuktuk_own_fleet_execution_days_v1 d where d.org_id=new.org_id and d.project_id=new.project_id and d.id=t.execution_id and t.revoked_at is null;
 end if;return new;
end $$;
create trigger own_fleet_tracking_entitlement_revoked_v2 after update of enabled on app_private.tuktuk_own_fleet_entitlements_v1 for each row execute function app_private.tuktuk_own_fleet_tracking_entitlement_revoked_v2();
revoke all on function app_private.tuktuk_own_fleet_tracking_staff_revoked_v2(),app_private.tuktuk_own_fleet_tracking_entitlement_revoked_v2() from public,anon,authenticated,service_role;

-- Separate private combination helper; existing wrappers stay unchanged until reviewed integration.
-- p_portal=true requires both company membership and own planner role for rows from own lane.
create function app_private.tuktuk_company_tracking_with_own_v2(p_project uuid,p_company uuid,p_day date,p_portal boolean,p_base jsonb)
returns jsonb language sql stable security definer set search_path='' as $$
 with x as(select coalesce(p_base->'routes','[]'::jsonb)||app_private.tuktuk_own_fleet_tracking_projection_v2(p_project,p_company,p_day,p_portal) routes,
 exists(select 1 from app_private.tuktuk_logistics_orgs_v1 o where o.project_id=p_project and app_private.tuktuk_own_fleet_tracking_scope_read_v2(p_project,p_company,o.id,p_portal)) own_enabled)
 select jsonb_build_object('own_fleet_enabled',own_enabled,'truncated',coalesce((p_base->>'truncated')::boolean,false) or jsonb_array_length(routes)>100,
 'routes',coalesce((select jsonb_agg(v order by n) from jsonb_array_elements(routes) with ordinality as q(v,n) where n<=100),'[]'::jsonb)) from x
$$;
revoke all on function app_private.tuktuk_own_fleet_tracking_active_v2(uuid,uuid),app_private.tuktuk_own_fleet_tracking_scope_read_v2(uuid,uuid,uuid,boolean),app_private.tuktuk_own_fleet_tracking_projection_v2(uuid,uuid,date,boolean),app_private.tuktuk_own_fleet_tracking_position_v2(uuid,uuid,uuid,date,boolean),app_private.tuktuk_own_fleet_tracking_share_v2(uuid,boolean),public.tuktuk_fleet_tracking_share_v2(uuid,boolean),app_private.tuktuk_own_fleet_tracking_publish_v2(uuid,numeric,numeric,numeric,timestamptz),public.tuktuk_fleet_tracking_publish_v2(uuid,numeric,numeric,numeric,timestamptz),app_private.tuktuk_own_fleet_tracking_close_v2(),app_private.tuktuk_own_fleet_tracking_release_v2(),app_private.tuktuk_company_tracking_with_own_v2(uuid,uuid,date,boolean,jsonb) from public,anon,authenticated,service_role;
commit;
