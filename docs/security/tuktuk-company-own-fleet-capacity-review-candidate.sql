-- SOURCE ONLY after own-fleet network evidence. No production migration, grants,
-- assignment, availability assertion, occupancy, release, wallet or payments.
begin;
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
commit;
