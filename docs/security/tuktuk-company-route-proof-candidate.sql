-- CANDIDATE ONLY, disposable PostgreSQL after the company orders candidate. NOT a migration.
-- No actual geocoding/provider calls, job, assignment, GPS, payment or notification. The future
-- authenticated Edge adapter must validate the session, read the immutable order's addresses,
-- geocode server-side using the existing project credentials, and call the service-only recorders.
begin;
create table public.tuktuk_company_route_plans (
 id uuid primary key default gen_random_uuid(), company_id uuid not null, project_id uuid not null, order_id uuid not null unique,
 actor_user_id uuid not null, request_key uuid not null, created_at timestamptz not null default clock_timestamp(),
 pickup_address text not null check(length(btrim(pickup_address)) between 1 and 160),
 depart_at timestamptz not null, unique(company_id,request_key), unique(company_id,project_id,order_id,id),
 foreign key(company_id,project_id,order_id) references public.tuktuk_company_orders(company_id,project_id,id)
);
create table app_private.tuktuk_company_route_plan_requests (
 plan_id uuid primary key references public.tuktuk_company_route_plans(id),
 payload_digest bytea not null check(octet_length(payload_digest)=32)
);
create table public.tuktuk_company_route_plan_parcels (
 company_id uuid not null, project_id uuid not null, order_id uuid not null, plan_id uuid not null, parcel_id uuid not null,
 weight_g integer not null check(weight_g between 1 and 100000000),
 length_mm integer not null check(length_mm between 1 and 20000),
 width_mm integer not null check(width_mm between 1 and 20000),
 height_mm integer not null check(height_mm between 1 and 20000),
 window_start timestamptz not null, window_end timestamptz not null check(window_end>window_start and window_end<=window_start+interval '24 hours'),
 primary key(plan_id,parcel_id), unique(company_id,project_id,order_id,plan_id,parcel_id),
 foreign key(company_id,project_id,order_id,plan_id) references public.tuktuk_company_route_plans(company_id,project_id,order_id,id),
 foreign key(company_id,project_id,order_id,parcel_id) references public.tuktuk_company_parcels(company_id,project_id,order_id,id)
);
-- Trusted geocoding batch is separate from the user-supplied inputs. No client can write it.
create table app_private.tuktuk_company_geocode_batches (
 id uuid primary key default gen_random_uuid(), company_id uuid not null, project_id uuid not null, order_id uuid not null, plan_id uuid not null,
 actor_user_id uuid not null, created_at timestamptz not null, expires_at timestamptz not null,
 pickup_lat numeric not null check(pickup_lat between 22.7 and 23.35), pickup_lon numeric not null check(pickup_lon between -82.75 and -81.95),
 pickup_source text not null check(pickup_source in ('mapbox','openstreetmap')),
 pickup_label text not null check(length(btrim(pickup_label)) between 1 and 240),
 unique(company_id,project_id,order_id,plan_id,id),
 foreign key(company_id,project_id,order_id,plan_id) references public.tuktuk_company_route_plans(company_id,project_id,order_id,id),
 check(expires_at>created_at and expires_at<=created_at+interval '15 minutes')
);
create table app_private.tuktuk_company_geocode_parcels (
 company_id uuid not null, project_id uuid not null, order_id uuid not null, plan_id uuid not null, batch_id uuid not null,
 parcel_id uuid not null, lat numeric not null check(lat between 22.7 and 23.35), lon numeric not null check(lon between -82.75 and -81.95),
 source text not null check(source in ('mapbox','openstreetmap')), label text not null check(length(btrim(label)) between 1 and 240),
 primary key(batch_id,parcel_id),
 unique(company_id,project_id,order_id,plan_id,batch_id,parcel_id),
 foreign key(company_id,project_id,order_id,plan_id,batch_id) references app_private.tuktuk_company_geocode_batches(company_id,project_id,order_id,plan_id,id),
 foreign key(company_id,project_id,order_id,plan_id,parcel_id) references public.tuktuk_company_route_plan_parcels(company_id,project_id,order_id,plan_id,parcel_id)
);
create table app_private.tuktuk_company_route_proofs (
 id uuid primary key default gen_random_uuid(), company_id uuid not null, project_id uuid not null, order_id uuid not null, plan_id uuid not null, batch_id uuid not null,
 actor_user_id uuid not null, provider text not null check(provider='mapbox'), algorithm text not null check(algorithm='deadline-nearest-v1'),
 created_at timestamptz not null, expires_at timestamptz not null check(expires_at>created_at and expires_at<=created_at+interval '15 minutes'),
 unique(batch_id), unique(company_id,project_id,order_id,plan_id,batch_id,id),
 foreign key(company_id,project_id,order_id,plan_id,batch_id) references app_private.tuktuk_company_geocode_batches(company_id,project_id,order_id,plan_id,id)
);
create table app_private.tuktuk_company_route_proof_routes (
 company_id uuid not null, project_id uuid not null, order_id uuid not null, plan_id uuid not null, batch_id uuid not null, proof_id uuid not null, route_id uuid not null,
 capacity_reference_vehicle_id text not null, -- private planning evidence, NOT assigned/reserved vehicle
 category_code text not null check(category_code in ('motorcycle','tricycle','van','truck')),
 capacity_weight_g bigint not null check(capacity_weight_g>0),
 capacity_volume_mm3 bigint not null check(capacity_volume_mm3>0),
 capacity_length_mm integer not null check(capacity_length_mm>0),
 capacity_width_mm integer not null check(capacity_width_mm>0),
 capacity_height_mm integer not null check(capacity_height_mm>0),
 load_weight_g bigint not null check(load_weight_g between 1 and capacity_weight_g),
 load_volume_mm3 bigint not null check(load_volume_mm3 between 1 and capacity_volume_mm3),
 distance_m integer not null check(distance_m between 0 and 500000),
 driving_seconds integer not null check(driving_seconds between 0 and 86400),
 completion_at timestamptz not null, geometry jsonb not null check(jsonb_typeof(geometry)='array'),
 primary key(proof_id,route_id), unique(company_id,project_id,order_id,plan_id,batch_id,proof_id,route_id),
 foreign key(company_id,project_id,order_id,plan_id,batch_id,proof_id) references app_private.tuktuk_company_route_proofs(company_id,project_id,order_id,plan_id,batch_id,id),
 foreign key(company_id,project_id,order_id,route_id) references public.tuktuk_company_routes(company_id,project_id,order_id,id)
);
create table app_private.tuktuk_company_route_proof_stops (
 company_id uuid not null, project_id uuid not null, order_id uuid not null, plan_id uuid not null, batch_id uuid not null, proof_id uuid not null, route_id uuid not null,
 ordinal integer not null check(ordinal between 1 and 500), parcel_id uuid not null,
 leg_m integer not null check(leg_m between 0 and 500000), leg_seconds integer not null check(leg_seconds between 0 and 86400),
 arrival_at timestamptz not null, service_start timestamptz not null check(service_start>=arrival_at),
 completed_at timestamptz not null check(completed_at>=service_start),
 primary key(proof_id,route_id,ordinal), unique(proof_id,parcel_id),
 foreign key(company_id,project_id,order_id,plan_id,batch_id,proof_id,route_id) references app_private.tuktuk_company_route_proof_routes(company_id,project_id,order_id,plan_id,batch_id,proof_id,route_id) deferrable initially deferred,
 foreign key(company_id,project_id,order_id,plan_id,batch_id,parcel_id) references app_private.tuktuk_company_geocode_parcels(company_id,project_id,order_id,plan_id,batch_id,parcel_id)
);

alter table public.tuktuk_company_route_plans enable row level security;
alter table public.tuktuk_company_route_plan_parcels enable row level security;
alter table app_private.tuktuk_company_route_plan_requests enable row level security;
alter table app_private.tuktuk_company_geocode_batches enable row level security;
alter table app_private.tuktuk_company_geocode_parcels enable row level security;
alter table app_private.tuktuk_company_route_proofs enable row level security;
alter table app_private.tuktuk_company_route_proof_routes enable row level security;
alter table app_private.tuktuk_company_route_proof_stops enable row level security;
revoke all on public.tuktuk_company_route_plans,public.tuktuk_company_route_plan_parcels,app_private.tuktuk_company_route_plan_requests,
 app_private.tuktuk_company_geocode_batches,app_private.tuktuk_company_geocode_parcels,app_private.tuktuk_company_route_proofs,
 app_private.tuktuk_company_route_proof_routes,app_private.tuktuk_company_route_proof_stops from public,anon,authenticated,service_role;
grant select on public.tuktuk_company_route_plans,public.tuktuk_company_route_plan_parcels to authenticated;
create policy tuktuk_company_route_plans_read on public.tuktuk_company_route_plans for select to authenticated
 using(app_private.tuktuk_company_member(company_id,project_id));
create policy tuktuk_company_route_plan_parcels_read on public.tuktuk_company_route_plan_parcels for select to authenticated
 using(app_private.tuktuk_company_member(company_id,project_id));
do $$declare t regclass;
begin
 foreach t in array array['public.tuktuk_company_route_plans','public.tuktuk_company_route_plan_parcels',
 'app_private.tuktuk_company_route_plan_requests','app_private.tuktuk_company_geocode_batches','app_private.tuktuk_company_geocode_parcels',
 'app_private.tuktuk_company_route_proofs','app_private.tuktuk_company_route_proof_routes','app_private.tuktuk_company_route_proof_stops']::regclass[]
 loop execute format('create trigger company_route_immutable before update or delete on %s for each row execute function app_private.tuktuk_company_immutable_order_row()',t); end loop;
end $$;

-- Service actor check: explicit actor comes only from validated session at the Edge, never from browser body.
-- Recheck live identity + membership under company lock (revocation uses same lock), exact order ownership.
create function app_private.tuktuk_company_route_actor_lock(p_actor uuid,p_company uuid,p_order uuid)
returns public.tuktuk_company_orders language plpgsql security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype; o public.tuktuk_company_orders%rowtype;
begin
 if not exists(select 1 from auth.users u where u.id=p_actor and u.email_confirmed_at is not null and u.deleted_at is null
     and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=now()) then
   raise exception 'COMPANY_ROUTE_FORBIDDEN' using errcode='42501'; end if;
 select * into c from public.tuktuk_company_accounts a where a.id=p_company and a.active and exists(select 1 from public.projects p where p.id=a.project_id and p.slug='tuktuk-control') for update;
 if not found or not exists(select 1 from public.tuktuk_company_memberships m where m.company_id=c.id and m.project_id=c.project_id and m.user_id=p_actor and m.active) then
   raise exception 'COMPANY_ROUTE_FORBIDDEN' using errcode='42501';end if;
 select * into o from public.tuktuk_company_orders where id=p_order and company_id=c.id and project_id=c.project_id and created_by=p_actor;
 if not found then raise exception 'COMPANY_ROUTE_FORBIDDEN' using errcode='42501';end if;
 return o;
end $$;

-- Browser may submit physical facts / schedule only. No coordinates, provider response, distance,
-- capacity, assigned vehicle, proof ID, stop order or other priced fields are accepted here.
create function app_private.tuktuk_company_submit_route_plan(p_company uuid,p_order uuid,p_request_key uuid,p_pickup_address text,p_depart_at timestamptz,p_parcels jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare actor uuid:=app_private.tuktuk_company_actor(); o public.tuktuk_company_orders%rowtype;
 id_plan uuid; digest bytea; prior_digest bytea; d jsonb; id_parcel uuid; w integer; l integer; wi integer; h integer; ws timestamptz; we timestamptz;
 k text;
begin
 o:=app_private.tuktuk_company_route_actor_lock(actor,p_company,p_order);
 if p_request_key is null or p_pickup_address is null or length(btrim(p_pickup_address)) not between 1 and 160 or p_depart_at is null
  or jsonb_typeof(p_parcels) is distinct from 'array' or pg_column_size(p_parcels)>1000000 then raise exception 'INVALID_ROUTE_PLAN' using errcode='22023';end if;
 if jsonb_array_length(p_parcels) not between 1 and 500 then raise exception 'INVALID_ROUTE_PLAN' using errcode='22023';end if;
 digest:=sha256(convert_to(jsonb_build_array(p_order,btrim(p_pickup_address),extract(epoch from p_depart_at),p_parcels)::text,'UTF8'));
 select id into id_plan from public.tuktuk_company_route_plans where company_id=o.company_id and request_key=p_request_key;
 if found then
   select payload_digest into strict prior_digest from app_private.tuktuk_company_route_plan_requests where plan_id=id_plan;
   if prior_digest is distinct from digest then raise exception 'ROUTE_PLAN_KEY_CONFLICT' using errcode='22023';end if;
   return id_plan;
 end if;
 if p_depart_at<clock_timestamp()+interval '2 minutes' or p_depart_at>clock_timestamp()+interval '90 days'
   or exists(select 1 from app_private.tuktuk_company_quote_acceptances where order_id=o.id)
   or exists(select 1 from public.tuktuk_company_route_plans where order_id=o.id) then raise exception 'ROUTE_PLAN_NOT_OPEN' using errcode='22023';end if;
 if exists(select 1 from public.tuktuk_company_parcels where order_id=o.id and length(address)>160) then raise exception 'ADDRESS_EXCEEDS_EXISTING_GEOCODER_LIMIT' using errcode='22023';end if;
 insert into public.tuktuk_company_route_plans(company_id,project_id,order_id,actor_user_id,request_key,pickup_address,depart_at)
 values(o.company_id,o.project_id,o.id,actor,p_request_key,btrim(p_pickup_address),p_depart_at) returning id into id_plan;
 insert into app_private.tuktuk_company_route_plan_requests values(id_plan,digest);
 for d in select value from jsonb_array_elements(p_parcels) loop
   if jsonb_typeof(d) is distinct from 'object' then raise exception 'INVALID_PARCEL_PLAN' using errcode='22023';end if;
   if d-array['parcel_id','weight_g','length_mm','width_mm','height_mm','window_start','window_end']::text[]<>'{}'::jsonb
    or jsonb_typeof(d->'parcel_id') is distinct from 'string' or coalesce(d->>'parcel_id','') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    then raise exception 'INVALID_PARCEL_PLAN' using errcode='22023';end if;
   foreach k in array array['weight_g','length_mm','width_mm','height_mm'] loop
     if jsonb_typeof(d->k) is distinct from 'number' or coalesce(d->>k,'') !~ '^[0-9]{1,9}$' then raise exception 'INVALID_PARCEL_DIMENSIONS' using errcode='22023';end if;
   end loop;
   w:=(d->>'weight_g')::integer; l:=(d->>'length_mm')::integer; wi:=(d->>'width_mm')::integer; h:=(d->>'height_mm')::integer;
   if w not between 1 and 100000000 or l not between 1 and 20000 or wi not between 1 and 20000 or h not between 1 and 20000 then raise exception 'INVALID_PARCEL_DIMENSIONS' using errcode='22023';end if;
   foreach k in array array['window_start','window_end'] loop
     if jsonb_typeof(d->k) is distinct from 'string' or coalesce(d->>k,'') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}([.][0-9]{1,6})?(Z|[+-][0-9]{2}:[0-9]{2})$' then
      raise exception 'INVALID_DELIVERY_WINDOW' using errcode='22023';end if;
   end loop;
   ws:=(d->>'window_start')::timestamptz; we:=(d->>'window_end')::timestamptz;
   if we<=ws or we<=p_depart_at or we>p_depart_at+interval '24 hours' or ws<p_depart_at-interval '24 hours' or we>ws+interval '24 hours' then
    raise exception 'INVALID_DELIVERY_WINDOW' using errcode='22023';end if;
   id_parcel:=(d->>'parcel_id')::uuid;
   if not exists(select 1 from public.tuktuk_company_parcels where id=id_parcel and company_id=o.company_id and project_id=o.project_id and order_id=o.id) then
     raise exception 'ROUTE_PARCEL_FORBIDDEN' using errcode='42501';end if;
   insert into public.tuktuk_company_route_plan_parcels values(o.company_id,o.project_id,o.id,id_plan,id_parcel,w,l,wi,h,ws,we);
 end loop;
 if (select count(*) from public.tuktuk_company_route_plan_parcels where plan_id=id_plan)<>(select count(*) from public.tuktuk_company_parcels where order_id=o.id) then
  raise exception 'INCOMPLETE_ROUTE_PLAN' using errcode='22023';end if;
 return id_plan;
end $$;
create function public.tuktuk_company_submit_route_plan(p_company uuid,p_order uuid,p_request_key uuid,p_pickup_address text,p_depart_at timestamptz,p_parcels jsonb)
returns uuid language sql security invoker set search_path='' as $$select app_private.tuktuk_company_submit_route_plan($1,$2,$3,$4,$5,$6)$$;

-- Scope-limited existing member read for the future authenticated Edge adapter (no phone, no reference, no contract).
create function app_private.tuktuk_company_route_input(p_company uuid,p_order uuid,p_plan uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare o public.tuktuk_company_orders%rowtype; p public.tuktuk_company_route_plans%rowtype; actor uuid:=app_private.tuktuk_company_actor();
begin
 o:=app_private.tuktuk_company_route_actor_lock(actor,p_company,p_order);
 select * into p from public.tuktuk_company_route_plans where id=p_plan and company_id=o.company_id and project_id=o.project_id and order_id=o.id and actor_user_id=actor;
 if not found then raise exception 'ROUTE_PLAN_FORBIDDEN' using errcode='42501';end if;
 return jsonb_build_object('company_id',o.company_id,'project_id',o.project_id,'order_id',o.id,'plan_id',p.id,'pickup_address',p.pickup_address,'depart_at',p.depart_at,
 'parcels',(select jsonb_agg(jsonb_build_object('parcel_id',x.parcel_id,'address',d.address,'weight_g',x.weight_g,'length_mm',x.length_mm,'width_mm',x.width_mm,'height_mm',x.height_mm,'window_start',x.window_start,'window_end',x.window_end) order by x.parcel_id)
  from public.tuktuk_company_route_plan_parcels x join public.tuktuk_company_parcels d on d.id=x.parcel_id where x.plan_id=p.id));
end $$;
create function public.tuktuk_company_route_input(p_company uuid,p_order uuid,p_plan uuid) returns jsonb
 language sql security invoker set search_path='' as $$select app_private.tuktuk_company_route_input($1,$2,$3)$$;

-- Strict coordinate checks mirror existing public Havana geocoding bbox; no caller-selected lat/lon.
create function app_private.tuktuk_company_valid_geocode(p_point jsonb,p_parcel boolean) returns boolean
language plpgsql immutable security invoker set search_path='' as $$
declare permitted text[];
begin
 if jsonb_typeof(p_point) is distinct from 'object' then return false;end if;
 permitted:=case when p_parcel then array['parcel_id','lat','lon','source','label'] else array['lat','lon','source','label'] end;
 if p_point-permitted<>'{}'::jsonb or jsonb_typeof(p_point->'lat') is distinct from 'number' or jsonb_typeof(p_point->'lon') is distinct from 'number'
  or jsonb_typeof(p_point->'source') is distinct from 'string' or jsonb_typeof(p_point->'label') is distinct from 'string'
  or coalesce(p_point->>'source','') not in ('mapbox','openstreetmap') or length(btrim(p_point->>'label')) not between 1 and 240 then return false;end if;
 if p_parcel and (jsonb_typeof(p_point->'parcel_id') is distinct from 'string' or coalesce(p_point->>'parcel_id','') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$') then return false;end if;
 return (p_point->>'lat')::numeric between 22.7 and 23.35 and (p_point->>'lon')::numeric between -82.75 and -81.95;
end $$;

-- SERVICE ROLE ONLY: selected results must be returned by the existing geocoder for stored addresses.
-- An Edge adapter must not copy direct browser coordinates, even when a user selects a pin.
create function public.service_tuktuk_company_record_geocodes(p_actor uuid,p_company uuid,p_order uuid,p_plan uuid,p_pickup jsonb,p_parcels jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare o public.tuktuk_company_orders%rowtype; p public.tuktuk_company_route_plans%rowtype; id_batch uuid; d jsonb; pid uuid; stamp timestamptz;
begin
 o:=app_private.tuktuk_company_route_actor_lock(p_actor,p_company,p_order);
 select * into p from public.tuktuk_company_route_plans where id=p_plan and order_id=o.id and company_id=o.company_id and project_id=o.project_id and actor_user_id=p_actor;
 if not found then raise exception 'ROUTE_PLAN_FORBIDDEN' using errcode='42501';end if;
 stamp:=clock_timestamp();
 if p.depart_at<=stamp or exists(select 1 from app_private.tuktuk_company_quote_acceptances where order_id=o.id) then raise exception 'ROUTE_PLAN_NOT_OPEN' using errcode='22023';end if;
 if not app_private.tuktuk_company_valid_geocode(p_pickup,false) or jsonb_typeof(p_parcels) is distinct from 'array' or pg_column_size(p_parcels)>1000000 then
  raise exception 'INVALID_GEOCODE_BATCH' using errcode='22023';end if;
 if jsonb_array_length(p_parcels) not between 1 and 500 then raise exception 'INVALID_GEOCODE_BATCH' using errcode='22023';end if;
 insert into app_private.tuktuk_company_geocode_batches(company_id,project_id,order_id,plan_id,actor_user_id,created_at,expires_at,pickup_lat,pickup_lon,pickup_source,pickup_label)
 values(o.company_id,o.project_id,o.id,p.id,p_actor,stamp,least(p.depart_at,stamp+interval '15 minutes'),(p_pickup->>'lat')::numeric,(p_pickup->>'lon')::numeric,p_pickup->>'source',btrim(p_pickup->>'label')) returning id into id_batch;
 for d in select value from jsonb_array_elements(p_parcels) loop
   if not app_private.tuktuk_company_valid_geocode(d,true) then raise exception 'INVALID_PARCEL_GEOCODE' using errcode='22023';end if;
   pid:=(d->>'parcel_id')::uuid;
   if not exists(select 1 from public.tuktuk_company_route_plan_parcels where plan_id=p.id and parcel_id=pid) then raise exception 'ROUTE_PARCEL_FORBIDDEN' using errcode='42501';end if;
   insert into app_private.tuktuk_company_geocode_parcels values(o.company_id,o.project_id,o.id,p.id,id_batch,pid,(d->>'lat')::numeric,(d->>'lon')::numeric,d->>'source',btrim(d->>'label'));
 end loop;
 if (select count(*) from app_private.tuktuk_company_geocode_parcels where batch_id=id_batch)<>(select count(*) from public.tuktuk_company_route_plan_parcels where plan_id=p.id) then
  raise exception 'INCOMPLETE_GEOCODE_BATCH' using errcode='22023';end if;
 return id_batch;
end $$;

-- Deterministic candidate order: earliest window deadline first, then local proximity from the previous point,
-- UUID breaks ties. Never accepts a caller stop order. Real travel times below decide feasibility; not globally optimal.
create function app_private.tuktuk_company_compute_route_order(p_plan uuid,p_batch uuid,p_route uuid) returns uuid[]
language plpgsql stable security definer set search_path='' as $$
declare chosen uuid[]:=array[]::uuid[]; step record; lat0 numeric; lon0 numeric; n integer;
begin
 select pickup_lat,pickup_lon into strict lat0,lon0 from app_private.tuktuk_company_geocode_batches where id=p_batch and plan_id=p_plan;
 select count(*)::integer into n from public.tuktuk_company_route_stops where route_id=p_route;
 if n not between 1 and 21 then raise exception 'ROUTE_PROVIDER_STOP_LIMIT' using errcode='22023';end if;
 loop
  select g.parcel_id,g.lat,g.lon into step from app_private.tuktuk_company_geocode_parcels g
  join public.tuktuk_company_route_plan_parcels p on p.plan_id=p_plan and p.parcel_id=g.parcel_id
  join public.tuktuk_company_route_stops s on s.route_id=p_route and s.parcel_id=g.parcel_id
  where g.plan_id=p_plan and g.batch_id=p_batch and not (g.parcel_id=any(chosen))
  order by p.window_end,((g.lat-lat0)^2+(g.lon-lon0)^2*0.85),g.parcel_id limit 1;
  exit when not found;
  chosen:=array_append(chosen,step.parcel_id); lat0:=step.lat;lon0:=step.lon;
 end loop;
 if cardinality(chosen)<>n then raise exception 'INCOMPLETE_ROUTE_GEOMETRY' using errcode='22023';end if;
 return chosen;
end $$;

-- Service-only route points for the provider request. Server supplies exact route IDs and sequence.
create function public.service_tuktuk_company_route_bundle(p_actor uuid,p_company uuid,p_order uuid,p_plan uuid,p_batch uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare o public.tuktuk_company_orders%rowtype; b app_private.tuktuk_company_geocode_batches%rowtype;
begin
 o:=app_private.tuktuk_company_route_actor_lock(p_actor,p_company,p_order);
 select * into b from app_private.tuktuk_company_geocode_batches where id=p_batch and company_id=o.company_id and project_id=o.project_id and order_id=o.id and plan_id=p_plan and actor_user_id=p_actor;
 if not found or b.expires_at<=clock_timestamp() then raise exception 'GEOCODE_BATCH_EXPIRED_OR_FORBIDDEN' using errcode='22023';end if;
 return jsonb_build_object('pickup',jsonb_build_object('lat',b.pickup_lat,'lon',b.pickup_lon),'batch_id',b.id,'expires_at',b.expires_at,
 'routes',(select jsonb_agg(jsonb_build_object('route_id',r.id,'vehicle_type',r.vehicle_type,'stops',
   (select jsonb_agg(jsonb_build_object('parcel_id',g.parcel_id,'lat',g.lat,'lon',g.lon) order by z.ordinality)
    from unnest(app_private.tuktuk_company_compute_route_order(p_plan,p_batch,r.id)) with ordinality z(parcel_id,ordinality)
    join app_private.tuktuk_company_geocode_parcels g on g.batch_id=b.id and g.parcel_id=z.parcel_id)) order by r.ordinal)
   from public.tuktuk_company_routes r where r.order_id=o.id));
end $$;

-- Validate trusted provider legs, exact computed order, windows, and conservative physical capacity.
-- The capacity reference is an existing fleet vehicle with matching category/cargo service; no assignment
-- or availability reservation. Future dispatch must independently revalidate actual assigned vehicle and driver.
create function public.service_tuktuk_company_record_route_proof(p_actor uuid,p_company uuid,p_order uuid,p_plan uuid,p_batch uuid,p_results jsonb)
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
 if not found or b.expires_at<=stamp or p.depart_at<=stamp or exists(select 1 from app_private.tuktuk_company_quote_acceptances where order_id=o.id) then raise exception 'GEOCODE_BATCH_EXPIRED_OR_FORBIDDEN' using errcode='22023';end if;
 if exists(select 1 from app_private.tuktuk_company_route_proofs where batch_id=b.id) then raise exception 'ROUTE_PROOF_ALREADY_RECORDED' using errcode='55000';end if;
 if jsonb_typeof(p_results) is distinct from 'array' or pg_column_size(p_results)>8000000 then raise exception 'INVALID_PROVIDER_ROUTES' using errcode='22023';end if;
 if jsonb_array_length(p_results) not between 1 and 500 or jsonb_array_length(p_results)<>(select count(*) from public.tuktuk_company_routes where order_id=o.id) then
  raise exception 'INCOMPLETE_PROVIDER_ROUTES' using errcode='22023';end if;
 insert into app_private.tuktuk_company_route_proofs(company_id,project_id,order_id,plan_id,batch_id,actor_user_id,provider,algorithm,created_at,expires_at)
 values(o.company_id,o.project_id,o.id,p.id,b.id,p_actor,'mapbox','deadline-nearest-v1',stamp,least(b.expires_at,p.depart_at,stamp+interval '15 minutes')) returning id into id_proof;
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
   -- Each point from the server's Mapbox geometry is bounded to Cuba; snaps at endpoints within roughly 300 m.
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

-- Service-only future dispatch gate, no dispatch performed. No caller-supplied proof data.
create function public.service_tuktuk_company_require_route_proof(p_actor uuid,p_company uuid,p_order uuid,p_plan uuid,p_proof uuid) returns boolean
language plpgsql security definer set search_path='' as $$
declare o public.tuktuk_company_orders%rowtype; p app_private.tuktuk_company_route_proofs%rowtype;
begin
 o:=app_private.tuktuk_company_route_actor_lock(p_actor,p_company,p_order);
 select * into p from app_private.tuktuk_company_route_proofs where id=p_proof and company_id=o.company_id and project_id=o.project_id and order_id=o.id and plan_id=p_plan and actor_user_id=p_actor;
 if not found or p.expires_at<=clock_timestamp() then raise exception 'ROUTE_PROOF_EXPIRED_OR_FORBIDDEN' using errcode='22023';end if;
 if (select count(*) from app_private.tuktuk_company_route_proof_routes where proof_id=p.id)<>(select count(*) from public.tuktuk_company_routes where order_id=o.id)
   or (select count(*) from app_private.tuktuk_company_route_proof_stops where proof_id=p.id)<>(select count(*) from public.tuktuk_company_parcels where order_id=o.id) then
   raise exception 'ROUTE_PROOF_INCOMPLETE' using errcode='22023';end if;
 return true;
end $$;

-- Member reads only its own sanitized route proof (not provider token, private capacity vehicle ID, driver or financial terms).
create function app_private.tuktuk_company_route_proof_view(p_company uuid,p_order uuid,p_plan uuid,p_proof uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare o public.tuktuk_company_orders%rowtype; p app_private.tuktuk_company_route_proofs%rowtype; b app_private.tuktuk_company_geocode_batches%rowtype;
 actor uuid:=app_private.tuktuk_company_actor();
begin
 o:=app_private.tuktuk_company_route_actor_lock(actor,p_company,p_order);
 select * into p from app_private.tuktuk_company_route_proofs where id=p_proof and company_id=o.company_id and project_id=o.project_id and order_id=o.id and plan_id=p_plan and actor_user_id=actor;
 if not found then raise exception 'ROUTE_PROOF_FORBIDDEN' using errcode='42501';end if;
 select * into strict b from app_private.tuktuk_company_geocode_batches where id=p.batch_id;
 return jsonb_build_object('proof_id',p.id,'order_id',o.id,'plan_id',p.plan_id,'created_at',p.created_at,'expires_at',p.expires_at,'fresh',p.expires_at>clock_timestamp(),
 'pickup',jsonb_build_object('lat',b.pickup_lat,'lon',b.pickup_lon,'label',b.pickup_label),
 'routes',(select coalesce(jsonb_agg(jsonb_build_object('route_id',r.route_id,'category_code',r.category_code,
   'distance_m',r.distance_m,'driving_seconds',r.driving_seconds,'completion_at',r.completion_at,'geometry',r.geometry,
   'load_weight_g',r.load_weight_g,'load_volume_mm3',r.load_volume_mm3,
   'stops',(select jsonb_agg(jsonb_build_object('parcel_id',s.parcel_id,'ordinal',s.ordinal,'lat',g.lat,'lon',g.lon,'label',g.label,
     'arrival_at',s.arrival_at,'service_start',s.service_start,'completed_at',s.completed_at) order by s.ordinal)
     from app_private.tuktuk_company_route_proof_stops s join app_private.tuktuk_company_geocode_parcels g on g.batch_id=s.batch_id and g.parcel_id=s.parcel_id
     where s.proof_id=p.id and s.route_id=r.route_id)) order by d.ordinal),'[]'::jsonb)
   from app_private.tuktuk_company_route_proof_routes r join public.tuktuk_company_routes d on d.id=r.route_id where r.proof_id=p.id));
end $$;
create function public.tuktuk_company_route_proof_view(p_company uuid,p_order uuid,p_plan uuid,p_proof uuid) returns jsonb
 language sql security invoker set search_path='' as $$select app_private.tuktuk_company_route_proof_view($1,$2,$3,$4)$$;

do $$declare f record;
begin
 for f in select p.oid::regprocedure as signature,p.proname from pg_proc p join pg_namespace n on n.oid=p.pronamespace
 where n.nspname in ('public','app_private') and p.proname in ('tuktuk_company_route_actor_lock','tuktuk_company_submit_route_plan','tuktuk_company_route_input',
 'tuktuk_company_valid_geocode','tuktuk_company_compute_route_order','tuktuk_company_route_proof_view','service_tuktuk_company_record_geocodes','service_tuktuk_company_route_bundle',
 'service_tuktuk_company_record_route_proof','service_tuktuk_company_require_route_proof')
 loop
  execute format('revoke all on function %s from public,anon,authenticated,service_role',f.signature);
  if f.proname in ('tuktuk_company_submit_route_plan','tuktuk_company_route_input','tuktuk_company_route_proof_view') then
    execute format('grant execute on function %s to authenticated',f.signature);
  elsif f.proname like 'service_tuktuk_company_%' then
    execute format('grant execute on function %s to service_role',f.signature);
  end if;
 end loop;
end $$;
commit;
