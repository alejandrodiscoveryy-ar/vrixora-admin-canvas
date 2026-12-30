\set ON_ERROR_STOP on
\ir ../../docs/security/tuktuk-company-materialize-v4-candidate.sql
begin;
-- Synthetic current company actor from exact-baseline candidate chain only.
insert into app_private.tuktuk_company_access_pilots(company_id,project_id,manager_user_id,enabled) values(current_setting('vquote.ca')::uuid,'00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000240',true);
insert into app_private.tuktuk_company_intake_policy_v3 values(current_setting('vquote.ca')::uuid,true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',true);
select app_private.tuktuk_company_submit_intake_v3(current_setting('vquote.ca')::uuid,gen_random_uuid(),'[{"parcel_key":"PX","recipient_name":"Persona prueba","address":"Calle prueba","phone":"55550000","reference":"Esquina","weight_g":2000,"length_mm":150,"width_mm":200,"height_mm":150}]') intake \gset
select set_config('mat.intake',:'intake',true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',true);
select app_private.tuktuk_company_review_intake_load_v3('00000000-0000-0000-0000-000000000100',:'intake',gen_random_uuid(),'[]');
select app_private.tuktuk_company_admin_save_route_draft_v4('00000000-0000-0000-0000-000000000100',:'intake',null,gen_random_uuid(),'Almacén ficticio',to_char((clock_timestamp()+interval '30 minutes') at time zone 'America/Havana','YYYY-MM-DD"T"HH24:MI'),'[{"vehicle_type":"triciclo","parcel_keys":["PX"]}]')->>'id' draft \gset
select set_config('mat.draft',:'draft',true);
do $$begin
 begin perform app_private.tuktuk_company_materialize_latest_draft_v4(current_setting('vquote.ca')::uuid,current_setting('mat.intake')::uuid,current_setting('mat.draft')::uuid,gen_random_uuid());raise exception 'operator impersonated company';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',true);
do $$declare q jsonb; x jsonb;begin
 q:=app_private.tuktuk_company_portal_intake_progress_v4(current_setting('vquote.ca')::uuid,25);
 if not exists(select 1 from jsonb_array_elements(q) a where a->>'id'=current_setting('mat.intake') and a->>'draft_id'=current_setting('mat.draft') and a->>'state'='route_draft_ready' and a->>'route_count'='1') then raise exception 'draft not visible to company %',q;end if;
 x:=app_private.tuktuk_company_materialize_latest_draft_v4(current_setting('vquote.ca')::uuid,current_setting('mat.intake')::uuid,current_setting('mat.draft')::uuid,'00000000-0000-0000-0000-000000000761');
 if x<>app_private.tuktuk_company_materialize_latest_draft_v4(current_setting('vquote.ca')::uuid,current_setting('mat.intake')::uuid,current_setting('mat.draft')::uuid,'00000000-0000-0000-0000-000000000761') then raise exception 'request retry';end if;
 if not exists(select 1 from public.tuktuk_company_parcels p join public.tuktuk_company_route_plan_parcels l on l.parcel_id=p.id where p.order_id=(x->>'order_id')::uuid and l.plan_id=(x->>'plan_id')::uuid and p.parcel_key='PX' and p.recipient_name='Persona prueba' and l.weight_g=2000) then raise exception 'exact materialization missing';end if;
 if exists(select 1 from app_private.tuktuk_company_order_quotes where order_id=(x->>'order_id')::uuid) then raise exception 'premature quote';end if;
 q:=app_private.tuktuk_company_portal_intake_progress_v4(current_setting('vquote.ca')::uuid,25);
 if not exists(select 1 from jsonb_array_elements(q) a where a->>'id'=current_setting('mat.intake') and a->>'state'='plan_confirmed') then raise exception 'confirmed plan not reflected';end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',true);
do $$begin
 begin perform app_private.tuktuk_company_admin_save_route_draft_v4('00000000-0000-0000-0000-000000000100',current_setting('mat.intake')::uuid,current_setting('mat.draft')::uuid,gen_random_uuid(),'Otro almacén',to_char((clock_timestamp()+interval '40 minutes') at time zone 'America/Havana','YYYY-MM-DD"T"HH24:MI'),'[{"vehicle_type":"moto","parcel_keys":["PX"]}]');raise exception 'materialized route revised';exception when invalid_parameter_value then null;end;
end $$;
rollback;
\echo PASS: real intake plus latest admin plan becomes exact company-owned draft; no impersonation, charge, quote or native service.
