-- SOURCE ONLY, after route evidence and journey segments. Validate up to
-- 50 reviewed delivery points; service computations are bounded to <=8
-- consecutive legs per invocation. No new production grants or Edge deploy.
begin;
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
commit;
