-- Dormant trusted OSM route proof, exact reviewed draft and operator location corrections.
-- No grant, activation, provider API, order creation, wallet or assignment change.
begin;
alter table app_private.tuktuk_company_geocode_batches drop constraint tuktuk_company_geocode_batches_check,
 drop constraint tuktuk_company_geocode_batches_pickup_source_check,
 add check(pickup_source in ('mapbox','openstreetmap','operator_confirmed')),
 add check(expires_at>created_at and expires_at<=created_at+case when pickup_source='mapbox' then interval '15 minutes' else interval '24 hours' end);
alter table app_private.tuktuk_company_geocode_parcels drop constraint tuktuk_company_geocode_parcels_source_check,
 add check(source in ('mapbox','openstreetmap','operator_confirmed'));
alter table app_private.tuktuk_company_route_proofs drop constraint tuktuk_company_route_proofs_provider_check,
 drop constraint tuktuk_company_route_proofs_check,
 add check(provider in ('mapbox','openstreetmap')),
 add check(expires_at>created_at and expires_at<=created_at+case when provider='mapbox' then interval '15 minutes' else interval '24 hours' end);
create table app_private.tuktuk_company_osm_point_reviews_v4(
 id uuid primary key default gen_random_uuid(),intake_id uuid not null references app_private.tuktuk_company_intakes_v3(id),
 draft_id uuid not null references app_private.tuktuk_company_intake_route_drafts_v4(id),
 parcel_key text not null,revision integer not null check(revision>0),actor uuid not null,request_key uuid not null,
 lat numeric not null check(lat between 22.87 and 23.23),lon numeric not null check(lon between -82.60 and -82.10),
 note text not null check(length(btrim(note)) between 3 and 160),created_at timestamptz not null default clock_timestamp(),
 unique(draft_id,parcel_key,revision),unique(actor,request_key)
);
create table app_private.tuktuk_company_osm_batches_v4(
 batch_id uuid primary key references app_private.tuktuk_company_geocode_batches(id),
 index_sha text not null check(index_sha='6d69c4a1b23f974cd94600b1373745eccaebee418659d8a7d6016394964ba40d'),
 graph_sha text not null check(graph_sha='44d6a9eca010ea655c257243ed04360050f688bb51f384abadff8a578c8eab4d')
);
alter table app_private.tuktuk_company_osm_point_reviews_v4 enable row level security;
alter table app_private.tuktuk_company_osm_batches_v4 enable row level security;
revoke all on app_private.tuktuk_company_osm_point_reviews_v4,app_private.tuktuk_company_osm_batches_v4 from public,anon,authenticated,service_role;
create trigger company_osm_point_immutable before update or delete on app_private.tuktuk_company_osm_point_reviews_v4 for each row execute function app_private.tuktuk_company_intake_immutable_v3();
create trigger company_osm_batch_immutable before update or delete on app_private.tuktuk_company_osm_batches_v4 for each row execute function app_private.tuktuk_company_intake_immutable_v3();
create function app_private.tuktuk_company_review_osm_point_v4(p_project uuid,p_intake uuid,p_draft uuid,p_parcel_key text,p_lat numeric,p_lon numeric,p_note text,p_request uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare i app_private.tuktuk_company_intakes_v3%rowtype;d app_private.tuktuk_company_intake_route_drafts_v4%rowtype;
 a uuid:=app_private.tuktuk_company_actor();r app_private.tuktuk_company_osm_point_reviews_v4%rowtype;rev integer;
begin
 if a is null or p_request is null or not app_private.tuktuk_company_intake_operator_v3(p_project) then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 select * into i from app_private.tuktuk_company_intakes_v3 where id=p_intake and project_id=p_project for update;
 if not found then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 select * into d from app_private.tuktuk_company_intake_route_drafts_v4 where intake_id=i.id order by revision desc limit 1;
 if not found or d.id<>p_draft then raise exception 'INTAKE_LATEST_DRAFT_REQUIRED' using errcode='22023';end if;
 if p_parcel_key is null or (p_parcel_key<>'' and not exists(select 1 from app_private.tuktuk_company_intake_parcels_v3 where intake_id=i.id and parcel_key=p_parcel_key)) or p_lat is null or p_lon is null or p_lat not between 22.87 and 23.23 or p_lon not between -82.60 and -82.10 or p_note is null or length(btrim(p_note)) not between 3 and 160 then raise exception 'OSM_POINT_INVALID' using errcode='22023';end if;
 select * into r from app_private.tuktuk_company_osm_point_reviews_v4 where actor=a and request_key=p_request;
 if found then if r.draft_id<>d.id or r.parcel_key<>p_parcel_key or r.lat<>p_lat or r.lon<>p_lon or r.note<>btrim(p_note) then raise exception 'OSM_REVIEW_CONFLICT' using errcode='22023';end if;return r.id;end if;
 -- Do not alter points after a proof; an unused batch can be superseded.
 if exists(select 1 from app_private.tuktuk_company_intake_v4_materializations m join app_private.tuktuk_company_geocode_batches b on b.order_id=m.order_id join app_private.tuktuk_company_route_proofs x on x.batch_id=b.id where m.draft_id=d.id) then raise exception 'OSM_REVIEW_ALREADY_USED' using errcode='22023';end if;
 select coalesce(max(revision),0)+1 into rev from app_private.tuktuk_company_osm_point_reviews_v4 where draft_id=d.id and parcel_key=p_parcel_key;
 insert into app_private.tuktuk_company_osm_point_reviews_v4(intake_id,draft_id,parcel_key,revision,actor,request_key,lat,lon,note) values(i.id,d.id,p_parcel_key,rev,a,p_request,p_lat,p_lon,btrim(p_note)) returning id into r.id;
 return r.id;
end $$;
create function public.admin_tuktuk_company_review_osm_point_v4(p_project uuid,p_intake uuid,p_draft uuid,p_parcel_key text,p_lat numeric,p_lon numeric,p_note text,p_request uuid)
returns uuid language sql security invoker set search_path='' as $$select app_private.tuktuk_company_review_osm_point_v4($1,$2,$3,$4,$5,$6,$7,$8)$$;
create function app_private.tuktuk_company_osm_input_v4(p_actor uuid,p_company uuid,p_order uuid,p_plan uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare o public.tuktuk_company_orders%rowtype;m app_private.tuktuk_company_intake_v4_materializations%rowtype;d app_private.tuktuk_company_intake_route_drafts_v4%rowtype;
begin
 o:=app_private.tuktuk_company_route_actor_lock(p_actor,p_company,p_order);
 select * into m from app_private.tuktuk_company_intake_v4_materializations where order_id=o.id and plan_id=p_plan and actor=p_actor;
 if not found or not exists(select 1 from app_private.tuktuk_company_access_pilots where company_id=p_company and enabled) or not exists(select 1 from app_private.tuktuk_company_intake_policy_v3 where company_id=p_company and enabled) then raise exception 'OSM_PLAN_FORBIDDEN' using errcode='42501';end if;
 perform 1 from app_private.tuktuk_company_intakes_v3 where id=m.intake_id for update;
 select * into strict d from app_private.tuktuk_company_intake_route_drafts_v4 where id=m.draft_id;
 return jsonb_build_object('pickup_address',d.pickup_address,'depart_at',d.depart_at,
 'pickup_review',(select jsonb_build_object('lat',r.lat,'lon',r.lon) from app_private.tuktuk_company_osm_point_reviews_v4 r where r.draft_id=d.id and r.parcel_key='' order by revision desc limit 1),
 'parcels',(select jsonb_agg(jsonb_build_object('parcel_id',p.id,'address',p.address,'reference',p.reference,
 'review',(select jsonb_build_object('lat',r.lat,'lon',r.lon) from app_private.tuktuk_company_osm_point_reviews_v4 r where r.draft_id=d.id and r.parcel_key=p.parcel_key order by revision desc limit 1)) order by p.id) from public.tuktuk_company_parcels p where p.order_id=o.id),
 'routes',(select jsonb_agg(jsonb_build_object('route_id',r.id,'vehicle_type',r.vehicle_type) order by r.ordinal) from public.tuktuk_company_routes r where r.order_id=o.id));
end $$;
create function public.service_tuktuk_company_osm_input_v4(p_actor uuid,p_company uuid,p_order uuid,p_plan uuid)
returns jsonb language sql security invoker set search_path='' as $$select app_private.tuktuk_company_osm_input_v4($1,$2,$3,$4)$$;
create function app_private.tuktuk_company_osm_point_review_matches_v4(p_order uuid,p_parcel uuid,p_point jsonb)
returns boolean language plpgsql stable security definer set search_path='' as $$
declare m app_private.tuktuk_company_intake_v4_materializations%rowtype;k text;r app_private.tuktuk_company_osm_point_reviews_v4%rowtype;
begin
 select * into m from app_private.tuktuk_company_intake_v4_materializations where order_id=p_order;
 if not found then return false;end if;
 if p_parcel is null then k:='';else select parcel_key into k from public.tuktuk_company_parcels where id=p_parcel and order_id=p_order;if not found then return false;end if;end if;
 select * into r from app_private.tuktuk_company_osm_point_reviews_v4 where draft_id=m.draft_id and parcel_key=k order by revision desc limit 1;
 if found then return p_point->>'source'='operator_confirmed' and r.lat=(p_point->>'lat')::numeric and r.lon=(p_point->>'lon')::numeric;end if;
 return p_point->>'source'='openstreetmap'; -- verified server-side exact index match; no client coordinates
end $$;
create function app_private.tuktuk_company_valid_osm_geocode_v4(p_point jsonb,p_parcel boolean) returns boolean
language plpgsql immutable security invoker set search_path='' as $$
declare permitted text[];
begin
 if jsonb_typeof(p_point) is distinct from 'object' then return false;end if;
 permitted:=case when p_parcel then array['parcel_id','lat','lon','source','label'] else array['lat','lon','source','label'] end;
 if p_point-permitted<>'{}'::jsonb or jsonb_typeof(p_point->'lat') is distinct from 'number' or jsonb_typeof(p_point->'lon') is distinct from 'number'
  or jsonb_typeof(p_point->'source') is distinct from 'string' or jsonb_typeof(p_point->'label') is distinct from 'string'
  or coalesce(p_point->>'source','') not in ('openstreetmap','operator_confirmed') or length(btrim(p_point->>'label')) not between 1 and 240 then return false;end if;
 if p_parcel and (jsonb_typeof(p_point->'parcel_id') is distinct from 'string' or coalesce(p_point->>'parcel_id','') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$') then return false;end if;
 return (p_point->>'lat')::numeric between 22.7 and 23.35 and (p_point->>'lon')::numeric between -82.75 and -81.95;
end $$;
create function public.service_tuktuk_company_record_osm_geocodes_v4(p_actor uuid,p_company uuid,p_order uuid,p_plan uuid,p_pickup jsonb,p_parcels jsonb,p_index_sha text,p_graph_sha text)
returns uuid language plpgsql security definer set search_path='' as $$
declare o public.tuktuk_company_orders%rowtype; p public.tuktuk_company_route_plans%rowtype; id_batch uuid; d jsonb; pid uuid; stamp timestamptz;
begin
 o:=app_private.tuktuk_company_route_actor_lock(p_actor,p_company,p_order);
 select * into p from public.tuktuk_company_route_plans where id=p_plan and order_id=o.id and company_id=o.company_id and project_id=o.project_id and actor_user_id=p_actor;
 if not found then raise exception 'ROUTE_PLAN_FORBIDDEN' using errcode='42501';end if;
 stamp:=clock_timestamp();
 perform app_private.tuktuk_company_osm_input_v4(p_actor,p_company,p_order,p_plan);
 if p_index_sha is distinct from '6d69c4a1b23f974cd94600b1373745eccaebee418659d8a7d6016394964ba40d' or p_graph_sha is distinct from '44d6a9eca010ea655c257243ed04360050f688bb51f384abadff8a578c8eab4d' then raise exception 'OSM_ASSET_MISMATCH' using errcode='22023';end if;
 if p.depart_at<=stamp or p.depart_at>stamp+interval '24 hours' or exists(select 1 from app_private.tuktuk_company_quote_acceptances where order_id=o.id) then raise exception 'ROUTE_PLAN_NOT_OPEN' using errcode='22023';end if;
 if (select count(*) from app_private.tuktuk_company_geocode_batches where plan_id=p.id and created_at>stamp-interval '5 minutes')>=3 then raise exception 'OSM_PROOF_RETRY_LIMIT' using errcode='22023';end if;
 if not app_private.tuktuk_company_valid_osm_geocode_v4(p_pickup,false) or jsonb_typeof(p_parcels) is distinct from 'array' or pg_column_size(p_parcels)>1000000 then
  raise exception 'INVALID_GEOCODE_BATCH' using errcode='22023';end if;
 if not app_private.tuktuk_company_osm_point_review_matches_v4(o.id,null,p_pickup) then raise exception 'OSM_POINT_REVIEW_REQUIRED' using errcode='22023';end if;
 if jsonb_array_length(p_parcels) not between 1 and 500 then raise exception 'INVALID_GEOCODE_BATCH' using errcode='22023';end if;
 insert into app_private.tuktuk_company_geocode_batches(company_id,project_id,order_id,plan_id,actor_user_id,created_at,expires_at,pickup_lat,pickup_lon,pickup_source,pickup_label)
 values(o.company_id,o.project_id,o.id,p.id,p_actor,stamp,least(p.depart_at,stamp+interval '24 hours'),(p_pickup->>'lat')::numeric,(p_pickup->>'lon')::numeric,p_pickup->>'source',btrim(p_pickup->>'label')) returning id into id_batch;
 for d in select value from jsonb_array_elements(p_parcels) loop
   if not app_private.tuktuk_company_valid_osm_geocode_v4(d,true) then raise exception 'INVALID_PARCEL_GEOCODE' using errcode='22023';end if;
   pid:=(d->>'parcel_id')::uuid;
   if not app_private.tuktuk_company_osm_point_review_matches_v4(o.id,pid,d) then raise exception 'OSM_POINT_REVIEW_REQUIRED' using errcode='22023';end if;
   if not exists(select 1 from public.tuktuk_company_route_plan_parcels where plan_id=p.id and parcel_id=pid) then raise exception 'ROUTE_PARCEL_FORBIDDEN' using errcode='42501';end if;
   insert into app_private.tuktuk_company_geocode_parcels values(o.company_id,o.project_id,o.id,p.id,id_batch,pid,(d->>'lat')::numeric,(d->>'lon')::numeric,d->>'source',btrim(d->>'label'));
 end loop;
 if (select count(*) from app_private.tuktuk_company_geocode_parcels where batch_id=id_batch)<>(select count(*) from public.tuktuk_company_route_plan_parcels where plan_id=p.id) then
  raise exception 'INCOMPLETE_GEOCODE_BATCH' using errcode='22023';end if;
 insert into app_private.tuktuk_company_osm_batches_v4(batch_id,index_sha,graph_sha) values(id_batch,p_index_sha,p_graph_sha);
 return id_batch;
end $$;
create function public.service_tuktuk_company_record_osm_route_proof_v4(p_actor uuid,p_company uuid,p_order uuid,p_plan uuid,p_batch uuid,p_results jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare o public.tuktuk_company_orders%rowtype; b app_private.tuktuk_company_geocode_batches%rowtype; p public.tuktuk_company_route_plans%rowtype;
 r public.tuktuk_company_routes%rowtype; v record; rr jsonb; leg jsonb; g jsonb; point1 jsonb; point2 jsonb; u uuid; id_route uuid; id_proof uuid;
 expected uuid[]; seen uuid[]:=array[]::uuid[]; i integer; category text; stamp timestamptz; t timestamptz; started timestamptz; finished timestamptz;
 ws timestamptz; we timestamptz; lat0 numeric; lon0 numeric; lat1 numeric; lon1 numeric; d integer; sec integer; total_d bigint; total_sec bigint;
 cap_w bigint; cap_vol bigint; cap_l integer; cap_wi integer; cap_h integer; max_dims integer[]; load_w bigint; load_vol bigint;
begin
 o:=app_private.tuktuk_company_route_actor_lock(p_actor,p_company,p_order);
 select * into p from public.tuktuk_company_route_plans where id=p_plan and company_id=o.company_id and project_id=o.project_id and order_id=o.id and actor_user_id=p_actor;
 if not found then raise exception 'ROUTE_PLAN_FORBIDDEN' using errcode='42501';end if;
 select * into b from app_private.tuktuk_company_geocode_batches where id=p_batch and company_id=o.company_id and project_id=o.project_id and order_id=o.id and plan_id=p.id and actor_user_id=p_actor;
 stamp:=clock_timestamp();
 perform app_private.tuktuk_company_osm_input_v4(p_actor,p_company,p_order,p_plan);
 if not exists(select 1 from app_private.tuktuk_company_osm_batches_v4 where batch_id=p_batch) then raise exception 'OSM_BATCH_PROVENANCE_REQUIRED' using errcode='22023';end if;
 if b.id is null or b.expires_at<=stamp or p.depart_at<=stamp or exists(select 1 from app_private.tuktuk_company_quote_acceptances where order_id=o.id) then raise exception 'GEOCODE_BATCH_EXPIRED_OR_FORBIDDEN' using errcode='22023';end if;
 if not app_private.tuktuk_company_osm_point_review_matches_v4(o.id,null,jsonb_build_object('source',b.pickup_source,'lat',b.pickup_lat,'lon',b.pickup_lon)) or exists(select 1 from app_private.tuktuk_company_geocode_parcels g where g.batch_id=b.id and not app_private.tuktuk_company_osm_point_review_matches_v4(o.id,g.parcel_id,jsonb_build_object('source',g.source,'lat',g.lat,'lon',g.lon))) then raise exception 'OSM_POINT_REVIEW_CHANGED' using errcode='22023';end if;
 if exists(select 1 from app_private.tuktuk_company_route_proofs where batch_id=b.id) then raise exception 'ROUTE_PROOF_ALREADY_RECORDED' using errcode='55000';end if;
 if jsonb_typeof(p_results) is distinct from 'array' or pg_column_size(p_results)>8000000 then raise exception 'INVALID_PROVIDER_ROUTES' using errcode='22023';end if;
 if jsonb_array_length(p_results) not between 1 and 500 or jsonb_array_length(p_results)<>(select count(*) from public.tuktuk_company_routes where order_id=o.id) then
  raise exception 'INCOMPLETE_PROVIDER_ROUTES' using errcode='22023';end if;
 insert into app_private.tuktuk_company_route_proofs(company_id,project_id,order_id,plan_id,batch_id,actor_user_id,provider,algorithm,created_at,expires_at)
 values(o.company_id,o.project_id,o.id,p.id,b.id,p_actor,'openstreetmap','deadline-nearest-v1',stamp,least(b.expires_at,p.depart_at,stamp+interval '24 hours')) returning id into id_proof;
 for rr in select value from jsonb_array_elements(p_results) loop
   if jsonb_typeof(rr) is distinct from 'object' then raise exception 'INVALID_PROVIDER_ROUTE' using errcode='22023';end if;
   if rr-array['route_id','capacity_reference_vehicle_id','legs','geometry']::text[]<>'{}'::jsonb
     or jsonb_typeof(rr->'route_id') is distinct from 'string' or coalesce(rr->>'route_id','') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     or jsonb_typeof(rr->'capacity_reference_vehicle_id') is distinct from 'string' or length(rr->>'capacity_reference_vehicle_id') not between 1 and 160
     or jsonb_typeof(rr->'legs') is distinct from 'array' or jsonb_typeof(rr->'geometry') is distinct from 'array' then
     raise exception 'INVALID_PROVIDER_ROUTE' using errcode='22023';end if;
   id_route:=(rr->>'route_id')::uuid;
   if id_route=any(seen) then raise exception 'DUPLICATE_PROVIDER_ROUTE' using errcode='22023';end if;
   seen:=array_append(seen,id_route);
   select * into r from public.tuktuk_company_routes where id=id_route and company_id=o.company_id and project_id=o.project_id and order_id=o.id;
   if not found then raise exception 'ROUTE_FORBIDDEN' using errcode='42501';end if;
   expected:=app_private.tuktuk_company_compute_route_order(p.id,b.id,r.id);
   if jsonb_array_length(rr->'legs')<>cardinality(expected) or jsonb_array_length(rr->'geometry') not between 2 and 5000 then raise exception 'PROVIDER_ROUTE_SHAPE_INVALID' using errcode='22023';end if;
   category:=case r.vehicle_type when 'moto' then 'motorcycle' when 'triciclo' then 'tricycle' when 'furgoneta' then 'van' when 'camion' then 'truck' end;
   select x.cargo_capacity_kg,x.cargo_volume_m3,x.cargo_length_cm,x.cargo_width_cm,x.cargo_height_cm into v
    from public.vehicles x where x.project_id=o.project_id and x.id=rr->>'capacity_reference_vehicle_id' and x.category_code=category
    and x.marketplace_status='active' and x.deleted_at is null
    and exists(select 1 from public.vehicle_services vs where vs.project_id=x.project_id and vs.vehicle_id=x.id and vs.enabled and vs.service_code in ('cargo','courier')) for share;
   if not found or v.cargo_capacity_kg is null or v.cargo_capacity_kg not between 0.001 and 1000000
    or v.cargo_volume_m3 is null or v.cargo_volume_m3 not between 0.000000001 and 1000000
    or v.cargo_length_cm is null or v.cargo_length_cm not between 0.1 and 100000
    or v.cargo_width_cm is null or v.cargo_width_cm not between 0.1 and 100000
    or v.cargo_height_cm is null or v.cargo_height_cm not between 0.1 and 100000 then raise exception 'CAPACITY_REFERENCE_UNAVAILABLE' using errcode='22023';end if;
   cap_w:=floor(v.cargo_capacity_kg*1000)::bigint; cap_vol:=floor(v.cargo_volume_m3*1000000000)::bigint;
   cap_l:=floor(v.cargo_length_cm*10)::integer;cap_wi:=floor(v.cargo_width_cm*10)::integer;cap_h:=floor(v.cargo_height_cm*10)::integer;
   select array_agg(z order by z) into max_dims from unnest(array[cap_l,cap_wi,cap_h]) z;
   select sum(x.weight_g)::bigint,sum(x.length_mm::bigint*x.width_mm*x.height_mm)::bigint into load_w,load_vol
   from public.tuktuk_company_route_plan_parcels x where x.plan_id=p.id and x.parcel_id=any(expected);
   if load_w>cap_w or load_vol>cap_vol or exists(select 1 from public.tuktuk_company_route_plan_parcels x where x.plan_id=p.id and x.parcel_id=any(expected)
    and exists(select 1 from (select array_agg(z order by z) as dims from unnest(array[x.length_mm,x.width_mm,x.height_mm]) z) f
    where f.dims[1]>max_dims[1] or f.dims[2]>max_dims[2] or f.dims[3]>max_dims[3]))
    then raise exception 'ROUTE_CAPACITY_EXCEEDED' using errcode='22023';end if;
   -- Each point from the server's hash-verified OSM geometry is bounded to Cuba; snaps at endpoints within roughly 300 m.
   for g in select value from jsonb_array_elements(rr->'geometry') loop
    if jsonb_typeof(g) is distinct from 'object' then raise exception 'INVALID_PROVIDER_GEOMETRY' using errcode='22023';end if;
    if g-array['lat','lon']::text[]<>'{}'::jsonb or jsonb_typeof(g->'lat') is distinct from 'number' or jsonb_typeof(g->'lon') is distinct from 'number'
     or (g->>'lat')::numeric not between 18 and 24.5 or (g->>'lon')::numeric not between -85.5 and -73 then raise exception 'INVALID_PROVIDER_GEOMETRY' using errcode='22023';end if;
   end loop;
   point1:=rr->'geometry'->0; point2:=rr->'geometry'->(jsonb_array_length(rr->'geometry')-1);
   select lat,lon into strict lat1,lon1 from app_private.tuktuk_company_geocode_parcels where batch_id=b.id and parcel_id=expected[cardinality(expected)];
   if abs((point1->>'lat')::numeric-b.pickup_lat)>0.003 or abs((point1->>'lon')::numeric-b.pickup_lon)>0.003
    or abs((point2->>'lat')::numeric-lat1)>0.003 or abs((point2->>'lon')::numeric-lon1)>0.003 then raise exception 'PROVIDER_GEOMETRY_ENDPOINT_MISMATCH' using errcode='22023';end if;
   t:=p.depart_at; total_d:=0; total_sec:=0; i:=0; lat0:=b.pickup_lat;lon0:=b.pickup_lon;
   for leg in select value from jsonb_array_elements(rr->'legs') loop
     i:=i+1;
     if jsonb_typeof(leg) is distinct from 'object' then raise exception 'INVALID_PROVIDER_LEG' using errcode='22023';end if;
     if leg-array['parcel_id','distance_m','duration_seconds']::text[]<>'{}'::jsonb
       or jsonb_typeof(leg->'parcel_id') is distinct from 'string' or coalesce(leg->>'parcel_id','') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
       or jsonb_typeof(leg->'distance_m') is distinct from 'number' or coalesce(leg->>'distance_m','') !~ '^[0-9]{1,6}$'
       or jsonb_typeof(leg->'duration_seconds') is distinct from 'number' or coalesce(leg->>'duration_seconds','') !~ '^[0-9]{1,5}$' then raise exception 'INVALID_PROVIDER_LEG' using errcode='22023';end if;
     u:=(leg->>'parcel_id')::uuid; d:=(leg->>'distance_m')::integer;sec:=(leg->>'duration_seconds')::integer;
     if u<>expected[i] or d not between 0 and 500000 or sec not between 0 and 86400 then raise exception 'PROVIDER_ORDER_OR_METRICS_MISMATCH' using errcode='22023';end if;
     select g1.lat,g1.lon,x.window_start,x.window_end into strict lat1,lon1,ws,we
       from app_private.tuktuk_company_geocode_parcels g1 join public.tuktuk_company_route_plan_parcels x on x.plan_id=p.id and x.parcel_id=g1.parcel_id
       where g1.batch_id=b.id and g1.parcel_id=u;
     if (sec=0 or d=0) and row(lat0,lon0) is distinct from row(lat1,lon1) then raise exception 'PROVIDER_ZERO_LEG_INVALID' using errcode='22023';end if;
     if not exists(select 1 from jsonb_array_elements(rr->'geometry') x where abs((x->>'lat')::numeric-lat1)<=0.003 and abs((x->>'lon')::numeric-lon1)<=0.003) then raise exception 'PROVIDER_GEOMETRY_STOP_MISMATCH' using errcode='22023';end if;
     t:=t+make_interval(secs=>sec); started:=greatest(t,ws);finished:=started+interval '5 minutes'; -- candidate service allowance, not live SLA
     if finished>we or finished>p.depart_at+interval '24 hours' then raise exception 'DELIVERY_WINDOW_INFEASIBLE' using errcode='22023';end if;
     insert into app_private.tuktuk_company_route_proof_stops values(o.company_id,o.project_id,o.id,p.id,b.id,id_proof,r.id,i,u,d,sec,t,started,finished);
     t:=finished; total_d:=total_d+d;total_sec:=total_sec+sec;lat0:=lat1;lon0:=lon1;
   end loop;
   if total_d>500000 or total_sec>86400 then raise exception 'PROVIDER_ROUTE_LIMITS_EXCEEDED' using errcode='22023';end if;
   insert into app_private.tuktuk_company_route_proof_routes values(o.company_id,o.project_id,o.id,p.id,b.id,id_proof,r.id,rr->>'capacity_reference_vehicle_id',category,
    cap_w,cap_vol,cap_l,cap_wi,cap_h,load_w,load_vol,total_d::integer,total_sec::integer,t,rr->'geometry');
 end loop;
 if (select count(*) from app_private.tuktuk_company_route_proof_stops where proof_id=id_proof)<>(select count(*) from public.tuktuk_company_parcels where order_id=o.id) then
  raise exception 'PROVIDER_COVERAGE_MISMATCH' using errcode='22023';end if;
 return id_proof;
end $$;
revoke all on function app_private.tuktuk_company_review_osm_point_v4(uuid,uuid,uuid,text,numeric,numeric,text,uuid),public.admin_tuktuk_company_review_osm_point_v4(uuid,uuid,uuid,text,numeric,numeric,text,uuid),app_private.tuktuk_company_osm_input_v4(uuid,uuid,uuid,uuid),public.service_tuktuk_company_osm_input_v4(uuid,uuid,uuid,uuid),app_private.tuktuk_company_osm_point_review_matches_v4(uuid,uuid,jsonb),app_private.tuktuk_company_valid_osm_geocode_v4(jsonb,boolean),public.service_tuktuk_company_record_osm_geocodes_v4(uuid,uuid,uuid,uuid,jsonb,jsonb,text,text),public.service_tuktuk_company_record_osm_route_proof_v4(uuid,uuid,uuid,uuid,uuid,jsonb) from public,anon,authenticated,service_role;

-- Select a real, strictly eligible vehicle as planning capacity reference; not an assignment.
create function public.service_tuktuk_company_osm_capacity_refs_v4(p_actor uuid,p_company uuid,p_order uuid,p_plan uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare o public.tuktuk_company_orders%rowtype;
begin
 perform app_private.tuktuk_company_osm_input_v4(p_actor,p_company,p_order,p_plan);
 o:=app_private.tuktuk_company_route_actor_lock(p_actor,p_company,p_order);
 return (select coalesce(jsonb_agg(jsonb_build_object('route_id',r.id,'capacity_reference_vehicle_id',v.id) order by r.ordinal),'[]'::jsonb)
 from public.tuktuk_company_routes r
 left join lateral (
  select x.id from public.vehicles x
  join public.driver_vehicle_assignments a on a.project_id=x.project_id and a.vehicle_id=x.id and a.is_active and a.accepting_jobs
  join public.driver_profiles d on d.project_id=a.project_id and d.user_id=a.driver_user_id and d.status='active' and d.activated_at is not null and d.suspended_at is null
  join auth.users u on u.id=d.user_id and u.email_confirmed_at is not null and u.deleted_at is null and not u.is_anonymous and coalesce(u.banned_until,'-infinity'::timestamptz)<=now()
  where x.project_id=o.project_id and x.marketplace_status='active' and x.deleted_at is null
  and x.category_code=case r.vehicle_type when 'moto' then 'motorcycle' when 'triciclo' then 'tricycle' when 'furgoneta' then 'van' when 'camion' then 'truck' end
  and x.cargo_capacity_kg between .001 and 1000000 and x.cargo_volume_m3 between .000000001 and 1000000
  and x.cargo_length_cm between .1 and 100000 and x.cargo_width_cm between .1 and 100000 and x.cargo_height_cm between .1 and 100000
  and exists(select 1 from public.vehicle_services vs where vs.project_id=x.project_id and vs.vehicle_id=x.id and vs.enabled and vs.service_code in ('cargo','courier'))
  and exists(select 1 from app_private.marketplace_impulsa_applications i where i.project_id=d.project_id and i.driver_user_id=d.user_id and i.status='approved')
  and app_private.marketplace_driver_identity_verified_v1(d.project_id,d.user_id)
  and app_private.marketplace_onboarding_requirements_complete(d.user_id,x.id)
  and app_private.tuktuk_company_paid_active_v2(d.project_id,d.user_id)
  and coalesce(app_private.wallet_debt(d.project_id,d.user_id),1)=0
  and (select sum(p.weight_g) from public.tuktuk_company_route_plan_parcels p join public.tuktuk_company_route_stops s on s.parcel_id=p.parcel_id and s.route_id=r.id where p.plan_id=p_plan)<=floor(x.cargo_capacity_kg*1000)
  and (select sum(p.length_mm::bigint*p.width_mm*p.height_mm) from public.tuktuk_company_route_plan_parcels p join public.tuktuk_company_route_stops s on s.parcel_id=p.parcel_id and s.route_id=r.id where p.plan_id=p_plan)<=floor(x.cargo_volume_m3*1000000000)
  and not exists(select 1 from public.tuktuk_company_route_plan_parcels p join public.tuktuk_company_route_stops s on s.parcel_id=p.parcel_id and s.route_id=r.id
    cross join lateral (select array_agg(z order by z) dims from unnest(array[p.length_mm,p.width_mm,p.height_mm]) z) pd
    cross join lateral (select array_agg(z order by z) dims from unnest(array[floor(x.cargo_length_cm*10)::integer,floor(x.cargo_width_cm*10)::integer,floor(x.cargo_height_cm*10)::integer]) z) vd
    where p.plan_id=p_plan and (pd.dims[1]>vd.dims[1] or pd.dims[2]>vd.dims[2] or pd.dims[3]>vd.dims[3]))
  order by x.cargo_capacity_kg,x.id limit 1
 ) v on true where r.order_id=o.id);
end $$;
revoke all on function public.service_tuktuk_company_osm_capacity_refs_v4(uuid,uuid,uuid,uuid) from public,anon,authenticated,service_role;


create function public.service_tuktuk_company_existing_osm_proof_v4(p_actor uuid,p_company uuid,p_order uuid,p_plan uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare p uuid;
begin
 perform app_private.tuktuk_company_osm_input_v4(p_actor,p_company,p_order,p_plan);
 select id into p from app_private.tuktuk_company_route_proofs where order_id=p_order and plan_id=p_plan and actor_user_id=p_actor and provider='openstreetmap' and expires_at>clock_timestamp() order by created_at desc limit 1;
 if p is not null then perform app_private.tuktuk_company_verified_proof(p_actor,p_company,p_order,p_plan,p,true);end if;
 return p;
end $$;
revoke all on function public.service_tuktuk_company_existing_osm_proof_v4(uuid,uuid,uuid,uuid) from public,anon,authenticated,service_role;
commit;
