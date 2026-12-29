\set ON_ERROR_STOP on
reset role;
\ir ../../docs/security/tuktuk-company-intake-v3-candidate.sql
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',false);
select set_config('intake.deliveries','[
 {"parcel_key":"M1","recipient_name":"Receptor uno","address":"Calle ficticia uno","phone":"+53 5555-1234","alternate_phone":"55556789","reference":"Puerta ficticia","weight_g":2000,"length_mm":300,"width_mm":200,"height_mm":200},
 {"parcel_key":"M2","recipient_name":"Receptor dos","address":"Calle ficticia dos","phone":"55554321","reference":"Esquina de prueba","length_mm":250}
 ]',false);
do $$begin
 begin perform app_private.tuktuk_company_submit_intake_v3(current_setting('vquote.ca')::uuid,gen_random_uuid(),current_setting('intake.deliveries')::jsonb);raise exception 'disabled intake submitted';exception when insufficient_privilege then null;end;
end $$;
insert into app_private.tuktuk_company_intake_policy_v3(company_id,enabled) values(current_setting('vquote.ca')::uuid,true);
do $$begin
 begin perform app_private.tuktuk_company_submit_intake_v3(current_setting('vquote.ca')::uuid,gen_random_uuid(),current_setting('intake.deliveries')::jsonb#-'{0,recipient_name}');raise exception 'missing recipient';exception when invalid_parameter_value then null;end;
 begin perform app_private.tuktuk_company_submit_intake_v3(current_setting('vquote.ca')::uuid,gen_random_uuid(),jsonb_set(current_setting('intake.deliveries')::jsonb,'{0,alternate_phone}','"bad"'));raise exception 'bad optional alternate';exception when invalid_parameter_value then null;end;
 if exists(select 1 from app_private.tuktuk_company_intakes_v3) then raise exception 'failed intake left data';end if;
end $$;
select app_private.tuktuk_company_submit_intake_v3(current_setting('vquote.ca')::uuid,'00000000-0000-0000-0000-000000000951',current_setting('intake.deliveries')::jsonb) intake \gset
select set_config('intake.id',:'intake',false);
do $$begin
 if app_private.tuktuk_company_submit_intake_v3(current_setting('vquote.ca')::uuid,'00000000-0000-0000-0000-000000000951',current_setting('intake.deliveries')::jsonb)<>current_setting('intake.id')::uuid then raise exception 'retry wrong';end if;
 if not exists(select 1 from app_private.tuktuk_company_intake_parcels_v3 where intake_id=current_setting('intake.id')::uuid and parcel_key='M2' and weight_g is null and length_mm=250 and width_mm is null and height_mm is null and alternate_phone is null) then raise exception 'unknown fields invented';end if;
 begin perform app_private.tuktuk_company_admin_intake_details_v3('00000000-0000-0000-0000-000000000100',current_setting('intake.id')::uuid);raise exception 'company accessed admin details';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
do $$declare inbox jsonb;detail jsonb;begin
 inbox:=app_private.tuktuk_company_admin_intakes_v3('00000000-0000-0000-0000-000000000100',25);
 if jsonb_array_length(inbox)<>1 or inbox->0->>'state'<>'pending_load_review' or inbox->0->>'unmeasured'<>'1' or inbox::text like '%recipient_name%' or inbox::text like '%phone%' then raise exception 'queue mismatch %',inbox;end if;
 detail:=app_private.tuktuk_company_admin_intake_details_v3('00000000-0000-0000-0000-000000000100',current_setting('intake.id')::uuid);
 if detail->0->>'recipient_name'<>'Receptor uno' or detail->0->>'alternate_phone'<>'55556789' then raise exception 'contact mismatch %',detail;end if;
 begin perform app_private.tuktuk_company_review_intake_load_v3('00000000-0000-0000-0000-000000000100',current_setting('intake.id')::uuid,gen_random_uuid(),'[{"parcel_key":"M2","weight_g":3000}]');raise exception 'partial estimates accepted';exception when invalid_parameter_value then null;end;
 begin perform app_private.tuktuk_company_review_intake_load_v3('00000000-0000-0000-0000-000000000100',current_setting('intake.id')::uuid,gen_random_uuid(),'[{"parcel_key":"M1","weight_g":5000},{"parcel_key":"M2","weight_g":3000,"width_mm":250,"height_mm":150}]');raise exception 'declared measurement silently overwritten';exception when invalid_parameter_value then null;end;
 if exists(select 1 from app_private.tuktuk_company_intake_reviews_v3) or exists(select 1 from app_private.tuktuk_company_intake_loads_v3) then raise exception 'partial review leaked';end if;
end $$;
select app_private.tuktuk_company_review_intake_load_v3('00000000-0000-0000-0000-000000000100',current_setting('intake.id')::uuid,'00000000-0000-0000-0000-000000000952','[{"parcel_key":"M2","weight_g":3000,"width_mm":250,"height_mm":150}]');
do $$begin
 if not exists(select 1 from app_private.tuktuk_company_intake_loads_v3 where intake_id=current_setting('intake.id')::uuid and parcel_key='M1' and weight_g=2000 and not weight_manual and not length_manual)
 or not exists(select 1 from app_private.tuktuk_company_intake_loads_v3 where intake_id=current_setting('intake.id')::uuid and parcel_key='M2' and weight_g=3000 and length_mm=250 and width_mm=250 and height_mm=150 and weight_manual and not length_manual and width_manual and height_manual) then raise exception 'manual provenance wrong';end if;
 begin perform app_private.tuktuk_company_prepare_intake_plan_v3('00000000-0000-0000-0000-000000000100',current_setting('intake.id')::uuid,gen_random_uuid(),'Almacén ficticio',clock_timestamp()+interval '1 hour','[{"vehicle_type":"triciclo","parcel_keys":["M1"]}]');raise exception 'missing parcel plan';exception when invalid_parameter_value then null;end;
end $$;
select app_private.tuktuk_company_prepare_intake_plan_v3('00000000-0000-0000-0000-000000000100',current_setting('intake.id')::uuid,'00000000-0000-0000-0000-000000000953','Almacén ficticio',clock_timestamp()+interval '1 hour','[{"vehicle_type":"triciclo","parcel_keys":["M1","M2"]}]') intake_plan \gset
select set_config('intake.plan',:'intake_plan',false);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000241',false);
do $$begin
 begin perform app_private.tuktuk_company_materialize_intake_v3(current_setting('vquote.ca')::uuid,current_setting('intake.id')::uuid,current_setting('intake.plan')::uuid,gen_random_uuid());raise exception 'other company materialized';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',false);
select app_private.tuktuk_company_materialize_intake_v3(current_setting('vquote.ca')::uuid,current_setting('intake.id')::uuid,current_setting('intake.plan')::uuid,'00000000-0000-0000-0000-000000000954') result \gset
select set_config('intake.result',:'result',false);
do $$declare q jsonb; o uuid;rp uuid;begin
 q:=app_private.tuktuk_company_materialize_intake_v3(current_setting('vquote.ca')::uuid,current_setting('intake.id')::uuid,current_setting('intake.plan')::uuid,'00000000-0000-0000-0000-000000000954');
 if q<>current_setting('intake.result')::jsonb then raise exception 'materialization retry';end if;
 o:=(q->>'order_id')::uuid;rp:=(q->>'plan_id')::uuid;
 if not exists(select 1 from public.tuktuk_company_parcels d join public.tuktuk_company_route_plan_parcels m on m.parcel_id=d.id and m.plan_id=rp where d.order_id=o and d.parcel_key='M1' and d.recipient_name='Receptor uno' and d.alternate_phone='55556789' and m.weight_g=2000)
 or not exists(select 1 from public.tuktuk_company_parcels d join public.tuktuk_company_route_plan_parcels m on m.parcel_id=d.id and m.plan_id=rp where d.order_id=o and d.parcel_key='M2' and d.recipient_name='Receptor dos' and d.alternate_phone is null and m.weight_g=3000 and m.length_mm=250 and m.width_mm=250 and m.height_mm=150) then raise exception 'materialization lost contact/load';end if;
 if (select count(*) from app_private.tuktuk_company_order_quotes where order_id=o)<>0 or exists(select 1 from public.jobs) or exists(select 1 from public.job_assignments) or (select count(*) from public.wallet_transactions)<>2 then raise exception 'intake created quote/native/financial mutation';end if;
 if has_function_privilege('authenticated','app_private.tuktuk_company_submit_intake_v3(uuid,uuid,jsonb)','execute') or has_table_privilege('authenticated','app_private.tuktuk_company_intake_parcels_v3','select') then raise exception 'premature grants';end if;
end $$;
\echo PASS: minimal intake with NULL load, private recipient/alternate, manual review provenance, exact company materialization, no native/financial mutation.
