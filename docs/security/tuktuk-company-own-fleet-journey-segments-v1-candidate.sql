-- SOURCE ONLY. Existing draft route holds the entire ordered load of one
-- vehicle (one jornada). This layer partitions that route into sequential
-- operational routes without repeating a vehicle or inventing new depot legs.
-- No assignment, proof of availability, load/road approval or live grants.
begin;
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
commit;
