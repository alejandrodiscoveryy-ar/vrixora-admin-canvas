\set ON_ERROR_STOP on
-- After access + order fixtures in SAME disposable PostgreSQL service. Fake vehicle capacity only.
reset role;
create table public.vehicles(project_id uuid not null,id text not null,category_code text,marketplace_status text,deleted_at timestamptz,
 cargo_capacity_kg numeric,cargo_volume_m3 numeric,cargo_length_cm numeric,cargo_width_cm numeric,cargo_height_cm numeric,primary key(project_id,id));
create table public.vehicle_services(project_id uuid not null,vehicle_id text not null,enabled boolean not null,service_code text);
insert into public.vehicles values
 ('00000000-0000-0000-0000-000000000100','fixture-tricycle','tricycle','active',null,20,1,100,100,100),
 ('00000000-0000-0000-0000-000000000100','fixture-moto','motorcycle','active',null,10,0.5,60,60,60),
 ('00000000-0000-0000-0000-000000000100','fixture-heavy-fail','tricycle','active',null,10,1,100,100,100),
 ('00000000-0000-0000-0000-000000000100','fixture-volume-fail','tricycle','active',null,20,0.01,100,100,100),
 ('00000000-0000-0000-0000-000000000100','fixture-dims-fail','tricycle','active',null,20,1,5,100,100),
 ('00000000-0000-0000-0000-000000000100','fixture-inactive','tricycle','inactive',null,20,1,100,100,100),
 ('00000000-0000-0000-0000-000000000100','fixture-missing-capacity','tricycle','active',null,null,1,100,100,100),
 ('00000000-0000-0000-0000-000000000100','fixture-no-cargo','tricycle','active',null,20,1,100,100,100),
 ('00000000-0000-0000-0000-000000000101','fixture-other-project','tricycle','active',null,20,1,100,100,100);
insert into public.vehicle_services select project_id,id,id<>'fixture-no-cargo','cargo' from public.vehicles;
\ir ../../docs/security/tuktuk-company-route-proof-candidate.sql

insert into auth.users(id,email,email_confirmed_at) values
 ('00000000-0000-0000-0000-000000000230','route-a@example.test',now()),
 ('00000000-0000-0000-0000-000000000231','route-b@example.test',now()),
 ('00000000-0000-0000-0000-000000000232','route-other-member@example.test',now());
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
select public.tuktuk_company_save_contract('00000000-0000-0000-0000-000000000100',null,'Ruta fixture A',250,1500,300000)->>'company_id' as ca \gset
select public.tuktuk_company_save_contract('00000000-0000-0000-0000-000000000100',null,'Ruta fixture B',250,1500)->>'company_id' as cb \gset
select public.tuktuk_company_invite(:'ca','route-a@example.test',48) as ia \gset
select public.tuktuk_company_invite(:'cb','route-b@example.test',48) as ib \gset
select public.tuktuk_company_invite(:'ca','route-other-member@example.test',48) as ic \gset
select set_config('routing.ca',:'ca',false),set_config('routing.cb',:'cb',false);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000231',false);
select public.tuktuk_company_claim(:'ib');
select public.tuktuk_company_create_order(:'cb',gen_random_uuid(),'[{"parcel_key":"QB","recipient_name":"Receptor ficticio QB","address":"Otra calle","phone":"55550001","reference":"Puerta"}]','[{"vehicle_type":"moto","parcel_keys":["QB"]}]') as ob \gset
select id as pb from public.tuktuk_company_parcels where order_id=:'ob' \gset
select set_config('routing.other_order',:'ob',false),set_config('routing.other_parcel',:'pb',false);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000232',false);
select public.tuktuk_company_claim(:'ic');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000230',false);
select public.tuktuk_company_claim(:'ia');
select public.tuktuk_company_create_order(:'ca',gen_random_uuid(),'[
 {"parcel_key":"P1","recipient_name":"Receptor ficticio P1","address":"Calle 1","phone":"55550001","reference":"Puerta 1"},
 {"parcel_key":"P2","recipient_name":"Receptor ficticio P2","address":"Calle 2","phone":"55550002","reference":"Puerta 2"},
 {"parcel_key":"P3","recipient_name":"Receptor ficticio P3","address":"Calle 3","phone":"55550003","reference":"Puerta 3"}]',
 '[{"vehicle_type":"triciclo","parcel_keys":["P1","P2"]},{"vehicle_type":"moto","parcel_keys":["P3"]}]') as oa \gset
select id as p1 from public.tuktuk_company_parcels where order_id=:'oa' and parcel_key='P1' \gset
select id as p2 from public.tuktuk_company_parcels where order_id=:'oa' and parcel_key='P2' \gset
select id as p3 from public.tuktuk_company_parcels where order_id=:'oa' and parcel_key='P3' \gset
select id as r1 from public.tuktuk_company_routes where order_id=:'oa' and ordinal=1 \gset
select id as r2 from public.tuktuk_company_routes where order_id=:'oa' and ordinal=2 \gset
select set_config('routing.order',:'oa',false),set_config('routing.p1',:'p1',false),set_config('routing.p2',:'p2',false),set_config('routing.p3',:'p3',false),set_config('routing.r1',:'r1',false),set_config('routing.r2',:'r2',false);
select set_config('routing.depart',(clock_timestamp()+interval '10 minutes')::text,false);
select set_config('routing.inputs', (select jsonb_agg(jsonb_build_object('parcel_id',parcel,'weight_g',weight,'length_mm',300,'width_mm',300,'height_mm',300,
   'window_start',to_char(current_setting('routing.depart')::timestamptz at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS"Z"'),
   'window_end',to_char((current_setting('routing.depart')::timestamptz+make_interval(mins=>mins)) at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS"Z"')) order by ord)::text
 from (values (1,:'p1'::uuid,6000,60),(2,:'p2'::uuid,7000,30),(3,:'p3'::uuid,1000,30)) q(ord,parcel,weight,mins)),false);

do $$declare c uuid:=current_setting('routing.ca')::uuid; o uuid:=current_setting('routing.order')::uuid; t timestamptz:=current_setting('routing.depart')::timestamptz; x jsonb:=current_setting('routing.inputs')::jsonb;
begin
 begin perform public.tuktuk_company_submit_route_plan(c,o,gen_random_uuid(),'Almacén',t,x#-'{0,weight_g}');raise exception 'missing weight accepted';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_company_submit_route_plan(c,o,gen_random_uuid(),'Almacén',t,jsonb_set(x,'{0,length_mm}','0'));raise exception 'bad dimension accepted';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_company_submit_route_plan(c,o,gen_random_uuid(),'Almacén',t,jsonb_set(x,'{0,lat}','23.1'));raise exception 'client coordinate accepted';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_company_submit_route_plan(c,o,gen_random_uuid(),'Almacén',t,jsonb_set(x,'{0,window_end}','"2020-01-01T00:00:00Z"'));raise exception 'wrong window accepted';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_company_submit_route_plan(c,o,gen_random_uuid(),'Almacén',t,x-0);raise exception 'missing parcel accepted';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_company_submit_route_plan(c,o,gen_random_uuid(),'Almacén',t,jsonb_set(x,'{0,parcel_id}',to_jsonb(current_setting('routing.other_parcel'))));raise exception 'cross-tenant parcel accepted';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_company_submit_route_plan(c,o,gen_random_uuid(),'Almacén',t,jsonb_set(x,'{0,parcel_id}',to_jsonb(current_setting('routing.p2'))));raise exception 'duplicate parcel accepted';exception when unique_violation then null;end;
 if exists(select 1 from public.tuktuk_company_route_plans) then raise exception 'invalid route inputs partially persisted';end if;
end $$;
select public.tuktuk_company_submit_route_plan(:'ca',:'oa','00000000-0000-0000-0000-000000000330','Almacén fixture',current_setting('routing.depart')::timestamptz,current_setting('routing.inputs')::jsonb) as plan \gset
select set_config('routing.plan',:'plan',false);
do $$declare c uuid:=current_setting('routing.ca')::uuid; o uuid:=current_setting('routing.order')::uuid; t timestamptz:=current_setting('routing.depart')::timestamptz; x jsonb:=current_setting('routing.inputs')::jsonb; p uuid:=current_setting('routing.plan')::uuid; q jsonb;
begin
 if public.tuktuk_company_submit_route_plan(c,o,'00000000-0000-0000-0000-000000000330','Almacén fixture',t,x)<>p then raise exception 'route plan idempotency failure';end if;
 begin perform public.tuktuk_company_submit_route_plan(c,o,'00000000-0000-0000-0000-000000000330','Different address',t,x);raise exception 'changed plan key accepted';exception when invalid_parameter_value then null;end;
 q:=public.tuktuk_company_route_input(c,o,p);
 if jsonb_array_length(q->'parcels')<>3 or exists(select 1 from jsonb_array_elements(q->'parcels') a where a ? 'phone' or a ? 'reference' or a ? 'lat') then raise exception 'route input privacy/scope failed';end if;
 begin perform public.service_tuktuk_company_record_geocodes('00000000-0000-0000-0000-000000000230',c,o,p,'{}','[]');raise exception 'browser recorded geocodes';exception when insufficient_privilege then null;end;
 begin perform public.service_tuktuk_company_record_route_proof('00000000-0000-0000-0000-000000000230',c,o,p,gen_random_uuid(),'[]');raise exception 'browser recorded proof';exception when insufficient_privilege then null;end;
 if has_table_privilege('authenticated','app_private.tuktuk_company_route_proofs','SELECT') or has_table_privilege('authenticated','app_private.tuktuk_company_geocode_batches','INSERT')
  or has_function_privilege('anon','public.tuktuk_company_submit_route_plan(uuid,uuid,uuid,text,timestamptz,jsonb)','EXECUTE') then raise exception 'unsafe routing grants';end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000232',false);
do $$begin
 begin perform public.tuktuk_company_route_input(current_setting('routing.ca')::uuid,current_setting('routing.order')::uuid,current_setting('routing.plan')::uuid);raise exception 'same-company different actor route input';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000231',false);
do $$begin
 if exists(select 1 from public.tuktuk_company_route_plans) or exists(select 1 from public.tuktuk_company_route_plan_parcels) then raise exception 'route plan tenant visibility';end if;
 begin perform public.tuktuk_company_route_input(current_setting('routing.ca')::uuid,current_setting('routing.order')::uuid,current_setting('routing.plan')::uuid);raise exception 'cross-tenant route input';exception when insufficient_privilege then null;end;
end $$;
reset role;
select set_config('routing.pickup','{"lat":23.10,"lon":-82.37,"source":"mapbox","label":"Almacén fixture"}',false);
select set_config('routing.geocodes',jsonb_build_array(
 jsonb_build_object('parcel_id',:'p1','lat',23.12,'lon',-82.36,'source','mapbox','label','Calle 1'),
 jsonb_build_object('parcel_id',:'p2','lat',23.11,'lon',-82.37,'source','openstreetmap','label','Calle 2'),
 jsonb_build_object('parcel_id',:'p3','lat',23.13,'lon',-82.38,'source','mapbox','label','Calle 3'))::text,false);
set role service_role;
do $$declare actor uuid:='00000000-0000-0000-0000-000000000230'; c uuid:=current_setting('routing.ca')::uuid; o uuid:=current_setting('routing.order')::uuid;
 p uuid:=current_setting('routing.plan')::uuid; pickup jsonb:=current_setting('routing.pickup')::jsonb; x jsonb:=current_setting('routing.geocodes')::jsonb;
begin
 begin perform public.service_tuktuk_company_record_geocodes('00000000-0000-0000-0000-000000000231',c,o,p,pickup,x);raise exception 'service geocode cross actor';exception when insufficient_privilege then null;end;
 begin perform public.service_tuktuk_company_record_geocodes('00000000-0000-0000-0000-000000000232',c,o,p,pickup,x);raise exception 'service geocode same tenant other actor';exception when insufficient_privilege then null;end;
 begin perform public.service_tuktuk_company_record_geocodes(actor,c,o,p,jsonb_set(pickup,'{lat}','90'),x);raise exception 'pickup coordinate outside region accepted';exception when invalid_parameter_value then null;end;
 begin perform public.service_tuktuk_company_record_geocodes(actor,c,o,p,pickup,jsonb_set(x,'{0,source}','"browser"'));raise exception 'untrusted geocode source accepted';exception when invalid_parameter_value then null;end;
 begin perform public.service_tuktuk_company_record_geocodes(actor,c,o,p,pickup,x-0);raise exception 'partial geocode batch accepted';exception when invalid_parameter_value then null;end;
 begin perform public.service_tuktuk_company_record_geocodes(actor,c,o,p,pickup,jsonb_set(x,'{0,parcel_id}',to_jsonb(current_setting('routing.other_parcel'))));raise exception 'foreign geocode parcel accepted';exception when insufficient_privilege then null;end;
end $$;
select public.service_tuktuk_company_record_geocodes('00000000-0000-0000-0000-000000000230',:'ca',:'oa',:'plan',current_setting('routing.pickup')::jsonb,current_setting('routing.geocodes')::jsonb) as batch \gset
select set_config('routing.batch',:'batch',false);
select public.service_tuktuk_company_route_bundle('00000000-0000-0000-0000-000000000230',:'ca',:'oa',:'plan',:'batch') as bundle \gset
select set_config('routing.bundle',:'bundle',false);
do $$declare q jsonb:=current_setting('routing.bundle')::jsonb;
begin
 if q->'routes'->0->'stops'->0->>'parcel_id'<>current_setting('routing.p2') or q->'routes'->0->'stops'->1->>'parcel_id'<>current_setting('routing.p1') then raise exception 'server did not compute deadline/proximity order: %',q;end if;
end $$;
reset role;
select set_config('routing.results',jsonb_build_array(
 jsonb_build_object('route_id',:'r1','capacity_reference_vehicle_id','fixture-tricycle','legs',jsonb_build_array(
   jsonb_build_object('parcel_id',:'p2','distance_m',1000,'duration_seconds',60),
   jsonb_build_object('parcel_id',:'p1','distance_m',2000,'duration_seconds',120)),
   'geometry','[{"lat":23.10,"lon":-82.37},{"lat":23.11,"lon":-82.37},{"lat":23.12,"lon":-82.36}]'::jsonb),
 jsonb_build_object('route_id',:'r2','capacity_reference_vehicle_id','fixture-moto','legs',jsonb_build_array(
   jsonb_build_object('parcel_id',:'p3','distance_m',3000,'duration_seconds',180)),
   'geometry','[{"lat":23.10,"lon":-82.37},{"lat":23.13,"lon":-82.38}]'::jsonb))::text,false);
set role service_role;
do $$declare actor uuid:='00000000-0000-0000-0000-000000000230'; c uuid:=current_setting('routing.ca')::uuid; o uuid:=current_setting('routing.order')::uuid;
 p uuid:=current_setting('routing.plan')::uuid; b uuid:=current_setting('routing.batch')::uuid; x jsonb:=current_setting('routing.results')::jsonb; name text;
begin
 begin perform public.service_tuktuk_company_record_route_proof('00000000-0000-0000-0000-000000000232',c,o,p,b,x);raise exception 'proof other actor accepted';exception when insufficient_privilege then null;end;
 begin perform public.service_tuktuk_company_record_route_proof(actor,c,o,p,b,x-0);raise exception 'missing routes accepted';exception when invalid_parameter_value then null;end;
 begin perform public.service_tuktuk_company_record_route_proof(actor,c,o,p,b,jsonb_set(x,'{0,legs,0,parcel_id}',to_jsonb(current_setting('routing.p1'))));raise exception 'caller route sequence accepted';exception when invalid_parameter_value then null;end;
 begin perform public.service_tuktuk_company_record_route_proof(actor,c,o,p,b,jsonb_set(x,'{0,legs,0,duration_seconds}','3600'));raise exception 'missed delivery window accepted';exception when invalid_parameter_value then null;end;
 begin perform public.service_tuktuk_company_record_route_proof(actor,c,o,p,b,jsonb_set(x,'{0,legs,0,distance_m}','0'));raise exception 'zero travel for distinct coordinates accepted';exception when invalid_parameter_value then null;end;
 begin perform public.service_tuktuk_company_record_route_proof(actor,c,o,p,b,jsonb_set(x,'{0,geometry,0,lat}','23.35'));raise exception 'wrong geometry endpoint accepted';exception when invalid_parameter_value then null;end;
 foreach name in array array['fixture-heavy-fail','fixture-volume-fail','fixture-dims-fail','fixture-moto','fixture-inactive','fixture-missing-capacity','fixture-no-cargo','fixture-other-project'] loop
  begin perform public.service_tuktuk_company_record_route_proof(actor,c,o,p,b,jsonb_set(x,'{0,capacity_reference_vehicle_id}',to_jsonb(name)));raise exception 'invalid capacity accepted: %',name;
  exception when invalid_parameter_value then null;end;
 end loop;
end $$;
reset role;
do $$begin if exists(select 1 from app_private.tuktuk_company_route_proofs) then raise exception 'invalid provider results partially persisted';end if;end $$;
set role service_role;
select public.service_tuktuk_company_record_route_proof('00000000-0000-0000-0000-000000000230',:'ca',:'oa',:'plan',:'batch',current_setting('routing.results')::jsonb) as proof \gset
select set_config('routing.proof',:'proof',false);
do $$declare actor uuid:='00000000-0000-0000-0000-000000000230'; c uuid:=current_setting('routing.ca')::uuid; o uuid:=current_setting('routing.order')::uuid;
 p uuid:=current_setting('routing.plan')::uuid; b uuid:=current_setting('routing.batch')::uuid; x jsonb:=current_setting('routing.results')::jsonb; q uuid:=current_setting('routing.proof')::uuid;
begin
 if not public.service_tuktuk_company_require_route_proof(actor,c,o,p,q) then raise exception 'valid proof not accepted';end if;
 begin perform public.service_tuktuk_company_record_route_proof(actor,c,o,p,b,x);raise exception 'proof replay';exception when object_not_in_prerequisite_state then null;end;
 begin perform public.service_tuktuk_company_require_route_proof(actor,c,o,p,gen_random_uuid());raise exception 'forged proof passed';exception when invalid_parameter_value then null;end;
end $$;
reset role;
do $$declare q uuid:=current_setting('routing.proof')::uuid;
begin
 if (select count(*) from app_private.tuktuk_company_route_proof_routes where proof_id=q)<>2 or (select count(*) from app_private.tuktuk_company_route_proof_stops where proof_id=q)<>3 then raise exception 'proof coverage wrong';end if;
 if not exists(select 1 from app_private.tuktuk_company_route_proof_routes where proof_id=q and route_id=current_setting('routing.r1')::uuid and load_weight_g=13000 and load_volume_mm3=54000000 and distance_m=3000 and driving_seconds=180) then raise exception 'capacity/route metrics wrong';end if;
 if not exists(select 1 from app_private.tuktuk_company_route_proof_stops where proof_id=q and route_id=current_setting('routing.r1')::uuid and ordinal=1 and parcel_id=current_setting('routing.p2')::uuid and completed_at=service_start+interval '5 minutes') then raise exception 'stop schedule wrong';end if;
 begin update app_private.tuktuk_company_route_proofs set expires_at=expires_at;raise exception 'proof update allowed';exception when object_not_in_prerequisite_state then null;end;
end $$;
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000230',false);
do $$declare q jsonb;
begin
 q:=public.tuktuk_company_route_proof_view(current_setting('routing.ca')::uuid,current_setting('routing.order')::uuid,current_setting('routing.plan')::uuid,current_setting('routing.proof')::uuid);
 if q->>'fresh'<>'true' or jsonb_array_length(q->'routes')<>2 or q->'routes'->0->'stops'->0->>'parcel_id'<>current_setting('routing.p2')
  or q::text like '%fixture-tricycle%' or q::text like '%capacity_reference_vehicle_id%' or q::text like '%phone%' then raise exception 'member map-proof scopes invalid: %',q;end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000231',false);
do $$begin
 begin perform public.tuktuk_company_route_proof_view(current_setting('routing.ca')::uuid,current_setting('routing.order')::uuid,current_setting('routing.plan')::uuid,current_setting('routing.proof')::uuid);raise exception 'cross-company proof view allowed';exception when insufficient_privilege then null;end;
end $$;
reset role;
-- Artificial expired fixtures only; no production clock or evidence modification.
insert into app_private.tuktuk_company_geocode_batches(company_id,project_id,order_id,plan_id,actor_user_id,created_at,expires_at,pickup_lat,pickup_lon,pickup_source,pickup_label)
 select company_id,project_id,order_id,plan_id,actor_user_id,now()-interval '20 minutes',now()-interval '5 minutes',pickup_lat,pickup_lon,pickup_source,pickup_label
 from app_private.tuktuk_company_geocode_batches where id=:'batch' returning id as expired_batch \gset
insert into app_private.tuktuk_company_route_proofs(company_id,project_id,order_id,plan_id,batch_id,actor_user_id,provider,algorithm,created_at,expires_at)
 select company_id,project_id,order_id,plan_id,:'expired_batch',actor_user_id,provider,algorithm,now()-interval '20 minutes',now()-interval '5 minutes'
 from app_private.tuktuk_company_route_proofs where id=:'proof' returning id as expired_proof \gset
select set_config('routing.expired_batch',:'expired_batch',false),set_config('routing.expired_proof',:'expired_proof',false);
set role service_role;
do $$declare actor uuid:='00000000-0000-0000-0000-000000000230'; c uuid:=current_setting('routing.ca')::uuid; o uuid:=current_setting('routing.order')::uuid;
 p uuid:=current_setting('routing.plan')::uuid;
begin
 begin perform public.service_tuktuk_company_route_bundle(actor,c,o,p,current_setting('routing.expired_batch')::uuid);raise exception 'expired batch accepted';exception when invalid_parameter_value then null;end;
 begin perform public.service_tuktuk_company_require_route_proof(actor,c,o,p,current_setting('routing.expired_proof')::uuid);raise exception 'expired proof accepted';exception when invalid_parameter_value then null;end;
end $$;
reset role;
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
select public.tuktuk_company_revoke_member(:'ca','00000000-0000-0000-0000-000000000230');
reset role;
set role service_role;
do $$begin
 begin perform public.service_tuktuk_company_require_route_proof('00000000-0000-0000-0000-000000000230',current_setting('routing.ca')::uuid,current_setting('routing.order')::uuid,current_setting('routing.plan')::uuid,current_setting('routing.proof')::uuid);raise exception 'revoked actor may dispatch';exception when insufficient_privilege then null;end;
end $$;
reset role;
\echo Route-plan inputs, tenant+actor scope, trusted coordinate proof, deadline/proximity ordering, actual fleet capacity, scheduling, expiry and immutable evidence passed.
