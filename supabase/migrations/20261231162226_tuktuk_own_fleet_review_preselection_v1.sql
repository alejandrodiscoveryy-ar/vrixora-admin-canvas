-- SOURCE-ONLY canonical installation bundle. No grants or data activation.
BEGIN;

-- BEGIN SOURCE tuktuk-company-own-fleet-journey-segments-v1-candidate.sql SHA256 aab72b5d8015f7707a8d4e832a5f0b713c1ac13a2e3f2f158814204fe71829dc
-- SOURCE ONLY. Existing draft route holds the entire ordered load of one
-- vehicle (one jornada). This layer partitions that route into sequential
-- operational routes without repeating a vehicle or inventing new depot legs.
-- No assignment, proof of availability, load/road approval or live grants.
create table app_private.tuktuk_own_fleet_journey_segments_v1(
 id uuid primary key default gen_random_uuid(),draft_id uuid not null,batch_id uuid not null,org_id uuid not null,project_id uuid not null,
 request_key uuid not null,prepared_by uuid not null references auth.users(id),
 payload_digest bytea not null check(octet_length(payload_digest)=32),segments jsonb not null,
 created_at timestamptz not null default clock_timestamp(),unique(draft_id,request_key),
 foreign key(draft_id,batch_id,org_id,project_id) references app_private.tuktuk_own_fleet_draft_revisions_v1(id,batch_id,org_id,project_id)
);
create index own_fleet_journey_segments_latest_v1 on app_private.tuktuk_own_fleet_journey_segments_v1(draft_id,created_at desc,id desc);
alter table app_private.tuktuk_own_fleet_journey_segments_v1 enable row level security;
revoke all on app_private.tuktuk_own_fleet_journey_segments_v1 from public,anon,authenticated,service_role;
create trigger own_fleet_segments_immutable before update or delete on app_private.tuktuk_own_fleet_journey_segments_v1 for each row execute function app_private.tuktuk_own_fleet_immutable_v1();
-- Explicit one sequence of segment sizes per already chosen vehicle. Stops and
-- segment order come only from the canonical immutable draft; not client IDs.
create function app_private.tuktuk_own_fleet_prepare_journey_segments_v1(p_project uuid,p_org uuid,p_draft uuid,p_key uuid,p_plan jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare d app_private.tuktuk_own_fleet_draft_revisions_v1%rowtype;existing app_private.tuktuk_own_fleet_journey_segments_v1%rowtype;
 r app_private.tuktuk_own_fleet_draft_routes_v1%rowtype;el jsonb;n jsonb;counts jsonb;stops jsonb;segment jsonb;segments jsonb;result jsonb:='[]';
 dg bytea;route_n integer:=0;segment_n integer:=0;pos integer;size_n integer;total integer:=0;result_id uuid;
begin
 if not app_private.tuktuk_own_fleet_planner_v1(p_project,p_org) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 if p_key is null or jsonb_typeof(p_plan) is distinct from 'array' or pg_column_size(p_plan)>20000 then raise exception 'OWN_FLEET_SEGMENT_INVALID' using errcode='22023';end if;
 perform 1 from app_private.tuktuk_logistics_orgs_v1 where id=p_org and project_id=p_project and active for update;
 if not found or not app_private.tuktuk_own_fleet_planner_v1(p_project,p_org) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 select * into d from app_private.tuktuk_own_fleet_draft_revisions_v1 where id=p_draft and org_id=p_org and project_id=p_project;
 if not found then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 if exists(select 1 from app_private.tuktuk_own_fleet_draft_revisions_v1 x where x.batch_id=d.batch_id and x.org_id=p_org and x.project_id=p_project and x.revision>d.revision) then raise exception 'OWN_FLEET_DRAFT_STALE' using errcode='40001';end if;
 if jsonb_array_length(p_plan) not between 1 and 50 or jsonb_array_length(p_plan)<>(select count(*) from app_private.tuktuk_own_fleet_draft_routes_v1 where revision_id=d.id) then raise exception 'OWN_FLEET_SEGMENT_INVALID' using errcode='22023';end if;
 for el in select value from jsonb_array_elements(p_plan) loop
  route_n:=route_n+1;pos:=0;
  if jsonb_typeof(el) is distinct from 'object' or el-array['route_ordinal','segment_counts']::text[]<>'{}'::jsonb or jsonb_typeof(el->'route_ordinal') is distinct from 'number' or el->>'route_ordinal'<>route_n::text or jsonb_typeof(el->'segment_counts') is distinct from 'array' then raise exception 'OWN_FLEET_SEGMENT_INVALID' using errcode='22023';end if;
  select * into r from app_private.tuktuk_own_fleet_draft_routes_v1 where revision_id=d.id and ordinal=route_n and org_id=p_org and project_id=p_project;
  if not found or r.vehicle_id is null then raise exception 'OWN_FLEET_SEGMENT_VEHICLE' using errcode='22023';end if;
  perform 1 from app_private.tuktuk_own_fleet_vehicles_v1 where id=r.vehicle_id and org_id=p_org and project_id=p_project and status='active' and category=r.category for share;
  if not found then raise exception 'OWN_FLEET_SEGMENT_VEHICLE' using errcode='22023';end if;
  counts:=el->'segment_counts';segments:='[]';segment_n:=0;
  select coalesce(jsonb_agg(s.parcel_key order by s.stop_ordinal),'[]') into stops from app_private.tuktuk_own_fleet_draft_stops_v1 s where s.revision_id=d.id and s.route_ordinal=route_n;
  if jsonb_array_length(counts) not between 1 and 50 then raise exception 'OWN_FLEET_SEGMENT_INVALID' using errcode='22023';end if;
  for n in select value from jsonb_array_elements(counts) loop
   if jsonb_typeof(n) is distinct from 'number' or n::text !~ '^[0-9]{1,3}$' then raise exception 'OWN_FLEET_SEGMENT_INVALID' using errcode='22023';end if;
   size_n:=(n::text)::integer;segment_n:=segment_n+1;total:=total+1;
   if size_n not between 1 and 500 or pos+size_n>jsonb_array_length(stops) or total>50 then raise exception 'OWN_FLEET_SEGMENT_INVALID' using errcode='22023';end if;
   select jsonb_agg(s.value order by s.ordinality) into segment from jsonb_array_elements(stops) with ordinality s(value,ordinality) where s.ordinality>pos and s.ordinality<=pos+size_n;
   segments:=segments||jsonb_build_array(jsonb_build_object('ordinal',segment_n,'offset',pos,'parcel_keys',segment));
   pos:=pos+size_n;
  end loop;
  if pos<>jsonb_array_length(stops) then raise exception 'OWN_FLEET_SEGMENT_INCOMPLETE' using errcode='22023';end if;
  result:=result||jsonb_build_array(jsonb_build_object('route_ordinal',route_n,'vehicle_id',r.vehicle_id,'segments',segments));
 end loop;
 dg:=sha256(convert_to(jsonb_build_object('draft',d.id,'segments',result)::text,'UTF8'));
 select * into existing from app_private.tuktuk_own_fleet_journey_segments_v1 where draft_id=d.id and request_key=p_key;
 if found then
  if existing.prepared_by<>app_private.tuktuk_company_actor() or existing.payload_digest<>dg then raise exception 'OWN_FLEET_SEGMENT_KEY_CONFLICT' using errcode='22023';end if;
  return existing.id;
 end if;
 insert into app_private.tuktuk_own_fleet_journey_segments_v1(draft_id,batch_id,org_id,project_id,request_key,prepared_by,payload_digest,segments)
 values(d.id,d.batch_id,p_org,p_project,p_key,app_private.tuktuk_company_actor(),dg,result) returning id into result_id;
 return result_id;
end $$;
create function app_private.tuktuk_own_fleet_journey_segments_read_v1(p_project uuid,p_org uuid,p_draft uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare d app_private.tuktuk_own_fleet_draft_revisions_v1%rowtype;s app_private.tuktuk_own_fleet_journey_segments_v1%rowtype;begin
 if not app_private.tuktuk_own_fleet_planner_v1(p_project,p_org) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 select * into d from app_private.tuktuk_own_fleet_draft_revisions_v1 where id=p_draft and org_id=p_org and project_id=p_project;
 if not found then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 if exists(select 1 from app_private.tuktuk_own_fleet_draft_revisions_v1 x where x.batch_id=d.batch_id and x.org_id=p_org and x.project_id=p_project and x.revision>d.revision) then raise exception 'OWN_FLEET_DRAFT_STALE' using errcode='40001';end if;
 select * into s from app_private.tuktuk_own_fleet_journey_segments_v1 where draft_id=d.id order by created_at desc,id desc limit 1;
 if not found then return null;end if;
 if exists(select 1 from jsonb_array_elements(s.segments) x where not exists(select 1 from app_private.tuktuk_own_fleet_vehicles_v1 v where v.id=(x->>'vehicle_id')::uuid and v.org_id=p_org and v.project_id=p_project and v.status='active')) then return null;end if;
 return jsonb_build_object('id',s.id,'draft_id',d.id,'state','segmented_draft_only','journeys',s.segments);
end $$;
revoke all on function app_private.tuktuk_own_fleet_prepare_journey_segments_v1(uuid,uuid,uuid,uuid,jsonb),app_private.tuktuk_own_fleet_journey_segments_read_v1(uuid,uuid,uuid) from public,anon,authenticated,service_role;
create function public.tuktuk_fleet_prepare_journey_segments_v1(p_project uuid,p_org uuid,p_draft uuid,p_key uuid,p_plan jsonb) returns uuid language sql security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_prepare_journey_segments_v1(p_project,p_org,p_draft,p_key,p_plan)$$;
create function public.tuktuk_fleet_journey_segments_read_v1(p_project uuid,p_org uuid,p_draft uuid) returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_journey_segments_read_v1(p_project,p_org,p_draft)$$;
revoke all on function public.tuktuk_fleet_prepare_journey_segments_v1(uuid,uuid,uuid,uuid,jsonb),public.tuktuk_fleet_journey_segments_read_v1(uuid,uuid,uuid) from public,anon,authenticated,service_role;
-- END SOURCE tuktuk-company-own-fleet-journey-segments-v1-candidate.sql

-- BEGIN SOURCE tuktuk-company-own-fleet-route-evidence-candidate.sql SHA256 a3bf0996e196b45861e2477a3b150e30b97e7c5afc4ea115d668f0146231e03e
-- SOURCE ONLY. Independent own-fleet coordinate review and network evidence.
-- No production apply, role grants, capacity approval, occupancy, execution or activation.
create table app_private.tuktuk_own_fleet_location_reviews_v1(
 id uuid primary key default gen_random_uuid(),draft_id uuid not null,batch_id uuid not null,org_id uuid not null,project_id uuid not null,
 request_key uuid not null,reviewer uuid not null references auth.users(id),points jsonb not null,payload_digest bytea not null check(octet_length(payload_digest)=32),
 created_at timestamptz not null default clock_timestamp(),unique(draft_id,request_key),unique(id,draft_id,batch_id,org_id,project_id),
 foreign key(draft_id,batch_id,org_id,project_id) references app_private.tuktuk_own_fleet_draft_revisions_v1(id,batch_id,org_id,project_id)
);
create index own_fleet_location_latest_v1 on app_private.tuktuk_own_fleet_location_reviews_v1(draft_id,created_at desc,id desc);
create table app_private.tuktuk_own_fleet_network_proofs_v1(
 id uuid primary key default gen_random_uuid(),review_id uuid not null unique,draft_id uuid not null,batch_id uuid not null,org_id uuid not null,project_id uuid not null,
 verified_by uuid not null references auth.users(id),proof_digest bytea not null check(octet_length(proof_digest)=32),
 index_sha text not null check(index_sha='6d69c4a1b23f974cd94600b1373745eccaebee418659d8a7d6016394964ba40d'),
 graph_sha text not null check(graph_sha='44d6a9eca010ea655c257243ed04360050f688bb51f384abadff8a578c8eab4d'),
 routes jsonb not null,created_at timestamptz not null default clock_timestamp(),
 foreign key(review_id,draft_id,batch_id,org_id,project_id) references app_private.tuktuk_own_fleet_location_reviews_v1(id,draft_id,batch_id,org_id,project_id)
);
alter table app_private.tuktuk_own_fleet_location_reviews_v1 enable row level security;
alter table app_private.tuktuk_own_fleet_network_proofs_v1 enable row level security;
revoke all on app_private.tuktuk_own_fleet_location_reviews_v1,app_private.tuktuk_own_fleet_network_proofs_v1 from public,anon,authenticated,service_role;
create trigger own_fleet_location_immutable before update or delete on app_private.tuktuk_own_fleet_location_reviews_v1 for each row execute function app_private.tuktuk_own_fleet_immutable_v1();
create trigger own_fleet_network_immutable before update or delete on app_private.tuktuk_own_fleet_network_proofs_v1 for each row execute function app_private.tuktuk_own_fleet_immutable_v1();
-- Bound and whitelist points; operator-confirmed point does not establish physical address accuracy.
create function app_private.tuktuk_own_fleet_point_ok_v1(p jsonb)
returns boolean language plpgsql immutable security invoker set search_path='' as $$
begin
 if jsonb_typeof(p) is distinct from 'object' or p-array['lat','lon','source']::text[]<>'{}'::jsonb or not (p ?& array['lat','lon','source']) or
 jsonb_typeof(p->'lat') is distinct from 'number' or jsonb_typeof(p->'lon') is distinct from 'number' or
 jsonb_typeof(p->'source') is distinct from 'string' or p->>'source' not in ('mapped_address','mapped_block','operator_point') then return false;end if;
 return (p->>'lat')::numeric between 22.87 and 23.23 and (p->>'lon')::numeric between -82.60 and -82.10;
end $$;
create function app_private.tuktuk_own_fleet_review_locations_v1(p_project uuid,p_org uuid,p_draft uuid,p_key uuid,p_points jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare d app_private.tuktuk_own_fleet_draft_revisions_v1%rowtype;r app_private.tuktuk_own_fleet_location_reviews_v1%rowtype;k text;v jsonb;dg bytea;n integer:=0;
begin
 if not app_private.tuktuk_own_fleet_planner_v1(p_project,p_org) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 if p_key is null or jsonb_typeof(p_points) is distinct from 'object' or pg_column_size(p_points)>20000 or p_points-array['pickup','parcels','service_minutes']::text[]<>'{}'::jsonb or
 not app_private.tuktuk_own_fleet_point_ok_v1(p_points->'pickup') or jsonb_typeof(p_points->'parcels') is distinct from 'object' or
 jsonb_typeof(p_points->'service_minutes') is distinct from 'number' or (p_points->>'service_minutes') !~ '^[0-9]{1,3}$' or (p_points->>'service_minutes')::integer>120
 then raise exception 'OWN_FLEET_LOCATION_INVALID' using errcode='22023';end if;
 perform 1 from app_private.tuktuk_logistics_orgs_v1 where id=p_org and project_id=p_project and active for update;
 if not found or not app_private.tuktuk_own_fleet_planner_v1(p_project,p_org) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 select * into d from app_private.tuktuk_own_fleet_draft_revisions_v1 where id=p_draft and org_id=p_org and project_id=p_project;
 if not found or exists(select 1 from app_private.tuktuk_own_fleet_draft_revisions_v1 n where n.batch_id=d.batch_id and n.revision>d.revision) then raise exception 'OWN_FLEET_DRAFT_STALE' using errcode='40001';end if;
 for k,v in select key,value from jsonb_each(p_points->'parcels') loop
  if not app_private.tuktuk_own_fleet_point_ok_v1(v) or not exists(select 1 from app_private.tuktuk_own_fleet_parcels_v1 x where x.batch_id=d.batch_id and x.org_id=p_org and x.project_id=p_project and x.parcel_key=k) then raise exception 'OWN_FLEET_LOCATION_INVALID' using errcode='22023';end if;n:=n+1;
 end loop;
 if n not between 1 and 15 or n<>(select count(*) from app_private.tuktuk_own_fleet_parcels_v1 where batch_id=d.batch_id and org_id=p_org and project_id=p_project) then raise exception 'OWN_FLEET_LOCATION_INCOMPLETE' using errcode='22023';end if;
 dg:=sha256(convert_to(p_points::text,'UTF8'));
 select * into r from app_private.tuktuk_own_fleet_location_reviews_v1 where draft_id=p_draft and request_key=p_key;
 if found then if r.reviewer<>app_private.tuktuk_company_actor() or r.payload_digest<>dg then raise exception 'OWN_FLEET_LOCATION_CONFLICT' using errcode='22023';end if;return r.id;end if;
 insert into app_private.tuktuk_own_fleet_location_reviews_v1(draft_id,batch_id,org_id,project_id,request_key,reviewer,points,payload_digest)
 values(d.id,d.batch_id,p_org,p_project,p_key,app_private.tuktuk_company_actor(),p_points,dg) returning * into r;return r.id;
end $$;
-- service-only checked actor from validated JWT, independent from Admin/legacy transport.
create function app_private.tuktuk_own_fleet_service_actor_v1(p_project uuid,p_org uuid,p_actor uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from app_private.tuktuk_logistics_orgs_v1 o
 join app_private.tuktuk_own_fleet_entitlements_v1 e on e.org_id=o.id and e.project_id=o.project_id and e.enabled
 join app_private.tuktuk_own_fleet_staff_v1 s on s.org_id=o.id and s.project_id=o.project_id and s.status='active' and s.role in ('manager','dispatcher')
 join auth.users u on u.id=s.user_id and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=now()
 join public.projects p on p.id=o.project_id and p.slug='tuktuk-control'
 where o.id=p_org and o.project_id=p_project and o.active and u.id=p_actor and p.owner_id<>p_actor
 and not exists(select 1 from public.project_members m where m.project_id=p_project and m.user_id=p_actor))
$$;
create function app_private.tuktuk_own_fleet_evidence_input_v1(p_project uuid,p_org uuid,p_actor uuid,p_review uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare r app_private.tuktuk_own_fleet_location_reviews_v1%rowtype;d app_private.tuktuk_own_fleet_draft_revisions_v1%rowtype;
begin
 if current_setting('role',true) is distinct from 'service_role' or not app_private.tuktuk_own_fleet_service_actor_v1(p_project,p_org,p_actor) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 select * into r from app_private.tuktuk_own_fleet_location_reviews_v1 where id=p_review and org_id=p_org and project_id=p_project;
 if not found then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 select * into d from app_private.tuktuk_own_fleet_draft_revisions_v1 where id=r.draft_id and batch_id=r.batch_id and org_id=p_org and project_id=p_project;
 if not found or exists(select 1 from app_private.tuktuk_own_fleet_draft_revisions_v1 n where n.batch_id=d.batch_id and n.revision>d.revision)
 or r.id is distinct from (select x.id from app_private.tuktuk_own_fleet_location_reviews_v1 x where x.draft_id=d.id order by x.created_at desc,x.id desc limit 1)
 then raise exception 'OWN_FLEET_EVIDENCE_STALE' using errcode='40001';end if;
 return jsonb_build_object('draft_id',d.id,'review_id',r.id,'review_digest',encode(r.payload_digest,'hex'),'pickup',d.pickup,'depart_local',d.depart_local,'points',r.points,
 'existing_proof',(select x.id from app_private.tuktuk_own_fleet_network_proofs_v1 x where x.review_id=r.id),
 'routes',(select jsonb_agg(jsonb_build_object('ordinal',route.ordinal,'stops',
 (select jsonb_agg(jsonb_build_object('parcel_key',s.parcel_key,'address',p.address,'reference',p.reference,'window_from',p.window_from,'window_until',p.window_until) order by s.stop_ordinal)
 from app_private.tuktuk_own_fleet_draft_stops_v1 s join app_private.tuktuk_own_fleet_parcels_v1 p on p.batch_id=s.batch_id and p.org_id=s.org_id and p.project_id=s.project_id and p.parcel_key=s.parcel_key
 where s.revision_id=d.id and s.route_ordinal=route.ordinal)) order by route.ordinal) from app_private.tuktuk_own_fleet_draft_routes_v1 route where route.revision_id=d.id));
end $$;
-- Only reviewed service-role Edge may call this in a future release. Bound exact
-- original ordered keys and metrics, recheck current review/draft and actor under org lock.
-- No capacity approval, position accuracy, driver, occupancy, route release or tracking.
create function app_private.tuktuk_own_fleet_record_network_v1(p_project uuid,p_org uuid,p_actor uuid,p_review uuid,p_digest text,p_index_sha text,p_graph_sha text,p_routes jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare inp jsonb;r app_private.tuktuk_own_fleet_location_reviews_v1%rowtype;pr app_private.tuktuk_own_fleet_network_proofs_v1%rowtype;route jsonb;leg jsonb;idx integer:=0;pos integer;dg bytea;total_m bigint;total_s bigint;expected jsonb;
begin
 if current_setting('role',true) is distinct from 'service_role' or not app_private.tuktuk_own_fleet_service_actor_v1(p_project,p_org,p_actor) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 perform 1 from app_private.tuktuk_logistics_orgs_v1 where id=p_org and project_id=p_project and active for update;
 if not found then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 inp:=app_private.tuktuk_own_fleet_evidence_input_v1(p_project,p_org,p_actor,p_review);
 if p_digest is distinct from inp->>'review_digest' or p_index_sha is distinct from '6d69c4a1b23f974cd94600b1373745eccaebee418659d8a7d6016394964ba40d' or p_graph_sha is distinct from '44d6a9eca010ea655c257243ed04360050f688bb51f384abadff8a578c8eab4d' or
 jsonb_typeof(p_routes) is distinct from 'array' or pg_column_size(p_routes)>100000 or jsonb_array_length(p_routes)<>jsonb_array_length(inp->'routes') then raise exception 'OWN_FLEET_NETWORK_INVALID' using errcode='22023';end if;
 for route in select value from jsonb_array_elements(p_routes) loop
  expected:=inp->'routes'->idx;idx:=idx+1;pos:=0;total_m:=0;total_s:=0;
  if jsonb_typeof(route) is distinct from 'object' or route-array['ordinal','legs']::text[]<>'{}'::jsonb or route->'ordinal' is distinct from expected->'ordinal'
  or jsonb_typeof(route->'legs') is distinct from 'array' or jsonb_array_length(route->'legs')<>jsonb_array_length(expected->'stops') then raise exception 'OWN_FLEET_NETWORK_INVALID' using errcode='22023';end if;
  for leg in select value from jsonb_array_elements(route->'legs') loop
   if jsonb_typeof(leg) is distinct from 'object' or leg-array['parcel_key','distance_m','duration_seconds']::text[]<>'{}'::jsonb or leg->'parcel_key' is distinct from expected->'stops'->pos->'parcel_key'
   or jsonb_typeof(leg->'distance_m') is distinct from 'number' or (leg->>'distance_m') !~ '^[0-9]{1,6}$' or (leg->>'distance_m')::integer>500000
   or jsonb_typeof(leg->'duration_seconds') is distinct from 'number' or (leg->>'duration_seconds') !~ '^[0-9]{1,6}$' or (leg->>'duration_seconds')::integer>360000 then raise exception 'OWN_FLEET_NETWORK_INVALID' using errcode='22023';end if;
   total_m:=total_m+(leg->>'distance_m')::integer;total_s:=total_s+(leg->>'duration_seconds')::integer;pos:=pos+1;
  end loop;
  if total_m>500000 or total_s>360000 then raise exception 'OWN_FLEET_NETWORK_LIMIT' using errcode='22023';end if;
 end loop;
 dg:=sha256(convert_to(jsonb_build_object('review',p_digest,'index',p_index_sha,'graph',p_graph_sha,'routes',p_routes)::text,'UTF8'));
 select * into pr from app_private.tuktuk_own_fleet_network_proofs_v1 where review_id=p_review;
 if found then if pr.proof_digest<>dg then raise exception 'OWN_FLEET_NETWORK_CONFLICT' using errcode='22023';end if;return pr.id;end if;
 select * into r from app_private.tuktuk_own_fleet_location_reviews_v1 where id=p_review and org_id=p_org and project_id=p_project;
 insert into app_private.tuktuk_own_fleet_network_proofs_v1(review_id,draft_id,batch_id,org_id,project_id,verified_by,proof_digest,index_sha,graph_sha,routes)
 values(r.id,r.draft_id,r.batch_id,p_org,p_project,p_actor,dg,p_index_sha,p_graph_sha,p_routes) returning * into pr;return pr.id;
end $$;
create function app_private.tuktuk_own_fleet_evidence_status_v1(p_project uuid,p_org uuid,p_draft uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare r app_private.tuktuk_own_fleet_location_reviews_v1%rowtype;d app_private.tuktuk_own_fleet_draft_revisions_v1%rowtype;proof uuid;
begin
 if not app_private.tuktuk_own_fleet_planner_v1(p_project,p_org) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 select * into d from app_private.tuktuk_own_fleet_draft_revisions_v1 where id=p_draft and org_id=p_org and project_id=p_project;
 if not found or exists(select 1 from app_private.tuktuk_own_fleet_draft_revisions_v1 n where n.batch_id=d.batch_id and n.revision>d.revision) then raise exception 'OWN_FLEET_DRAFT_STALE' using errcode='40001';end if;
 select * into r from app_private.tuktuk_own_fleet_location_reviews_v1 where draft_id=d.id order by created_at desc,id desc limit 1;
 if not found then return jsonb_build_object('draft_id',d.id,'review_id',null,'proof_id',null,'state','location_pending');end if;
 select id into proof from app_private.tuktuk_own_fleet_network_proofs_v1 where review_id=r.id;
 return jsonb_build_object('draft_id',d.id,'review_id',r.id,'proof_id',proof,'state',case when proof is null then 'network_pending' else 'network_checked_only' end);
end $$;
revoke all on function app_private.tuktuk_own_fleet_point_ok_v1(jsonb),app_private.tuktuk_own_fleet_review_locations_v1(uuid,uuid,uuid,uuid,jsonb),
 app_private.tuktuk_own_fleet_service_actor_v1(uuid,uuid,uuid),app_private.tuktuk_own_fleet_evidence_input_v1(uuid,uuid,uuid,uuid),
 app_private.tuktuk_own_fleet_record_network_v1(uuid,uuid,uuid,uuid,text,text,text,jsonb),app_private.tuktuk_own_fleet_evidence_status_v1(uuid,uuid,uuid) from public,anon,authenticated,service_role;
create function public.tuktuk_fleet_review_locations_v1(p_project uuid,p_org uuid,p_draft uuid,p_key uuid,p_points jsonb) returns uuid language sql security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_review_locations_v1(p_project,p_org,p_draft,p_key,p_points)$$;
create function public.tuktuk_fleet_evidence_status_v1(p_project uuid,p_org uuid,p_draft uuid) returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_evidence_status_v1(p_project,p_org,p_draft)$$;
create function public.service_tuktuk_fleet_evidence_input_v1(p_project uuid,p_org uuid,p_actor uuid,p_review uuid) returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_evidence_input_v1(p_project,p_org,p_actor,p_review)$$;
create function public.service_tuktuk_fleet_record_network_v1(p_project uuid,p_org uuid,p_actor uuid,p_review uuid,p_digest text,p_index_sha text,p_graph_sha text,p_routes jsonb) returns uuid language sql security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_record_network_v1(p_project,p_org,p_actor,p_review,p_digest,p_index_sha,p_graph_sha,p_routes)$$;
revoke all on function public.tuktuk_fleet_review_locations_v1(uuid,uuid,uuid,uuid,jsonb),public.tuktuk_fleet_evidence_status_v1(uuid,uuid,uuid),
 public.service_tuktuk_fleet_evidence_input_v1(uuid,uuid,uuid,uuid),public.service_tuktuk_fleet_record_network_v1(uuid,uuid,uuid,uuid,text,text,text,jsonb) from public,anon,authenticated,service_role;
-- END SOURCE tuktuk-company-own-fleet-route-evidence-candidate.sql

-- BEGIN SOURCE tuktuk-company-own-fleet-capacity-review-candidate.sql SHA256 c4a2c04e944562e92793c1fc87595d9972f7c521a714a5d74043d967ad52476a
-- SOURCE ONLY after own-fleet network evidence. No production migration, grants,
-- assignment, availability assertion, occupancy, release, wallet or payments.
create table app_private.tuktuk_own_fleet_load_reviews_v1(
 id uuid primary key default gen_random_uuid(),proof_id uuid not null references app_private.tuktuk_own_fleet_network_proofs_v1(id),draft_id uuid not null,batch_id uuid not null,org_id uuid not null,project_id uuid not null,
 reviewer uuid not null references auth.users(id),request_key uuid not null,source_digest bytea not null check(octet_length(source_digest)=32),
 payload_digest bytea not null check(octet_length(payload_digest)=32),parcel_measurements jsonb not null,vehicle_measurements jsonb not null,
 packing_attested boolean not null check(packing_attested),created_at timestamptz not null default clock_timestamp(),
 unique(draft_id,request_key),unique(id,draft_id,batch_id,org_id,project_id),
 foreign key(draft_id,batch_id,org_id,project_id) references app_private.tuktuk_own_fleet_draft_revisions_v1(id,batch_id,org_id,project_id)
);
create index own_fleet_load_review_latest_v1 on app_private.tuktuk_own_fleet_load_reviews_v1(draft_id,created_at desc,id desc);
alter table app_private.tuktuk_own_fleet_load_reviews_v1 enable row level security;
revoke all on app_private.tuktuk_own_fleet_load_reviews_v1 from public,anon,authenticated,service_role;
create trigger own_fleet_load_immutable before update or delete on app_private.tuktuk_own_fleet_load_reviews_v1 for each row execute function app_private.tuktuk_own_fleet_immutable_v1();
-- Only the dimensions and physical vehicle reference needed for capacity checking.
-- No recipient/contact, no location/address, no access to any other organization.
create function app_private.tuktuk_own_fleet_load_input_v1(p_project uuid,p_org uuid,p_draft uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare d app_private.tuktuk_own_fleet_draft_revisions_v1%rowtype;status jsonb;routes jsonb;source jsonb;review app_private.tuktuk_own_fleet_load_reviews_v1%rowtype;digest bytea;
begin
 status:=app_private.tuktuk_own_fleet_evidence_status_v1(p_project,p_org,p_draft);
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
-- Canonical input cannot be silently replaced. Only missing measures can be filled
-- using measured integer values. No inference, zero defaults or edits to base data.
create function app_private.tuktuk_own_fleet_measures_merge_v1(existing jsonb,measured jsonb,dimension_limit integer)
returns jsonb language plpgsql immutable security invoker set search_path='' as $$
declare key text;value jsonb;v bigint;result jsonb:='{}';bound bigint;
begin
 if jsonb_typeof(existing) is distinct from 'object' or jsonb_typeof(measured) is distinct from 'object' or measured-array['weight_g','length_mm','width_mm','height_mm']::text[]<>'{}'::jsonb then raise exception 'OWN_FLEET_LOAD_INVALID' using errcode='22023';end if;
 foreach key in array array['weight_g','length_mm','width_mm','height_mm'] loop
  bound:=case when key='weight_g' then 100000000 else dimension_limit end;value:=measured->key;
  if jsonb_typeof(value) is distinct from 'number' or value::text !~ '^[0-9]{1,9}$' then raise exception 'OWN_FLEET_LOAD_MEASURE_REQUIRED' using errcode='22023';end if;
  v:=(value::text)::bigint;
  if v<1 or v>bound or (existing->>key is not null and v<>(existing->>key)::bigint) then raise exception 'OWN_FLEET_LOAD_INVALID' using errcode='22023';end if;
  result:=result||jsonb_build_object(key,v);
 end loop;return result;
end $$;
create function app_private.tuktuk_own_fleet_review_load_v1(p_project uuid,p_org uuid,p_draft uuid,p_key uuid,p_source_digest text,p_parcels jsonb,p_vehicles jsonb,p_attested boolean)
returns uuid language plpgsql security definer set search_path='' as $$
declare input jsonb;route jsonb;p jsonb;v jsonb;parcel jsonb;proof uuid;review app_private.tuktuk_own_fleet_load_reviews_v1%rowtype;source bytea;dg bytea;vehicle_key text;parcel_key text;pc integer:=0;vc integer:=0;total_weight bigint;total_volume numeric;dim_parcel bigint[];dim_vehicle bigint[];known_parcels jsonb:='{}';known_vehicles jsonb:='{}';
begin
 if not app_private.tuktuk_own_fleet_planner_v1(p_project,p_org) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 if p_key is null or p_attested is distinct from true or jsonb_typeof(p_parcels) is distinct from 'object' or jsonb_typeof(p_vehicles) is distinct from 'object' or pg_column_size(p_parcels)>20000 or pg_column_size(p_vehicles)>20000 then raise exception 'OWN_FLEET_LOAD_INVALID' using errcode='22023';end if;
 perform 1 from app_private.tuktuk_logistics_orgs_v1 where id=p_org and project_id=p_project and active for update;
 if not found or not app_private.tuktuk_own_fleet_planner_v1(p_project,p_org) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 -- Pin every selected physical vehicle snapshot against concurrent retirement or edits.
 perform 1 from app_private.tuktuk_own_fleet_vehicles_v1 v join app_private.tuktuk_own_fleet_draft_routes_v1 r on r.vehicle_id=v.id and r.org_id=v.org_id and r.project_id=v.project_id where r.revision_id=p_draft and r.org_id=p_org and r.project_id=p_project order by v.id for share of v;
 input:=app_private.tuktuk_own_fleet_load_input_v1(p_project,p_org,p_draft);
 if input->>'state' not in ('measurements_pending','load_reviewed_only') or p_source_digest is distinct from input->>'source_digest' then raise exception 'OWN_FLEET_LOAD_STALE' using errcode='40001';end if;
 proof:=(input->>'proof_id')::uuid;source:=decode(p_source_digest,'hex');
 for route in select value from jsonb_array_elements(input->'routes') loop
  vc:=vc+1;vehicle_key:=route->>'vehicle_id';
  if route->>'vehicle_active'<>'true' or vehicle_key is null or not (p_vehicles ? vehicle_key) or known_vehicles ? vehicle_key then raise exception 'OWN_FLEET_LOAD_VEHICLE' using errcode='22023';end if;
  v:=app_private.tuktuk_own_fleet_measures_merge_v1(route->'vehicle',p_vehicles->vehicle_key,30000);
  known_vehicles:=known_vehicles||jsonb_build_object(vehicle_key,v);total_weight:=0;total_volume:=0;
  select array_agg(x order by x) into dim_vehicle from unnest(array[(v->>'length_mm')::bigint,(v->>'width_mm')::bigint,(v->>'height_mm')::bigint]) x;
  for p in select value from jsonb_array_elements(route->'parcels') loop
   pc:=pc+1;parcel_key:=p->>'parcel_key';if not (p_parcels ? parcel_key) or known_parcels ? parcel_key then raise exception 'OWN_FLEET_LOAD_PARCEL' using errcode='22023';end if;
   parcel:=app_private.tuktuk_own_fleet_measures_merge_v1(p-'parcel_key',p_parcels->parcel_key,20000);
   known_parcels:=known_parcels||jsonb_build_object(parcel_key,parcel);
   total_weight:=total_weight+(parcel->>'weight_g')::bigint;
   select array_agg(x order by x) into dim_parcel from unnest(array[(parcel->>'length_mm')::bigint,(parcel->>'width_mm')::bigint,(parcel->>'height_mm')::bigint]) x;
   if dim_parcel[1]>dim_vehicle[1] or dim_parcel[2]>dim_vehicle[2] or dim_parcel[3]>dim_vehicle[3] then raise exception 'OWN_FLEET_LOAD_EXCEEDS_DIMENSIONS' using errcode='22023';end if;
   total_volume:=total_volume+dim_parcel[1]::numeric*dim_parcel[2]*dim_parcel[3];
  end loop;
  if total_weight>(v->>'weight_g')::bigint or total_volume>dim_vehicle[1]::numeric*dim_vehicle[2]*dim_vehicle[3] then raise exception 'OWN_FLEET_LOAD_EXCEEDS_CAPACITY' using errcode='22023';end if;
 end loop;
 if pc not between 1 and 15 or vc not between 1 and 15 or pc<>(select count(*) from jsonb_object_keys(p_parcels)) or vc<>(select count(*) from jsonb_object_keys(p_vehicles)) then raise exception 'OWN_FLEET_LOAD_INCOMPLETE' using errcode='22023';end if;
 dg:=sha256(convert_to(jsonb_build_object('source',p_source_digest,'parcels',known_parcels,'vehicles',known_vehicles,'attested',true)::text,'UTF8'));
 select * into review from app_private.tuktuk_own_fleet_load_reviews_v1 where draft_id=p_draft and request_key=p_key;
 if found then
  if review.reviewer<>app_private.tuktuk_company_actor() or review.payload_digest<>dg then raise exception 'OWN_FLEET_LOAD_KEY_CONFLICT' using errcode='22023';end if;return review.id;
 end if;
 insert into app_private.tuktuk_own_fleet_load_reviews_v1(proof_id,draft_id,batch_id,org_id,project_id,reviewer,request_key,source_digest,payload_digest,parcel_measurements,vehicle_measurements,packing_attested)
 select proof,d.id,d.batch_id,p_org,p_project,app_private.tuktuk_company_actor(),p_key,source,dg,known_parcels,known_vehicles,true from app_private.tuktuk_own_fleet_draft_revisions_v1 d where d.id=p_draft and d.org_id=p_org and d.project_id=p_project returning * into review;
 return review.id;
end $$;
revoke all on function app_private.tuktuk_own_fleet_load_input_v1(uuid,uuid,uuid),app_private.tuktuk_own_fleet_measures_merge_v1(jsonb,jsonb,integer),app_private.tuktuk_own_fleet_review_load_v1(uuid,uuid,uuid,uuid,text,jsonb,jsonb,boolean) from public,anon,authenticated,service_role;
create function public.tuktuk_fleet_load_input_v1(p_project uuid,p_org uuid,p_draft uuid) returns jsonb language sql stable security invoker set search_path='' as $$ select app_private.tuktuk_own_fleet_load_input_v1(p_project,p_org,p_draft) $$;
create function public.tuktuk_fleet_review_load_v1(p_project uuid,p_org uuid,p_draft uuid,p_key uuid,p_source_digest text,p_parcels jsonb,p_vehicles jsonb,p_attested boolean) returns uuid language sql security invoker set search_path='' as $$ select app_private.tuktuk_own_fleet_review_load_v1(p_project,p_org,p_draft,p_key,p_source_digest,p_parcels,p_vehicles,p_attested) $$;
revoke all on function public.tuktuk_fleet_load_input_v1(uuid,uuid,uuid), public.tuktuk_fleet_review_load_v1(uuid,uuid,uuid,uuid,text,jsonb,jsonb,boolean) from public,anon,authenticated,service_role;
-- END SOURCE tuktuk-company-own-fleet-capacity-review-candidate.sql

-- BEGIN SOURCE tuktuk-company-own-fleet-segment-network-v2-candidate.sql SHA256 a7b769972c4fbe18d90dfa0b265c5691f25a466d9110b3c723ba601bb76d27d0
-- SOURCE ONLY, after route evidence and journey segments. Validate up to
-- 50 reviewed delivery points; service computations are bounded to <=8
-- consecutive legs per invocation. No new production grants or Edge deploy.
create function app_private.tuktuk_own_fleet_review_locations_v2(p_project uuid,p_org uuid,p_draft uuid,p_key uuid,p_points jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare d app_private.tuktuk_own_fleet_draft_revisions_v1%rowtype;r app_private.tuktuk_own_fleet_location_reviews_v1%rowtype;k text;v jsonb;dg bytea;n integer:=0;
begin
 if not app_private.tuktuk_own_fleet_planner_v1(p_project,p_org) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 if p_key is null or jsonb_typeof(p_points) is distinct from 'object' or pg_column_size(p_points)>50000 or p_points-array['pickup','parcels','service_minutes']::text[]<>'{}'::jsonb or
 not app_private.tuktuk_own_fleet_point_ok_v1(p_points->'pickup') or jsonb_typeof(p_points->'parcels') is distinct from 'object' or
 jsonb_typeof(p_points->'service_minutes') is distinct from 'number' or (p_points->>'service_minutes') !~ '^[0-9]{1,3}$' or (p_points->>'service_minutes')::integer>120
 then raise exception 'OWN_FLEET_LOCATION_INVALID' using errcode='22023';end if;
 perform 1 from app_private.tuktuk_logistics_orgs_v1 where id=p_org and project_id=p_project and active for update;
 if not found or not app_private.tuktuk_own_fleet_planner_v1(p_project,p_org) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 select * into d from app_private.tuktuk_own_fleet_draft_revisions_v1 where id=p_draft and org_id=p_org and project_id=p_project;
 if not found or exists(select 1 from app_private.tuktuk_own_fleet_draft_revisions_v1 n where n.batch_id=d.batch_id and n.revision>d.revision) then raise exception 'OWN_FLEET_DRAFT_STALE' using errcode='40001';end if;
 for k,v in select key,value from jsonb_each(p_points->'parcels') loop
  if not app_private.tuktuk_own_fleet_point_ok_v1(v) or not exists(select 1 from app_private.tuktuk_own_fleet_parcels_v1 x where x.batch_id=d.batch_id and x.org_id=p_org and x.project_id=p_project and x.parcel_key=k) then raise exception 'OWN_FLEET_LOCATION_INVALID' using errcode='22023';end if;n:=n+1;
 end loop;
 if n not between 1 and 50 or n<>(select count(*) from app_private.tuktuk_own_fleet_parcels_v1 where batch_id=d.batch_id and org_id=p_org and project_id=p_project) then raise exception 'OWN_FLEET_LOCATION_INCOMPLETE' using errcode='22023';end if;
 dg:=sha256(convert_to(p_points::text,'UTF8'));
 select * into r from app_private.tuktuk_own_fleet_location_reviews_v1 where draft_id=p_draft and request_key=p_key;
 if found then if r.reviewer<>app_private.tuktuk_company_actor() or r.payload_digest<>dg then raise exception 'OWN_FLEET_LOCATION_CONFLICT' using errcode='22023';end if;return r.id;end if;
 insert into app_private.tuktuk_own_fleet_location_reviews_v1(draft_id,batch_id,org_id,project_id,request_key,reviewer,points,payload_digest)
 values(d.id,d.batch_id,p_org,p_project,p_key,app_private.tuktuk_company_actor(),p_points,dg) returning * into r;return r.id;
end $$;
create table app_private.tuktuk_own_fleet_segment_network_v2(
 review_id uuid not null references app_private.tuktuk_own_fleet_location_reviews_v1(id),
 journey_id uuid not null references app_private.tuktuk_own_fleet_journey_segments_v1(id),
 project_id uuid not null,org_id uuid not null,route_ordinal integer not null,segment_ordinal integer not null,
 verified_by uuid not null references auth.users(id),source_digest bytea not null check(octet_length(source_digest)=32),proof_digest bytea not null check(octet_length(proof_digest)=32),
 legs jsonb not null,created_at timestamptz not null default clock_timestamp(),
 primary key(review_id,journey_id,route_ordinal,segment_ordinal)
);
alter table app_private.tuktuk_own_fleet_segment_network_v2 enable row level security;
revoke all on app_private.tuktuk_own_fleet_segment_network_v2 from public,anon,authenticated,service_role;
create trigger own_fleet_segment_network_immutable before update or delete on app_private.tuktuk_own_fleet_segment_network_v2 for each row execute function app_private.tuktuk_own_fleet_immutable_v1();
-- Scope the trusted service input to the exact current canonical segment.
-- Previous public/operator-reviewed point is the origin, not a fake depot return.
create function app_private.tuktuk_own_fleet_segment_input_v2(p_project uuid,p_org uuid,p_actor uuid,p_review uuid,p_journey uuid,p_route integer,p_segment integer)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare original jsonb;j app_private.tuktuk_own_fleet_journey_segments_v1%rowtype;rd jsonb;sd jsonb;rs jsonb;origin jsonb;stops jsonb;prev jsonb;offset_n integer;count_n integer;source jsonb;existing app_private.tuktuk_own_fleet_segment_network_v2%rowtype;
begin
 original:=app_private.tuktuk_own_fleet_evidence_input_v1(p_project,p_org,p_actor,p_review);
 if p_route is null or p_route not between 1 and 50 or p_segment is null or p_segment not between 1 and 50 then raise exception 'OWN_FLEET_SEGMENT_INVALID' using errcode='22023';end if;
 select * into j from app_private.tuktuk_own_fleet_journey_segments_v1 where id=p_journey and draft_id=(original->>'draft_id')::uuid and org_id=p_org and project_id=p_project;
 if not found or j.id is distinct from(select x.id from app_private.tuktuk_own_fleet_journey_segments_v1 x where x.draft_id=(original->>'draft_id')::uuid order by x.created_at desc,x.id desc limit 1) then raise exception 'OWN_FLEET_SEGMENT_STALE' using errcode='40001';end if;
 rd:=j.segments->(p_route-1);sd:=rd->'segments'->(p_segment-1);rs:=original->'routes'->(p_route-1);
 if rd->>'route_ordinal' is distinct from p_route::text or sd->>'ordinal' is distinct from p_segment::text or rs->>'ordinal' is distinct from p_route::text or not exists(select 1 from app_private.tuktuk_own_fleet_vehicles_v1 v where v.id=(rd->>'vehicle_id')::uuid and v.org_id=p_org and v.project_id=p_project and v.status='active') then raise exception 'OWN_FLEET_SEGMENT_STALE' using errcode='40001';end if;
 offset_n:=(sd->>'offset')::integer;count_n:=jsonb_array_length(sd->'parcel_keys');
 if count_n not between 1 and 8 then raise exception 'OWN_FLEET_SEGMENT_LIMIT' using errcode='22023';end if;
 select jsonb_agg(s.value||jsonb_build_object('point',original->'points'->'parcels'->(s.value->>'parcel_key')) order by s.ordinality) into stops from jsonb_array_elements(rs->'stops') with ordinality s(value,ordinality) where s.ordinality>offset_n and s.ordinality<=offset_n+count_n;
 if (select jsonb_agg(x.value->'parcel_key' order by x.ordinality) from jsonb_array_elements(stops) with ordinality x(value,ordinality)) is distinct from sd->'parcel_keys' then raise exception 'OWN_FLEET_SEGMENT_STALE' using errcode='40001';end if;
 if offset_n=0 then origin:=jsonb_build_object('address',original->>'pickup','reference','','point',original->'points'->'pickup');
 else prev:=rs->'stops'->(offset_n-1);origin:=jsonb_build_object('address',prev->>'address','reference',prev->>'reference','point',original->'points'->'parcels'->(prev->>'parcel_key'));end if;
 source:=jsonb_build_object('review_id',p_review,'review_digest',original->>'review_digest','journey_id',j.id,'journey_digest',encode(j.payload_digest,'hex'),'route_ordinal',p_route,'segment_ordinal',p_segment,'origin',origin,'stops',stops);
 select * into existing from app_private.tuktuk_own_fleet_segment_network_v2 where review_id=p_review and journey_id=p_journey and route_ordinal=p_route and segment_ordinal=p_segment;
 return source||jsonb_build_object('source_digest',encode(sha256(convert_to(source::text,'UTF8')),'hex'),'already_verified',existing.review_id is not null);
end $$;
create function app_private.tuktuk_own_fleet_segment_record_v2(p_project uuid,p_org uuid,p_actor uuid,p_review uuid,p_journey uuid,p_route integer,p_segment integer,p_digest text,p_index_sha text,p_graph_sha text,p_legs jsonb)
returns boolean language plpgsql security definer set search_path='' as $$
declare inp jsonb;leg jsonb;pos integer:=0;dg bytea;prior bytea;
begin
 if current_setting('role',true) is distinct from 'service_role' or not app_private.tuktuk_own_fleet_service_actor_v1(p_project,p_org,p_actor) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 perform 1 from app_private.tuktuk_logistics_orgs_v1 where id=p_org and project_id=p_project and active for update;if not found then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 inp:=app_private.tuktuk_own_fleet_segment_input_v2(p_project,p_org,p_actor,p_review,p_journey,p_route,p_segment);
 if p_digest is distinct from inp->>'source_digest' or p_index_sha is distinct from '6d69c4a1b23f974cd94600b1373745eccaebee418659d8a7d6016394964ba40d' or p_graph_sha is distinct from '44d6a9eca010ea655c257243ed04360050f688bb51f384abadff8a578c8eab4d' or jsonb_typeof(p_legs) is distinct from 'array' or pg_column_size(p_legs)>10000 or jsonb_array_length(p_legs)<>jsonb_array_length(inp->'stops') then raise exception 'OWN_FLEET_SEGMENT_METRICS' using errcode='22023';end if;
 for leg in select value from jsonb_array_elements(p_legs) loop
  if jsonb_typeof(leg) is distinct from 'object' or leg-array['parcel_key','distance_m','duration_seconds']::text[]<>'{}' or leg->'parcel_key' is distinct from inp->'stops'->pos->'parcel_key'
   or jsonb_typeof(leg->'distance_m') is distinct from 'number' or (leg->>'distance_m')!~'^[0-9]{1,6}$' or (leg->>'distance_m')::integer>500000
   or jsonb_typeof(leg->'duration_seconds') is distinct from 'number' or (leg->>'duration_seconds')!~'^[0-9]{1,6}$' or (leg->>'duration_seconds')::integer>360000 then raise exception 'OWN_FLEET_SEGMENT_METRICS' using errcode='22023';end if;
  pos:=pos+1;
 end loop;
 dg:=sha256(convert_to(jsonb_build_object('source',p_digest,'index',p_index_sha,'graph',p_graph_sha,'legs',p_legs)::text,'UTF8'));
 select proof_digest into prior from app_private.tuktuk_own_fleet_segment_network_v2 where review_id=p_review and journey_id=p_journey and route_ordinal=p_route and segment_ordinal=p_segment;
 if found then if prior<>dg then raise exception 'OWN_FLEET_SEGMENT_CONFLICT' using errcode='22023';end if;return true;end if;
 insert into app_private.tuktuk_own_fleet_segment_network_v2(review_id,journey_id,project_id,org_id,route_ordinal,segment_ordinal,verified_by,source_digest,proof_digest,legs)
 values(p_review,p_journey,p_project,p_org,p_route,p_segment,p_actor,decode(p_digest,'hex'),dg,p_legs);return true;
end $$;
-- Only assemble the canonical old network proof after every segment is checked.
-- Reconstruct whole-day clock including bridge legs, time windows and service;
-- no restarting the clock or reusing an old review/segment proof.
create function app_private.tuktuk_own_fleet_segment_finalize_v2(p_project uuid,p_org uuid,p_actor uuid,p_review uuid,p_journey uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare original jsonb;j app_private.tuktuk_own_fleet_journey_segments_v1%rowtype;rd jsonb;sd jsonb;inp jsonb;leg jsonb;stop jsonb;result jsonb:='[]';day_legs jsonb;part jsonb;route_n integer;seg_n integer;stop_n integer;day_seconds integer;start_seconds integer;earliest integer;latest integer;service_seconds integer;
begin
 if current_setting('role',true) is distinct from 'service_role' or not app_private.tuktuk_own_fleet_service_actor_v1(p_project,p_org,p_actor) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 perform 1 from app_private.tuktuk_logistics_orgs_v1 where id=p_org and project_id=p_project and active for update;if not found then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 original:=app_private.tuktuk_own_fleet_evidence_input_v1(p_project,p_org,p_actor,p_review);
 select * into j from app_private.tuktuk_own_fleet_journey_segments_v1 where id=p_journey and draft_id=(original->>'draft_id')::uuid and org_id=p_org and project_id=p_project;
 if not found or j.id is distinct from(select x.id from app_private.tuktuk_own_fleet_journey_segments_v1 x where x.draft_id=(original->>'draft_id')::uuid order by x.created_at desc,x.id desc limit 1) then raise exception 'OWN_FLEET_SEGMENT_STALE' using errcode='40001';end if;
 if original->>'depart_local' is null then raise exception 'OWN_FLEET_SEGMENT_DEPARTURE' using errcode='22023';end if;
 start_seconds:=extract(epoch from ((original->>'depart_local')::timestamp without time zone)::time)::integer;
 service_seconds:=(original->'points'->>'service_minutes')::integer*60;
 for rd in select value from jsonb_array_elements(j.segments) loop
  route_n:=(rd->>'route_ordinal')::integer;day_seconds:=start_seconds;day_legs:='[]';stop_n:=0;
  for sd in select value from jsonb_array_elements(rd->'segments') loop
   seg_n:=(sd->>'ordinal')::integer;
   inp:=app_private.tuktuk_own_fleet_segment_input_v2(p_project,p_org,p_actor,p_review,p_journey,route_n,seg_n);
   select legs into part from app_private.tuktuk_own_fleet_segment_network_v2 where review_id=p_review and journey_id=p_journey and route_ordinal=route_n and segment_ordinal=seg_n and source_digest=decode(inp->>'source_digest','hex');
   if not found then raise exception 'OWN_FLEET_SEGMENT_PENDING' using errcode='22023';end if;
   for leg in select value from jsonb_array_elements(part) loop
    stop:=original->'routes'->(route_n-1)->'stops'->stop_n;stop_n:=stop_n+1;
    day_seconds:=day_seconds+(leg->>'duration_seconds')::integer;
    earliest:=extract(epoch from (stop->>'window_from')::time)::integer;latest:=extract(epoch from (stop->>'window_until')::time)::integer;
    if (earliest is null)<>(latest is null) or (earliest is not null and latest<=earliest) then raise exception 'OWN_FLEET_SEGMENT_WINDOW' using errcode='22023';end if;
    if earliest is not null then day_seconds:=greatest(day_seconds,earliest);end if;
    day_seconds:=day_seconds+service_seconds;
    if day_seconds>86400 or (latest is not null and day_seconds>latest) then raise exception 'OWN_FLEET_SEGMENT_WINDOW' using errcode='22023';end if;
    day_legs:=day_legs||jsonb_build_array(leg);
   end loop;
  end loop;
  result:=result||jsonb_build_array(jsonb_build_object('ordinal',route_n,'legs',day_legs));
 end loop;
 return app_private.tuktuk_own_fleet_record_network_v1(p_project,p_org,p_actor,p_review,original->>'review_digest','6d69c4a1b23f974cd94600b1373745eccaebee418659d8a7d6016394964ba40d','44d6a9eca010ea655c257243ed04360050f688bb51f384abadff8a578c8eab4d',result);
end $$;
revoke all on function app_private.tuktuk_own_fleet_review_locations_v2(uuid,uuid,uuid,uuid,jsonb),app_private.tuktuk_own_fleet_segment_input_v2(uuid,uuid,uuid,uuid,uuid,integer,integer),app_private.tuktuk_own_fleet_segment_record_v2(uuid,uuid,uuid,uuid,uuid,integer,integer,text,text,text,jsonb),app_private.tuktuk_own_fleet_segment_finalize_v2(uuid,uuid,uuid,uuid,uuid) from public,anon,authenticated,service_role;
-- Future public invoker wrappers are still deliberately ungranted.
create function public.tuktuk_fleet_review_locations_v2(p_project uuid,p_org uuid,p_draft uuid,p_key uuid,p_points jsonb) returns uuid language sql security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_review_locations_v2(p_project,p_org,p_draft,p_key,p_points)$$;
create function public.service_tuktuk_fleet_segment_input_v2(p_project uuid,p_org uuid,p_actor uuid,p_review uuid,p_journey uuid,p_route integer,p_segment integer) returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_segment_input_v2(p_project,p_org,p_actor,p_review,p_journey,p_route,p_segment)$$;
create function public.service_tuktuk_fleet_segment_record_v2(p_project uuid,p_org uuid,p_actor uuid,p_review uuid,p_journey uuid,p_route integer,p_segment integer,p_digest text,p_index_sha text,p_graph_sha text,p_legs jsonb) returns boolean language sql security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_segment_record_v2(p_project,p_org,p_actor,p_review,p_journey,p_route,p_segment,p_digest,p_index_sha,p_graph_sha,p_legs)$$;
create function public.service_tuktuk_fleet_segment_finalize_v2(p_project uuid,p_org uuid,p_actor uuid,p_review uuid,p_journey uuid) returns uuid language sql security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_segment_finalize_v2(p_project,p_org,p_actor,p_review,p_journey)$$;
revoke all on function public.tuktuk_fleet_review_locations_v2(uuid,uuid,uuid,uuid,jsonb),public.service_tuktuk_fleet_segment_input_v2(uuid,uuid,uuid,uuid,uuid,integer,integer),public.service_tuktuk_fleet_segment_record_v2(uuid,uuid,uuid,uuid,uuid,integer,integer,text,text,text,jsonb),public.service_tuktuk_fleet_segment_finalize_v2(uuid,uuid,uuid,uuid,uuid) from public,anon,authenticated,service_role;
-- Whole day load is checked over the complete base path, not independently
-- against each operational segment. The v2 write only raises the bounded
-- number of delivery orders, not the number of vehicles or physical load.
create function app_private.tuktuk_own_fleet_review_load_v2(p_project uuid,p_org uuid,p_draft uuid,p_key uuid,p_source_digest text,p_parcels jsonb,p_vehicles jsonb,p_attested boolean)
returns uuid language plpgsql security definer set search_path='' as $$
declare input jsonb;route jsonb;p jsonb;v jsonb;parcel jsonb;proof uuid;review app_private.tuktuk_own_fleet_load_reviews_v1%rowtype;source bytea;dg bytea;vehicle_key text;parcel_key text;pc integer:=0;vc integer:=0;total_weight bigint;total_volume numeric;dim_parcel bigint[];dim_vehicle bigint[];known_parcels jsonb:='{}';known_vehicles jsonb:='{}';
begin
 if not app_private.tuktuk_own_fleet_planner_v1(p_project,p_org) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 if p_key is null or p_attested is distinct from true or jsonb_typeof(p_parcels) is distinct from 'object' or jsonb_typeof(p_vehicles) is distinct from 'object' or pg_column_size(p_parcels)>50000 or pg_column_size(p_vehicles)>20000 then raise exception 'OWN_FLEET_LOAD_INVALID' using errcode='22023';end if;
 perform 1 from app_private.tuktuk_logistics_orgs_v1 where id=p_org and project_id=p_project and active for update;
 if not found or not app_private.tuktuk_own_fleet_planner_v1(p_project,p_org) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 -- Pin every selected physical vehicle snapshot against concurrent retirement or edits.
 perform 1 from app_private.tuktuk_own_fleet_vehicles_v1 v join app_private.tuktuk_own_fleet_draft_routes_v1 r on r.vehicle_id=v.id and r.org_id=v.org_id and r.project_id=v.project_id where r.revision_id=p_draft and r.org_id=p_org and r.project_id=p_project order by v.id for share of v;
 input:=app_private.tuktuk_own_fleet_load_input_v1(p_project,p_org,p_draft);
 if input->>'state' not in ('measurements_pending','load_reviewed_only') or p_source_digest is distinct from input->>'source_digest' then raise exception 'OWN_FLEET_LOAD_STALE' using errcode='40001';end if;
 proof:=(input->>'proof_id')::uuid;source:=decode(p_source_digest,'hex');
 for route in select value from jsonb_array_elements(input->'routes') loop
  vc:=vc+1;vehicle_key:=route->>'vehicle_id';
  if route->>'vehicle_active'<>'true' or vehicle_key is null or not (p_vehicles ? vehicle_key) or known_vehicles ? vehicle_key then raise exception 'OWN_FLEET_LOAD_VEHICLE' using errcode='22023';end if;
  v:=app_private.tuktuk_own_fleet_measures_merge_v1(route->'vehicle',p_vehicles->vehicle_key,30000);
  known_vehicles:=known_vehicles||jsonb_build_object(vehicle_key,v);total_weight:=0;total_volume:=0;
  select array_agg(x order by x) into dim_vehicle from unnest(array[(v->>'length_mm')::bigint,(v->>'width_mm')::bigint,(v->>'height_mm')::bigint]) x;
  for p in select value from jsonb_array_elements(route->'parcels') loop
   pc:=pc+1;parcel_key:=p->>'parcel_key';if not (p_parcels ? parcel_key) or known_parcels ? parcel_key then raise exception 'OWN_FLEET_LOAD_PARCEL' using errcode='22023';end if;
   parcel:=app_private.tuktuk_own_fleet_measures_merge_v1(p-'parcel_key',p_parcels->parcel_key,20000);
   known_parcels:=known_parcels||jsonb_build_object(parcel_key,parcel);
   total_weight:=total_weight+(parcel->>'weight_g')::bigint;
   select array_agg(x order by x) into dim_parcel from unnest(array[(parcel->>'length_mm')::bigint,(parcel->>'width_mm')::bigint,(parcel->>'height_mm')::bigint]) x;
   if dim_parcel[1]>dim_vehicle[1] or dim_parcel[2]>dim_vehicle[2] or dim_parcel[3]>dim_vehicle[3] then raise exception 'OWN_FLEET_LOAD_EXCEEDS_DIMENSIONS' using errcode='22023';end if;
   total_volume:=total_volume+dim_parcel[1]::numeric*dim_parcel[2]*dim_parcel[3];
  end loop;
  if total_weight>(v->>'weight_g')::bigint or total_volume>dim_vehicle[1]::numeric*dim_vehicle[2]*dim_vehicle[3] then raise exception 'OWN_FLEET_LOAD_EXCEEDS_CAPACITY' using errcode='22023';end if;
 end loop;
 if pc not between 1 and 50 or vc not between 1 and 15 or pc<>(select count(*) from jsonb_object_keys(p_parcels)) or vc<>(select count(*) from jsonb_object_keys(p_vehicles)) then raise exception 'OWN_FLEET_LOAD_INCOMPLETE' using errcode='22023';end if;
 dg:=sha256(convert_to(jsonb_build_object('source',p_source_digest,'parcels',known_parcels,'vehicles',known_vehicles,'attested',true)::text,'UTF8'));
 select * into review from app_private.tuktuk_own_fleet_load_reviews_v1 where draft_id=p_draft and request_key=p_key;
 if found then
  if review.reviewer<>app_private.tuktuk_company_actor() or review.payload_digest<>dg then raise exception 'OWN_FLEET_LOAD_KEY_CONFLICT' using errcode='22023';end if;return review.id;
 end if;
 insert into app_private.tuktuk_own_fleet_load_reviews_v1(proof_id,draft_id,batch_id,org_id,project_id,reviewer,request_key,source_digest,payload_digest,parcel_measurements,vehicle_measurements,packing_attested)
 select proof,d.id,d.batch_id,p_org,p_project,app_private.tuktuk_company_actor(),p_key,source,dg,known_parcels,known_vehicles,true from app_private.tuktuk_own_fleet_draft_revisions_v1 d where d.id=p_draft and d.org_id=p_org and d.project_id=p_project returning * into review;
 return review.id;
end $$;
create function public.tuktuk_fleet_review_load_v2(p_project uuid,p_org uuid,p_draft uuid,p_key uuid,p_source_digest text,p_parcels jsonb,p_vehicles jsonb,p_attested boolean) returns uuid language sql security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_review_load_v2(p_project,p_org,p_draft,p_key,p_source_digest,p_parcels,p_vehicles,p_attested)$$;
revoke all on function app_private.tuktuk_own_fleet_review_load_v2(uuid,uuid,uuid,uuid,text,jsonb,jsonb,boolean),public.tuktuk_fleet_review_load_v2(uuid,uuid,uuid,uuid,text,jsonb,jsonb,boolean) from public,anon,authenticated,service_role;
-- END SOURCE tuktuk-company-own-fleet-segment-network-v2-candidate.sql

-- BEGIN SOURCE tuktuk-company-own-fleet-preselection-candidate.sql SHA256 080694cc2e33bd2f6064198133fbfaf6d2261a8cd82d4c1344198eaffdb10174
-- SOURCE ONLY; no deployment, activation, grants, jobs, payments or occupancy.
-- Independent fleet identity and one candidate driver per whole vehicle day.
-- Exact registration evidence may link an existing native vehicle, never creates one.
create function app_private.tuktuk_own_fleet_registration_key_v1(p_registration text)
returns text language sql immutable security invoker set search_path='' as $$
 select case when p_registration is not null and length(p_registration) between 3 and 32
   and p_registration ~ '^[A-Za-z0-9 -]+$'
   and upper(regexp_replace(btrim(p_registration),'[ -]','','g')) ~ '^[A-Z0-9]{3,16}$'
  then upper(regexp_replace(btrim(p_registration),'[ -]','','g')) else null end
$$;
create table app_private.tuktuk_own_fleet_physical_identity_v1(
 id uuid primary key default gen_random_uuid(),project_id uuid not null,org_id uuid not null,vehicle_id uuid not null,
 registration_key text not null check(registration_key ~ '^[A-Z0-9]{3,16}$'),
 native_vehicle_id text,native_owner_user_id uuid references auth.users(id),native_updated_at timestamptz,
 request_key uuid not null,prepared_by uuid not null references auth.users(id),attested boolean not null check(attested),
 created_at timestamptz not null default clock_timestamp(),
 unique(project_id,registration_key),unique(project_id,vehicle_id),unique(project_id,native_vehicle_id),unique(project_id,request_key),
 check((native_vehicle_id is null)=(native_owner_user_id is null) and (native_vehicle_id is null)=(native_updated_at is null)),
 foreign key(vehicle_id,org_id,project_id) references app_private.tuktuk_own_fleet_vehicles_v1(id,org_id,project_id),
 foreign key(project_id,native_vehicle_id) references public.vehicles(project_id,id)
);
alter table app_private.tuktuk_own_fleet_physical_identity_v1 enable row level security;
revoke all on app_private.tuktuk_own_fleet_physical_identity_v1 from public,anon,authenticated,service_role;
create trigger own_fleet_physical_identity_immutable before update or delete on app_private.tuktuk_own_fleet_physical_identity_v1 for each row execute function app_private.tuktuk_own_fleet_immutable_v1();

create function app_private.tuktuk_own_fleet_prepare_physical_identity_v1(p_project uuid,p_org uuid,p_vehicle uuid,p_key uuid,p_registration text,p_native_id text,p_attested boolean)
returns uuid language plpgsql security definer set search_path='' as $$
declare reg text:=app_private.tuktuk_own_fleet_registration_key_v1(p_registration);actor uuid:=app_private.tuktuk_company_actor();
 found_count integer;native_id text;native_owner uuid;native_revision timestamptz;prior app_private.tuktuk_own_fleet_physical_identity_v1%rowtype;result uuid;
begin
 if not app_private.tuktuk_own_fleet_admin_v1(p_project) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 if p_key is null or reg is null or p_attested is distinct from true or (p_native_id is not null and (length(p_native_id) not between 1 and 200 or p_native_id<>btrim(p_native_id))) then raise exception 'OWN_FLEET_PHYSICAL_INVALID' using errcode='22023';end if;
 -- Same order as existing owner preparation: project, organization, vehicle.
 perform 1 from public.projects where id=p_project and owner_id=actor and slug='tuktuk-control' for update;
 if not found or not app_private.tuktuk_own_fleet_admin_v1(p_project) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 perform 1 from app_private.tuktuk_logistics_orgs_v1 where id=p_org and project_id=p_project and active for update;
 if not found then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 perform 1 from app_private.tuktuk_own_fleet_vehicles_v1 where id=p_vehicle and org_id=p_org and project_id=p_project and status in ('prepared','active') for share;
 if not found then raise exception 'OWN_FLEET_PHYSICAL_INVALID' using errcode='22023';end if;
 -- Exact matching only; ambiguity or newly discovered native counterpart blocks.
 -- This advisory lock protects candidate preparations, NOT native activity.
 perform pg_advisory_xact_lock(hashtextextended('own_fleet_physical:'||p_project::text||':'||reg,0));
 perform 1 from public.vehicles v where v.project_id=p_project and v.deleted_at is null
  and app_private.tuktuk_own_fleet_registration_key_v1(v.registration)=reg order by v.id for share;
 select count(*) into found_count from public.vehicles v where v.project_id=p_project and v.deleted_at is null and app_private.tuktuk_own_fleet_registration_key_v1(v.registration)=reg;
 if found_count>1 then raise exception 'OWN_FLEET_PHYSICAL_AMBIGUOUS' using errcode='22023';end if;
 if found_count=1 then
  select v.id,v.owner_user_id,v.updated_at into native_id,native_owner,native_revision from public.vehicles v where v.project_id=p_project and v.deleted_at is null and app_private.tuktuk_own_fleet_registration_key_v1(v.registration)=reg;
 end if;
 if p_native_id is distinct from native_id then raise exception 'OWN_FLEET_PHYSICAL_NATIVE_MISMATCH' using errcode='22023';end if;
 select * into prior from app_private.tuktuk_own_fleet_physical_identity_v1 where project_id=p_project and request_key=p_key;
 if found then
  if prior.org_id<>p_org or prior.vehicle_id<>p_vehicle or prior.registration_key<>reg or prior.native_vehicle_id is distinct from native_id or prior.native_owner_user_id is distinct from native_owner or prior.native_updated_at is distinct from native_revision or prior.prepared_by<>actor then raise exception 'OWN_FLEET_PHYSICAL_KEY_CONFLICT' using errcode='22023';end if;
  return prior.id;
 end if;
 if exists(select 1 from app_private.tuktuk_own_fleet_physical_identity_v1 where project_id=p_project and (registration_key=reg or vehicle_id=p_vehicle)) then raise exception 'OWN_FLEET_PHYSICAL_ALREADY_LINKED' using errcode='23505';end if;
 insert into app_private.tuktuk_own_fleet_physical_identity_v1(project_id,org_id,vehicle_id,registration_key,native_vehicle_id,native_owner_user_id,native_updated_at,request_key,prepared_by,attested)
 values(p_project,p_org,p_vehicle,reg,native_id,native_owner,native_revision,p_key,actor,true) returning id into result;
 return result;
end $$;
-- A prepared identity is never proof of availability. Changes in native tag,
-- owner, deletion or duplicate native registrations invalidate it immediately.
create function app_private.tuktuk_own_fleet_physical_ready_v1(p_id uuid,p_project uuid,p_org uuid,p_vehicle uuid)
returns boolean language plpgsql stable security definer set search_path='' as $$
declare ident app_private.tuktuk_own_fleet_physical_identity_v1%rowtype;n integer;
begin
 select * into ident from app_private.tuktuk_own_fleet_physical_identity_v1 where id=p_id and project_id=p_project and org_id=p_org and vehicle_id=p_vehicle;
 if not found or not exists(select 1 from app_private.tuktuk_own_fleet_vehicles_v1 v where v.id=p_vehicle and v.project_id=p_project and v.org_id=p_org and v.status='active') then return false;end if;
 select count(*) into n from public.vehicles v where v.project_id=p_project and v.deleted_at is null and app_private.tuktuk_own_fleet_registration_key_v1(v.registration)=ident.registration_key;
 if ident.native_vehicle_id is null then return n=0;end if;
 return n=1 and exists(select 1 from public.vehicles v where v.project_id=p_project and v.id=ident.native_vehicle_id and v.deleted_at is null and v.owner_user_id=ident.native_owner_user_id and v.updated_at=ident.native_updated_at and app_private.tuktuk_own_fleet_registration_key_v1(v.registration)=ident.registration_key);
end $$;

create table app_private.tuktuk_own_fleet_preselections_v1(
 id uuid primary key default gen_random_uuid(),draft_id uuid not null,batch_id uuid not null,org_id uuid not null,project_id uuid not null,
 journey_id uuid not null references app_private.tuktuk_own_fleet_journey_segments_v1(id),
 load_review_id uuid not null references app_private.tuktuk_own_fleet_load_reviews_v1(id),
 request_key uuid not null,prepared_by uuid not null references auth.users(id),source_digest bytea not null check(octet_length(source_digest)=32),
 payload_digest bytea not null check(octet_length(payload_digest)=32),selection jsonb not null,
 created_at timestamptz not null default clock_timestamp(),unique(draft_id,request_key),
 foreign key(draft_id,batch_id,org_id,project_id) references app_private.tuktuk_own_fleet_draft_revisions_v1(id,batch_id,org_id,project_id)
);
create index own_fleet_preselection_latest_v1 on app_private.tuktuk_own_fleet_preselections_v1(draft_id,created_at desc,id desc);
alter table app_private.tuktuk_own_fleet_preselections_v1 enable row level security;
revoke all on app_private.tuktuk_own_fleet_preselections_v1 from public,anon,authenticated,service_role;
create trigger own_fleet_preselection_immutable before update or delete on app_private.tuktuk_own_fleet_preselections_v1 for each row execute function app_private.tuktuk_own_fleet_immutable_v1();

-- Own-fleet driver eligibility is independent of native commercial verification,
-- wallet or balance. Existing ordinary native profiles are allowed, but no
-- owner/project-members privilege barrier is weakened.
create function app_private.tuktuk_own_fleet_active_driver_v1(p_project uuid,p_org uuid,p_user uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from app_private.tuktuk_own_fleet_staff_v1 s
 join auth.users u on u.id=s.user_id join public.projects p on p.id=s.project_id
 where s.project_id=p_project and s.org_id=p_org and s.user_id=p_user and s.role='driver' and s.status='active'
 and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false)
 and coalesce(u.banned_until,'-infinity'::timestamptz)<=now() and p.owner_id<>u.id
 and not exists(select 1 from public.project_members m where m.project_id=p_project and m.user_id=u.id))
$$;

-- A large segmented proof must still match the exact latest journey overlay.
-- The legacy aggregate is kept, but new segmentation invalidates this preparation
-- until all current segment proofs exist and reproduce the aggregate.
create function app_private.tuktuk_own_fleet_preselection_segments_ready_v1(p_project uuid,p_org uuid,p_journey uuid,p_proof uuid)
returns boolean language plpgsql stable security definer set search_path='' as $$
declare j app_private.tuktuk_own_fleet_journey_segments_v1%rowtype;p app_private.tuktuk_own_fleet_network_proofs_v1%rowtype;
 r jsonb;s jsonb;part jsonb;all_legs jsonb;keys jsonb;expected integer:=0;rn integer;sn integer;
begin
 select * into j from app_private.tuktuk_own_fleet_journey_segments_v1 where id=p_journey and project_id=p_project and org_id=p_org;
 if not found then return false;end if;
 select * into p from app_private.tuktuk_own_fleet_network_proofs_v1 where id=p_proof and project_id=p_project and org_id=p_org and draft_id=j.draft_id;
 if not found then return false;end if;
 if (select count(*) from app_private.tuktuk_own_fleet_draft_stops_v1 where revision_id=j.draft_id)<=15 then return true;end if;
 for r in select value from jsonb_array_elements(j.segments) loop
  rn:=(r->>'route_ordinal')::integer;all_legs:='[]';
  for s in select value from jsonb_array_elements(r->'segments') loop
   sn:=(s->>'ordinal')::integer;expected:=expected+1;
   select legs into part from app_private.tuktuk_own_fleet_segment_network_v2 where review_id=p.review_id and journey_id=j.id and project_id=p_project and org_id=p_org and route_ordinal=rn and segment_ordinal=sn;
   if not found then return false;end if;
   select jsonb_agg(value->'parcel_key' order by ordinality) into keys from jsonb_array_elements(part) with ordinality;
   if keys is distinct from s->'parcel_keys' then return false;end if;
   all_legs:=all_legs||part;
  end loop;
  if all_legs is distinct from p.routes->(rn-1)->'legs' then return false;end if;
 end loop;
 return expected=(select count(*) from app_private.tuktuk_own_fleet_segment_network_v2 where review_id=p.review_id and journey_id=j.id and project_id=p_project and org_id=p_org);
end $$;

-- Canonical proof, full day load, exact latest jornada, active vehicles and driver
-- roster. Never returns recipient/location/phone data, gross or wallet.
create function app_private.tuktuk_own_fleet_preselection_input_v1(p_project uuid,p_org uuid,p_draft uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare d app_private.tuktuk_own_fleet_draft_revisions_v1%rowtype;j app_private.tuktuk_own_fleet_journey_segments_v1%rowtype;
 latest app_private.tuktuk_own_fleet_preselections_v1%rowtype;load_data jsonb;routes jsonb;drivers jsonb;source jsonb;dg bytea;state text;
begin
 if not app_private.tuktuk_own_fleet_planner_v1(p_project,p_org) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 load_data:=app_private.tuktuk_own_fleet_load_input_v1(p_project,p_org,p_draft);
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

create function app_private.tuktuk_own_fleet_prepare_preselection_v1(p_project uuid,p_org uuid,p_draft uuid,p_key uuid,p_source text,p_assignments jsonb,p_confirmed boolean)
returns uuid language plpgsql security definer set search_path='' as $$
declare inp jsonb;d app_private.tuktuk_own_fleet_draft_revisions_v1%rowtype;prior app_private.tuktuk_own_fleet_preselections_v1%rowtype;
 a jsonb;r jsonb;uid uuid;seen uuid[]:='{}';rn integer:=0;chosen jsonb:='[]';dg bytea;result uuid;
begin
 if not app_private.tuktuk_own_fleet_planner_v1(p_project,p_org) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 if p_key is null or p_confirmed is distinct from true or jsonb_typeof(p_assignments) is distinct from 'array' or pg_column_size(p_assignments)>20000 then raise exception 'OWN_FLEET_PRESELECTION_INVALID' using errcode='22023';end if;
 perform 1 from app_private.tuktuk_logistics_orgs_v1 where id=p_org and project_id=p_project and active for update;
 if not found or not app_private.tuktuk_own_fleet_planner_v1(p_project,p_org) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 -- Read-only candidate locks, not an occupancy reservation. Future shared
 -- native/own-fleet start must acquire cross-mode occupancy locks separately.
 perform 1 from app_private.tuktuk_own_fleet_staff_v1 where project_id=p_project and org_id=p_org order by user_id for share;
 perform 1 from app_private.tuktuk_own_fleet_vehicles_v1 v join app_private.tuktuk_own_fleet_draft_routes_v1 r on r.vehicle_id=v.id and r.org_id=v.org_id and r.project_id=v.project_id
 where r.revision_id=p_draft and r.org_id=p_org and r.project_id=p_project order by v.id for share of v;
 inp:=app_private.tuktuk_own_fleet_preselection_input_v1(p_project,p_org,p_draft);
 if inp->>'state' not in ('preselection_ready','preselected_only') or p_source is distinct from inp->>'source_digest' then raise exception 'OWN_FLEET_PRESELECTION_STALE' using errcode='40001';end if;
 if jsonb_array_length(p_assignments) not between 1 and 50 or jsonb_array_length(p_assignments)<>jsonb_array_length(inp->'routes') then raise exception 'OWN_FLEET_PRESELECTION_INVALID' using errcode='22023';end if;
 for a in select value from jsonb_array_elements(p_assignments) loop
  rn:=rn+1;r:=inp->'routes'->(rn-1);
  if jsonb_typeof(a) is distinct from 'object' or a-array['route_ordinal','driver_id']::text[]<>'{}'::jsonb or jsonb_typeof(a->'route_ordinal') is distinct from 'number' or a->>'route_ordinal'<>rn::text or jsonb_typeof(a->'driver_id') is distinct from 'string' or coalesce(a->>'driver_id','') !~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$' then raise exception 'OWN_FLEET_PRESELECTION_INVALID' using errcode='22023';end if;
  uid:=(a->>'driver_id')::uuid;
  if uid=any(seen) or not app_private.tuktuk_own_fleet_active_driver_v1(p_project,p_org,uid) or not app_private.tuktuk_own_fleet_physical_ready_v1((r->>'identity_id')::uuid,p_project,p_org,(r->>'vehicle_id')::uuid) then raise exception 'OWN_FLEET_PRESELECTION_INVALID' using errcode='22023';end if;
  seen:=array_append(seen,uid);
  chosen:=chosen||jsonb_build_array(jsonb_build_object('route_ordinal',rn,'vehicle_id',r->'vehicle_id','identity_id',r->'identity_id','driver_id',uid));
 end loop;
 dg:=sha256(convert_to(jsonb_build_object('source',p_source,'selection',chosen)::text,'UTF8'));
 select * into prior from app_private.tuktuk_own_fleet_preselections_v1 where draft_id=p_draft and request_key=p_key;
 if found then
  if prior.prepared_by<>app_private.tuktuk_company_actor() or prior.payload_digest<>dg then raise exception 'OWN_FLEET_PRESELECTION_KEY_CONFLICT' using errcode='22023';end if;
  return prior.id;
 end if;
 select * into d from app_private.tuktuk_own_fleet_draft_revisions_v1 where id=p_draft and project_id=p_project and org_id=p_org;
 insert into app_private.tuktuk_own_fleet_preselections_v1(draft_id,batch_id,org_id,project_id,journey_id,load_review_id,request_key,prepared_by,source_digest,payload_digest,selection)
 values(d.id,d.batch_id,p_org,p_project,(inp->>'journey_id')::uuid,(inp->>'load_review_id')::uuid,p_key,app_private.tuktuk_company_actor(),decode(p_source,'hex'),dg,chosen) returning id into result;
 return result;
end $$;
revoke all on function app_private.tuktuk_own_fleet_registration_key_v1(text),app_private.tuktuk_own_fleet_prepare_physical_identity_v1(uuid,uuid,uuid,uuid,text,text,boolean),app_private.tuktuk_own_fleet_physical_ready_v1(uuid,uuid,uuid,uuid),app_private.tuktuk_own_fleet_active_driver_v1(uuid,uuid,uuid),app_private.tuktuk_own_fleet_preselection_segments_ready_v1(uuid,uuid,uuid,uuid),app_private.tuktuk_own_fleet_preselection_input_v1(uuid,uuid,uuid),app_private.tuktuk_own_fleet_prepare_preselection_v1(uuid,uuid,uuid,uuid,text,jsonb,boolean) from public,anon,authenticated,service_role;
create function public.tuktuk_fleet_prepare_physical_identity_v1(p_project uuid,p_org uuid,p_vehicle uuid,p_key uuid,p_registration text,p_native_id text,p_attested boolean) returns uuid language sql security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_prepare_physical_identity_v1(p_project,p_org,p_vehicle,p_key,p_registration,p_native_id,p_attested)$$;
create function public.tuktuk_fleet_preselection_input_v1(p_project uuid,p_org uuid,p_draft uuid) returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_preselection_input_v1(p_project,p_org,p_draft)$$;
create function public.tuktuk_fleet_prepare_preselection_v1(p_project uuid,p_org uuid,p_draft uuid,p_key uuid,p_source text,p_assignments jsonb,p_confirmed boolean) returns uuid language sql security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_prepare_preselection_v1(p_project,p_org,p_draft,p_key,p_source,p_assignments,p_confirmed)$$;
revoke all on function public.tuktuk_fleet_prepare_physical_identity_v1(uuid,uuid,uuid,uuid,text,text,boolean),public.tuktuk_fleet_preselection_input_v1(uuid,uuid,uuid),public.tuktuk_fleet_prepare_preselection_v1(uuid,uuid,uuid,uuid,text,jsonb,boolean) from public,anon,authenticated,service_role;
-- Owner-only exact lookup. Does not expose native owner data or other tenant IDs.
-- A prepared vehicle can have its identity recorded without becoming active.
create function app_private.tuktuk_own_fleet_physical_lookup_v1(p_project uuid,p_org uuid,p_vehicle uuid,p_registration text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare reg text:=app_private.tuktuk_own_fleet_registration_key_v1(p_registration);
 native_id text; native_owner uuid; native_revision timestamptz; n integer;
 prior app_private.tuktuk_own_fleet_physical_identity_v1%rowtype; state text; result_id uuid;
begin
 if not app_private.tuktuk_own_fleet_admin_v1(p_project) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 if reg is null then raise exception 'OWN_FLEET_PHYSICAL_INVALID' using errcode='22023';end if;
 if not exists(select 1 from app_private.tuktuk_logistics_orgs_v1 where id=p_org and project_id=p_project and active)
 or not exists(select 1 from app_private.tuktuk_own_fleet_vehicles_v1 where id=p_vehicle and org_id=p_org and project_id=p_project and status in ('prepared','active')) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 select count(*) into n from public.vehicles v where v.project_id=p_project and v.deleted_at is null and app_private.tuktuk_own_fleet_registration_key_v1(v.registration)=reg;
 if n=1 then select v.id,v.owner_user_id,v.updated_at into native_id,native_owner,native_revision from public.vehicles v where v.project_id=p_project and v.deleted_at is null and app_private.tuktuk_own_fleet_registration_key_v1(v.registration)=reg;end if;
 select * into prior from app_private.tuktuk_own_fleet_physical_identity_v1 where project_id=p_project and org_id=p_org and vehicle_id=p_vehicle;
 if found then
  if prior.registration_key<>reg then state:='conflict';
  else
   result_id:=prior.id;
   state:=case when n<=1 and prior.native_vehicle_id is not distinct from native_id and prior.native_owner_user_id is not distinct from native_owner and prior.native_updated_at is not distinct from native_revision then 'recorded_current' else 'recorded_stale' end;
  end if;
 elsif exists(select 1 from app_private.tuktuk_own_fleet_physical_identity_v1 where project_id=p_project and registration_key=reg) then state:='conflict';
 elsif n>1 then state:='ambiguous';
 elsif n=1 and (native_owner is null or native_revision is null) then state:='conflict';
 elsif n=1 then state:='native_match';
 else state:='independent_candidate';end if;
 return jsonb_build_object('vehicle_id',p_vehicle,'registration_key',reg,'native_vehicle_id',case when state in ('native_match','recorded_current') then native_id else null end,'identity_id',result_id,'state',state);
end $$;
create function public.tuktuk_fleet_physical_lookup_v1(p_project uuid,p_org uuid,p_vehicle uuid,p_registration text) returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_physical_lookup_v1(p_project,p_org,p_vehicle,p_registration)$$;
revoke all on function app_private.tuktuk_own_fleet_physical_lookup_v1(uuid,uuid,uuid,text),public.tuktuk_fleet_physical_lookup_v1(uuid,uuid,uuid,text) from public,anon,authenticated,service_role;

-- END SOURCE tuktuk-company-own-fleet-preselection-candidate.sql

COMMIT;
