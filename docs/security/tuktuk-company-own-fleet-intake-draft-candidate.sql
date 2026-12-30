-- SOURCE-ONLY after own-fleet foundation. No real migration, RPC grants, fleet
-- assignment, quote, wallet, job, GPS, route proof or activation.
begin;
create table app_private.tuktuk_own_fleet_batches_v1(
 id uuid primary key default gen_random_uuid(),org_id uuid not null,project_id uuid not null,
 submitted_by uuid not null references auth.users(id),request_key uuid not null,
 payload_digest bytea not null check(octet_length(payload_digest)=32),created_at timestamptz not null default clock_timestamp(),
 unique(id,org_id,project_id),unique(org_id,request_key),
 foreign key(org_id,project_id) references app_private.tuktuk_logistics_orgs_v1(id,project_id)
);
create index own_fleet_batches_org_v1 on app_private.tuktuk_own_fleet_batches_v1(org_id,project_id,created_at desc,id desc);
create table app_private.tuktuk_own_fleet_parcels_v1(
 batch_id uuid not null,org_id uuid not null,project_id uuid not null,parcel_key text not null check(length(parcel_key) between 1 and 80),
 recipient_name text not null check(length(btrim(recipient_name)) between 1 and 120),
 address text not null check(length(btrim(address)) between 1 and 300),
 phone text not null check(phone ~ '^[+]?[0-9]{8,15}$'),
 alternate_phone text check(alternate_phone is null or alternate_phone ~ '^[+]?[0-9]{8,15}$'),
 reference text not null check(length(btrim(reference)) between 1 and 300),
 weight_g integer check(weight_g between 1 and 100000000),length_mm integer check(length_mm between 1 and 20000),
 width_mm integer check(width_mm between 1 and 20000),height_mm integer check(height_mm between 1 and 20000),
 window_from time,window_until time,primary key(batch_id,parcel_key),unique(batch_id,org_id,project_id,parcel_key),
 foreign key(batch_id,org_id,project_id) references app_private.tuktuk_own_fleet_batches_v1(id,org_id,project_id),
 check((window_from is null and window_until is null) or (window_from is not null and window_until is not null and window_until>window_from))
);
-- Draft revisions are immutable and never pretend to be an approved/verified route.
create table app_private.tuktuk_own_fleet_draft_revisions_v1(
 id uuid primary key default gen_random_uuid(),batch_id uuid not null,org_id uuid not null,project_id uuid not null,
 revision integer not null check(revision>=1),parent_id uuid,request_key uuid not null,
 payload_digest bytea not null check(octet_length(payload_digest)=32),created_by uuid not null references auth.users(id),
 pickup text not null check(length(btrim(pickup)) between 1 and 300),
 depart_local timestamp without time zone,created_at timestamptz not null default clock_timestamp(),
 unique(batch_id,revision),unique(batch_id,request_key),unique(id,batch_id,org_id,project_id),
 foreign key(batch_id,org_id,project_id) references app_private.tuktuk_own_fleet_batches_v1(id,org_id,project_id),
 foreign key(parent_id,batch_id,org_id,project_id) references app_private.tuktuk_own_fleet_draft_revisions_v1(id,batch_id,org_id,project_id),
 check((revision=1 and parent_id is null) or (revision>1 and parent_id is not null))
);
create table app_private.tuktuk_own_fleet_draft_routes_v1(
 revision_id uuid not null,batch_id uuid not null,org_id uuid not null,project_id uuid not null,
 ordinal integer not null check(ordinal between 1 and 50),category text not null check(category in ('moto','bicitaxi','triciclo','auto','furgoneta','camion','otro')),
 vehicle_id uuid,
 primary key(revision_id,ordinal),unique(revision_id,batch_id,org_id,project_id,ordinal),
 foreign key(revision_id,batch_id,org_id,project_id) references app_private.tuktuk_own_fleet_draft_revisions_v1(id,batch_id,org_id,project_id),
 foreign key(vehicle_id,org_id,project_id) references app_private.tuktuk_own_fleet_vehicles_v1(id,org_id,project_id),
 unique(revision_id,vehicle_id)
);
create index own_fleet_draft_vehicle_ref_v1 on app_private.tuktuk_own_fleet_draft_routes_v1(vehicle_id,org_id,project_id) where vehicle_id is not null;
create table app_private.tuktuk_own_fleet_draft_stops_v1(
 revision_id uuid not null,batch_id uuid not null,org_id uuid not null,project_id uuid not null,route_ordinal integer not null,
 stop_ordinal integer not null check(stop_ordinal between 1 and 500),parcel_key text not null,
 primary key(revision_id,parcel_key),unique(revision_id,route_ordinal,stop_ordinal),
 foreign key(revision_id,batch_id,org_id,project_id,route_ordinal) references app_private.tuktuk_own_fleet_draft_routes_v1(revision_id,batch_id,org_id,project_id,ordinal),
 foreign key(batch_id,org_id,project_id,parcel_key) references app_private.tuktuk_own_fleet_parcels_v1(batch_id,org_id,project_id,parcel_key)
);
-- Avoid unsigned replacements and deletion of accepted snapshots; a separate audited
-- revision workflow will accommodate eventual real delivery changes.
create function app_private.tuktuk_own_fleet_immutable_v1() returns trigger language plpgsql security invoker set search_path='' as $$
begin raise exception 'OWN_FLEET_IMMUTABLE_SNAPSHOT' using errcode='55000';end $$;
revoke all on function app_private.tuktuk_own_fleet_immutable_v1() from public,anon,authenticated,service_role;
do $$declare t regclass;begin
 foreach t in array array['app_private.tuktuk_own_fleet_batches_v1','app_private.tuktuk_own_fleet_parcels_v1','app_private.tuktuk_own_fleet_draft_revisions_v1','app_private.tuktuk_own_fleet_draft_routes_v1','app_private.tuktuk_own_fleet_draft_stops_v1']::regclass[] loop
 execute format('alter table %s enable row level security',t);
 execute format('revoke all on %s from public,anon,authenticated,service_role',t);
 execute format('create trigger own_fleet_snapshot_immutable before update or delete on %s for each row execute function app_private.tuktuk_own_fleet_immutable_v1()',t);
 end loop;
end $$;
create function app_private.tuktuk_own_fleet_planner_v1(p_project uuid,p_org uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select coalesce(app_private.tuktuk_own_fleet_context_v1(p_project,p_org)->>'role' in ('manager','dispatcher'),false)
$$;
-- Same strict payload fields and shared measurement validator as existing transport
-- intake, but separate tenant persistence and no transport contract/pipeline access.
create function app_private.tuktuk_own_fleet_submit_batch_v1(p_project uuid,p_org uuid,p_key uuid,p_deliveries jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare actor uuid:=app_private.tuktuk_company_actor(); b app_private.tuktuk_own_fleet_batches_v1%rowtype;
 d jsonb; dg bytea; phone text; alt text; wf time; wu time;
begin
 if not app_private.tuktuk_own_fleet_planner_v1(p_project,p_org) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 if p_key is null or jsonb_typeof(p_deliveries) is distinct from 'array' or pg_column_size(p_deliveries)>1000000 then raise exception 'OWN_FLEET_BATCH_INVALID' using errcode='22023';end if;
 if jsonb_array_length(p_deliveries) not between 1 and 500 then raise exception 'OWN_FLEET_BATCH_INVALID' using errcode='22023';end if;
 -- One lock order across organization preparation and intake, then re-check scope.
 perform 1 from app_private.tuktuk_logistics_orgs_v1 where id=p_org and project_id=p_project and active for update;
 if not found or not app_private.tuktuk_own_fleet_planner_v1(p_project,p_org) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 dg:=sha256(convert_to(p_deliveries::text,'UTF8'));
 select * into b from app_private.tuktuk_own_fleet_batches_v1 where org_id=p_org and project_id=p_project and request_key=p_key;
 if found then
  if b.submitted_by<>actor or b.payload_digest is distinct from dg then raise exception 'OWN_FLEET_BATCH_KEY_CONFLICT' using errcode='22023';end if;
  return b.id;
 end if;
 insert into app_private.tuktuk_own_fleet_batches_v1(org_id,project_id,submitted_by,request_key,payload_digest) values(p_org,p_project,actor,p_key,dg) returning * into b;
 for d in select value from jsonb_array_elements(p_deliveries) loop
  if jsonb_typeof(d)<>'object' or d-array['parcel_key','recipient_name','address','phone','alternate_phone','reference','weight_g','length_mm','width_mm','height_mm','window_from','window_until']::text[]<>'{}'::jsonb
  or not (d ?& array['parcel_key','recipient_name','address','phone','reference'])
  or jsonb_typeof(d->'parcel_key') is distinct from 'string' or length(btrim(d->>'parcel_key')) not between 1 and 80 or d->>'parcel_key'<>btrim(d->>'parcel_key')
  or jsonb_typeof(d->'recipient_name') is distinct from 'string' or length(btrim(d->>'recipient_name')) not between 1 and 120
  or jsonb_typeof(d->'address') is distinct from 'string' or length(btrim(d->>'address')) not between 1 and 300
  or jsonb_typeof(d->'reference') is distinct from 'string' or length(btrim(d->>'reference')) not between 1 and 300
  or jsonb_typeof(d->'phone') is distinct from 'string' or length(d->>'phone')>40
  or (d ? 'alternate_phone' and jsonb_typeof(d->'alternate_phone') not in ('string','null')) or length(coalesce(d->>'alternate_phone',''))>40
  then raise exception 'OWN_FLEET_INVALID_CONTACT' using errcode='22023';end if;
  phone:=regexp_replace(btrim(d->>'phone'),'[[:space:]().-]','','g');
  alt:=nullif(regexp_replace(btrim(coalesce(d->>'alternate_phone','')),'[[:space:]().-]','','g'),'');
  if phone !~ '^[+]?[0-9]{8,15}$' or (alt is not null and alt !~ '^[+]?[0-9]{8,15}$') then raise exception 'OWN_FLEET_INVALID_PHONE' using errcode='22023';end if;
  wf:=null;wu:=null;
  if nullif(d->>'window_from','') is not null or nullif(d->>'window_until','') is not null then
   if jsonb_typeof(d->'window_from') is distinct from 'string' or jsonb_typeof(d->'window_until') is distinct from 'string' or
    (d->>'window_from') !~ '^(0[0-9]|1[0-9]|2[0-3]):[0-5][0-9]$' or (d->>'window_until') !~ '^(0[0-9]|1[0-9]|2[0-3]):[0-5][0-9]$'
   then raise exception 'OWN_FLEET_INVALID_WINDOW' using errcode='22023';end if;
   wf:=(d->>'window_from')::time;wu:=(d->>'window_until')::time;if wu<=wf then raise exception 'OWN_FLEET_INVALID_WINDOW' using errcode='22023';end if;
  end if;
  insert into app_private.tuktuk_own_fleet_parcels_v1 values(b.id,p_org,p_project,d->>'parcel_key',btrim(d->>'recipient_name'),btrim(d->>'address'),phone,alt,btrim(d->>'reference'),
  app_private.tuktuk_company_intake_measure_v3(d,'weight_g',100000000),app_private.tuktuk_company_intake_measure_v3(d,'length_mm',20000),
  app_private.tuktuk_company_intake_measure_v3(d,'width_mm',20000),app_private.tuktuk_company_intake_measure_v3(d,'height_mm',20000),wf,wu);
 end loop;
 return b.id;
end $$;

-- Strict own-fleet draft: exactly one inclusion of every batch parcel, unique optional
-- company vehicle in this revision, immutable revision chain and idempotent retry.
-- Draft estimate/selection is not an occupancy or assignment. No price, GPS or geometry
-- is trusted or persisted as verified; the server proof path will be independent.
create function app_private.tuktuk_own_fleet_save_draft_v1(p_project uuid,p_org uuid,p_batch uuid,p_expected uuid,p_key uuid,
 p_pickup text,p_depart_local timestamp without time zone,p_routes jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare actor uuid:=app_private.tuktuk_company_actor(); b app_private.tuktuk_own_fleet_batches_v1%rowtype;
 draft app_private.tuktuk_own_fleet_draft_revisions_v1%rowtype; prior app_private.tuktuk_own_fleet_draft_revisions_v1%rowtype;
 item jsonb;k jsonb;dg bytea;vehicle uuid;route_category text;route_n integer:=0;stop_n integer;expected_count integer;actual_count integer:=0;
begin
 if not app_private.tuktuk_own_fleet_planner_v1(p_project,p_org) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 if p_key is null or p_pickup is null or length(btrim(p_pickup)) not between 1 and 300 or jsonb_typeof(p_routes) is distinct from 'array' or pg_column_size(p_routes)>250000 or (p_depart_local is not null and not isfinite(p_depart_local))
 then raise exception 'OWN_FLEET_DRAFT_INVALID' using errcode='22023';end if;
 if jsonb_array_length(p_routes) not between 1 and 50 then raise exception 'OWN_FLEET_DRAFT_INVALID' using errcode='22023';end if;
 perform 1 from app_private.tuktuk_logistics_orgs_v1 where id=p_org and project_id=p_project and active for update;
 if not found or not app_private.tuktuk_own_fleet_planner_v1(p_project,p_org) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 select * into b from app_private.tuktuk_own_fleet_batches_v1 where id=p_batch and org_id=p_org and project_id=p_project for update;
 if not found then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 dg:=sha256(convert_to(jsonb_build_object('expected',p_expected,'pickup',btrim(p_pickup),'depart_local',p_depart_local,'routes',p_routes)::text,'UTF8'));
 select * into draft from app_private.tuktuk_own_fleet_draft_revisions_v1 where batch_id=p_batch and org_id=p_org and project_id=p_project and request_key=p_key;
 if found then
  if draft.created_by<>actor or draft.payload_digest is distinct from dg then raise exception 'OWN_FLEET_DRAFT_KEY_CONFLICT' using errcode='22023';end if;
  return draft.id;
 end if;
 select * into prior from app_private.tuktuk_own_fleet_draft_revisions_v1 where batch_id=p_batch and org_id=p_org and project_id=p_project order by revision desc limit 1;
 if prior.id is distinct from p_expected then raise exception 'OWN_FLEET_DRAFT_STALE' using errcode='40001';end if;
 select count(*) into expected_count from app_private.tuktuk_own_fleet_parcels_v1 where batch_id=p_batch and org_id=p_org and project_id=p_project;
 insert into app_private.tuktuk_own_fleet_draft_revisions_v1(batch_id,org_id,project_id,revision,parent_id,request_key,payload_digest,created_by,pickup,depart_local)
 values(p_batch,p_org,p_project,coalesce(prior.revision,0)+1,prior.id,p_key,dg,actor,btrim(p_pickup),p_depart_local) returning * into draft;
 for item in select value from jsonb_array_elements(p_routes) loop
  if jsonb_typeof(item)<>'object' or item-array['category','vehicle_id','parcel_keys']::text[]<>'{}'::jsonb
   or jsonb_typeof(item->'category') is distinct from 'string' or item->>'category' not in ('moto','bicitaxi','triciclo','auto','furgoneta','camion','otro')
   or jsonb_typeof(item->'parcel_keys') is distinct from 'array' or (item ? 'vehicle_id' and jsonb_typeof(item->'vehicle_id') not in ('string','null'))
  then raise exception 'OWN_FLEET_DRAFT_ROUTE_INVALID' using errcode='22023';end if;
  if jsonb_array_length(item->'parcel_keys') not between 1 and 500 then raise exception 'OWN_FLEET_DRAFT_ROUTE_INVALID' using errcode='22023';end if;
  route_n:=route_n+1;stop_n:=0;vehicle:=null;route_category:=item->>'category';
  if nullif(item->>'vehicle_id','') is not null then
   if (item->>'vehicle_id') !~* '^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$' then raise exception 'OWN_FLEET_DRAFT_VEHICLE_INVALID' using errcode='22023';end if;
   vehicle:=(item->>'vehicle_id')::uuid;
   if not exists(select 1 from app_private.tuktuk_own_fleet_vehicles_v1 v where v.id=vehicle and v.org_id=p_org and v.project_id=p_project and v.category=route_category and v.status='active')
   then raise exception 'OWN_FLEET_DRAFT_VEHICLE_INVALID' using errcode='22023';end if;
  end if;
  insert into app_private.tuktuk_own_fleet_draft_routes_v1 values(draft.id,p_batch,p_org,p_project,route_n,route_category,vehicle);
  for k in select value from jsonb_array_elements(item->'parcel_keys') loop
   if jsonb_typeof(k)<>'string' or not exists(select 1 from app_private.tuktuk_own_fleet_parcels_v1 d where d.batch_id=p_batch and d.org_id=p_org and d.project_id=p_project and d.parcel_key=(k#>>'{}'))
   then raise exception 'OWN_FLEET_DRAFT_PARCEL_INVALID' using errcode='22023';end if;
   stop_n:=stop_n+1;actual_count:=actual_count+1;
   insert into app_private.tuktuk_own_fleet_draft_stops_v1 values(draft.id,p_batch,p_org,p_project,route_n,stop_n,k#>>'{}');
  end loop;
 end loop;
 if actual_count<>expected_count then raise exception 'OWN_FLEET_DRAFT_INCOMPLETE' using errcode='22023';end if;
 return draft.id;
end $$;

-- Read only tenant-scoped summaries/details. Driver cannot read any unassigned intake.
create function app_private.tuktuk_own_fleet_list_batches_v1(p_project uuid,p_org uuid,p_limit integer default 25)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare r jsonb;begin
 if not app_private.tuktuk_own_fleet_planner_v1(p_project,p_org) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 if p_limit is null or p_limit not between 1 and 50 then raise exception 'OWN_FLEET_LIMIT' using errcode='22023';end if;
 select coalesce(jsonb_agg(to_jsonb(v) order by v.created_at desc,v.id desc),'[]'::jsonb) into r from (
  select b.id,b.created_at,(select count(*) from app_private.tuktuk_own_fleet_parcels_v1 d where d.batch_id=b.id and d.org_id=p_org and d.project_id=p_project) as deliveries,
   (select count(*) from app_private.tuktuk_own_fleet_parcels_v1 d where d.batch_id=b.id and d.org_id=p_org and d.project_id=p_project and (d.weight_g is null or d.length_mm is null or d.width_mm is null or d.height_mm is null)) as unknown_load,
   (select v.id from app_private.tuktuk_own_fleet_draft_revisions_v1 v where v.batch_id=b.id and v.org_id=p_org and v.project_id=p_project order by v.revision desc limit 1) as latest_draft_id
  from app_private.tuktuk_own_fleet_batches_v1 b where b.org_id=p_org and b.project_id=p_project order by b.created_at desc,b.id desc limit p_limit
 )v;return r;
end $$;
create function app_private.tuktuk_own_fleet_batch_details_v1(p_project uuid,p_org uuid,p_batch uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare r jsonb;begin
 if not app_private.tuktuk_own_fleet_planner_v1(p_project,p_org) or not exists(select 1 from app_private.tuktuk_own_fleet_batches_v1 where id=p_batch and org_id=p_org and project_id=p_project)
 then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 select coalesce(jsonb_agg(to_jsonb(v) order by v.parcel_key),'[]'::jsonb) into r from (
  select parcel_key,recipient_name,address,phone,alternate_phone,reference,weight_g,length_mm,width_mm,height_mm,window_from,window_until
  from app_private.tuktuk_own_fleet_parcels_v1 where batch_id=p_batch and org_id=p_org and project_id=p_project
 )v;return r;
end $$;
create function app_private.tuktuk_own_fleet_latest_draft_v1(p_project uuid,p_org uuid,p_batch uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare d app_private.tuktuk_own_fleet_draft_revisions_v1%rowtype; routes jsonb;begin
 if not app_private.tuktuk_own_fleet_planner_v1(p_project,p_org) or not exists(select 1 from app_private.tuktuk_own_fleet_batches_v1 where id=p_batch and org_id=p_org and project_id=p_project)
 then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 select * into d from app_private.tuktuk_own_fleet_draft_revisions_v1 where batch_id=p_batch and org_id=p_org and project_id=p_project order by revision desc limit 1;
 if not found then return null;end if;
 select jsonb_agg(jsonb_build_object('ordinal',r.ordinal,'category',r.category,'vehicle_id',r.vehicle_id,'parcel_keys',
  (select jsonb_agg(s.parcel_key order by s.stop_ordinal) from app_private.tuktuk_own_fleet_draft_stops_v1 s where s.revision_id=d.id and s.route_ordinal=r.ordinal and s.batch_id=p_batch and s.org_id=p_org and s.project_id=p_project)) order by r.ordinal)
 into routes from app_private.tuktuk_own_fleet_draft_routes_v1 r where r.revision_id=d.id and r.batch_id=p_batch and r.org_id=p_org and r.project_id=p_project;
 return jsonb_build_object('id',d.id,'batch_id',d.batch_id,'revision',d.revision,'pickup',d.pickup,'depart_local',d.depart_local,'state','draft_unverified','routes',routes);
end $$;
revoke all on function app_private.tuktuk_own_fleet_planner_v1(uuid,uuid),
 app_private.tuktuk_own_fleet_submit_batch_v1(uuid,uuid,uuid,jsonb),
 app_private.tuktuk_own_fleet_save_draft_v1(uuid,uuid,uuid,uuid,uuid,text,timestamp without time zone,jsonb),
 app_private.tuktuk_own_fleet_list_batches_v1(uuid,uuid,integer),app_private.tuktuk_own_fleet_batch_details_v1(uuid,uuid,uuid),
 app_private.tuktuk_own_fleet_latest_draft_v1(uuid,uuid,uuid) from public,anon,authenticated,service_role;
commit;
