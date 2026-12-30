\set ON_ERROR_STOP on
-- Runs after access, orders and route-proof fixtures in same disposable PostgreSQL.
\ir ../../docs/security/tuktuk-company-verified-quote-candidate.sql
reset role;
update public.project_exchange_settings set current_rate=970,rate_updated_at=now();
insert into auth.users(id,email,email_confirmed_at) values
 ('00000000-0000-0000-0000-000000000240','verified-a@example.test',now()),
 ('00000000-0000-0000-0000-000000000241','verified-b@example.test',now()),
 ('00000000-0000-0000-0000-000000000242','verified-other-member@example.test',now());
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
select public.tuktuk_company_save_contract('00000000-0000-0000-0000-000000000100',null,'Print Market verified fixture',250,1500,300000)->>'company_id' as ca \gset
select public.tuktuk_company_save_contract('00000000-0000-0000-0000-000000000100',null,'Verified tenant B fixture',300,2000)->>'company_id' as cb \gset
select public.tuktuk_company_invite(:'ca','verified-a@example.test',48) as ia \gset
select public.tuktuk_company_invite(:'cb','verified-b@example.test',48) as ib \gset
select public.tuktuk_company_invite(:'ca','verified-other-member@example.test',48) as ic \gset
select set_config('vquote.ca',:'ca',false),set_config('vquote.cb',:'cb',false);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000241',false);
select public.tuktuk_company_claim(:'ib');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000242',false);
select public.tuktuk_company_claim(:'ic');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',false);
select public.tuktuk_company_claim(:'ia');
select public.tuktuk_company_create_order(:'ca',gen_random_uuid(),'[
 {"parcel_key":"Q1","recipient_name":"Receptor ficticio Q1","address":"Calle fixture uno","phone":"55550001","reference":"Puerta 1"},
 {"parcel_key":"Q2","recipient_name":"Receptor ficticio Q2","address":"Calle fixture dos","phone":"55550002","reference":"Puerta 2"}]',
 '[{"vehicle_type":"triciclo","parcel_keys":["Q1"]},{"vehicle_type":"moto","parcel_keys":["Q2"]}]') as oa \gset
select public.tuktuk_company_create_order(:'ca',gen_random_uuid(),
 '[{"parcel_key":"OTHER","recipient_name":"Receptor ficticio OTHER","address":"Otra dirección fixture","phone":"55550003","reference":"Puerta 3"}]',
 '[{"vehicle_type":"moto","parcel_keys":["OTHER"]}]') as other_order \gset
select id as p1 from public.tuktuk_company_parcels where order_id=:'oa' and parcel_key='Q1' \gset
select id as p2 from public.tuktuk_company_parcels where order_id=:'oa' and parcel_key='Q2' \gset
select id as r1 from public.tuktuk_company_routes where order_id=:'oa' and ordinal=1 \gset
select id as r2 from public.tuktuk_company_routes where order_id=:'oa' and ordinal=2 \gset
select set_config('vquote.order',:'oa',false),set_config('vquote.other_order',:'other_order',false),set_config('vquote.p1',:'p1',false),set_config('vquote.p2',:'p2',false),set_config('vquote.r1',:'r1',false),set_config('vquote.r2',:'r2',false);
select set_config('vquote.depart',(clock_timestamp()+interval '10 minutes')::text,false);
select public.tuktuk_company_submit_route_plan(:'ca',:'oa',gen_random_uuid(),'Almacén fixture',current_setting('vquote.depart')::timestamptz,
 (select jsonb_agg(jsonb_build_object('parcel_id',parcel,'weight_g',1000,'length_mm',100,'width_mm',100,'height_mm',100,
  'window_start',to_char(current_setting('vquote.depart')::timestamptz at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS"Z"'),
  'window_end',to_char((current_setting('vquote.depart')::timestamptz+interval '45 minutes') at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS"Z"')))
  from (values (:'p1'::uuid),(:'p2'::uuid)) q(parcel))) as plan \gset
select set_config('vquote.plan',:'plan',false);

-- Previous financial-only API and private implementations cannot bypass the final layer.
do $$begin
 if has_function_privilege('authenticated','public.tuktuk_company_quote_order(uuid,uuid,uuid)','EXECUTE')
  or has_function_privilege('authenticated','app_private.tuktuk_company_quote_order(uuid,uuid,uuid)','EXECUTE')
  or has_function_privilege('authenticated','public.tuktuk_company_accept_quote(uuid,uuid,uuid,uuid)','EXECUTE')
  or has_function_privilege('authenticated','app_private.tuktuk_company_accept_quote(uuid,uuid,uuid,uuid)','EXECUTE')
  or has_function_privilege('service_role','public.service_tuktuk_company_require_route_proof(uuid,uuid,uuid,uuid,uuid)','EXECUTE')
  or has_function_privilege('authenticated','public.service_tuktuk_company_require_accepted_route_quote(uuid,uuid,uuid,uuid,uuid,uuid)','EXECUTE')
  or has_function_privilege('authenticated','app_private.tuktuk_company_verified_snapshot(uuid,uuid)','EXECUTE')
  or has_table_privilege('authenticated','app_private.tuktuk_company_verified_quote_bindings','SELECT')
  or has_table_privilege('service_role','app_private.tuktuk_company_verified_acceptances','INSERT')
  then raise exception 'legacy or private authorization exposed';end if;
 begin perform public.tuktuk_company_quote_order(current_setting('vquote.ca')::uuid,current_setting('vquote.order')::uuid,gen_random_uuid());raise exception 'quote bypass accepted';exception when insufficient_privilege then null;end;
 begin perform app_private.tuktuk_company_accept_quote(current_setting('vquote.ca')::uuid,current_setting('vquote.order')::uuid,gen_random_uuid(),gen_random_uuid());raise exception 'private accept bypass accepted';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_company_quote_verified_order(current_setting('vquote.ca')::uuid,current_setting('vquote.order')::uuid,current_setting('vquote.plan')::uuid,gen_random_uuid(),gen_random_uuid());raise exception 'caller fabricated proof';exception when insufficient_privilege then null;end;
end $$;
reset role;
select set_config('vquote.pickup','{"lat":23.10,"lon":-82.37,"source":"mapbox","label":"Almacén fixture"}',false);
select set_config('vquote.geocodes',jsonb_build_array(
 jsonb_build_object('parcel_id',:'p1','lat',23.12,'lon',-82.36,'source','mapbox','label','Calle 1'),
 jsonb_build_object('parcel_id',:'p2','lat',23.11,'lon',-82.37,'source','openstreetmap','label','Calle 2'))::text,false);
select set_config('vquote.results',jsonb_build_array(
 jsonb_build_object('route_id',:'r1','capacity_reference_vehicle_id','fixture-tricycle','legs',
  jsonb_build_array(jsonb_build_object('parcel_id',:'p1','distance_m',2000,'duration_seconds',120)),
  'geometry','[{"lat":23.10,"lon":-82.37},{"lat":23.12,"lon":-82.36}]'::jsonb),
 jsonb_build_object('route_id',:'r2','capacity_reference_vehicle_id','fixture-moto','legs',
  jsonb_build_array(jsonb_build_object('parcel_id',:'p2','distance_m',1000,'duration_seconds',60)),
  'geometry','[{"lat":23.10,"lon":-82.37},{"lat":23.11,"lon":-82.37}]'::jsonb))::text,false);
set role service_role;
select public.service_tuktuk_company_record_geocodes('00000000-0000-0000-0000-000000000240',:'ca',:'oa',:'plan',current_setting('vquote.pickup')::jsonb,current_setting('vquote.geocodes')::jsonb) as batch1 \gset
select public.service_tuktuk_company_record_route_proof('00000000-0000-0000-0000-000000000240',:'ca',:'oa',:'plan',:'batch1',current_setting('vquote.results')::jsonb) as proof1 \gset
select set_config('vquote.proof1',:'proof1',false);

-- Deliberately malformed private fixture with equal counts but swapped route/parcel pairing, no real data.
reset role;
insert into app_private.tuktuk_company_geocode_batches(company_id,project_id,order_id,plan_id,actor_user_id,created_at,expires_at,pickup_lat,pickup_lon,pickup_source,pickup_label)
 select company_id,project_id,order_id,plan_id,actor_user_id,created_at,expires_at,pickup_lat,pickup_lon,pickup_source,pickup_label
 from app_private.tuktuk_company_geocode_batches where id=:'batch1' returning id as fakebatch \gset
insert into app_private.tuktuk_company_geocode_parcels select company_id,project_id,order_id,plan_id,:'fakebatch'::uuid,parcel_id,lat,lon,source,label
 from app_private.tuktuk_company_geocode_parcels where batch_id=:'batch1';
insert into app_private.tuktuk_company_route_proofs(company_id,project_id,order_id,plan_id,batch_id,actor_user_id,provider,algorithm,created_at,expires_at)
 select company_id,project_id,order_id,plan_id,:'fakebatch'::uuid,actor_user_id,provider,algorithm,created_at,expires_at
 from app_private.tuktuk_company_route_proofs where id=:'proof1' returning id as fakeproof \gset
insert into app_private.tuktuk_company_route_proof_routes select company_id,project_id,order_id,plan_id,:'fakebatch'::uuid,:'fakeproof'::uuid,route_id,
 capacity_reference_vehicle_id,category_code,capacity_weight_g,capacity_volume_mm3,capacity_length_mm,capacity_width_mm,capacity_height_mm,
 load_weight_g,load_volume_mm3,distance_m,driving_seconds,completion_at,geometry from app_private.tuktuk_company_route_proof_routes where proof_id=:'proof1';
insert into app_private.tuktuk_company_route_proof_stops select company_id,project_id,order_id,plan_id,:'fakebatch'::uuid,:'fakeproof'::uuid,route_id,
 ordinal,case when parcel_id=:'p1' then :'p2'::uuid else :'p1'::uuid end,leg_m,leg_seconds,arrival_at,service_start,completed_at
 from app_private.tuktuk_company_route_proof_stops where proof_id=:'proof1';
-- Synthetic expired batch/proof. Created/expires timestamps deliberately in past, no live mutation.
insert into app_private.tuktuk_company_geocode_batches(company_id,project_id,order_id,plan_id,actor_user_id,created_at,expires_at,pickup_lat,pickup_lon,pickup_source,pickup_label)
 select company_id,project_id,order_id,plan_id,actor_user_id,now()-interval '20 minutes',now()-interval '5 minutes',pickup_lat,pickup_lon,pickup_source,pickup_label
 from app_private.tuktuk_company_geocode_batches where id=:'batch1' returning id as expired_batch \gset
insert into app_private.tuktuk_company_route_proofs(company_id,project_id,order_id,plan_id,batch_id,actor_user_id,provider,algorithm,created_at,expires_at)
 select company_id,project_id,order_id,plan_id,:'expired_batch'::uuid,actor_user_id,provider,algorithm,now()-interval '20 minutes',now()-interval '5 minutes'
 from app_private.tuktuk_company_route_proofs where id=:'proof1' returning id as expired_proof \gset
select set_config('vquote.fakeproof',:'fakeproof',false),set_config('vquote.expiredproof',:'expired_proof',false);
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',false);
do $$declare c uuid:=current_setting('vquote.ca')::uuid; o uuid:=current_setting('vquote.order')::uuid; p uuid:=current_setting('vquote.plan')::uuid; e uuid:=current_setting('vquote.proof1')::uuid;
begin
 begin perform public.tuktuk_company_quote_verified_order(c,o,p,current_setting('vquote.fakeproof')::uuid,gen_random_uuid());raise exception 'equal-count wrong parcel/route coverage accepted';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_company_quote_verified_order(c,o,p,current_setting('vquote.expiredproof')::uuid,gen_random_uuid());raise exception 'expired proof quoted';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_company_quote_verified_order(c,current_setting('vquote.other_order')::uuid,p,e,gen_random_uuid());raise exception 'cross-order proof quoted';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_company_quote_verified_order(c,o,gen_random_uuid(),e,gen_random_uuid());raise exception 'wrong plan quoted';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000241',false);
do $$begin
 begin perform public.tuktuk_company_quote_verified_order(current_setting('vquote.ca')::uuid,current_setting('vquote.order')::uuid,current_setting('vquote.plan')::uuid,current_setting('vquote.proof1')::uuid,gen_random_uuid());raise exception 'cross-company proof quoted';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000242',false);
do $$begin
 begin perform public.tuktuk_company_quote_verified_order(current_setting('vquote.ca')::uuid,current_setting('vquote.order')::uuid,current_setting('vquote.plan')::uuid,current_setting('vquote.proof1')::uuid,gen_random_uuid());raise exception 'same-company wrong actor quoted';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',false);
select public.tuktuk_company_quote_verified_order(:'ca',:'oa',:'plan',:'proof1','00000000-0000-0000-0000-000000000341') as quote1 \gset
select set_config('vquote.quote1',:'quote1',false),set_config('vquote.qid1',(:'quote1'::jsonb->>'quote_id'),false);
do $$declare q jsonb:=current_setting('vquote.quote1')::jsonb;
begin
 if q->>'verified'<>'true' or q->>'route_proof_id'<>current_setting('vquote.proof1') or q->>'cup_cents'<>'1085000'
   or q->>'delivery_cup_cents'<>'485000' or q->>'helper_gross_cup_cents'<>'600000'
   or q ? 'commission_cup_cents' or q ? 'driver_net_cup_cents' then raise exception 'verified quote calculation or privacy failed: %',q;end if;
 if public.tuktuk_company_quote_verified_order(current_setting('vquote.ca')::uuid,current_setting('vquote.order')::uuid,current_setting('vquote.plan')::uuid,current_setting('vquote.proof1')::uuid,'00000000-0000-0000-0000-000000000341')<>q then
   raise exception 'verified quote retry changed';end if;
 begin perform public.tuktuk_company_quote_verified_order(current_setting('vquote.ca')::uuid,current_setting('vquote.order')::uuid,current_setting('vquote.plan')::uuid,current_setting('vquote.proof1')::uuid,gen_random_uuid());raise exception 'proof reused for second quote';exception when object_not_in_prerequisite_state then null;end;
end $$;
reset role;
set role service_role;
do $$begin
 begin perform public.service_tuktuk_company_require_accepted_route_quote('00000000-0000-0000-0000-000000000240',current_setting('vquote.ca')::uuid,current_setting('vquote.order')::uuid,current_setting('vquote.plan')::uuid,current_setting('vquote.proof1')::uuid,current_setting('vquote.qid1')::uuid);raise exception 'unaccepted quote passed dispatch guard';exception when insufficient_privilege then null;end;
end $$;
reset role;

-- Repricing after a changed elTOQUE event requires a newly verified proof, never automatic acceptance.
update public.project_exchange_settings set current_rate=975,rate_updated_at=now();
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',false);
do $$begin
 begin perform public.tuktuk_company_accept_verified_quote(current_setting('vquote.ca')::uuid,current_setting('vquote.order')::uuid,current_setting('vquote.plan')::uuid,current_setting('vquote.proof1')::uuid,current_setting('vquote.qid1')::uuid,gen_random_uuid());raise exception 'stale rate accepted';exception when invalid_parameter_value then null;end;
end $$;
reset role;
set role service_role;
select public.service_tuktuk_company_record_geocodes('00000000-0000-0000-0000-000000000240',:'ca',:'oa',:'plan',current_setting('vquote.pickup')::jsonb,current_setting('vquote.geocodes')::jsonb) as batch2 \gset
select public.service_tuktuk_company_record_route_proof('00000000-0000-0000-0000-000000000240',:'ca',:'oa',:'plan',:'batch2',current_setting('vquote.results')::jsonb) as proof2 \gset
select set_config('vquote.proof2',:'proof2',false);
reset role;
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',false);
do $$begin
 begin perform public.tuktuk_company_quote_verified_order(current_setting('vquote.ca')::uuid,current_setting('vquote.order')::uuid,current_setting('vquote.plan')::uuid,current_setting('vquote.proof2')::uuid,'00000000-0000-0000-0000-000000000341');raise exception 'new proof reused prior quote key';exception when invalid_parameter_value then null;end;
end $$;
select public.tuktuk_company_quote_verified_order(:'ca',:'oa',:'plan',:'proof2','00000000-0000-0000-0000-000000000342')->>'quote_id' as qid2 \gset
select set_config('vquote.qid2',:'qid2',false);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
select public.tuktuk_company_save_contract('00000000-0000-0000-0000-000000000100',:'ca','Print Market verified fixture',275,1600,400000);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',false);
do $$begin
 begin perform public.tuktuk_company_accept_verified_quote(current_setting('vquote.ca')::uuid,current_setting('vquote.order')::uuid,current_setting('vquote.plan')::uuid,current_setting('vquote.proof2')::uuid,current_setting('vquote.qid2')::uuid,gen_random_uuid());raise exception 'stale contract accepted';exception when invalid_parameter_value then null;end;
end $$;
reset role;
set role service_role;
select public.service_tuktuk_company_record_geocodes('00000000-0000-0000-0000-000000000240',:'ca',:'oa',:'plan',current_setting('vquote.pickup')::jsonb,current_setting('vquote.geocodes')::jsonb) as batch3 \gset
select public.service_tuktuk_company_record_route_proof('00000000-0000-0000-0000-000000000240',:'ca',:'oa',:'plan',:'batch3',current_setting('vquote.results')::jsonb) as proof3 \gset
select set_config('vquote.proof3',:'proof3',false);
reset role;
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',false);
select public.tuktuk_company_quote_verified_order(:'ca',:'oa',:'plan',:'proof3','00000000-0000-0000-0000-000000000343')->>'quote_id' as qid3 \gset
select set_config('vquote.qid3',:'qid3',false);
do $$begin
 begin perform public.tuktuk_company_accept_verified_quote(current_setting('vquote.ca')::uuid,current_setting('vquote.order')::uuid,current_setting('vquote.plan')::uuid,current_setting('vquote.proof2')::uuid,current_setting('vquote.qid3')::uuid,gen_random_uuid());raise exception 'quote accepted with another proof';exception when insufficient_privilege then null;end;
end $$;
select public.tuktuk_company_accept_verified_quote(:'ca',:'oa',:'plan',:'proof3',:'qid3','00000000-0000-0000-0000-000000000351') as receipt \gset
select set_config('vquote.receipt',:'receipt',false);
do $$declare q jsonb:=current_setting('vquote.receipt')::jsonb;
begin
 if q->>'accepted_at' is null or q->>'contract_version'<>'2' or q->>'exchange_rate'<>'975' or q->>'usd_cents'<>'550'
    or q->>'delivery_count'<>'2' or q->>'route_count'<>'2' or q->>'delivery_cup_cents'<>'536250'
    or q->>'helper_gross_cup_cents'<>'800000' or q->>'cup_cents'<>'1336250' then raise exception 'accepted verified snapshot calculation: %',q;end if;
 begin perform public.tuktuk_company_accept_verified_quote(current_setting('vquote.ca')::uuid,current_setting('vquote.order')::uuid,current_setting('vquote.plan')::uuid,current_setting('vquote.proof3')::uuid,current_setting('vquote.qid3')::uuid,gen_random_uuid());raise exception 'double verified acceptance';exception when object_not_in_prerequisite_state then null;end;
 begin perform public.tuktuk_company_accept_verified_quote(current_setting('vquote.ca')::uuid,current_setting('vquote.order')::uuid,current_setting('vquote.plan')::uuid,current_setting('vquote.proof2')::uuid,current_setting('vquote.qid2')::uuid,'00000000-0000-0000-0000-000000000351');raise exception 'accept key reused with other verified quote';exception when invalid_parameter_value then null;end;
end $$;
reset role;
set role service_role;
do $$begin
 if not public.service_tuktuk_company_require_accepted_route_quote('00000000-0000-0000-0000-000000000240',current_setting('vquote.ca')::uuid,current_setting('vquote.order')::uuid,current_setting('vquote.plan')::uuid,current_setting('vquote.proof3')::uuid,current_setting('vquote.qid3')::uuid) then
  raise exception 'valid accepted route proof failed';end if;
 begin perform public.service_tuktuk_company_require_accepted_route_quote('00000000-0000-0000-0000-000000000240',current_setting('vquote.ca')::uuid,current_setting('vquote.order')::uuid,current_setting('vquote.plan')::uuid,current_setting('vquote.proof2')::uuid,current_setting('vquote.qid2')::uuid);raise exception 'unaccepted superseded proof passed';exception when insufficient_privilege then null;end;
 begin perform public.service_tuktuk_company_require_accepted_route_quote('00000000-0000-0000-0000-000000000242',current_setting('vquote.ca')::uuid,current_setting('vquote.order')::uuid,current_setting('vquote.plan')::uuid,current_setting('vquote.proof3')::uuid,current_setting('vquote.qid3')::uuid);raise exception 'wrong actor dispatched verified proof';exception when insufficient_privilege then null;end;
end $$;
reset role;
-- Assert only one final accepted commercial snapshot and binding history, exact net and no new work.
do $$declare q app_private.tuktuk_company_order_quotes%rowtype; n integer;
begin
 select * into strict q from app_private.tuktuk_company_order_quotes where id=current_setting('vquote.qid3')::uuid;
 if q.commission_cup_cents<>213800 or q.driver_net_cup_cents<>1122450 or (select sum(driver_net_cup_cents) from app_private.tuktuk_company_quote_route_lines where quote_id=q.id)<>1122450 then raise exception 'exact verified net mismatch';end if;
 select count(*) into n from app_private.tuktuk_company_verified_acceptances where order_id=current_setting('vquote.order')::uuid;
 if n<>1 or (select count(*) from app_private.tuktuk_company_verified_quote_bindings where order_id=current_setting('vquote.order')::uuid)<>3 then raise exception 'verified history count';end if;
 begin update app_private.tuktuk_company_verified_quote_bindings set snapshot_digest=snapshot_digest;raise exception 'binding mutable';exception when object_not_in_prerequisite_state then null;end;
 begin delete from app_private.tuktuk_company_verified_acceptances;raise exception 'verified acceptance mutable';exception when object_not_in_prerequisite_state then null;end;
end $$;
-- Future edits never reprice an already accepted quote and service readiness does not collect commission anew.
update public.project_exchange_settings set current_rate=999,rate_updated_at=now();
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
select public.tuktuk_company_save_contract('00000000-0000-0000-0000-000000000100',:'ca','Print Market verified fixture',300,1700,500000);
do $$declare h jsonb; q jsonb;
begin
 h:=public.tuktuk_company_verified_quote_history(current_setting('vquote.ca')::uuid,current_setting('vquote.order')::uuid);
 if jsonb_array_length(h)<>3 then raise exception 'verified quote history incomplete';end if;
 select x into q from jsonb_array_elements(h) x where x->>'quote_id'=current_setting('vquote.qid3');
 if q->>'commission_cup_cents'<>'213800' or q->>'driver_net_cup_cents'<>'1122450' or q->>'exchange_rate'<>'975' or q->>'contract_version'<>'2' then raise exception 'commercial immutable acceptance history wrong';end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',false);
set timezone='America/Havana';
do $$declare h jsonb;
begin
 if public.tuktuk_company_accept_verified_quote(current_setting('vquote.ca')::uuid,current_setting('vquote.order')::uuid,current_setting('vquote.plan')::uuid,current_setting('vquote.proof3')::uuid,current_setting('vquote.qid3')::uuid,'00000000-0000-0000-0000-000000000351')<>current_setting('vquote.receipt')::jsonb then raise exception 'accepted retry changed across contract/rate/timezone';end if;
 h:=public.tuktuk_company_verified_quote_history(current_setting('vquote.ca')::uuid,current_setting('vquote.order')::uuid);
 if exists(select 1 from jsonb_array_elements(h) x where x ? 'commission_cup_cents' or x ? 'driver_net_cup_cents') then raise exception 'tenant verified history leaked commission';end if;
end $$;
reset timezone;
reset role;
set role service_role;
do $$begin
 if not public.service_tuktuk_company_require_accepted_route_quote('00000000-0000-0000-0000-000000000240',current_setting('vquote.ca')::uuid,current_setting('vquote.order')::uuid,current_setting('vquote.plan')::uuid,current_setting('vquote.proof3')::uuid,current_setting('vquote.qid3')::uuid) then raise exception 'accepted quote required repricing';end if;
end $$;
reset role;
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
select public.tuktuk_company_revoke_member(:'ca','00000000-0000-0000-0000-000000000240');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',false);
do $$begin
 begin perform public.tuktuk_company_accept_verified_quote(current_setting('vquote.ca')::uuid,current_setting('vquote.order')::uuid,current_setting('vquote.plan')::uuid,current_setting('vquote.proof3')::uuid,current_setting('vquote.qid3')::uuid,'00000000-0000-0000-0000-000000000351');raise exception 'revoked actor retried accepted quote';exception when insufficient_privilege then null;end;
end $$;
reset role;
set role service_role;
do $$begin
 begin perform public.service_tuktuk_company_require_accepted_route_quote('00000000-0000-0000-0000-000000000240',current_setting('vquote.ca')::uuid,current_setting('vquote.order')::uuid,current_setting('vquote.plan')::uuid,current_setting('vquote.proof3')::uuid,current_setting('vquote.qid3')::uuid);raise exception 'revoked actor dispatch gate';exception when insufficient_privilege then null;end;
end $$;
reset role;
\echo Server-verified quote binding, exact parcel/route scope, proof freshness and single use, immutable FX/contract/fee snapshot, verified idempotent acceptance, legacy bypass denial and no dispatch before acceptance passed.
