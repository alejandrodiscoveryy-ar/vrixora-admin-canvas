-- SOURCE-ONLY canonical installation bundle. No grants or data activation.
BEGIN;

-- BEGIN SOURCE tuktuk-company-own-fleet-shared-occupancy-candidate.sql SHA256 7300648e4fb098573ea56f12cfddbca3e1d2fe5634d8bd21304468851576323d
-- SOURCE ONLY. No grants, policy activation, real execution or production DDL.
-- Cross-mode occupied driver + exact vehicle registration, no financial effects.
-- Reuse the currently installed native/company v3 advisory key order. A second
-- registration lock catches aliases and independent vehicles later registered.
create function app_private.tuktuk_own_fleet_evidence_status_core_v2(p_project uuid,p_org uuid,p_draft uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare r app_private.tuktuk_own_fleet_location_reviews_v1%rowtype;d app_private.tuktuk_own_fleet_draft_revisions_v1%rowtype;proof uuid;
begin
 select * into d from app_private.tuktuk_own_fleet_draft_revisions_v1 where id=p_draft and org_id=p_org and project_id=p_project;
 if not found or exists(select 1 from app_private.tuktuk_own_fleet_draft_revisions_v1 n where n.batch_id=d.batch_id and n.revision>d.revision) then raise exception 'OWN_FLEET_DRAFT_STALE' using errcode='40001';end if;
 select * into r from app_private.tuktuk_own_fleet_location_reviews_v1 where draft_id=d.id order by created_at desc,id desc limit 1;
 if not found then return jsonb_build_object('draft_id',d.id,'review_id',null,'proof_id',null,'state','location_pending');end if;
 select id into proof from app_private.tuktuk_own_fleet_network_proofs_v1 where review_id=r.id;
 return jsonb_build_object('draft_id',d.id,'review_id',r.id,'proof_id',proof,'state',case when proof is null then 'network_pending' else 'network_checked_only' end);
end $$;
create function app_private.tuktuk_own_fleet_load_input_core_v2(p_project uuid,p_org uuid,p_draft uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare d app_private.tuktuk_own_fleet_draft_revisions_v1%rowtype;status jsonb;routes jsonb;source jsonb;review app_private.tuktuk_own_fleet_load_reviews_v1%rowtype;digest bytea;
begin
 status:=app_private.tuktuk_own_fleet_evidence_status_core_v2(p_project,p_org,p_draft);
 select * into d from app_private.tuktuk_own_fleet_draft_revisions_v1 where id=p_draft and org_id=p_org and project_id=p_project;
 if not found then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 select jsonb_agg(jsonb_build_object('ordinal',r.ordinal,'category',r.category,'vehicle_id',r.vehicle_id,'vehicle_active',coalesce(v.status='active' and v.category=r.category,false),
 'vehicle',case when v.id is null then null else jsonb_build_object('weight_g',v.max_weight_g,'length_mm',v.cargo_length_mm,'width_mm',v.cargo_width_mm,'height_mm',v.cargo_height_mm) end,
 'parcels',(select jsonb_agg(jsonb_build_object('parcel_key',p.parcel_key,'weight_g',p.weight_g,'length_mm',p.length_mm,'width_mm',p.width_mm,'height_mm',p.height_mm) order by s.stop_ordinal)
 from app_private.tuktuk_own_fleet_draft_stops_v1 s join app_private.tuktuk_own_fleet_parcels_v1 p on p.batch_id=s.batch_id and p.org_id=s.org_id and p.project_id=s.project_id and p.parcel_key=s.parcel_key
 where s.revision_id=d.id and s.route_ordinal=r.ordinal)) order by r.ordinal) into routes from app_private.tuktuk_own_fleet_draft_routes_v1 r
 left join app_private.tuktuk_own_fleet_vehicles_v1 v on v.id=r.vehicle_id and v.org_id=p_org and v.project_id=p_project where r.revision_id=d.id;
 source:=jsonb_build_object('draft_id',d.id,'proof_id',status->'proof_id','routes',routes);
 digest:=sha256(convert_to(source::text,'UTF8'));
 select * into review from app_private.tuktuk_own_fleet_load_reviews_v1 where draft_id=d.id order by created_at desc,id desc limit 1;
 return source||jsonb_build_object('source_digest',encode(digest,'hex'),'load_review_id',case when status->>'state'='network_checked_only' and review.source_digest=digest then review.id else null end,
 'recorded_parcels',case when status->>'state'='network_checked_only' and review.source_digest=digest then review.parcel_measurements else null end,
 'recorded_vehicles',case when status->>'state'='network_checked_only' and review.source_digest=digest then review.vehicle_measurements else null end,
 'state',case when status->>'state'<>'network_checked_only' then 'network_pending'
  when exists(select 1 from jsonb_array_elements(routes) r where r->>'vehicle_active'<>'true') then 'vehicle_pending'
  when review.source_digest=digest then 'load_reviewed_only' else 'measurements_pending' end);
end $$;
create function app_private.tuktuk_own_fleet_preselection_input_core_v2(p_project uuid,p_org uuid,p_draft uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare d app_private.tuktuk_own_fleet_draft_revisions_v1%rowtype;j app_private.tuktuk_own_fleet_journey_segments_v1%rowtype;
 latest app_private.tuktuk_own_fleet_preselections_v1%rowtype;load_data jsonb;routes jsonb;drivers jsonb;source jsonb;dg bytea;state text;
begin
 load_data:=app_private.tuktuk_own_fleet_load_input_core_v2(p_project,p_org,p_draft);
 select * into d from app_private.tuktuk_own_fleet_draft_revisions_v1 where id=p_draft and project_id=p_project and org_id=p_org;
 if not found then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 select * into j from app_private.tuktuk_own_fleet_journey_segments_v1 where draft_id=d.id and project_id=p_project and org_id=p_org order by created_at desc,id desc limit 1;
 select coalesce(jsonb_agg(jsonb_build_object('route_ordinal',r.ordinal,'vehicle_id',r.vehicle_id,'vehicle_code',v.vehicle_code,
 'identity_id',i.id,'physical_ready',coalesce(app_private.tuktuk_own_fleet_physical_ready_v1(i.id,p_project,p_org,r.vehicle_id),false)) order by r.ordinal),'[]') into routes
 from app_private.tuktuk_own_fleet_draft_routes_v1 r
 left join app_private.tuktuk_own_fleet_vehicles_v1 v on v.id=r.vehicle_id and v.org_id=p_org and v.project_id=p_project
 left join app_private.tuktuk_own_fleet_physical_identity_v1 i on i.vehicle_id=r.vehicle_id and i.org_id=p_org and i.project_id=p_project
 where r.revision_id=d.id and r.org_id=p_org and r.project_id=p_project;
 select coalesce(jsonb_agg(jsonb_build_object('driver_id',s.user_id,'label',u.email,'activated_at',s.activated_at) order by s.user_id),'[]') into drivers
 from app_private.tuktuk_own_fleet_staff_v1 s join auth.users u on u.id=s.user_id
 where s.org_id=p_org and s.project_id=p_project and app_private.tuktuk_own_fleet_active_driver_v1(p_project,p_org,s.user_id);
 state:=case when d.depart_local is null then 'departure_pending'
  when j.id is null then 'journey_pending'
  when load_data->>'state'<>'load_reviewed_only' then 'load_pending'
  when not app_private.tuktuk_own_fleet_preselection_segments_ready_v1(p_project,p_org,j.id,(load_data->>'proof_id')::uuid) then 'segment_evidence_pending'
  when exists(select 1 from jsonb_array_elements(routes) r where r->>'physical_ready' is distinct from 'true') then 'physical_identity_pending'
  when jsonb_array_length(drivers)<jsonb_array_length(routes) then 'drivers_pending'
  else 'preselection_ready' end;
 source:=jsonb_build_object('draft_id',d.id,'journey_id',j.id,'journey_digest',encode(j.payload_digest,'hex'),
 'load_review_id',load_data->'load_review_id','proof_id',load_data->'proof_id','departure',d.depart_local,'routes',routes,'drivers',drivers,'state',state);
 dg:=sha256(convert_to(source::text,'UTF8'));
 select * into latest from app_private.tuktuk_own_fleet_preselections_v1 where draft_id=d.id order by created_at desc,id desc limit 1;
 return source||jsonb_build_object('source_digest',encode(dg,'hex'),
 'preselection_id',case when state='preselection_ready' and latest.source_digest=dg then latest.id else null end,
 'selection',case when state='preselection_ready' and latest.source_digest=dg then latest.selection else null end,
 'state',case when state='preselection_ready' and latest.source_digest=dg then 'preselected_only' else state end);
end $$;
create or replace function app_private.tuktuk_own_fleet_evidence_status_v1(p_project uuid,p_org uuid,p_draft uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not app_private.tuktuk_own_fleet_planner_v1(p_project,p_org) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 return app_private.tuktuk_own_fleet_evidence_status_core_v2(p_project,p_org,p_draft);
end $$;
create or replace function app_private.tuktuk_own_fleet_load_input_v1(p_project uuid,p_org uuid,p_draft uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not app_private.tuktuk_own_fleet_planner_v1(p_project,p_org) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 return app_private.tuktuk_own_fleet_load_input_core_v2(p_project,p_org,p_draft);
end $$;
create or replace function app_private.tuktuk_own_fleet_preselection_input_v1(p_project uuid,p_org uuid,p_draft uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not app_private.tuktuk_own_fleet_planner_v1(p_project,p_org) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 return app_private.tuktuk_own_fleet_preselection_input_core_v2(p_project,p_org,p_draft);
end $$;
revoke all on function app_private.tuktuk_own_fleet_evidence_status_core_v2(uuid,uuid,uuid),app_private.tuktuk_own_fleet_load_input_core_v2(uuid,uuid,uuid),app_private.tuktuk_own_fleet_preselection_input_core_v2(uuid,uuid,uuid) from public,anon,authenticated,service_role;
create table app_private.tuktuk_own_fleet_execution_policy_v1(
 project_id uuid primary key references public.projects(id),enabled boolean not null default false
);
alter table app_private.tuktuk_own_fleet_execution_policy_v1 enable row level security;
revoke all on app_private.tuktuk_own_fleet_execution_policy_v1 from public,anon,authenticated,service_role;
create table app_private.tuktuk_own_fleet_active_occupancies_v1(
 id uuid primary key default gen_random_uuid(),project_id uuid not null,org_id uuid not null,
 draft_id uuid not null,preselection_id uuid not null references app_private.tuktuk_own_fleet_preselections_v1(id),
 route_ordinal integer not null check(route_ordinal between 1 and 50),vehicle_id uuid not null,
 physical_id uuid not null references app_private.tuktuk_own_fleet_physical_identity_v1(id),
 registration_key text not null check(registration_key ~ '^[A-Z0-9]{3,16}$'),
 native_vehicle_id text,driver_id uuid not null references auth.users(id),
 request_key uuid not null,acquired_at timestamptz not null default clock_timestamp(),released_at timestamptz,
 unique(draft_id,route_ordinal),unique(project_id,request_key),
 check(released_at is null or released_at>=acquired_at),
 foreign key(vehicle_id,org_id,project_id) references app_private.tuktuk_own_fleet_vehicles_v1(id,org_id,project_id),
 foreign key(project_id,native_vehicle_id) references public.vehicles(project_id,id)
);
create unique index own_fleet_active_driver_v1 on app_private.tuktuk_own_fleet_active_occupancies_v1(project_id,driver_id) where released_at is null;
create unique index own_fleet_active_vehicle_v1 on app_private.tuktuk_own_fleet_active_occupancies_v1(project_id,vehicle_id) where released_at is null;
create unique index own_fleet_active_registration_v1 on app_private.tuktuk_own_fleet_active_occupancies_v1(project_id,registration_key) where released_at is null;
create unique index own_fleet_active_native_vehicle_v1 on app_private.tuktuk_own_fleet_active_occupancies_v1(project_id,native_vehicle_id) where released_at is null and native_vehicle_id is not null;
alter table app_private.tuktuk_own_fleet_active_occupancies_v1 enable row level security;
revoke all on app_private.tuktuk_own_fleet_active_occupancies_v1 from public,anon,authenticated,service_role;
-- No release interface yet; later durable execution closure must release its
-- exact occupancy in the same transaction, not a generic admin toggle.
create function app_private.tuktuk_own_fleet_occupancy_immutable_v1()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 if tg_op='DELETE' then raise exception 'OWN_FLEET_OCCUPANCY_IMMUTABLE' using errcode='55000';end if;
 if old.released_at is not null or new.released_at is null or (to_jsonb(old)-'released_at') is distinct from (to_jsonb(new)-'released_at') then
 raise exception 'OWN_FLEET_OCCUPANCY_IMMUTABLE' using errcode='55000';end if;
 return new;
end $$;
create trigger own_fleet_occupancy_immutable before update or delete on app_private.tuktuk_own_fleet_active_occupancies_v1 for each row execute function app_private.tuktuk_own_fleet_occupancy_immutable_v1();
create function app_private.tuktuk_own_fleet_interlock_required_v1(p_project uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from app_private.tuktuk_own_fleet_execution_policy_v1 where project_id=p_project and enabled)
 or exists(select 1 from app_private.tuktuk_own_fleet_active_occupancies_v1 where project_id=p_project and released_at is null)
$$;
create function app_private.tuktuk_own_fleet_native_registration_v1(p_project uuid,p_vehicle text)
returns text language sql stable security definer set search_path='' as $$
 select app_private.tuktuk_own_fleet_registration_key_v1(v.registration) from public.vehicles v where v.project_id=p_project and v.id=p_vehicle and v.deleted_at is null
$$;
create function app_private.tuktuk_own_fleet_lock_registration_v1(p_project uuid,p_registration text)
returns void language plpgsql security definer set search_path='' as $$
begin
 if p_registration is not null then perform pg_advisory_xact_lock(hashtextextended('tuktuk-own-fleet-registration:'||p_project::text||':'||p_registration,0));end if;
end $$;
create function app_private.tuktuk_own_fleet_cross_lane_guard_v1(p_project uuid,p_driver uuid,p_native text)
returns void language plpgsql security definer set search_path='' as $$
declare reg text;
begin
 if not app_private.tuktuk_own_fleet_interlock_required_v1(p_project) then return;end if;
 perform app_private.tuktuk_company_lock_shared_occupancy_v3(p_project,p_driver,p_native);
 reg:=app_private.tuktuk_own_fleet_native_registration_v1(p_project,p_native);
 perform app_private.tuktuk_own_fleet_lock_registration_v1(p_project,reg);
 -- Re-read in the volatile statement after taking the registration lock.
 if reg is distinct from app_private.tuktuk_own_fleet_native_registration_v1(p_project,p_native) then raise exception 'OWN_FLEET_PHYSICAL_CHANGED' using errcode='40001';end if;
 if exists(select 1 from app_private.tuktuk_own_fleet_active_occupancies_v1 o where o.project_id=p_project and o.released_at is null and (o.driver_id=p_driver or o.native_vehicle_id=p_native or o.registration_key=reg)) then
 raise exception 'OWN_FLEET_DRIVER_OR_VEHICLE_IN_SERVICE' using errcode='42501';end if;
end $$;
-- Additional triggers, not replacements: legacy v3 native/commercial checks
-- and finishing/cancellation remain intact. Disabled + empty returns early.
create function app_private.tuktuk_own_fleet_native_assignment_guard_v1()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.completed_at is null and new.cancelled_at is null then perform app_private.tuktuk_own_fleet_cross_lane_guard_v1(new.project_id,new.driver_user_id,new.vehicle_id);end if;
 return new;
end $$;
create trigger zz_own_fleet_native_assignment_guard_v1 before insert or update of project_id,driver_user_id,vehicle_id,completed_at,cancelled_at on public.job_assignments for each row execute function app_private.tuktuk_own_fleet_native_assignment_guard_v1();
create function app_private.tuktuk_own_fleet_commercial_occupancy_guard_v1()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.released_at is null then perform app_private.tuktuk_own_fleet_cross_lane_guard_v1(new.project_id,new.driver_id,new.vehicle_id);end if;
 return new;
end $$;
create trigger zz_own_fleet_commercial_occupancy_guard_v1 before insert or update of project_id,driver_id,vehicle_id,released_at on app_private.tuktuk_company_route_occupancies_v3 for each row execute function app_private.tuktuk_own_fleet_commercial_occupancy_guard_v1();
-- Changing identity must not permit an alias during active custody. No
-- driver/vehicle advisory lock is taken here: only sorted registration keys,
-- so native code holding vehicle row locks cannot deadlock on a reversed order.
create function app_private.tuktuk_own_fleet_native_identity_guard_v1()
returns trigger language plpgsql security definer set search_path='' as $$
declare old_project uuid;new_project uuid;old_id text;new_id text;old_reg text;new_reg text;k record;
begin
 if tg_op<>'INSERT' then old_project:=old.project_id;old_id:=old.id;old_reg:=app_private.tuktuk_own_fleet_registration_key_v1(old.registration);end if;
 if tg_op<>'DELETE' then new_project:=new.project_id;new_id:=new.id;new_reg:=app_private.tuktuk_own_fleet_registration_key_v1(new.registration);end if;
 if tg_op='UPDATE' and (old.project_id,old.id,old.owner_user_id,old.registration,old.deleted_at) is not distinct from (new.project_id,new.id,new.owner_user_id,new.registration,new.deleted_at) then return new;end if;
 if not (coalesce(app_private.tuktuk_own_fleet_interlock_required_v1(old_project),false) or coalesce(app_private.tuktuk_own_fleet_interlock_required_v1(new_project),false)) then
 if tg_op='DELETE' then return old;else return new;end if;end if;
 for k in select distinct project_id,reg from (values(old_project,old_reg),(new_project,new_reg)) t(project_id,reg) where project_id is not null and reg is not null order by project_id,reg loop
 perform app_private.tuktuk_own_fleet_lock_registration_v1(k.project_id,k.reg);end loop;
 if exists(select 1 from app_private.tuktuk_own_fleet_active_occupancies_v1 o where o.released_at is null and
 ((o.project_id=old_project and (o.native_vehicle_id=old_id or o.registration_key=old_reg)) or
 (o.project_id=new_project and (o.native_vehicle_id=new_id or o.registration_key=new_reg)))) then
 raise exception 'OWN_FLEET_PHYSICAL_IN_SERVICE' using errcode='42501';end if;
 if tg_op='DELETE' then return old;else return new;end if;
end $$;
create trigger zz_own_fleet_native_identity_guard_v1 before insert or update of project_id,id,owner_user_id,registration,deleted_at or delete on public.vehicles for each row execute function app_private.tuktuk_own_fleet_native_identity_guard_v1();
-- Internal candidate called only by the future assigned-driver start path.
-- Auth identity cannot be supplied by a caller. Fresh scope and exact latest
-- digest are required. It reserves actual custody, not a commercial offer.
create function app_private.tuktuk_own_fleet_acquire_occupancy_v1(p_preselection uuid,p_ordinal integer,p_key uuid,p_confirmed boolean)
returns uuid language plpgsql security definer set search_path='' as $$
declare actor uuid:=app_private.tuktuk_company_actor();s app_private.tuktuk_own_fleet_preselections_v1%rowtype;
 chosen jsonb;fresh jsonb;ident app_private.tuktuk_own_fleet_physical_identity_v1%rowtype;prior app_private.tuktuk_own_fleet_active_occupancies_v1%rowtype;
 vehicle uuid;result uuid;
begin
 if actor is null or p_key is null or p_confirmed is distinct from true or p_ordinal is null or p_ordinal not between 1 and 50 then raise exception 'OWN_FLEET_START_FORBIDDEN' using errcode='42501';end if;
 select * into s from app_private.tuktuk_own_fleet_preselections_v1 where id=p_preselection;
 if not found then raise exception 'OWN_FLEET_START_FORBIDDEN' using errcode='42501';end if;
 chosen:=s.selection->(p_ordinal-1);
 if chosen is null or chosen->>'route_ordinal' is distinct from p_ordinal::text or chosen->>'driver_id' is distinct from actor::text then raise exception 'OWN_FLEET_START_FORBIDDEN' using errcode='42501';end if;
 perform 1 from app_private.tuktuk_logistics_orgs_v1 where id=s.org_id and project_id=s.project_id and active for update;
 if not found or not app_private.tuktuk_own_fleet_active_driver_v1(s.project_id,s.org_id,actor) then raise exception 'OWN_FLEET_START_FORBIDDEN' using errcode='42501';end if;
 perform 1 from app_private.tuktuk_own_fleet_entitlements_v1 where org_id=s.org_id and project_id=s.project_id and enabled for share;
 if not found then raise exception 'OWN_FLEET_START_FORBIDDEN' using errcode='42501';end if;
 perform 1 from app_private.tuktuk_own_fleet_execution_policy_v1 where project_id=s.project_id and enabled for share;
 if not found then raise exception 'OWN_FLEET_START_DISABLED' using errcode='42501';end if;
 perform 1 from app_private.tuktuk_own_fleet_staff_v1 where project_id=s.project_id and org_id=s.org_id order by user_id for share;
 perform 1 from app_private.tuktuk_own_fleet_vehicles_v1 v join app_private.tuktuk_own_fleet_draft_routes_v1 r on r.vehicle_id=v.id and r.org_id=v.org_id and r.project_id=v.project_id where r.revision_id=s.draft_id order by v.id for share of v;
 vehicle:=(chosen->>'vehicle_id')::uuid;
 select * into ident from app_private.tuktuk_own_fleet_physical_identity_v1 where id=(chosen->>'identity_id')::uuid and project_id=s.project_id and org_id=s.org_id and vehicle_id=vehicle;
 if not found then raise exception 'OWN_FLEET_PHYSICAL_INVALID' using errcode='22023';end if;
 perform app_private.tuktuk_company_lock_shared_occupancy_v3(s.project_id,actor,coalesce(ident.native_vehicle_id,'own-fleet:'||vehicle::text));
 perform app_private.tuktuk_own_fleet_lock_registration_v1(s.project_id,ident.registration_key);
 select * into prior from app_private.tuktuk_own_fleet_active_occupancies_v1 where draft_id=s.draft_id and route_ordinal=p_ordinal;
 if found then
 if prior.preselection_id=s.id and prior.driver_id=actor and prior.request_key=p_key and prior.released_at is null then return prior.id;end if;
 raise exception 'OWN_FLEET_START_ALREADY_RECORDED' using errcode='22023';end if;
 if not app_private.tuktuk_own_fleet_active_driver_v1(s.project_id,s.org_id,actor) or not app_private.tuktuk_own_fleet_physical_ready_v1(ident.id,s.project_id,s.org_id,vehicle) then raise exception 'OWN_FLEET_START_STALE' using errcode='40001';end if;
 fresh:=app_private.tuktuk_own_fleet_preselection_input_core_v2(s.project_id,s.org_id,s.draft_id);
 if fresh->>'state' is distinct from 'preselected_only' or fresh->>'preselection_id' is distinct from s.id::text or fresh->>'source_digest' is distinct from encode(s.source_digest,'hex') or fresh->'selection' is distinct from s.selection then raise exception 'OWN_FLEET_START_STALE' using errcode='40001';end if;
 if exists(select 1 from public.job_assignments x where x.project_id=s.project_id and x.completed_at is null and x.cancelled_at is null and (x.driver_user_id=actor or x.vehicle_id=ident.native_vehicle_id or app_private.tuktuk_own_fleet_native_registration_v1(x.project_id,x.vehicle_id)=ident.registration_key))
 or exists(select 1 from app_private.tuktuk_company_route_occupancies_v3 x where x.project_id=s.project_id and x.released_at is null and (x.driver_id=actor or x.vehicle_id=ident.native_vehicle_id or app_private.tuktuk_own_fleet_native_registration_v1(x.project_id,x.vehicle_id)=ident.registration_key))
 or exists(select 1 from app_private.tuktuk_own_fleet_active_occupancies_v1 x where x.project_id=s.project_id and x.released_at is null and (x.driver_id=actor or x.vehicle_id=vehicle or x.registration_key=ident.registration_key or x.native_vehicle_id=ident.native_vehicle_id))
 then raise exception 'OWN_FLEET_DRIVER_OR_VEHICLE_IN_SERVICE' using errcode='42501';end if;
 insert into app_private.tuktuk_own_fleet_active_occupancies_v1(project_id,org_id,draft_id,preselection_id,route_ordinal,vehicle_id,physical_id,registration_key,native_vehicle_id,driver_id,request_key)
 values(s.project_id,s.org_id,s.draft_id,s.id,p_ordinal,vehicle,ident.id,ident.registration_key,ident.native_vehicle_id,actor,p_key) returning id into result;
 return result;
end $$;
revoke all on function app_private.tuktuk_own_fleet_occupancy_immutable_v1(),app_private.tuktuk_own_fleet_interlock_required_v1(uuid),app_private.tuktuk_own_fleet_native_registration_v1(uuid,text),app_private.tuktuk_own_fleet_lock_registration_v1(uuid,text),app_private.tuktuk_own_fleet_cross_lane_guard_v1(uuid,uuid,text),app_private.tuktuk_own_fleet_native_assignment_guard_v1(),app_private.tuktuk_own_fleet_commercial_occupancy_guard_v1(),app_private.tuktuk_own_fleet_native_identity_guard_v1(),app_private.tuktuk_own_fleet_acquire_occupancy_v1(uuid,integer,uuid,boolean) from public,anon,authenticated,service_role;
-- END SOURCE tuktuk-company-own-fleet-shared-occupancy-candidate.sql

-- BEGIN SOURCE tuktuk-company-own-fleet-day-execution-candidate.sql SHA256 7dee45019613ae97a64b7d469003e04053f9770bcf8aa68615102c01eab13ebc
-- SOURCE CANDIDATE: durable own-fleet execution and closure.
-- No deployment/grants, proof upload, real records, jobs, billing or dispatch.
-- A verified receipt reference can only be created by a future trusted storage
-- gateway. The driver cannot insert a receipt or assert its verification.
create table app_private.tuktuk_own_fleet_execution_days_v1(
 id uuid primary key default gen_random_uuid(),
 occupancy_id uuid not null unique references app_private.tuktuk_own_fleet_active_occupancies_v1(id),
 preselection_id uuid not null references app_private.tuktuk_own_fleet_preselections_v1(id),
 project_id uuid not null,org_id uuid not null,batch_id uuid not null,draft_id uuid not null,
 journey_id uuid not null references app_private.tuktuk_own_fleet_journey_segments_v1(id),
 proof_id uuid not null references app_private.tuktuk_own_fleet_network_proofs_v1(id),
 route_ordinal integer not null check(route_ordinal between 1 and 50),
 driver_id uuid not null references auth.users(id),vehicle_id uuid not null,
 request_key uuid not null,started_at timestamptz not null,
 stop_count integer not null check(stop_count between 1 and 50),
 planned_distance_m integer not null check(planned_distance_m between 0 and 500000),
 planned_duration_s integer not null check(planned_duration_s between 0 and 360000),
 unique(draft_id,route_ordinal),unique(project_id,request_key),unique(id,draft_id,route_ordinal),
 foreign key(draft_id,batch_id,org_id,project_id) references app_private.tuktuk_own_fleet_draft_revisions_v1(id,batch_id,org_id,project_id)
);
create table app_private.tuktuk_own_fleet_verified_receipts_v1(
 id uuid primary key default gen_random_uuid(),execution_id uuid not null references app_private.tuktuk_own_fleet_execution_days_v1(id),
 stop_ordinal integer not null check(stop_ordinal between 1 and 50),parcel_key text not null,
 driver_id uuid not null references auth.users(id),request_key uuid not null,receiver_name text not null check(length(btrim(receiver_name)) between 1 and 120),
 signature_object text not null,photo_object text not null,
 signature_sha256 bytea not null check(octet_length(signature_sha256)=32),photo_sha256 bytea not null check(octet_length(photo_sha256)=32),
 verified_at timestamptz not null,
 unique(execution_id,request_key),unique(signature_object),unique(photo_object),unique(execution_id,stop_ordinal,id),
 check(signature_object='own-fleet/'||execution_id::text||'/'||stop_ordinal::text||'/'||request_key::text||'/signature.png'),
 check(photo_object='own-fleet/'||execution_id::text||'/'||stop_ordinal::text||'/'||request_key::text||'/photo.jpg')
);
create table app_private.tuktuk_own_fleet_stop_outcomes_v1(
 id uuid primary key default gen_random_uuid(),execution_id uuid not null references app_private.tuktuk_own_fleet_execution_days_v1(id),
 draft_id uuid not null,route_ordinal integer not null,stop_ordinal integer not null,parcel_key text not null,
 request_key uuid not null,actor_id uuid not null references auth.users(id),
 disposition text not null check(disposition in ('delivered','incident','not_performed')),
 reason text,note text check(note is null or length(btrim(note)) between 1 and 250),
 source text not null check(source in ('driver','correction','day_close')),
 previous_event_id uuid unique references app_private.tuktuk_own_fleet_stop_outcomes_v1(id),
 receipt_id uuid unique references app_private.tuktuk_own_fleet_verified_receipts_v1(id),
 recorded_at timestamptz not null default clock_timestamp(),
 unique(execution_id,request_key),unique(execution_id,stop_ordinal,id),
 foreign key(execution_id,draft_id,route_ordinal) references app_private.tuktuk_own_fleet_execution_days_v1(id,draft_id,route_ordinal),
 foreign key(execution_id,stop_ordinal,previous_event_id) references app_private.tuktuk_own_fleet_stop_outcomes_v1(execution_id,stop_ordinal,id),
 foreign key(execution_id,stop_ordinal,receipt_id) references app_private.tuktuk_own_fleet_verified_receipts_v1(execution_id,stop_ordinal,id),
 foreign key(draft_id,route_ordinal,stop_ordinal) references app_private.tuktuk_own_fleet_draft_stops_v1(revision_id,route_ordinal,stop_ordinal),
 check((source='correction')=(previous_event_id is not null)),
 check((disposition='delivered' and receipt_id is not null and reason is null and source='driver')
 or (disposition='incident' and receipt_id is null and reason is not null and reason in ('client_absent','client_refused','address_wrong','vehicle_issue','other') and source<>'day_close' and (reason<>'other' or note is not null))
 or (disposition='not_performed' and receipt_id is null and reason is not null and reason in ('not_performed','day_closed') and note is not null and ((reason='day_closed')=(source='day_close'))))
);
create unique index own_fleet_stop_initial_v1 on app_private.tuktuk_own_fleet_stop_outcomes_v1(execution_id,stop_ordinal) where previous_event_id is null;
create index own_fleet_stop_read_v1 on app_private.tuktuk_own_fleet_stop_outcomes_v1(execution_id,stop_ordinal);
create table app_private.tuktuk_own_fleet_day_closures_v1(
 id uuid primary key default gen_random_uuid(),execution_id uuid not null unique references app_private.tuktuk_own_fleet_execution_days_v1(id),
 request_key uuid not null,actor_id uuid not null references auth.users(id),reason text check(reason is null or length(btrim(reason)) between 1 and 250),
 delivered integer not null check(delivered>=0),incidents integer not null check(incidents>=0),not_performed integer not null check(not_performed>=0),
 closed_at timestamptz not null,
 check(delivered+incidents+not_performed between 1 and 50),check((incidents+not_performed=0) or reason is not null)
);
alter table app_private.tuktuk_own_fleet_execution_days_v1 enable row level security;
alter table app_private.tuktuk_own_fleet_verified_receipts_v1 enable row level security;
alter table app_private.tuktuk_own_fleet_stop_outcomes_v1 enable row level security;
alter table app_private.tuktuk_own_fleet_day_closures_v1 enable row level security;
revoke all on app_private.tuktuk_own_fleet_execution_days_v1,app_private.tuktuk_own_fleet_verified_receipts_v1,app_private.tuktuk_own_fleet_stop_outcomes_v1,app_private.tuktuk_own_fleet_day_closures_v1 from public,anon,authenticated,service_role;
create trigger own_fleet_day_immutable before update or delete on app_private.tuktuk_own_fleet_execution_days_v1 for each row execute function app_private.tuktuk_own_fleet_immutable_v1();
create trigger own_fleet_receipt_immutable before update or delete on app_private.tuktuk_own_fleet_verified_receipts_v1 for each row execute function app_private.tuktuk_own_fleet_immutable_v1();
create trigger own_fleet_outcome_immutable before update or delete on app_private.tuktuk_own_fleet_stop_outcomes_v1 for each row execute function app_private.tuktuk_own_fleet_immutable_v1();
create trigger own_fleet_closure_immutable before update or delete on app_private.tuktuk_own_fleet_day_closures_v1 for each row execute function app_private.tuktuk_own_fleet_immutable_v1();
-- Active entitlement and exact own staff relationship, independent of native
-- driver's commercial wallet and verification. Revoked identities cannot read
-- or alter a day; a separately audited recovery must be built before activation.
create function app_private.tuktuk_own_fleet_driver_day_allowed_v1(p_project uuid,p_org uuid,p_driver uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select coalesce(p_driver=app_private.tuktuk_company_actor(),false)
 and app_private.tuktuk_own_fleet_active_driver_v1(p_project,p_org,p_driver)
 and exists(select 1 from app_private.tuktuk_logistics_orgs_v1 o join app_private.tuktuk_own_fleet_entitlements_v1 e on e.org_id=o.id and e.project_id=o.project_id where o.id=p_org and o.project_id=p_project and o.active and e.enabled)
$$;
create function app_private.tuktuk_own_fleet_start_day_v1(p_preselection uuid,p_route integer,p_key uuid,p_confirmed boolean)
returns uuid language plpgsql security definer set search_path='' as $$
declare a uuid:=app_private.tuktuk_company_actor();s app_private.tuktuk_own_fleet_preselections_v1%rowtype;
 d app_private.tuktuk_own_fleet_draft_revisions_v1%rowtype;existing app_private.tuktuk_own_fleet_execution_days_v1%rowtype;
 occ app_private.tuktuk_own_fleet_active_occupancies_v1%rowtype;j app_private.tuktuk_own_fleet_journey_segments_v1%rowtype;
 proof app_private.tuktuk_own_fleet_network_proofs_v1%rowtype;chosen jsonb;legs jsonb;result uuid;occ_id uuid;n integer;pm integer;ps integer;
begin
 if a is null or p_route is null or p_route not between 1 and 50 or p_key is null or p_confirmed is distinct from true then raise exception 'OWN_FLEET_DAY_FORBIDDEN' using errcode='42501';end if;
 select * into s from app_private.tuktuk_own_fleet_preselections_v1 where id=p_preselection;
 if not found or not app_private.tuktuk_own_fleet_driver_day_allowed_v1(s.project_id,s.org_id,a) then raise exception 'OWN_FLEET_DAY_FORBIDDEN' using errcode='42501';end if;
 chosen:=s.selection->(p_route-1);
 if chosen->>'driver_id' is distinct from a::text or chosen->>'route_ordinal' is distinct from p_route::text then raise exception 'OWN_FLEET_DAY_FORBIDDEN' using errcode='42501';end if;
 select * into existing from app_private.tuktuk_own_fleet_execution_days_v1 where draft_id=s.draft_id and route_ordinal=p_route;
 if found then
 if existing.request_key=p_key and existing.preselection_id=s.id and existing.driver_id=a then return existing.id;end if;
 raise exception 'OWN_FLEET_DAY_ALREADY_STARTED' using errcode='22023';end if;
 select * into d from app_private.tuktuk_own_fleet_draft_revisions_v1 where id=s.draft_id and project_id=s.project_id and org_id=s.org_id;
 if not found or d.depart_local is null or d.depart_local::date is distinct from timezone('America/Havana',clock_timestamp())::date then raise exception 'OWN_FLEET_DAY_DATE_REQUIRED' using errcode='22023';end if;
 -- The exact lock, active entitlement, current source digest and physical
 -- registration checks occur in acquire; any failure rolls back this start.
 occ_id:=app_private.tuktuk_own_fleet_acquire_occupancy_v1(s.id,p_route,p_key,true);
 select * into occ from app_private.tuktuk_own_fleet_active_occupancies_v1 where id=occ_id;
 if not found or occ.driver_id<>a or occ.preselection_id<>s.id or occ.released_at is not null then raise exception 'OWN_FLEET_OCCUPANCY_STALE' using errcode='40001';end if;
 -- A concurrent idempotent start may have committed while the lock was held.
 select * into existing from app_private.tuktuk_own_fleet_execution_days_v1 where occupancy_id=occ.id;
 if found then if existing.request_key=p_key and existing.driver_id=a then return existing.id;end if;raise exception 'OWN_FLEET_DAY_ALREADY_STARTED' using errcode='22023';end if;
 select * into j from app_private.tuktuk_own_fleet_journey_segments_v1 where id=s.journey_id and draft_id=d.id and project_id=s.project_id and org_id=s.org_id;
 if not found then raise exception 'OWN_FLEET_DAY_STALE' using errcode='40001';end if;
 select * into proof from app_private.tuktuk_own_fleet_network_proofs_v1 where draft_id=d.id and project_id=s.project_id and org_id=s.org_id and id=(app_private.tuktuk_own_fleet_preselection_input_core_v2(s.project_id,s.org_id,d.id)->>'proof_id')::uuid;
 if not found then raise exception 'OWN_FLEET_DAY_STALE' using errcode='40001';end if;
 legs:=proof.routes->(p_route-1)->'legs';
 select count(*) into n from app_private.tuktuk_own_fleet_draft_stops_v1 where revision_id=d.id and route_ordinal=p_route and project_id=s.project_id and org_id=s.org_id;
 if n not between 1 and 50 or jsonb_array_length(legs) is distinct from n or
 (select jsonb_agg(parcel_key order by stop_ordinal) from app_private.tuktuk_own_fleet_draft_stops_v1 where revision_id=d.id and route_ordinal=p_route)
 is distinct from (select jsonb_agg(value->'parcel_key' order by ordinality) from jsonb_array_elements(legs) with ordinality) then
 raise exception 'OWN_FLEET_DAY_STALE' using errcode='40001';end if;
 select sum((value->>'distance_m')::integer),sum((value->>'duration_seconds')::integer) into pm,ps from jsonb_array_elements(legs);
 insert into app_private.tuktuk_own_fleet_execution_days_v1(occupancy_id,preselection_id,project_id,org_id,batch_id,draft_id,journey_id,proof_id,route_ordinal,driver_id,vehicle_id,request_key,started_at,stop_count,planned_distance_m,planned_duration_s)
 values(occ.id,s.id,s.project_id,s.org_id,d.batch_id,d.id,j.id,proof.id,p_route,a,occ.vehicle_id,p_key,occ.acquired_at,n,pm,ps) returning id into result;
 return result;
end $$;
-- No PII in the following projection. Latest outcome is the unique leaf of
-- an immutable, non-forking event chain. Missing event means pending.
create function app_private.tuktuk_own_fleet_day_outcomes_core_v1(p_execution uuid)
returns table(stop_ordinal integer,parcel_key text,disposition text,reason text,note text,event_id uuid,recorded_at timestamptz)
language sql stable security definer set search_path='' as $$
 select st.stop_ordinal,st.parcel_key,coalesce(o.disposition,'pending'),o.reason,o.note,o.id,o.recorded_at
 from app_private.tuktuk_own_fleet_execution_days_v1 d join app_private.tuktuk_own_fleet_draft_stops_v1 st on st.revision_id=d.draft_id and st.route_ordinal=d.route_ordinal and st.org_id=d.org_id and st.project_id=d.project_id
 left join app_private.tuktuk_own_fleet_stop_outcomes_v1 o on o.execution_id=d.id and o.stop_ordinal=st.stop_ordinal and not exists(select 1 from app_private.tuktuk_own_fleet_stop_outcomes_v1 child where child.previous_event_id=o.id)
 where d.id=p_execution order by st.stop_ordinal
$$;
create function app_private.tuktuk_own_fleet_record_outcome_v1(p_execution uuid,p_stop integer,p_key uuid,p_disposition text,p_reason text,p_note text,p_receipt uuid,p_corrects uuid,p_confirmed boolean)
returns uuid language plpgsql security definer set search_path='' as $$
declare d app_private.tuktuk_own_fleet_execution_days_v1%rowtype;old app_private.tuktuk_own_fleet_stop_outcomes_v1%rowtype;
 current_event record;next_stop integer;note_text text:=nullif(btrim(p_note),'');result uuid;
begin
 if p_key is null or p_stop is null or p_stop not between 1 and 50 or p_confirmed is distinct from true or length(note_text)>250 then raise exception 'OWN_FLEET_OUTCOME_INVALID' using errcode='22023';end if;
 select * into d from app_private.tuktuk_own_fleet_execution_days_v1 where id=p_execution and driver_id=app_private.tuktuk_company_actor() for update;
 if not found or not app_private.tuktuk_own_fleet_driver_day_allowed_v1(d.project_id,d.org_id,d.driver_id) then raise exception 'OWN_FLEET_DAY_FORBIDDEN' using errcode='42501';end if;
 select * into old from app_private.tuktuk_own_fleet_stop_outcomes_v1 where execution_id=d.id and request_key=p_key;
 if found then
 if (old.stop_ordinal,old.disposition,old.reason,old.note,old.receipt_id,old.previous_event_id,old.actor_id) is distinct from (p_stop,p_disposition,p_reason,note_text,p_receipt,p_corrects,d.driver_id) then raise exception 'OWN_FLEET_OUTCOME_KEY_CONFLICT' using errcode='22023';end if;return old.id;end if;
 if exists(select 1 from app_private.tuktuk_own_fleet_day_closures_v1 where execution_id=d.id) or not exists(select 1 from app_private.tuktuk_own_fleet_active_occupancies_v1 where id=d.occupancy_id and released_at is null) then raise exception 'OWN_FLEET_DAY_CLOSED' using errcode='22023';end if;
 select * into current_event from app_private.tuktuk_own_fleet_day_outcomes_core_v1(d.id) x where x.stop_ordinal=p_stop;
 if not found then raise exception 'OWN_FLEET_OUTCOME_INVALID' using errcode='22023';end if;
 if p_corrects is null then
 select min(x.stop_ordinal) into next_stop from app_private.tuktuk_own_fleet_day_outcomes_core_v1(d.id) x where x.disposition='pending';
 if p_stop is distinct from next_stop or current_event.disposition<>'pending' then raise exception 'OWN_FLEET_STOP_ORDER' using errcode='22023';end if;
 else
 if current_event.event_id is distinct from p_corrects or current_event.disposition<>'delivered' or p_disposition not in ('incident','not_performed') or note_text is null then raise exception 'OWN_FLEET_CORRECTION_INVALID' using errcode='22023';end if;
 end if;
 if p_disposition='delivered' then
 if p_reason is not null or p_corrects is not null or not exists(select 1 from app_private.tuktuk_own_fleet_verified_receipts_v1 r where r.id=p_receipt and r.execution_id=d.id and r.stop_ordinal=p_stop and r.parcel_key=current_event.parcel_key and r.driver_id=d.driver_id) then raise exception 'OWN_FLEET_RECEIPT_REQUIRED' using errcode='22023';end if;
 elsif p_disposition='incident' then
 if p_receipt is not null or p_reason is null or p_reason not in ('client_absent','client_refused','address_wrong','vehicle_issue','other') or (p_reason='other' and note_text is null) then raise exception 'OWN_FLEET_OUTCOME_INVALID' using errcode='22023';end if;
 elsif p_disposition='not_performed' then
 if p_receipt is not null or p_reason is distinct from 'not_performed' or note_text is null then raise exception 'OWN_FLEET_OUTCOME_INVALID' using errcode='22023';end if;
 else raise exception 'OWN_FLEET_OUTCOME_INVALID' using errcode='22023';end if;
 insert into app_private.tuktuk_own_fleet_stop_outcomes_v1(execution_id,draft_id,route_ordinal,stop_ordinal,parcel_key,request_key,actor_id,disposition,reason,note,source,previous_event_id,receipt_id)
 values(d.id,d.draft_id,d.route_ordinal,p_stop,current_event.parcel_key,p_key,d.driver_id,p_disposition,p_reason,note_text,case when p_corrects is null then 'driver' else 'correction' end,p_corrects,p_receipt)
 returning id into result;
 return result;
end $$;
-- Exact once closure atomically retains the unresolved stops and releases its
-- OWN custody. No native job, company-offer custody, proof deletion or billing.
create function app_private.tuktuk_own_fleet_close_day_v1(p_execution uuid,p_key uuid,p_reason text,p_confirmed boolean)
returns uuid language plpgsql security definer set search_path='' as $$
declare d app_private.tuktuk_own_fleet_execution_days_v1%rowtype;old app_private.tuktuk_own_fleet_day_closures_v1%rowtype;
 close_reason text:=nullif(btrim(p_reason),'');n_done integer;n_incident integer;n_not integer;n_pending integer;at_time timestamptz;result uuid;
begin
 if p_key is null or p_confirmed is distinct from true or length(close_reason)>250 then raise exception 'OWN_FLEET_CLOSE_INVALID' using errcode='22023';end if;
 select * into d from app_private.tuktuk_own_fleet_execution_days_v1 where id=p_execution and driver_id=app_private.tuktuk_company_actor() for update;
 if not found or not app_private.tuktuk_own_fleet_driver_day_allowed_v1(d.project_id,d.org_id,d.driver_id) then raise exception 'OWN_FLEET_DAY_FORBIDDEN' using errcode='42501';end if;
 select * into old from app_private.tuktuk_own_fleet_day_closures_v1 where execution_id=d.id;
 if found then if old.request_key=p_key and old.reason is not distinct from close_reason and old.actor_id=d.driver_id then return old.id;end if;raise exception 'OWN_FLEET_DAY_CLOSED' using errcode='22023';end if;
 perform 1 from app_private.tuktuk_own_fleet_active_occupancies_v1 where id=d.occupancy_id and project_id=d.project_id and org_id=d.org_id and driver_id=d.driver_id and released_at is null for update;
 if not found then raise exception 'OWN_FLEET_OCCUPANCY_STALE' using errcode='40001';end if;
 select count(*) filter(where disposition='delivered'),count(*) filter(where disposition='incident'),count(*) filter(where disposition='not_performed'),count(*) filter(where disposition='pending') into n_done,n_incident,n_not,n_pending from app_private.tuktuk_own_fleet_day_outcomes_core_v1(d.id);
 if n_done+n_incident+n_not+n_pending<>d.stop_count or (n_incident+n_not+n_pending>0 and close_reason is null) then raise exception 'OWN_FLEET_CLOSE_REASON_REQUIRED' using errcode='22023';end if;
 at_time:=clock_timestamp();
 insert into app_private.tuktuk_own_fleet_stop_outcomes_v1(execution_id,draft_id,route_ordinal,stop_ordinal,parcel_key,request_key,actor_id,disposition,reason,note,source,recorded_at)
 select d.id,d.draft_id,d.route_ordinal,x.stop_ordinal,x.parcel_key,gen_random_uuid(),d.driver_id,'not_performed','day_closed',close_reason,'day_close',at_time from app_private.tuktuk_own_fleet_day_outcomes_core_v1(d.id) x where x.disposition='pending';
 insert into app_private.tuktuk_own_fleet_day_closures_v1(execution_id,request_key,actor_id,reason,delivered,incidents,not_performed,closed_at)
 values(d.id,p_key,d.driver_id,close_reason,n_done,n_incident,n_not+n_pending,at_time) returning id into result;
 update app_private.tuktuk_own_fleet_active_occupancies_v1 set released_at=at_time where id=d.occupancy_id and released_at is null;
 if not found then raise exception 'OWN_FLEET_OCCUPANCY_STALE' using errcode='40001';end if;
 return result;
end $$;
-- Readback on reconnect: proof metadata, names, phone, receipt assets and
-- commercial data are not exposed by this summary. Actual GPS/duration are
-- explicitly unknown, not inferred from planned segments or outcome counts.
create function app_private.tuktuk_own_fleet_day_summary_core_v1(p_execution uuid)
returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('execution_id',d.id,'state',case when c.id is null then 'started' when c.delivered=d.stop_count then 'closed_complete' else 'closed_incomplete' end,
 'started_at',d.started_at,'closed_at',c.closed_at,'closure_id',c.id,'closed_by',c.actor_id,'close_reason',c.reason,'stop_count',d.stop_count,
 'delivered',x.delivered,'incidents',x.incidents,'not_performed',x.not_performed,'pending',x.pending,'planned_distance_m',d.planned_distance_m,'planned_duration_s',d.planned_duration_s,'actual_distance_m',null,'actual_duration_s',null,
 'segments',(j.segments->(d.route_ordinal-1))->'segments','stops',x.stops)
 from app_private.tuktuk_own_fleet_execution_days_v1 d left join app_private.tuktuk_own_fleet_day_closures_v1 c on c.execution_id=d.id
 join app_private.tuktuk_own_fleet_journey_segments_v1 j on j.id=d.journey_id
 cross join lateral (select count(*) filter(where o.disposition='delivered') delivered,count(*) filter(where o.disposition='incident') incidents,count(*) filter(where o.disposition='not_performed') not_performed,count(*) filter(where o.disposition='pending') pending,
 jsonb_agg(jsonb_build_object('ordinal',o.stop_ordinal,'parcel_key',o.parcel_key,'status',o.disposition,'reason',o.reason,'note',o.note,'event_id',o.event_id,'recorded_at',o.recorded_at) order by o.stop_ordinal) stops from app_private.tuktuk_own_fleet_day_outcomes_core_v1(d.id) o) x
 where d.id=p_execution
$$;
create function app_private.tuktuk_own_fleet_driver_day_read_v1(p_execution uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare d app_private.tuktuk_own_fleet_execution_days_v1%rowtype;
begin
 select * into d from app_private.tuktuk_own_fleet_execution_days_v1 where id=p_execution;
 if not found or not app_private.tuktuk_own_fleet_driver_day_allowed_v1(d.project_id,d.org_id,d.driver_id) then raise exception 'OWN_FLEET_DAY_FORBIDDEN' using errcode='42501';end if;return app_private.tuktuk_own_fleet_day_summary_core_v1(d.id);
end $$;
create function app_private.tuktuk_own_fleet_planner_day_read_v1(p_project uuid,p_org uuid,p_execution uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not app_private.tuktuk_own_fleet_planner_v1(p_project,p_org) or not exists(select 1 from app_private.tuktuk_own_fleet_execution_days_v1 where id=p_execution and project_id=p_project and org_id=p_org) then raise exception 'OWN_FLEET_DAY_FORBIDDEN' using errcode='42501';end if;return app_private.tuktuk_own_fleet_day_summary_core_v1(p_execution);
end $$;
-- Candidate API wrappers, still closed. No verified receipt registration RPC.
create function public.tuktuk_fleet_start_day_v1(p_preselection uuid,p_route integer,p_key uuid,p_confirmed boolean) returns uuid language sql security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_start_day_v1(p_preselection,p_route,p_key,p_confirmed)$$;
create function public.tuktuk_fleet_record_outcome_v1(p_execution uuid,p_stop integer,p_key uuid,p_disposition text,p_reason text,p_note text,p_receipt uuid,p_corrects uuid,p_confirmed boolean) returns uuid language sql security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_record_outcome_v1(p_execution,p_stop,p_key,p_disposition,p_reason,p_note,p_receipt,p_corrects,p_confirmed)$$;
create function public.tuktuk_fleet_close_day_v1(p_execution uuid,p_key uuid,p_reason text,p_confirmed boolean) returns uuid language sql security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_close_day_v1(p_execution,p_key,p_reason,p_confirmed)$$;
create function public.tuktuk_fleet_driver_day_read_v1(p_execution uuid) returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_driver_day_read_v1(p_execution)$$;
create function public.tuktuk_fleet_planner_day_read_v1(p_project uuid,p_org uuid,p_execution uuid) returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_planner_day_read_v1(p_project,p_org,p_execution)$$;
revoke all on function app_private.tuktuk_own_fleet_driver_day_allowed_v1(uuid,uuid,uuid),app_private.tuktuk_own_fleet_start_day_v1(uuid,integer,uuid,boolean),app_private.tuktuk_own_fleet_day_outcomes_core_v1(uuid),app_private.tuktuk_own_fleet_record_outcome_v1(uuid,integer,uuid,text,text,text,uuid,uuid,boolean),app_private.tuktuk_own_fleet_close_day_v1(uuid,uuid,text,boolean),app_private.tuktuk_own_fleet_day_summary_core_v1(uuid),app_private.tuktuk_own_fleet_driver_day_read_v1(uuid),app_private.tuktuk_own_fleet_planner_day_read_v1(uuid,uuid,uuid),
public.tuktuk_fleet_start_day_v1(uuid,integer,uuid,boolean),public.tuktuk_fleet_record_outcome_v1(uuid,integer,uuid,text,text,text,uuid,uuid,boolean),public.tuktuk_fleet_close_day_v1(uuid,uuid,text,boolean),public.tuktuk_fleet_driver_day_read_v1(uuid),public.tuktuk_fleet_planner_day_read_v1(uuid,uuid,uuid) from public,anon,authenticated,service_role;
-- END SOURCE tuktuk-company-own-fleet-day-execution-candidate.sql

-- BEGIN SOURCE tuktuk-company-own-fleet-order-contents-v2-candidate.sql SHA256 1117fedfd58a1ed65c44a63e47157464ccc5ede40de18fb73be3f171cf6913ab
-- SOURCE ONLY after candidate intake-draft. Adds optional order contents to
-- the same immutable delivery, not new stops. No live grants or deployment.
create table app_private.tuktuk_own_fleet_order_content_batches_v2(
 batch_id uuid primary key,org_id uuid not null,project_id uuid not null,
 payload_digest bytea not null check(octet_length(payload_digest)=32),created_at timestamptz not null default clock_timestamp(),
 unique(batch_id,org_id,project_id),foreign key(batch_id,org_id,project_id) references app_private.tuktuk_own_fleet_batches_v1(id,org_id,project_id)
);
create table app_private.tuktuk_own_fleet_order_contents_v2(
 batch_id uuid not null,org_id uuid not null,project_id uuid not null,parcel_key text not null,
 order_ref text check(order_ref is null or length(btrim(order_ref)) between 1 and 100),
 package_count integer check(package_count between 1 and 500),
 products jsonb not null check(jsonb_typeof(products)='array' and jsonb_array_length(products)<=100),
 primary key(batch_id,parcel_key),unique(batch_id,order_ref),
 foreign key(batch_id,org_id,project_id) references app_private.tuktuk_own_fleet_order_content_batches_v2(batch_id,org_id,project_id),
 foreign key(batch_id,org_id,project_id,parcel_key) references app_private.tuktuk_own_fleet_parcels_v1(batch_id,org_id,project_id,parcel_key)
);
alter table app_private.tuktuk_own_fleet_order_content_batches_v2 enable row level security;
alter table app_private.tuktuk_own_fleet_order_contents_v2 enable row level security;
revoke all on app_private.tuktuk_own_fleet_order_content_batches_v2,app_private.tuktuk_own_fleet_order_contents_v2 from public,anon,authenticated,service_role;
create trigger own_fleet_content_batch_immutable before update or delete on app_private.tuktuk_own_fleet_order_content_batches_v2 for each row execute function app_private.tuktuk_own_fleet_immutable_v1();
create trigger own_fleet_order_contents_immutable before update or delete on app_private.tuktuk_own_fleet_order_contents_v2 for each row execute function app_private.tuktuk_own_fleet_immutable_v1();
-- Validate and save delivery rows and content rows in the SAME transaction.
-- The input delivery weight and dimensions remain the reviewed aggregate of
-- the physical load; product quantities do not determine weight or bultos.
create function app_private.tuktuk_own_fleet_submit_order_batch_v2(p_project uuid,p_org uuid,p_key uuid,p_deliveries jsonb,p_contents jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare bid uuid;existing uuid;dg bytea;prior bytea;item jsonb;product jsonb;key text;ref text;n integer;
begin
 if not app_private.tuktuk_own_fleet_planner_v1(p_project,p_org) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 if p_key is null or jsonb_typeof(p_deliveries) is distinct from 'array' or jsonb_typeof(p_contents) is distinct from 'array' or pg_column_size(p_contents)>500000
 then raise exception 'OWN_FLEET_CONTENTS_INVALID' using errcode='22023';end if;
 if jsonb_array_length(p_contents) not between 1 and 500 or jsonb_array_length(p_contents)<>jsonb_array_length(p_deliveries) then raise exception 'OWN_FLEET_CONTENTS_INCOMPLETE' using errcode='22023';end if;
 perform 1 from app_private.tuktuk_logistics_orgs_v1 where id=p_org and project_id=p_project and active for update;
 if not found or not app_private.tuktuk_own_fleet_planner_v1(p_project,p_org) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 -- A legacy v1 idempotency key cannot add contents after the fact.
 select id into existing from app_private.tuktuk_own_fleet_batches_v1 where org_id=p_org and project_id=p_project and request_key=p_key;
 dg:=sha256(convert_to(p_contents::text,'UTF8'));
 bid:=app_private.tuktuk_own_fleet_submit_batch_v1(p_project,p_org,p_key,p_deliveries);
 if existing is not null then
  select payload_digest into prior from app_private.tuktuk_own_fleet_order_content_batches_v2 where batch_id=bid and org_id=p_org and project_id=p_project;
  if prior is distinct from dg then raise exception 'OWN_FLEET_CONTENTS_KEY_CONFLICT' using errcode='22023';end if;
  return bid;
 end if;
 insert into app_private.tuktuk_own_fleet_order_content_batches_v2(batch_id,org_id,project_id,payload_digest) values(bid,p_org,p_project,dg);
 for item in select value from jsonb_array_elements(p_contents) loop
  if jsonb_typeof(item) is distinct from 'object' or item-array['parcel_key','order_ref','package_count','products']::text[]<>'{}'::jsonb
   or not(item ?& array['parcel_key','order_ref','package_count','products'])
   or jsonb_typeof(item->'parcel_key') is distinct from 'string'
   or jsonb_typeof(item->'order_ref') not in ('string','null') or jsonb_typeof(item->'package_count') not in ('number','null')
   or jsonb_typeof(item->'products') is distinct from 'array' or jsonb_array_length(item->'products')>100
   then raise exception 'OWN_FLEET_CONTENTS_INVALID' using errcode='22023';end if;
  key:=item->>'parcel_key';ref:=item->>'order_ref';n:=null;
  if ref is not null and (ref<>btrim(ref) or length(ref) not between 1 and 100 or ref~'[[:cntrl:]]' or ref~'^\s*[=@]') then raise exception 'OWN_FLEET_CONTENTS_INVALID' using errcode='22023';end if;
  if item->>'package_count' is not null then
   if item->>'package_count' !~ '^[0-9]{1,3}$' or (item->>'package_count')::integer not between 1 and 500 then raise exception 'OWN_FLEET_CONTENTS_INVALID' using errcode='22023';end if;n:=(item->>'package_count')::integer;
  end if;
  for product in select value from jsonb_array_elements(item->'products') loop
   if jsonb_typeof(product) is distinct from 'object' or product-array['name','quantity','unit']::text[]<>'{}'::jsonb or not (product ?& array['name','quantity','unit'])
    or jsonb_typeof(product->'name') is distinct from 'string' or length(btrim(product->>'name')) not between 1 and 240 or length(product->>'name')>240
    or product->>'name'~'[[:cntrl:]]' or product->>'name'~'^\s*[=@]'
    or jsonb_typeof(product->'quantity') not in ('string','null') or jsonb_typeof(product->'unit') not in ('string','null')
    then raise exception 'OWN_FLEET_CONTENTS_PRODUCT' using errcode='22023';end if;
   if product->>'quantity' is not null then
    if product->>'quantity' !~ '^[0-9]{1,7}(\.[0-9]{1,3})?$' or (product->>'quantity')::numeric<=0 then raise exception 'OWN_FLEET_CONTENTS_PRODUCT' using errcode='22023';end if;
   end if;
   if product->>'unit' is not null and (length(btrim(product->>'unit')) not between 1 and 40 or length(product->>'unit')>40 or product->>'unit'~'[[:cntrl:]]' or product->>'unit'~'^\s*[=@]') then raise exception 'OWN_FLEET_CONTENTS_PRODUCT' using errcode='22023';end if;
  end loop;
  insert into app_private.tuktuk_own_fleet_order_contents_v2(batch_id,org_id,project_id,parcel_key,order_ref,package_count,products) values(bid,p_org,p_project,key,ref,n,item->'products');
 end loop;
 if (select count(*) from app_private.tuktuk_own_fleet_order_contents_v2 where batch_id=bid)<>(select count(*) from app_private.tuktuk_own_fleet_parcels_v1 where batch_id=bid) then raise exception 'OWN_FLEET_CONTENTS_INCOMPLETE' using errcode='22023';end if;
 return bid;
end $$;
create function app_private.tuktuk_own_fleet_order_contents_read_v2(p_project uuid,p_org uuid,p_batch uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare r jsonb;begin
 if not app_private.tuktuk_own_fleet_planner_v1(p_project,p_org) or not exists(select 1 from app_private.tuktuk_own_fleet_batches_v1 where id=p_batch and org_id=p_org and project_id=p_project) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 select coalesce(jsonb_agg(to_jsonb(v) order by v.parcel_key),'[]'::jsonb) into r from (
 select parcel_key,order_ref,package_count,products from app_private.tuktuk_own_fleet_order_contents_v2 where batch_id=p_batch and org_id=p_org and project_id=p_project)v;
 return r;
end $$;
revoke all on function app_private.tuktuk_own_fleet_submit_order_batch_v2(uuid,uuid,uuid,jsonb,jsonb),app_private.tuktuk_own_fleet_order_contents_read_v2(uuid,uuid,uuid) from public,anon,authenticated,service_role;
create function public.tuktuk_fleet_submit_order_batch_v2(p_project uuid,p_org uuid,p_key uuid,p_deliveries jsonb,p_contents jsonb) returns uuid language sql security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_submit_order_batch_v2(p_project,p_org,p_key,p_deliveries,p_contents)$$;
create function public.tuktuk_fleet_order_contents_read_v2(p_project uuid,p_org uuid,p_batch uuid) returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_order_contents_read_v2(p_project,p_org,p_batch)$$;
revoke all on function public.tuktuk_fleet_submit_order_batch_v2(uuid,uuid,uuid,jsonb,jsonb),public.tuktuk_fleet_order_contents_read_v2(uuid,uuid,uuid) from public,anon,authenticated,service_role;
-- END SOURCE tuktuk-company-own-fleet-order-contents-v2-candidate.sql

-- BEGIN SOURCE tuktuk-company-own-fleet-driver-read-candidate.sql SHA256 248697f5d28052514fedb6d1271305ac9f198d7e17ad0b5e1ee4671dc53b0738
-- SOURCE-ONLY assigned-day read and private working itinerary, no activation.
-- Once any vehicle has begun the batch, do not supersede its shared immutable
-- revision. Unresolved orders need a later explicitly linked reprogram workflow.
create function app_private.tuktuk_own_fleet_freeze_started_batch_v1()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 perform 1 from app_private.tuktuk_logistics_orgs_v1 where id=new.org_id and project_id=new.project_id for update;
 if exists(select 1 from app_private.tuktuk_own_fleet_execution_days_v1 e where e.batch_id=new.batch_id and e.org_id=new.org_id and e.project_id=new.project_id) then raise exception 'OWN_FLEET_BATCH_EXECUTED_REPROGRAM_REQUIRED' using errcode='22023';end if;
 return new;
end $$;
create trigger own_fleet_freeze_started_batch before insert on app_private.tuktuk_own_fleet_draft_revisions_v1 for each row execute function app_private.tuktuk_own_fleet_freeze_started_batch_v1();
-- Defense if older revisions existed before candidate installation. Other vehicles
-- in the SAME revision are permitted; acquisition and insert roll back together.
create function app_private.tuktuk_own_fleet_execution_revision_guard_v1()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 perform 1 from app_private.tuktuk_logistics_orgs_v1 where id=new.org_id and project_id=new.project_id for update;
 if exists(select 1 from app_private.tuktuk_own_fleet_execution_days_v1 e where e.batch_id=new.batch_id and e.org_id=new.org_id and e.project_id=new.project_id and e.draft_id<>new.draft_id) then raise exception 'OWN_FLEET_BATCH_EXECUTED_REPROGRAM_REQUIRED' using errcode='22023';end if;
 return new;
end $$;
create trigger own_fleet_execution_revision_guard before insert on app_private.tuktuk_own_fleet_execution_days_v1 for each row execute function app_private.tuktuk_own_fleet_execution_revision_guard_v1();
create index own_fleet_execution_driver_date_v1 on app_private.tuktuk_own_fleet_execution_days_v1(driver_id,started_at desc);
create index own_fleet_execution_batch_v1 on app_private.tuktuk_own_fleet_execution_days_v1(batch_id,draft_id);
create index own_fleet_preselection_driver_json_v1 on app_private.tuktuk_own_fleet_preselections_v1 using gin(selection jsonb_path_ops);
create function app_private.tuktuk_own_fleet_driver_list_days_v1(p_limit integer default 20)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare a uuid:=app_private.tuktuk_company_actor();today date:=timezone('America/Havana',now())::date;out_list jsonb:='[]';q record;fresh jsonb;leg_list jsonb;blocks jsonb;pm integer;ps integer;
begin
 if a is null then raise exception 'OWN_FLEET_DAY_FORBIDDEN' using errcode='42501';end if;
 if p_limit is null or p_limit not between 1 and 20 then raise exception 'OWN_FLEET_LIMIT' using errcode='22023';end if;
 -- First surface unfinished work, including work from a previous local day.
 for q in
 select e.id,e.project_id,e.org_id,e.route_ordinal,e.preselection_id,e.started_at,e.stop_count,e.planned_distance_m,e.planned_duration_s,d.depart_local,v.vehicle_code,coalesce(c.name,o.own_name) org_name
 from app_private.tuktuk_own_fleet_execution_days_v1 e
 join public.projects p on p.id=e.project_id and p.slug='tuktuk-control'
 join app_private.tuktuk_logistics_orgs_v1 o on o.id=e.org_id and o.project_id=e.project_id
 left join public.tuktuk_company_accounts c on c.id=o.transport_company_id and c.project_id=o.project_id
 join app_private.tuktuk_own_fleet_vehicles_v1 v on v.id=e.vehicle_id and v.org_id=e.org_id and v.project_id=e.project_id
 join app_private.tuktuk_own_fleet_draft_revisions_v1 d on d.id=e.draft_id
 where e.driver_id=a and app_private.tuktuk_own_fleet_driver_day_allowed_v1(e.project_id,e.org_id,a)
 and not exists(select 1 from app_private.tuktuk_own_fleet_day_closures_v1 x where x.execution_id=e.id)
 order by e.started_at desc,e.id limit p_limit
 loop
 out_list:=out_list||jsonb_build_array(jsonb_build_object('execution_id',q.id,'state','started','org_name',q.org_name,'route_ordinal',q.route_ordinal,'preselection_id',q.preselection_id,'depart_local',q.depart_local,'started_at',q.started_at,'vehicle_code',q.vehicle_code,'stop_count',q.stop_count,'planned_distance_m',q.planned_distance_m,'planned_duration_s',q.planned_duration_s));
 end loop;
 -- Upcoming candidate assignments are bounded and contain no contact, address,
 -- GPS, roster, other drivers, other vehicles' itineraries or wallet details.
 for q in
 select s.id,s.project_id,s.org_id,s.draft_id,s.source_digest,s.selection,d.depart_local,(j.value->>'route_ordinal')::integer as ordinal,(j.value->>'vehicle_id')::uuid as vehicle_id,coalesce(c.name,o.own_name) org_name
 from app_private.tuktuk_own_fleet_preselections_v1 s
 join public.projects p on p.id=s.project_id and p.slug='tuktuk-control'
 join app_private.tuktuk_own_fleet_draft_revisions_v1 d on d.id=s.draft_id and d.org_id=s.org_id and d.project_id=s.project_id
 join app_private.tuktuk_logistics_orgs_v1 o on o.id=s.org_id and o.project_id=s.project_id
 join app_private.tuktuk_own_fleet_execution_policy_v1 ep on ep.project_id=s.project_id and ep.enabled
 left join public.tuktuk_company_accounts c on c.id=o.transport_company_id and c.project_id=o.project_id
 cross join lateral jsonb_array_elements(s.selection) j
 where s.selection@>jsonb_build_array(jsonb_build_object('driver_id',a)) and j.value->>'driver_id'=a::text
 and app_private.tuktuk_own_fleet_driver_day_allowed_v1(s.project_id,s.org_id,a)
 and d.depart_local::date between today and today+7
 and not exists(select 1 from app_private.tuktuk_own_fleet_preselections_v1 n where n.draft_id=s.draft_id and (n.created_at,n.id)>(s.created_at,s.id))
 and not exists(select 1 from app_private.tuktuk_own_fleet_draft_revisions_v1 n where n.batch_id=d.batch_id and n.revision>d.revision)
 and not exists(select 1 from app_private.tuktuk_own_fleet_execution_days_v1 e where (e.draft_id=s.draft_id and e.route_ordinal=(j.value->>'route_ordinal')::integer) or (e.batch_id=d.batch_id and e.draft_id<>d.id))
 order by d.depart_local,s.id limit 50
 loop
 exit when jsonb_array_length(out_list)>=p_limit;
 fresh:=app_private.tuktuk_own_fleet_preselection_input_core_v2(q.project_id,q.org_id,q.draft_id);
 if fresh->>'state' is distinct from 'preselected_only' or fresh->>'preselection_id' is distinct from q.id::text or fresh->>'source_digest' is distinct from encode(q.source_digest,'hex') or fresh->'selection' is distinct from q.selection then continue;end if;
 select p.routes->(q.ordinal-1)->'legs' into leg_list from app_private.tuktuk_own_fleet_network_proofs_v1 p where p.id=(fresh->>'proof_id')::uuid and p.draft_id=q.draft_id and p.project_id=q.project_id and p.org_id=q.org_id;
 select j.segments->(q.ordinal-1)->'segments' into blocks from app_private.tuktuk_own_fleet_journey_segments_v1 j where j.id=(fresh->>'journey_id')::uuid and j.draft_id=q.draft_id and j.project_id=q.project_id and j.org_id=q.org_id;
 if jsonb_typeof(leg_list) is distinct from 'array' or jsonb_array_length(leg_list) not between 1 and 50 or jsonb_typeof(blocks) is distinct from 'array' then continue;end if;
 select sum((value->>'distance_m')::integer),sum((value->>'duration_seconds')::integer) into pm,ps from jsonb_array_elements(leg_list);
 out_list:=out_list||jsonb_build_array(jsonb_build_object('execution_id',null,'state','assigned','org_name',q.org_name,'route_ordinal',q.ordinal,'preselection_id',q.id,'depart_local',q.depart_local,'vehicle_code',(select vehicle_code from app_private.tuktuk_own_fleet_vehicles_v1 where id=q.vehicle_id and org_id=q.org_id and project_id=q.project_id),'stop_count',jsonb_array_length(leg_list),'block_count',jsonb_array_length(blocks),'planned_distance_m',pm,'planned_duration_s',ps,'can_request_start',q.depart_local::date=today));
 end loop;
 -- Closed history is intentionally a summary; no historical contact addresses,
 -- phones or exact coordinates. Current proof read has separate authorization.
 for q in
 select e.id,e.route_ordinal,e.stop_count,e.planned_distance_m,e.planned_duration_s,e.started_at,x.closed_at,x.delivered,x.incidents,x.not_performed,coalesce(c.name,o.own_name) org_name
 from app_private.tuktuk_own_fleet_execution_days_v1 e
 join app_private.tuktuk_own_fleet_day_closures_v1 x on x.execution_id=e.id
 join app_private.tuktuk_logistics_orgs_v1 o on o.id=e.org_id and o.project_id=e.project_id
 join public.projects p on p.id=e.project_id and p.slug='tuktuk-control'
 left join public.tuktuk_company_accounts c on c.id=o.transport_company_id and c.project_id=o.project_id
 where e.driver_id=a and app_private.tuktuk_own_fleet_driver_day_allowed_v1(e.project_id,e.org_id,a) and timezone('America/Havana',x.closed_at)::date>=today-30
 order by x.closed_at desc,x.id limit p_limit
 loop
 exit when jsonb_array_length(out_list)>=p_limit;
 out_list:=out_list||jsonb_build_array(jsonb_build_object('execution_id',q.id,'state',case when q.delivered=q.stop_count then 'closed_complete' else 'closed_incomplete' end,'org_name',q.org_name,'route_ordinal',q.route_ordinal,'started_at',q.started_at,'closed_at',q.closed_at,'stop_count',q.stop_count,'delivered',q.delivered,'incidents',q.incidents,'not_performed',q.not_performed,'planned_distance_m',q.planned_distance_m,'planned_duration_s',q.planned_duration_s,'actual_distance_m',null,'actual_duration_s',null));
 end loop;
 return out_list;
end $$;
create function app_private.tuktuk_own_fleet_driver_open_day_v1(p_execution uuid)
returns app_private.tuktuk_own_fleet_execution_days_v1 language plpgsql stable security definer set search_path='' as $$
declare d app_private.tuktuk_own_fleet_execution_days_v1%rowtype;
begin
 select * into d from app_private.tuktuk_own_fleet_execution_days_v1 where id=p_execution and driver_id=app_private.tuktuk_company_actor();
 if not found or not app_private.tuktuk_own_fleet_driver_day_allowed_v1(d.project_id,d.org_id,d.driver_id) or exists(select 1 from app_private.tuktuk_own_fleet_day_closures_v1 where execution_id=d.id) or not exists(select 1 from app_private.tuktuk_own_fleet_active_occupancies_v1 where id=d.occupancy_id and driver_id=d.driver_id and released_at is null) then raise exception 'OWN_FLEET_DAY_FORBIDDEN' using errcode='42501';end if;
 return d;
end $$;
create function app_private.tuktuk_own_fleet_driver_itinerary_v1(p_execution uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare d app_private.tuktuk_own_fleet_execution_days_v1%rowtype;points jsonb;legs jsonb;pickup_text text;stops jsonb;blocks jsonb;
begin
 d:=app_private.tuktuk_own_fleet_driver_open_day_v1(p_execution);
 select r.points,p.routes->(d.route_ordinal-1)->'legs',x.pickup into points,legs,pickup_text
 from app_private.tuktuk_own_fleet_network_proofs_v1 p join app_private.tuktuk_own_fleet_location_reviews_v1 r on r.id=p.review_id and r.draft_id=p.draft_id and r.org_id=p.org_id and r.project_id=p.project_id
 join app_private.tuktuk_own_fleet_draft_revisions_v1 x on x.id=p.draft_id and x.batch_id=d.batch_id and x.org_id=d.org_id and x.project_id=d.project_id
 where p.id=d.proof_id and p.draft_id=d.draft_id and p.org_id=d.org_id and p.project_id=d.project_id;
 if not found or app_private.tuktuk_own_fleet_point_ok_v1(points->'pickup') is distinct from true or jsonb_array_length(legs) is distinct from d.stop_count then raise exception 'OWN_FLEET_DAY_STALE' using errcode='40001';end if;
 select j.segments->(d.route_ordinal-1)->'segments' into blocks from app_private.tuktuk_own_fleet_journey_segments_v1 j where j.id=d.journey_id and j.draft_id=d.draft_id and j.org_id=d.org_id and j.project_id=d.project_id;
 select jsonb_agg(jsonb_build_object('ordinal',x.stop_ordinal,'parcel_key',x.parcel_key,'point',points->'parcels'->x.parcel_key,'status',x.disposition,'distance_m',(legs->(x.stop_ordinal-1))->'distance_m','duration_seconds',(legs->(x.stop_ordinal-1))->'duration_seconds') order by x.stop_ordinal) into stops from app_private.tuktuk_own_fleet_day_outcomes_core_v1(d.id) x;
 if jsonb_array_length(stops) is distinct from d.stop_count or jsonb_typeof(blocks) is distinct from 'array' or exists(select 1 from jsonb_array_elements(stops) x where app_private.tuktuk_own_fleet_point_ok_v1(x->'point') is distinct from true) then raise exception 'OWN_FLEET_DAY_STALE' using errcode='40001';end if;
 return jsonb_build_object('execution_id',d.id,'pickup',jsonb_build_object('label',pickup_text,'point',points->'pickup'),'blocks',blocks,'stops',stops,'planned_distance_m',d.planned_distance_m,'planned_duration_s',d.planned_duration_s,'actual_distance_m',null,'actual_duration_s',null,'route_source','reviewed_road_estimate');
end $$;
create function app_private.tuktuk_own_fleet_driver_stop_card_v1(p_execution uuid,p_stop integer)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare d app_private.tuktuk_own_fleet_execution_days_v1%rowtype;result jsonb;
begin
 if p_stop is null or p_stop not between 1 and 50 then raise exception 'OWN_FLEET_DAY_FORBIDDEN' using errcode='42501';end if;
 d:=app_private.tuktuk_own_fleet_driver_open_day_v1(p_execution);
 select jsonb_build_object('execution_id',d.id,'ordinal',x.stop_ordinal,'parcel_key',x.parcel_key,'status',x.disposition,'recipient_name',p.recipient_name,'phone',p.phone,'alternate_phone',p.alternate_phone,'address',p.address,'reference',p.reference,'window_from',p.window_from,'window_until',p.window_until,'order_ref',c.order_ref,'package_count',c.package_count,'products',c.products,'contents_recorded',c.batch_id is not null)
 into result from app_private.tuktuk_own_fleet_day_outcomes_core_v1(d.id) x
 join app_private.tuktuk_own_fleet_parcels_v1 p on p.batch_id=d.batch_id and p.org_id=d.org_id and p.project_id=d.project_id and p.parcel_key=x.parcel_key
 left join app_private.tuktuk_own_fleet_order_contents_v2 c on c.batch_id=p.batch_id and c.org_id=p.org_id and c.project_id=p.project_id and c.parcel_key=p.parcel_key
 where x.stop_ordinal=p_stop;
 if result is null then raise exception 'OWN_FLEET_DAY_FORBIDDEN' using errcode='42501';end if;
 return result;
end $$;
create function app_private.tuktuk_own_fleet_driver_ready_v1()
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from app_private.tuktuk_own_fleet_staff_v1 s join public.projects p on p.id=s.project_id and p.slug='tuktuk-control'
 where s.user_id=app_private.tuktuk_company_actor() and app_private.tuktuk_own_fleet_driver_day_allowed_v1(s.project_id,s.org_id,s.user_id)
 and (exists(select 1 from app_private.tuktuk_own_fleet_execution_policy_v1 ep where ep.project_id=s.project_id and ep.enabled)
 or exists(select 1 from app_private.tuktuk_own_fleet_execution_days_v1 d where d.project_id=s.project_id and d.org_id=s.org_id and d.driver_id=s.user_id and not exists(select 1 from app_private.tuktuk_own_fleet_day_closures_v1 c where c.execution_id=d.id))))
$$;
create function public.tuktuk_fleet_driver_ready_v1() returns boolean language sql stable security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_driver_ready_v1()$$;
revoke all on function app_private.tuktuk_own_fleet_driver_ready_v1(),public.tuktuk_fleet_driver_ready_v1() from public,anon,authenticated,service_role;
create function public.tuktuk_fleet_driver_list_days_v1(p_limit integer default 20) returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_driver_list_days_v1(p_limit)$$;
create function public.tuktuk_fleet_driver_itinerary_v1(p_execution uuid) returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_driver_itinerary_v1(p_execution)$$;
create function public.tuktuk_fleet_driver_stop_card_v1(p_execution uuid,p_stop integer) returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_driver_stop_card_v1(p_execution,p_stop)$$;
revoke all on function app_private.tuktuk_own_fleet_freeze_started_batch_v1(),app_private.tuktuk_own_fleet_execution_revision_guard_v1(),app_private.tuktuk_own_fleet_driver_list_days_v1(integer),app_private.tuktuk_own_fleet_driver_open_day_v1(uuid),app_private.tuktuk_own_fleet_driver_itinerary_v1(uuid),app_private.tuktuk_own_fleet_driver_stop_card_v1(uuid,integer),public.tuktuk_fleet_driver_list_days_v1(integer),public.tuktuk_fleet_driver_itinerary_v1(uuid),public.tuktuk_fleet_driver_stop_card_v1(uuid,integer) from public,anon,authenticated,service_role;
-- END SOURCE tuktuk-company-own-fleet-driver-read-candidate.sql

COMMIT;
