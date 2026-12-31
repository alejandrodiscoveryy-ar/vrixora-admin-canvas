-- SOURCE ONLY. No grants, policy activation, real execution or production DDL.
-- Cross-mode occupied driver + exact vehicle registration, no financial effects.
-- Reuse the currently installed native/company v3 advisory key order. A second
-- registration lock catches aliases and independent vehicles later registered.
begin;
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
commit;
