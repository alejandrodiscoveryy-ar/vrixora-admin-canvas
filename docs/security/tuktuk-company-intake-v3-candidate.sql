-- CANDIDATE ONLY: minimal persistent intake before route geometry/capacity or pricing.
-- Unknown weight/dimensions remain NULL. Manager estimates only missing measurements.
-- No callable grants, enabled company policy, pricing, job, wallet or notification.
begin;
create table app_private.tuktuk_company_intake_policy_v3(
 company_id uuid primary key references public.tuktuk_company_accounts(id),enabled boolean not null default false
);
create table app_private.tuktuk_company_intakes_v3(
 id uuid primary key default gen_random_uuid(),company_id uuid not null,project_id uuid not null,
 actor uuid not null,request_key uuid not null,payload_digest bytea not null check(octet_length(payload_digest)=32),
 created_at timestamptz not null default clock_timestamp(),unique(company_id,request_key),unique(company_id,project_id,id),
 foreign key(company_id,project_id) references public.tuktuk_company_accounts(id,project_id)
);
create index company_intake_queue_idx on app_private.tuktuk_company_intakes_v3(project_id,created_at desc,id desc);
create table app_private.tuktuk_company_intake_parcels_v3(
 intake_id uuid not null references app_private.tuktuk_company_intakes_v3(id),
 parcel_key text not null check(length(parcel_key) between 1 and 80),
 recipient_name text not null check(length(btrim(recipient_name)) between 1 and 120),
 address text not null check(length(btrim(address)) between 1 and 300),
 phone text not null check(phone ~ '^[+]?[0-9]{8,15}$'),
 alternate_phone text check(alternate_phone is null or alternate_phone ~ '^[+]?[0-9]{8,15}$'),
 reference text not null check(length(btrim(reference)) between 1 and 300),
 weight_g integer check(weight_g between 1 and 100000000), length_mm integer check(length_mm between 1 and 20000),
 width_mm integer check(width_mm between 1 and 20000),height_mm integer check(height_mm between 1 and 20000),
 window_from time,window_until time,primary key(intake_id,parcel_key),
 check((window_from is null and window_until is null) or (window_from is not null and window_until is not null and window_until>window_from))
);
create table app_private.tuktuk_company_intake_reviews_v3(
 intake_id uuid primary key references app_private.tuktuk_company_intakes_v3(id),reviewed_by uuid not null,
 request_key uuid not null,payload_digest bytea not null,reviewed_at timestamptz not null default clock_timestamp(),unique(reviewed_by,request_key)
);
create table app_private.tuktuk_company_intake_loads_v3(
 intake_id uuid not null references app_private.tuktuk_company_intake_reviews_v3(intake_id),parcel_key text not null,
 weight_g integer not null check(weight_g between 1 and 100000000),length_mm integer not null check(length_mm between 1 and 20000),
 width_mm integer not null check(width_mm between 1 and 20000),height_mm integer not null check(height_mm between 1 and 20000),
 weight_manual boolean not null,length_manual boolean not null,width_manual boolean not null,height_manual boolean not null,
 primary key(intake_id,parcel_key),foreign key(intake_id,parcel_key) references app_private.tuktuk_company_intake_parcels_v3(intake_id,parcel_key)
);
create table app_private.tuktuk_company_intake_plans_v3(
 intake_id uuid primary key references app_private.tuktuk_company_intake_reviews_v3(intake_id),
 id uuid not null unique default gen_random_uuid(),prepared_by uuid not null,request_key uuid not null,digest bytea not null,
 pickup_address text not null check(length(btrim(pickup_address)) between 1 and 160),depart_at timestamptz not null,
 routes jsonb not null,order_key uuid not null unique default gen_random_uuid(),plan_key uuid not null unique default gen_random_uuid(),
 prepared_at timestamptz not null default clock_timestamp(),unique(prepared_by,request_key)
);
create table app_private.tuktuk_company_intake_materializations_v3(
 intake_id uuid primary key references app_private.tuktuk_company_intake_plans_v3(intake_id),
 order_id uuid not null unique references public.tuktuk_company_orders(id),plan_id uuid not null unique references public.tuktuk_company_route_plans(id),
 actor uuid not null,request_key uuid not null,created_at timestamptz not null default clock_timestamp(),unique(actor,request_key)
);
do $$declare t regclass;begin
 foreach t in array array['app_private.tuktuk_company_intake_policy_v3','app_private.tuktuk_company_intakes_v3','app_private.tuktuk_company_intake_parcels_v3','app_private.tuktuk_company_intake_reviews_v3','app_private.tuktuk_company_intake_loads_v3','app_private.tuktuk_company_intake_plans_v3','app_private.tuktuk_company_intake_materializations_v3']::regclass[] loop
 execute format('alter table %s enable row level security',t);execute format('revoke all on %s from public,anon,authenticated,service_role',t);
 if t<>'app_private.tuktuk_company_intake_policy_v3'::regclass then execute format('create trigger company_intake_immutable before update or delete on %s for each row execute function app_private.tuktuk_company_immutable_order_row()',t);end if;
 end loop;
end $$;
create function app_private.tuktuk_company_intake_member_v3(p_company uuid,p_project uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select app_private.tuktuk_company_member(p_company,p_project)
 and exists(select 1 from public.tuktuk_company_accounts c join app_private.tuktuk_company_intake_policy_v3 p on p.company_id=c.id and p.enabled where c.id=p_company and c.project_id=p_project and c.active)
$$;
create function app_private.tuktuk_company_intake_measure_v3(d jsonb,k text,m integer)
returns integer language plpgsql immutable set search_path='' as $$
declare v jsonb:=d->k;
begin
 if v is null or v='null'::jsonb then return null;end if;
 if jsonb_typeof(v)<>'number' or (d->>k)!~'^[0-9]{1,9}$' or (d->>k)::numeric not between 1 and m then raise exception 'INTAKE_INVALID_MEASUREMENT' using errcode='22023';end if;
 return (d->>k)::integer;
end $$;
create function app_private.tuktuk_company_submit_intake_v3(p_company uuid,p_key uuid,p_deliveries jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype;i app_private.tuktuk_company_intakes_v3%rowtype;
 actor uuid:=app_private.tuktuk_company_actor();d jsonb;dg bytea;phone text;alt text;wf time;wu time;
begin
 if actor is null or p_key is null or jsonb_typeof(p_deliveries) is distinct from 'array' or pg_column_size(p_deliveries)>1000000 or jsonb_array_length(p_deliveries) not between 1 and 500 then raise exception 'INTAKE_INVALID' using errcode='22023';end if;
 select * into c from public.tuktuk_company_accounts where id=p_company and active for update;
 if not found or not app_private.tuktuk_company_intake_member_v3(c.id,c.project_id) then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 dg:=sha256(convert_to(p_deliveries::text,'UTF8'));
 select * into i from app_private.tuktuk_company_intakes_v3 where company_id=c.id and request_key=p_key;
 if found then if i.actor<>actor or i.payload_digest is distinct from dg then raise exception 'INTAKE_KEY_CONFLICT' using errcode='22023';end if;return i.id;end if;
 insert into app_private.tuktuk_company_intakes_v3(company_id,project_id,actor,request_key,payload_digest) values(c.id,c.project_id,actor,p_key,dg) returning * into i;
 for d in select value from jsonb_array_elements(p_deliveries) loop
  if jsonb_typeof(d)<>'object' or d-array['parcel_key','recipient_name','address','phone','alternate_phone','reference','weight_g','length_mm','width_mm','height_mm','window_from','window_until']::text[]<>'{}'::jsonb
  or not (d ?& array['parcel_key','recipient_name','address','phone','reference'])
  or jsonb_typeof(d->'parcel_key') is distinct from 'string' or length(btrim(d->>'parcel_key')) not between 1 and 80 or d->>'parcel_key'<>btrim(d->>'parcel_key')
  or jsonb_typeof(d->'recipient_name') is distinct from 'string' or length(btrim(d->>'recipient_name')) not between 1 and 120
  or jsonb_typeof(d->'address') is distinct from 'string' or length(btrim(d->>'address')) not between 1 and 300
  or jsonb_typeof(d->'reference') is distinct from 'string' or length(btrim(d->>'reference')) not between 1 and 300
  or jsonb_typeof(d->'phone') is distinct from 'string' or length(d->>'phone')>40
  or (d ? 'alternate_phone' and jsonb_typeof(d->'alternate_phone') not in ('string','null')) or length(coalesce(d->>'alternate_phone',''))>40
  then raise exception 'INTAKE_INVALID_CONTACT' using errcode='22023';end if;
  phone:=regexp_replace(btrim(d->>'phone'),'[[:space:]().-]','','g');alt:=nullif(regexp_replace(btrim(coalesce(d->>'alternate_phone','')),'[[:space:]().-]','','g'),'');
  if phone !~ '^[+]?[0-9]{8,15}$' or (alt is not null and alt !~ '^[+]?[0-9]{8,15}$') then raise exception 'INTAKE_INVALID_PHONE' using errcode='22023';end if;
  wf:=null;wu:=null;
  if nullif(d->>'window_from','') is not null or nullif(d->>'window_until','') is not null then
   if jsonb_typeof(d->'window_from') is distinct from 'string' or jsonb_typeof(d->'window_until') is distinct from 'string'
    or (d->>'window_from') !~ '^(0[0-9]|1[0-9]|2[0-3]):[0-5][0-9]$' or (d->>'window_until') !~ '^(0[0-9]|1[0-9]|2[0-3]):[0-5][0-9]$' then raise exception 'INTAKE_INVALID_WINDOW' using errcode='22023';end if;
   wf:=(d->>'window_from')::time;wu:=(d->>'window_until')::time;if wu<=wf then raise exception 'INTAKE_INVALID_WINDOW' using errcode='22023';end if;
  end if;
  insert into app_private.tuktuk_company_intake_parcels_v3 values(i.id,d->>'parcel_key',btrim(d->>'recipient_name'),btrim(d->>'address'),phone,alt,btrim(d->>'reference'),
   app_private.tuktuk_company_intake_measure_v3(d,'weight_g',100000000),app_private.tuktuk_company_intake_measure_v3(d,'length_mm',20000),app_private.tuktuk_company_intake_measure_v3(d,'width_mm',20000),app_private.tuktuk_company_intake_measure_v3(d,'height_mm',20000),wf,wu);
 end loop;
 return i.id;
end $$;
create function app_private.tuktuk_company_review_intake_load_v3(p_project uuid,p_intake uuid,p_key uuid,p_estimates jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare i app_private.tuktuk_company_intakes_v3%rowtype;old app_private.tuktuk_company_intake_reviews_v3%rowtype;
 d app_private.tuktuk_company_intake_parcels_v3%rowtype;e jsonb;actor uuid:=app_private.tuktuk_company_actor();dg bytea;
 w integer;l integer;wi integer;h integer;
begin
 if actor is null or p_key is null or not app_private.tuktuk_company_admin_inbox_operator(p_project) then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 if jsonb_typeof(p_estimates) is distinct from 'array' or jsonb_array_length(p_estimates)>500 or pg_column_size(p_estimates)>500000 then raise exception 'INTAKE_INVALID' using errcode='22023';end if;
 select * into i from app_private.tuktuk_company_intakes_v3 where id=p_intake and project_id=p_project for update;
 if not found then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 dg:=sha256(convert_to(p_estimates::text,'UTF8'));
 select * into old from app_private.tuktuk_company_intake_reviews_v3 where intake_id=i.id;
 if found then if old.reviewed_by<>actor or old.request_key<>p_key or old.payload_digest<>dg then raise exception 'INTAKE_ALREADY_REVIEWED' using errcode='22023';end if;return i.id;end if;
 if exists(select 1 from jsonb_array_elements(p_estimates) z where jsonb_typeof(z)<>'object' or z-array['parcel_key','weight_g','length_mm','width_mm','height_mm']::text[]<>'{}'::jsonb or jsonb_typeof(z->'parcel_key') is distinct from 'string' or not exists(select 1 from app_private.tuktuk_company_intake_parcels_v3 p where p.intake_id=i.id and p.parcel_key=z->>'parcel_key'))
 or (select count(distinct z->>'parcel_key') from jsonb_array_elements(p_estimates) z)<>jsonb_array_length(p_estimates) then raise exception 'INTAKE_INVALID_ESTIMATES' using errcode='22023';end if;
 insert into app_private.tuktuk_company_intake_reviews_v3(intake_id,reviewed_by,request_key,payload_digest) values(i.id,actor,p_key,dg);
 for d in select * from app_private.tuktuk_company_intake_parcels_v3 where intake_id=i.id order by parcel_key loop
  select value into e from jsonb_array_elements(p_estimates) where value->>'parcel_key'=d.parcel_key;
  w:=app_private.tuktuk_company_intake_measure_v3(coalesce(e,'{}'),'weight_g',100000000);
  l:=app_private.tuktuk_company_intake_measure_v3(coalesce(e,'{}'),'length_mm',20000);
  wi:=app_private.tuktuk_company_intake_measure_v3(coalesce(e,'{}'),'width_mm',20000);
  h:=app_private.tuktuk_company_intake_measure_v3(coalesce(e,'{}'),'height_mm',20000);
  if (d.weight_g is not null and w is not null and w<>d.weight_g) or (d.length_mm is not null and l is not null and l<>d.length_mm) or (d.width_mm is not null and wi is not null and wi<>d.width_mm) or (d.height_mm is not null and h is not null and h<>d.height_mm)
  or coalesce(d.weight_g,w) is null or coalesce(d.length_mm,l) is null or coalesce(d.width_mm,wi) is null or coalesce(d.height_mm,h) is null
  then raise exception 'INTAKE_ESTIMATE_REQUIRED_OR_CONFLICT' using errcode='22023';end if;
  insert into app_private.tuktuk_company_intake_loads_v3 values(i.id,d.parcel_key,coalesce(d.weight_g,w),coalesce(d.length_mm,l),coalesce(d.width_mm,wi),coalesce(d.height_mm,h),d.weight_g is null,d.length_mm is null,d.width_mm is null,d.height_mm is null);
 end loop;
 return i.id;
end $$;
create function app_private.tuktuk_company_prepare_intake_plan_v3(p_project uuid,p_intake uuid,p_key uuid,p_pickup text,p_depart timestamptz,p_routes jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare i app_private.tuktuk_company_intakes_v3%rowtype; old app_private.tuktuk_company_intake_plans_v3%rowtype; actor uuid:=app_private.tuktuk_company_actor();
 dg bytea;r jsonb;k jsonb;seen text[]:='{}';id_plan uuid;nk int;
begin
 if actor is null or p_key is null or not app_private.tuktuk_company_admin_inbox_operator(p_project) then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 if p_pickup is null or length(btrim(p_pickup)) not between 1 and 160 or p_depart is null or not isfinite(p_depart) or jsonb_typeof(p_routes) is distinct from 'array' or pg_column_size(p_routes)>1000000 or jsonb_array_length(p_routes) not between 1 and 20 then raise exception 'INTAKE_INVALID_PLAN' using errcode='22023';end if;
 select * into i from app_private.tuktuk_company_intakes_v3 where id=p_intake and project_id=p_project for update;
 if not found or not exists(select 1 from app_private.tuktuk_company_intake_reviews_v3 where intake_id=i.id) then raise exception 'INTAKE_REVIEW_REQUIRED' using errcode='42501';end if;
 dg:=sha256(convert_to(jsonb_build_array(btrim(p_pickup),extract(epoch from p_depart),p_routes)::text,'UTF8'));
 select * into old from app_private.tuktuk_company_intake_plans_v3 where intake_id=i.id;
 if found then if old.prepared_by<>actor or old.request_key<>p_key or old.digest<>dg then raise exception 'INTAKE_PLAN_CONFLICT' using errcode='22023';end if;return old.id;end if;
 if p_depart<clock_timestamp()+interval '2 minutes' or p_depart>clock_timestamp()+interval '90 days' then raise exception 'INTAKE_INVALID_DEPARTURE' using errcode='22023';end if;
 for r in select value from jsonb_array_elements(p_routes) loop
  if jsonb_typeof(r)<>'object' or r-array['vehicle_type','parcel_keys']::text[]<>'{}'::jsonb or coalesce(r->>'vehicle_type','') not in ('triciclo','moto','furgoneta','camion') or jsonb_typeof(r->'parcel_keys') is distinct from 'array' or jsonb_array_length(r->'parcel_keys')=0 then raise exception 'INTAKE_INVALID_ROUTE' using errcode='22023';end if;
  for k in select value from jsonb_array_elements(r->'parcel_keys') loop
   if jsonb_typeof(k)<>'string' or (k#>>'{}')=any(seen) or not exists(select 1 from app_private.tuktuk_company_intake_loads_v3 l where l.intake_id=i.id and l.parcel_key=k#>>'{}') then raise exception 'INTAKE_INVALID_ROUTE' using errcode='22023';end if;
   seen:=array_append(seen,k#>>'{}');
  end loop;
 end loop;
 select count(*) into nk from app_private.tuktuk_company_intake_parcels_v3 where intake_id=i.id;
 if cardinality(seen)<>nk then raise exception 'INTAKE_ROUTE_COVERAGE' using errcode='22023';end if;
 if exists(select 1 from app_private.tuktuk_company_intake_parcels_v3 d where d.intake_id=i.id and d.window_until is not null and (((p_depart at time zone 'America/Havana')::date+d.window_until) at time zone 'America/Havana')<=p_depart) then raise exception 'INTAKE_WINDOW_MISSED' using errcode='22023';end if;
 insert into app_private.tuktuk_company_intake_plans_v3(intake_id,prepared_by,request_key,digest,pickup_address,depart_at,routes) values(i.id,actor,p_key,dg,btrim(p_pickup),p_depart,p_routes) returning id into id_plan;
 return id_plan;
end $$;
-- Company explicitly continues the prepared route plan under its own verified actor, no impersonation.
-- This materializes draft order and exact route-plan data only; real provider proof, quote and assignment remain separate.
create function app_private.tuktuk_company_materialize_intake_v3(p_company uuid,p_intake uuid,p_plan uuid,p_key uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare i app_private.tuktuk_company_intakes_v3%rowtype;p app_private.tuktuk_company_intake_plans_v3%rowtype;
 old app_private.tuktuk_company_intake_materializations_v3%rowtype;v_actor uuid:=app_private.tuktuk_company_actor();
 parcels jsonb;measurements jsonb;o uuid;rp uuid;
begin
 if v_actor is null or p_key is null then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 select * into i from app_private.tuktuk_company_intakes_v3 where id=p_intake and company_id=p_company and actor=v_actor for update;
 if not found or not app_private.tuktuk_company_intake_member_v3(i.company_id,i.project_id) then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 select * into p from app_private.tuktuk_company_intake_plans_v3 where intake_id=i.id and id=p_plan;
 if not found then raise exception 'INTAKE_PLAN_REQUIRED' using errcode='42501';end if;
 select * into old from app_private.tuktuk_company_intake_materializations_v3 where intake_id=i.id;
 if found then if old.actor<>v_actor or old.request_key<>p_key then raise exception 'INTAKE_MATERIALIZATION_CONFLICT' using errcode='22023';end if;return jsonb_build_object('order_id',old.order_id,'plan_id',old.plan_id);end if;
 select jsonb_agg(jsonb_build_object('parcel_key',d.parcel_key,'recipient_name',d.recipient_name,'address',d.address,'phone',d.phone,'alternate_phone',d.alternate_phone,'reference',d.reference) order by d.parcel_key) into parcels from app_private.tuktuk_company_intake_parcels_v3 d where d.intake_id=i.id;
 o:=app_private.tuktuk_company_create_order(i.company_id,p.order_key,parcels,p.routes);
 select jsonb_agg(jsonb_build_object('parcel_id',op.id,'weight_g',l.weight_g,'length_mm',l.length_mm,'width_mm',l.width_mm,'height_mm',l.height_mm,
 'window_start',case when d.window_from is null then p.depart_at else (((p.depart_at at time zone 'America/Havana')::date+d.window_from) at time zone 'America/Havana') end,
 'window_end',case when d.window_until is null then p.depart_at+interval '24 hours' else (((p.depart_at at time zone 'America/Havana')::date+d.window_until) at time zone 'America/Havana') end) order by d.parcel_key) into measurements
 from app_private.tuktuk_company_intake_parcels_v3 d join app_private.tuktuk_company_intake_loads_v3 l on l.intake_id=d.intake_id and l.parcel_key=d.parcel_key join public.tuktuk_company_parcels op on op.order_id=o and op.parcel_key=d.parcel_key where d.intake_id=i.id;
 rp:=app_private.tuktuk_company_submit_route_plan(i.company_id,o,p.plan_key,p.pickup_address,p.depart_at,measurements);
 insert into app_private.tuktuk_company_intake_materializations_v3(intake_id,order_id,plan_id,actor,request_key) values(i.id,o,rp,v_actor,p_key);
 return jsonb_build_object('order_id',o,'plan_id',rp);
end $$;
create function app_private.tuktuk_company_admin_intakes_v3(p_project uuid,p_limit integer default 25)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not app_private.tuktuk_company_manager(p_project) then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 if p_limit is null or p_limit not between 1 and 50 then raise exception 'INTAKE_INVALID_LIMIT' using errcode='22023';end if;
 return (select coalesce(jsonb_agg(jsonb_build_object('intake_id',i.id,'company_name',c.name,'created_at',i.created_at,'deliveries',stats.n,'unmeasured',case when r.intake_id is null then stats.m else 0 end,'originally_unmeasured',stats.m,'state',case when m.intake_id is not null then 'order_materialized' when p.intake_id is not null then 'plan_prepared' when r.intake_id is not null then 'measurements_reviewed' else 'pending_load_review' end) order by i.created_at desc),'[]'::jsonb)
 from (select * from app_private.tuktuk_company_intakes_v3 where project_id=p_project order by created_at desc limit p_limit)i join public.tuktuk_company_accounts c on c.id=i.company_id
 cross join lateral(select count(*) n,count(*) filter(where weight_g is null or length_mm is null or width_mm is null or height_mm is null) m from app_private.tuktuk_company_intake_parcels_v3 d where d.intake_id=i.id)stats
 left join app_private.tuktuk_company_intake_reviews_v3 r on r.intake_id=i.id left join app_private.tuktuk_company_intake_plans_v3 p on p.intake_id=i.id left join app_private.tuktuk_company_intake_materializations_v3 m on m.intake_id=i.id);
end $$;
create function app_private.tuktuk_company_admin_intake_details_v3(p_project uuid,p_intake uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not app_private.tuktuk_company_manager(p_project) or not exists(select 1 from app_private.tuktuk_company_intakes_v3 where id=p_intake and project_id=p_project) then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 return (select coalesce(jsonb_agg(jsonb_build_object('parcel_key',d.parcel_key,'recipient_name',d.recipient_name,'phone',d.phone,'alternate_phone',d.alternate_phone,'address',d.address,'reference',d.reference,'weight_g',d.weight_g,'length_mm',d.length_mm,'width_mm',d.width_mm,'height_mm',d.height_mm,'window_from',d.window_from,'window_until',d.window_until,'reviewed_load',to_jsonb(l)-'intake_id'-'parcel_key') order by d.parcel_key),'[]'::jsonb) from app_private.tuktuk_company_intake_parcels_v3 d left join app_private.tuktuk_company_intake_loads_v3 l on l.intake_id=d.intake_id and l.parcel_key=d.parcel_key where d.intake_id=p_intake);
end $$;
-- Requests and contact details are private. No public wrappers yet and no client grants.
revoke all on function app_private.tuktuk_company_intake_member_v3(uuid,uuid),app_private.tuktuk_company_intake_measure_v3(jsonb,text,integer),app_private.tuktuk_company_submit_intake_v3(uuid,uuid,jsonb),app_private.tuktuk_company_review_intake_load_v3(uuid,uuid,uuid,jsonb),app_private.tuktuk_company_prepare_intake_plan_v3(uuid,uuid,uuid,text,timestamptz,jsonb),app_private.tuktuk_company_materialize_intake_v3(uuid,uuid,uuid,uuid),app_private.tuktuk_company_admin_intakes_v3(uuid,integer),app_private.tuktuk_company_admin_intake_details_v3(uuid,uuid) from public,anon,authenticated,service_role;
commit;
