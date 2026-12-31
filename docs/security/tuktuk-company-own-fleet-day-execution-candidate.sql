-- SOURCE CANDIDATE: durable own-fleet execution and closure.
-- No deployment/grants, proof upload, real records, jobs, billing or dispatch.
-- A verified receipt reference can only be created by a future trusted storage
-- gateway. The driver cannot insert a receipt or assert its verification.
begin;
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
commit;
