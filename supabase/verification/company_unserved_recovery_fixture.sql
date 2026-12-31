\set ON_ERROR_STOP on
\ir ../../docs/security/tuktuk-company-unserved-recovery-v7-candidate.sql
begin;
-- Same-day helper regression must stay within one Havana service day even
-- when CI starts near midnight. Freeze a local synthetic schedule anchor;
-- when less than two hours remain, use the next local day for all four routes.
select set_config('rec.fixture_service_anchor',case when timezone('America/Havana',clock_timestamp())::time>=time '22:00' then (date_trunc('day',timezone('America/Havana',clock_timestamp()))+interval '1 day')::text else timezone('America/Havana',clock_timestamp())::text end,true);
-- This final fixture runs in a new psql session after concurrent checks.
select set_config('vquote.ca',(select id::text from public.tuktuk_company_accounts where name='Print Market verified fixture'),true);
select set_config('vquote.order',(select o.id::text from public.tuktuk_company_orders o join public.tuktuk_company_parcels p on p.order_id=o.id where o.company_id=current_setting('vquote.ca')::uuid and p.parcel_key='Q1'),true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',true);
do $$begin
 if has_function_privilege('authenticated','public.admin_tuktuk_company_cancel_unserved_order_v7(uuid,uuid,text,uuid)','execute')
 or has_function_privilege('authenticated','app_private.tuktuk_company_record_effective_helper_v7(uuid,uuid,date,uuid,uuid,bigint)','execute')
 or has_function_privilege('authenticated','public.admin_tuktuk_company_dispatch_routes_v5(uuid,uuid)','execute') then raise exception 'premature recovery grant';end if;
 begin perform app_private.tuktuk_company_cancel_unserved_order_v7('00000000-0000-0000-0000-000000000100',current_setting('vquote.order')::uuid,'Fixture with custody',gen_random_uuid());raise exception 'accepted/custody order cancelled';exception when invalid_parameter_value then if sqlerrm not like '%RECOVERY_CUSTODY_REQUIRES_INCIDENT%' then raise;end if;end;
end $$;
-- Additional entirely synthetic paid, verified compatible driver for recovery.
insert into auth.users(id,email,email_confirmed_at) values('00000000-0000-0000-0000-000000000803','recovery-driver@example.test',now());
insert into public.profiles(id,email,display_name) values('00000000-0000-0000-0000-000000000803','recovery-driver@example.test','Conductor prueba Recuperación');
insert into public.driver_profiles values('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000803','active',null,now());
insert into app_private.marketplace_driver_promo_profiles values('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000803',null);
insert into app_private.fixture_driver_finance values('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000803',1000,0,true,true);
insert into public.vehicles(project_id,id,category_code,marketplace_status,deleted_at,cargo_capacity_kg,cargo_volume_m3,cargo_length_cm,cargo_width_cm,cargo_height_cm,owner_user_id)
 select project_id,'fixture-recovery','tricycle',marketplace_status,deleted_at,30,cargo_volume_m3,cargo_length_cm,cargo_width_cm,cargo_height_cm,'00000000-0000-0000-0000-000000000803'::uuid from public.vehicles where id='fixture-tricycle';
insert into public.vehicle_services(project_id,vehicle_id,service_code,enabled) select project_id,'fixture-recovery',service_code,enabled from public.vehicle_services where vehicle_id='fixture-tricycle';
insert into public.driver_vehicle_assignments values('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000803','fixture-recovery',true,true,true);
insert into public.topups values('00000000-0000-0000-0000-000000001980','00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000803','confirmed','CUP');
insert into public.wallet_transactions(project_id,source_id,source_type,amount_delta,user_id,currency,real_delta) values('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000001980','topup',1000,'00000000-0000-0000-0000-000000000803','CUP',1000);
insert into app_private.tuktuk_company_access_pilots(company_id,project_id,manager_user_id,enabled) values(current_setting('vquote.ca')::uuid,'00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000240',true);
insert into app_private.tuktuk_company_intake_policy_v3 values(current_setting('vquote.ca')::uuid,true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',true);
select app_private.tuktuk_company_submit_intake_v3(current_setting('vquote.ca')::uuid,gen_random_uuid(),'[{"parcel_key":"PX","recipient_name":"Persona prueba","address":"Calle prueba","phone":"55550000","reference":"Esquina","weight_g":2000,"length_mm":150,"width_mm":200,"height_mm":150}]') intake \gset
select set_config('mat.intake',:'intake',true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',true);
select app_private.tuktuk_company_review_intake_load_v3('00000000-0000-0000-0000-000000000100',:'intake',gen_random_uuid(),'[]');
select app_private.tuktuk_company_admin_save_route_draft_v4('00000000-0000-0000-0000-000000000100',:'intake',null,gen_random_uuid(),'Almacén ficticio',to_char(current_setting('rec.fixture_service_anchor')::timestamp+interval '30 minutes','YYYY-MM-DD"T"HH24:MI'),'[{"vehicle_type":"triciclo","parcel_keys":["PX"]}]')->>'id' draft \gset
select set_config('mat.draft',:'draft',true);
do $$begin
 begin perform app_private.tuktuk_company_materialize_latest_draft_v4(current_setting('vquote.ca')::uuid,current_setting('mat.intake')::uuid,current_setting('mat.draft')::uuid,gen_random_uuid());raise exception 'operator impersonated company';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',true);
do $$declare q jsonb; x jsonb;begin
 q:=app_private.tuktuk_company_portal_intake_progress_v4(current_setting('vquote.ca')::uuid,25);
 if not exists(select 1 from jsonb_array_elements(q) a where a->>'id'=current_setting('mat.intake') and a->>'draft_id'=current_setting('mat.draft') and a->>'state'='route_draft_ready' and a->>'route_count'='1') then raise exception 'draft not visible to company %',q;end if;
 x:=app_private.tuktuk_company_materialize_latest_draft_v4(current_setting('vquote.ca')::uuid,current_setting('mat.intake')::uuid,current_setting('mat.draft')::uuid,'00000000-0000-0000-0000-000000001761');
 if x<>app_private.tuktuk_company_materialize_latest_draft_v4(current_setting('vquote.ca')::uuid,current_setting('mat.intake')::uuid,current_setting('mat.draft')::uuid,'00000000-0000-0000-0000-000000001761') then raise exception 'request retry';end if;
 if not exists(select 1 from public.tuktuk_company_parcels p join public.tuktuk_company_route_plan_parcels l on l.parcel_id=p.id where p.order_id=(x->>'order_id')::uuid and l.plan_id=(x->>'plan_id')::uuid and p.parcel_key='PX' and p.recipient_name='Persona prueba' and l.weight_g=2000) then raise exception 'exact materialization missing';end if;
 if exists(select 1 from app_private.tuktuk_company_order_quotes where order_id=(x->>'order_id')::uuid) then raise exception 'premature quote';end if;
 q:=app_private.tuktuk_company_portal_intake_progress_v4(current_setting('vquote.ca')::uuid,25);
 if not exists(select 1 from jsonb_array_elements(q) a where a->>'id'=current_setting('mat.intake') and a->>'state'='plan_confirmed') then raise exception 'confirmed plan not reflected';end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',true);
do $$begin
 begin perform app_private.tuktuk_company_admin_save_route_draft_v4('00000000-0000-0000-0000-000000000100',current_setting('mat.intake')::uuid,current_setting('mat.draft')::uuid,gen_random_uuid(),'Otro almacén',to_char((clock_timestamp()+interval '40 minutes') at time zone 'America/Havana','YYYY-MM-DD"T"HH24:MI'),'[{"vehicle_type":"moto","parcel_keys":["PX"]}]');raise exception 'materialized route revised';exception when invalid_parameter_value then null;end;
end $$;

-- Synthetic SQL proof contract; distances are test fixtures only. The trusted Edge graph is tested separately.
select app_private.tuktuk_company_review_osm_point_v4('00000000-0000-0000-0000-000000000100',current_setting('mat.intake')::uuid,current_setting('mat.draft')::uuid,'',23.1000,-82.3700,'Punto confirmado en prueba',gen_random_uuid());
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',true);
do $$
declare m app_private.tuktuk_company_intake_v4_materializations%rowtype;p uuid;r uuid;b uuid;pr uuid;inp jsonb;geo jsonb;
 c uuid:=current_setting('vquote.ca')::uuid; a uuid:='00000000-0000-0000-0000-000000000240';
 ih text:='6d69c4a1b23f974cd94600b1373745eccaebee418659d8a7d6016394964ba40d';gh text:='44d6a9eca010ea655c257243ed04360050f688bb51f384abadff8a578c8eab4d';
 pick jsonb:='{"lat":23.10,"lon":-82.37,"source":"operator_confirmed","label":"Operador"}';
begin
 select * into strict m from app_private.tuktuk_company_intake_v4_materializations where intake_id=current_setting('mat.intake')::uuid;
 select id into strict p from public.tuktuk_company_parcels where order_id=m.order_id;
 select id into strict r from public.tuktuk_company_routes where order_id=m.order_id;
 inp:=app_private.tuktuk_company_osm_input_v4(a,c,m.order_id,m.plan_id);
 if jsonb_array_length(public.service_tuktuk_company_osm_capacity_refs_v4(a,c,m.order_id,m.plan_id))<>1 then raise exception 'capacity route coverage';end if;
 if (inp->'pickup_review'->>'lat')::numeric<>23.1 then raise exception 'review not read back';end if;
 geo:=jsonb_build_array(jsonb_build_object('parcel_id',p,'lat',23.101,'lon',-82.371,'source','openstreetmap','label','Dirección exacta de prueba'));
 begin perform public.service_tuktuk_company_record_osm_geocodes_v4(a,c,m.order_id,m.plan_id,pick,geo,'wrong',gh);raise exception 'untrusted hash accepted';exception when invalid_parameter_value then null;end;
 begin perform public.service_tuktuk_company_record_osm_geocodes_v4(a,c,m.order_id,m.plan_id,jsonb_set(pick,'{lat}','23.12'),geo,ih,gh);raise exception 'reviewed point changed';exception when invalid_parameter_value then null;end;
 begin perform public.service_tuktuk_company_record_osm_geocodes_v4(a,c,m.order_id,m.plan_id,pick,jsonb_set(geo,'{0,source}','"operator_confirmed"'),ih,gh);raise exception 'unreviewed operator point accepted';exception when invalid_parameter_value then null;end;
 b:=public.service_tuktuk_company_record_osm_geocodes_v4(a,c,m.order_id,m.plan_id,pick,geo,ih,gh);
 if not exists(select 1 from app_private.tuktuk_company_geocode_batches x where x.id=b and x.expires_at>x.created_at+interval '15 minutes') then raise exception 'daily proof duration missing';end if;
 pr:=public.service_tuktuk_company_record_osm_route_proof_v4(a,c,m.order_id,m.plan_id,b,jsonb_build_array(jsonb_build_object('route_id',r,'capacity_reference_vehicle_id','fixture-tricycle','legs',jsonb_build_array(jsonb_build_object('parcel_id',p,'distance_m',220,'duration_seconds',60)),'geometry',jsonb_build_array(jsonb_build_object('lat',23.10,'lon',-82.37),jsonb_build_object('lat',23.101,'lon',-82.371)))));
 if public.service_tuktuk_company_existing_osm_proof_v4(a,c,m.order_id,m.plan_id) is distinct from pr then raise exception 'proof retry lookup failed';end if;
 if not exists(select 1 from app_private.tuktuk_company_route_proofs x where x.id=pr and x.provider='openstreetmap' and x.expires_at>x.created_at+interval '15 minutes') then raise exception 'osm proof missing';end if;
 perform app_private.tuktuk_company_verified_proof(a,c,m.order_id,m.plan_id,pr,true);
 if has_function_privilege('authenticated','public.service_tuktuk_company_record_osm_route_proof_v4(uuid,uuid,uuid,uuid,uuid,jsonb)','execute') or has_function_privilege('service_role','public.service_tuktuk_company_record_osm_route_proof_v4(uuid,uuid,uuid,uuid,uuid,jsonb)','execute') then raise exception 'premature caller grant';end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',true);
do $$begin
 begin perform app_private.tuktuk_company_review_osm_point_v4('00000000-0000-0000-0000-000000000100',current_setting('mat.intake')::uuid,current_setting('mat.draft')::uuid,'',23.102,-82.370,'Cambio tardío',gen_random_uuid());raise exception 'review changed after proof';exception when invalid_parameter_value then null;end;
end $$;


select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',true);
do $$
declare m app_private.tuktuk_company_intake_v4_materializations%rowtype; f uuid; c uuid:=current_setting('vquote.ca')::uuid; r jsonb; q uuid; x jsonb;
begin
 select * into strict m from app_private.tuktuk_company_intake_v4_materializations where intake_id=current_setting('mat.intake')::uuid;
 select id into strict f from app_private.tuktuk_company_route_proofs where order_id=m.order_id;
 r:=app_private.tuktuk_company_portal_progress_v5(c,25);
 if not exists(select 1 from jsonb_array_elements(r) a where a->>'id'=m.intake_id::text and a->>'state'='plan_confirmed' and a->>'order_id'=m.order_id::text) then raise exception 'plan progress unavailable';end if;
 x:=app_private.tuktuk_company_portal_quote_action_v5(c,m.intake_id,'quote',f,'00000000-0000-0000-0000-000000001981');
 q:=(x->>'quote_id')::uuid;
 if q is null or (x->>'cup_cents')::bigint<=0 or x ? 'driver_net_cup_cents' or x ? 'commission_cup_cents' then raise exception 'quote projection unsafe %',x;end if;
 if not exists(select 1 from jsonb_array_elements(app_private.tuktuk_company_portal_progress_v5(c,25)) a where a->>'quote_id'=q::text and a->>'state'='quote_ready') then raise exception 'quote not listed';end if;
 x:=app_private.tuktuk_company_portal_quote_action_v5(c,m.intake_id,'accept_quote',q,'00000000-0000-0000-0000-000000001991');
 if x->>'accepted'<>'true' then raise exception 'quote acceptance missing';end if;
 if not exists(select 1 from jsonb_array_elements(app_private.tuktuk_company_portal_progress_v5(c,25)) a where a->>'quote_id'=q::text and a->>'state'='quote_accepted') then raise exception 'acceptance not listed';end if;
 if public.tuktuk_company_portal_receipts_v5(c,m.intake_id)<>'[]'::jsonb then raise exception 'unexpected receipt';end if;
 if has_function_privilege('authenticated','public.tuktuk_company_portal_quote_action_v5(uuid,uuid,text,uuid,uuid)','execute') then raise exception 'premature grant';end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',true);
do $$declare m app_private.tuktuk_company_intake_v4_materializations%rowtype;r jsonb;begin
 select * into strict m from app_private.tuktuk_company_intake_v4_materializations where intake_id=current_setting('mat.intake')::uuid;
 r:=public.admin_tuktuk_company_dispatch_routes_v5('00000000-0000-0000-0000-000000000100',m.order_id);
 if jsonb_array_length(r->'routes')<>1 or r->'routes'->0->>'offer_id' is not null then raise exception 'unexpected admin route %',r;end if;
 begin perform app_private.tuktuk_company_portal_quote_action_v5(current_setting('vquote.ca')::uuid,m.intake_id,'quote',gen_random_uuid(),gen_random_uuid());raise exception 'admin impersonation';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',true);
do $$
declare m app_private.tuktuk_company_intake_v4_materializations%rowtype; va app_private.tuktuk_company_verified_acceptances%rowtype;
 p uuid:='00000000-0000-0000-0000-000000000100'; c uuid:=current_setting('vquote.ca')::uuid; r uuid; a uuid; rev uuid; offer uuid; inputs jsonb; day date;
begin
 select * into strict m from app_private.tuktuk_company_intake_v4_materializations where intake_id=current_setting('mat.intake')::uuid;
 select * into strict va from app_private.tuktuk_company_verified_acceptances where order_id=m.order_id;
 select id into strict r from public.tuktuk_company_routes where order_id=m.order_id;
 a:=app_private.tuktuk_company_dispatch_approve(c,m.order_id,va.plan_id,va.proof_id,va.quote_id,r,gen_random_uuid());
 inputs:=jsonb_build_array(jsonb_build_object('approval_id',a,'driver_id','00000000-0000-0000-0000-000000000803','vehicle_id','fixture-recovery'));
 rev:=(app_private.tuktuk_company_propose_revision_v2(p,m.order_id,inputs,gen_random_uuid())->>'revision_id')::uuid;
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',true);
 perform app_private.tuktuk_company_accept_revision_v2(c,rev,gen_random_uuid());
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',true);
 perform app_private.tuktuk_company_select_accepted_revision_v2(p,rev,gen_random_uuid());
 offer:=app_private.tuktuk_company_issue_private_offer_v2(p,a,gen_random_uuid());
 select service_day into strict day from app_private.tuktuk_company_dispatch_selections_v2 where approval_id=a;
 if day is distinct from current_setting('rec.fixture_service_anchor')::timestamp::date then raise exception 'fixture unexpectedly crossed Havana service day';end if;
 perform set_config('rec.order1',m.order_id::text,true);
 perform set_config('rec.intake1',m.intake_id::text,true);
 perform set_config('rec.approval1',a::text,true);
 perform set_config('rec.rev1',rev::text,true);
 perform set_config('rec.offer1',offer::text,true);
 perform set_config('rec.day',day::text,true);
end $$;

do $$begin
 if (select helper_cup_cents from app_private.tuktuk_company_dispatch_selections_v2 where approval_id=current_setting('rec.approval1')::uuid)<=0 then raise exception 'first helper not awarded';end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',true);
select app_private.tuktuk_company_submit_intake_v3(current_setting('vquote.ca')::uuid,gen_random_uuid(),'[{"parcel_key":"PX","recipient_name":"Persona prueba","address":"Calle prueba","phone":"55550000","reference":"Esquina","weight_g":2000,"length_mm":150,"width_mm":200,"height_mm":150}]') intake \gset
select set_config('mat.intake',:'intake',true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',true);
select app_private.tuktuk_company_review_intake_load_v3('00000000-0000-0000-0000-000000000100',:'intake',gen_random_uuid(),'[]');
select app_private.tuktuk_company_admin_save_route_draft_v4('00000000-0000-0000-0000-000000000100',:'intake',null,gen_random_uuid(),'Almacén ficticio',to_char(current_setting('rec.fixture_service_anchor')::timestamp+interval '60 minutes','YYYY-MM-DD"T"HH24:MI'),'[{"vehicle_type":"triciclo","parcel_keys":["PX"]}]')->>'id' draft \gset
select set_config('mat.draft',:'draft',true);
do $$begin
 begin perform app_private.tuktuk_company_materialize_latest_draft_v4(current_setting('vquote.ca')::uuid,current_setting('mat.intake')::uuid,current_setting('mat.draft')::uuid,gen_random_uuid());raise exception 'operator impersonated company';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',true);
do $$declare q jsonb; x jsonb;begin
 q:=app_private.tuktuk_company_portal_intake_progress_v4(current_setting('vquote.ca')::uuid,25);
 if not exists(select 1 from jsonb_array_elements(q) a where a->>'id'=current_setting('mat.intake') and a->>'draft_id'=current_setting('mat.draft') and a->>'state'='route_draft_ready' and a->>'route_count'='1') then raise exception 'draft not visible to company %',q;end if;
 x:=app_private.tuktuk_company_materialize_latest_draft_v4(current_setting('vquote.ca')::uuid,current_setting('mat.intake')::uuid,current_setting('mat.draft')::uuid,'00000000-0000-0000-0000-000000001762');
 if x<>app_private.tuktuk_company_materialize_latest_draft_v4(current_setting('vquote.ca')::uuid,current_setting('mat.intake')::uuid,current_setting('mat.draft')::uuid,'00000000-0000-0000-0000-000000001762') then raise exception 'request retry';end if;
 if not exists(select 1 from public.tuktuk_company_parcels p join public.tuktuk_company_route_plan_parcels l on l.parcel_id=p.id where p.order_id=(x->>'order_id')::uuid and l.plan_id=(x->>'plan_id')::uuid and p.parcel_key='PX' and p.recipient_name='Persona prueba' and l.weight_g=2000) then raise exception 'exact materialization missing';end if;
 if exists(select 1 from app_private.tuktuk_company_order_quotes where order_id=(x->>'order_id')::uuid) then raise exception 'premature quote';end if;
 q:=app_private.tuktuk_company_portal_intake_progress_v4(current_setting('vquote.ca')::uuid,25);
 if not exists(select 1 from jsonb_array_elements(q) a where a->>'id'=current_setting('mat.intake') and a->>'state'='plan_confirmed') then raise exception 'confirmed plan not reflected';end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',true);
do $$begin
 begin perform app_private.tuktuk_company_admin_save_route_draft_v4('00000000-0000-0000-0000-000000000100',current_setting('mat.intake')::uuid,current_setting('mat.draft')::uuid,gen_random_uuid(),'Otro almacén',to_char((clock_timestamp()+interval '40 minutes') at time zone 'America/Havana','YYYY-MM-DD"T"HH24:MI'),'[{"vehicle_type":"moto","parcel_keys":["PX"]}]');raise exception 'materialized route revised';exception when invalid_parameter_value then null;end;
end $$;

-- Synthetic SQL proof contract; distances are test fixtures only. The trusted Edge graph is tested separately.
select app_private.tuktuk_company_review_osm_point_v4('00000000-0000-0000-0000-000000000100',current_setting('mat.intake')::uuid,current_setting('mat.draft')::uuid,'',23.1000,-82.3700,'Punto confirmado en prueba',gen_random_uuid());
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',true);
do $$
declare m app_private.tuktuk_company_intake_v4_materializations%rowtype;p uuid;r uuid;b uuid;pr uuid;inp jsonb;geo jsonb;
 c uuid:=current_setting('vquote.ca')::uuid; a uuid:='00000000-0000-0000-0000-000000000240';
 ih text:='6d69c4a1b23f974cd94600b1373745eccaebee418659d8a7d6016394964ba40d';gh text:='44d6a9eca010ea655c257243ed04360050f688bb51f384abadff8a578c8eab4d';
 pick jsonb:='{"lat":23.10,"lon":-82.37,"source":"operator_confirmed","label":"Operador"}';
begin
 select * into strict m from app_private.tuktuk_company_intake_v4_materializations where intake_id=current_setting('mat.intake')::uuid;
 select id into strict p from public.tuktuk_company_parcels where order_id=m.order_id;
 select id into strict r from public.tuktuk_company_routes where order_id=m.order_id;
 inp:=app_private.tuktuk_company_osm_input_v4(a,c,m.order_id,m.plan_id);
 if jsonb_array_length(public.service_tuktuk_company_osm_capacity_refs_v4(a,c,m.order_id,m.plan_id))<>1 then raise exception 'capacity route coverage';end if;
 if (inp->'pickup_review'->>'lat')::numeric<>23.1 then raise exception 'review not read back';end if;
 geo:=jsonb_build_array(jsonb_build_object('parcel_id',p,'lat',23.101,'lon',-82.371,'source','openstreetmap','label','Dirección exacta de prueba'));
 begin perform public.service_tuktuk_company_record_osm_geocodes_v4(a,c,m.order_id,m.plan_id,pick,geo,'wrong',gh);raise exception 'untrusted hash accepted';exception when invalid_parameter_value then null;end;
 begin perform public.service_tuktuk_company_record_osm_geocodes_v4(a,c,m.order_id,m.plan_id,jsonb_set(pick,'{lat}','23.12'),geo,ih,gh);raise exception 'reviewed point changed';exception when invalid_parameter_value then null;end;
 begin perform public.service_tuktuk_company_record_osm_geocodes_v4(a,c,m.order_id,m.plan_id,pick,jsonb_set(geo,'{0,source}','"operator_confirmed"'),ih,gh);raise exception 'unreviewed operator point accepted';exception when invalid_parameter_value then null;end;
 b:=public.service_tuktuk_company_record_osm_geocodes_v4(a,c,m.order_id,m.plan_id,pick,geo,ih,gh);
 if not exists(select 1 from app_private.tuktuk_company_geocode_batches x where x.id=b and x.expires_at>x.created_at+interval '15 minutes') then raise exception 'daily proof duration missing';end if;
 pr:=public.service_tuktuk_company_record_osm_route_proof_v4(a,c,m.order_id,m.plan_id,b,jsonb_build_array(jsonb_build_object('route_id',r,'capacity_reference_vehicle_id','fixture-tricycle','legs',jsonb_build_array(jsonb_build_object('parcel_id',p,'distance_m',220,'duration_seconds',60)),'geometry',jsonb_build_array(jsonb_build_object('lat',23.10,'lon',-82.37),jsonb_build_object('lat',23.101,'lon',-82.371)))));
 if public.service_tuktuk_company_existing_osm_proof_v4(a,c,m.order_id,m.plan_id) is distinct from pr then raise exception 'proof retry lookup failed';end if;
 if not exists(select 1 from app_private.tuktuk_company_route_proofs x where x.id=pr and x.provider='openstreetmap' and x.expires_at>x.created_at+interval '15 minutes') then raise exception 'osm proof missing';end if;
 perform app_private.tuktuk_company_verified_proof(a,c,m.order_id,m.plan_id,pr,true);
 if has_function_privilege('authenticated','public.service_tuktuk_company_record_osm_route_proof_v4(uuid,uuid,uuid,uuid,uuid,jsonb)','execute') or has_function_privilege('service_role','public.service_tuktuk_company_record_osm_route_proof_v4(uuid,uuid,uuid,uuid,uuid,jsonb)','execute') then raise exception 'premature caller grant';end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',true);
do $$begin
 begin perform app_private.tuktuk_company_review_osm_point_v4('00000000-0000-0000-0000-000000000100',current_setting('mat.intake')::uuid,current_setting('mat.draft')::uuid,'',23.102,-82.370,'Cambio tardío',gen_random_uuid());raise exception 'review changed after proof';exception when invalid_parameter_value then null;end;
end $$;


select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',true);
do $$
declare m app_private.tuktuk_company_intake_v4_materializations%rowtype; f uuid; c uuid:=current_setting('vquote.ca')::uuid; r jsonb; q uuid; x jsonb;
begin
 select * into strict m from app_private.tuktuk_company_intake_v4_materializations where intake_id=current_setting('mat.intake')::uuid;
 select id into strict f from app_private.tuktuk_company_route_proofs where order_id=m.order_id;
 r:=app_private.tuktuk_company_portal_progress_v5(c,25);
 if not exists(select 1 from jsonb_array_elements(r) a where a->>'id'=m.intake_id::text and a->>'state'='plan_confirmed' and a->>'order_id'=m.order_id::text) then raise exception 'plan progress unavailable';end if;
 x:=app_private.tuktuk_company_portal_quote_action_v5(c,m.intake_id,'quote',f,'00000000-0000-0000-0000-000000001982');
 q:=(x->>'quote_id')::uuid;
 if q is null or (x->>'cup_cents')::bigint<=0 or x ? 'driver_net_cup_cents' or x ? 'commission_cup_cents' then raise exception 'quote projection unsafe %',x;end if;
 if not exists(select 1 from jsonb_array_elements(app_private.tuktuk_company_portal_progress_v5(c,25)) a where a->>'quote_id'=q::text and a->>'state'='quote_ready') then raise exception 'quote not listed';end if;
 x:=app_private.tuktuk_company_portal_quote_action_v5(c,m.intake_id,'accept_quote',q,'00000000-0000-0000-0000-000000001992');
 if x->>'accepted'<>'true' then raise exception 'quote acceptance missing';end if;
 if not exists(select 1 from jsonb_array_elements(app_private.tuktuk_company_portal_progress_v5(c,25)) a where a->>'quote_id'=q::text and a->>'state'='quote_accepted') then raise exception 'acceptance not listed';end if;
 if public.tuktuk_company_portal_receipts_v5(c,m.intake_id)<>'[]'::jsonb then raise exception 'unexpected receipt';end if;
 if has_function_privilege('authenticated','public.tuktuk_company_portal_quote_action_v5(uuid,uuid,text,uuid,uuid)','execute') then raise exception 'premature grant';end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',true);
do $$declare m app_private.tuktuk_company_intake_v4_materializations%rowtype;r jsonb;begin
 select * into strict m from app_private.tuktuk_company_intake_v4_materializations where intake_id=current_setting('mat.intake')::uuid;
 r:=public.admin_tuktuk_company_dispatch_routes_v5('00000000-0000-0000-0000-000000000100',m.order_id);
 if jsonb_array_length(r->'routes')<>1 or r->'routes'->0->>'offer_id' is not null then raise exception 'unexpected admin route %',r;end if;
 begin perform app_private.tuktuk_company_portal_quote_action_v5(current_setting('vquote.ca')::uuid,m.intake_id,'quote',gen_random_uuid(),gen_random_uuid());raise exception 'admin impersonation';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',true);
do $$
declare m app_private.tuktuk_company_intake_v4_materializations%rowtype; va app_private.tuktuk_company_verified_acceptances%rowtype;
 p uuid:='00000000-0000-0000-0000-000000000100'; c uuid:=current_setting('vquote.ca')::uuid; r uuid; a uuid; rev uuid; offer uuid; inputs jsonb; day date;
begin
 select * into strict m from app_private.tuktuk_company_intake_v4_materializations where intake_id=current_setting('mat.intake')::uuid;
 select * into strict va from app_private.tuktuk_company_verified_acceptances where order_id=m.order_id;
 select id into strict r from public.tuktuk_company_routes where order_id=m.order_id;
 a:=app_private.tuktuk_company_dispatch_approve(c,m.order_id,va.plan_id,va.proof_id,va.quote_id,r,gen_random_uuid());
 inputs:=jsonb_build_array(jsonb_build_object('approval_id',a,'driver_id','00000000-0000-0000-0000-000000000803','vehicle_id','fixture-recovery'));
 rev:=(app_private.tuktuk_company_propose_revision_v2(p,m.order_id,inputs,gen_random_uuid())->>'revision_id')::uuid;
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',true);
 perform app_private.tuktuk_company_accept_revision_v2(c,rev,gen_random_uuid());
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',true);
 perform app_private.tuktuk_company_select_accepted_revision_v2(p,rev,gen_random_uuid());
 offer:=app_private.tuktuk_company_issue_private_offer_v2(p,a,gen_random_uuid());
 select service_day into strict day from app_private.tuktuk_company_dispatch_selections_v2 where approval_id=a;
 if day is distinct from current_setting('rec.fixture_service_anchor')::timestamp::date then raise exception 'fixture unexpectedly crossed Havana service day';end if;
 perform set_config('rec.order2',m.order_id::text,true);
 perform set_config('rec.intake2',m.intake_id::text,true);
 perform set_config('rec.approval2',a::text,true);
 perform set_config('rec.rev2',rev::text,true);
 perform set_config('rec.offer2',offer::text,true);
 perform set_config('rec.day',day::text,true);
end $$;

do $$
declare p uuid:='00000000-0000-0000-0000-000000000100'; c uuid:=current_setting('vquote.ca')::uuid; a uuid:=current_setting('rec.order1')::uuid; b uuid:=current_setting('rec.order2')::uuid; k uuid:=gen_random_uuid(); d uuid:='00000000-0000-0000-0000-000000000803'; day date:=current_setting('rec.day')::date;
begin
 if (select helper_cup_cents from app_private.tuktuk_company_dispatch_selections_v2 where approval_id=current_setting('rec.approval2')::uuid)<>0 then raise exception 'second helper double-awarded';end if;
 begin perform app_private.tuktuk_company_cancel_unserved_order_v7(p,a,'Cancel first unserved',gen_random_uuid());raise exception 'helper dependency cancellation admitted';exception when invalid_parameter_value then if sqlerrm not like '%RECOVERY_HELPER_DEPENDENCY_REVIEW%' then raise;end if;end;
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',true);
 begin perform app_private.tuktuk_company_cancel_unserved_order_v7(p,b,'Company may not cancel',gen_random_uuid());raise exception 'company actor cancelled';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',true);
 perform app_private.tuktuk_company_cancel_unserved_order_v7(p,b,'Cancel dependent unserved',gen_random_uuid());
 if app_private.tuktuk_company_cancel_unserved_order_v7(p,a,'Cancel first unserved',k)<>a or app_private.tuktuk_company_cancel_unserved_order_v7(p,a,'Cancel first unserved',k)<>a then raise exception 'recovery not idempotent';end if;
 if exists(select 1 from app_private.tuktuk_company_effective_helper_v7(p,d,day)) then raise exception 'cancelled helper still effective';end if;
 if not exists(select 1 from app_private.tuktuk_company_daily_helper_candidates where first_approval_id=current_setting('rec.approval1')::uuid) then raise exception 'immutable helper history removed';end if;
 if (select count(*) from app_private.tuktuk_company_private_offer_events_v2 where offer_id in (current_setting('rec.offer1')::uuid,current_setting('rec.offer2')::uuid) and event='cancelled')<>2 then raise exception 'open offers not terminal';end if;
 begin perform app_private.tuktuk_company_issue_private_offer_v2(p,current_setting('rec.approval1')::uuid,gen_random_uuid());raise exception 'cancelled approval issued';exception when invalid_parameter_value then if sqlerrm not like '%COMPANY_ORDER_CANCELLED%' then raise;end if;end;
 begin perform app_private.tuktuk_company_select_accepted_revision_v2(p,current_setting('rec.rev1')::uuid,gen_random_uuid());raise exception 'cancelled selection reused';exception when invalid_parameter_value then if sqlerrm not like '%COMPANY_ORDER_CANCELLED%' then raise;end if;end;
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',true);
 if not exists(select 1 from jsonb_array_elements(app_private.tuktuk_company_portal_progress_v5(c,25)) z where z->>'id'=current_setting('rec.intake1') and z->>'state'='cancelled') then raise exception 'company cancellation not visible';end if;
 begin perform app_private.tuktuk_company_portal_quote_action_v5(c,current_setting('rec.intake1')::uuid,'accept_revision',current_setting('rec.rev1')::uuid,gen_random_uuid());raise exception 'cancelled quote accepted';exception when invalid_parameter_value then if sqlerrm not like '%COMPANY_ORDER_CANCELLED%' then raise;end if;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',true);
select app_private.tuktuk_company_submit_intake_v3(current_setting('vquote.ca')::uuid,gen_random_uuid(),'[{"parcel_key":"PX","recipient_name":"Persona prueba","address":"Calle prueba","phone":"55550000","reference":"Esquina","weight_g":2000,"length_mm":150,"width_mm":200,"height_mm":150}]') intake \gset
select set_config('mat.intake',:'intake',true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',true);
select app_private.tuktuk_company_review_intake_load_v3('00000000-0000-0000-0000-000000000100',:'intake',gen_random_uuid(),'[]');
select app_private.tuktuk_company_admin_save_route_draft_v4('00000000-0000-0000-0000-000000000100',:'intake',null,gen_random_uuid(),'Almacén ficticio',to_char(current_setting('rec.fixture_service_anchor')::timestamp+interval '90 minutes','YYYY-MM-DD"T"HH24:MI'),'[{"vehicle_type":"triciclo","parcel_keys":["PX"]}]')->>'id' draft \gset
select set_config('mat.draft',:'draft',true);
do $$begin
 begin perform app_private.tuktuk_company_materialize_latest_draft_v4(current_setting('vquote.ca')::uuid,current_setting('mat.intake')::uuid,current_setting('mat.draft')::uuid,gen_random_uuid());raise exception 'operator impersonated company';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',true);
do $$declare q jsonb; x jsonb;begin
 q:=app_private.tuktuk_company_portal_intake_progress_v4(current_setting('vquote.ca')::uuid,25);
 if not exists(select 1 from jsonb_array_elements(q) a where a->>'id'=current_setting('mat.intake') and a->>'draft_id'=current_setting('mat.draft') and a->>'state'='route_draft_ready' and a->>'route_count'='1') then raise exception 'draft not visible to company %',q;end if;
 x:=app_private.tuktuk_company_materialize_latest_draft_v4(current_setting('vquote.ca')::uuid,current_setting('mat.intake')::uuid,current_setting('mat.draft')::uuid,'00000000-0000-0000-0000-000000001763');
 if x<>app_private.tuktuk_company_materialize_latest_draft_v4(current_setting('vquote.ca')::uuid,current_setting('mat.intake')::uuid,current_setting('mat.draft')::uuid,'00000000-0000-0000-0000-000000001763') then raise exception 'request retry';end if;
 if not exists(select 1 from public.tuktuk_company_parcels p join public.tuktuk_company_route_plan_parcels l on l.parcel_id=p.id where p.order_id=(x->>'order_id')::uuid and l.plan_id=(x->>'plan_id')::uuid and p.parcel_key='PX' and p.recipient_name='Persona prueba' and l.weight_g=2000) then raise exception 'exact materialization missing';end if;
 if exists(select 1 from app_private.tuktuk_company_order_quotes where order_id=(x->>'order_id')::uuid) then raise exception 'premature quote';end if;
 q:=app_private.tuktuk_company_portal_intake_progress_v4(current_setting('vquote.ca')::uuid,25);
 if not exists(select 1 from jsonb_array_elements(q) a where a->>'id'=current_setting('mat.intake') and a->>'state'='plan_confirmed') then raise exception 'confirmed plan not reflected';end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',true);
do $$begin
 begin perform app_private.tuktuk_company_admin_save_route_draft_v4('00000000-0000-0000-0000-000000000100',current_setting('mat.intake')::uuid,current_setting('mat.draft')::uuid,gen_random_uuid(),'Otro almacén',to_char((clock_timestamp()+interval '40 minutes') at time zone 'America/Havana','YYYY-MM-DD"T"HH24:MI'),'[{"vehicle_type":"moto","parcel_keys":["PX"]}]');raise exception 'materialized route revised';exception when invalid_parameter_value then null;end;
end $$;

-- Synthetic SQL proof contract; distances are test fixtures only. The trusted Edge graph is tested separately.
select app_private.tuktuk_company_review_osm_point_v4('00000000-0000-0000-0000-000000000100',current_setting('mat.intake')::uuid,current_setting('mat.draft')::uuid,'',23.1000,-82.3700,'Punto confirmado en prueba',gen_random_uuid());
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',true);
do $$
declare m app_private.tuktuk_company_intake_v4_materializations%rowtype;p uuid;r uuid;b uuid;pr uuid;inp jsonb;geo jsonb;
 c uuid:=current_setting('vquote.ca')::uuid; a uuid:='00000000-0000-0000-0000-000000000240';
 ih text:='6d69c4a1b23f974cd94600b1373745eccaebee418659d8a7d6016394964ba40d';gh text:='44d6a9eca010ea655c257243ed04360050f688bb51f384abadff8a578c8eab4d';
 pick jsonb:='{"lat":23.10,"lon":-82.37,"source":"operator_confirmed","label":"Operador"}';
begin
 select * into strict m from app_private.tuktuk_company_intake_v4_materializations where intake_id=current_setting('mat.intake')::uuid;
 select id into strict p from public.tuktuk_company_parcels where order_id=m.order_id;
 select id into strict r from public.tuktuk_company_routes where order_id=m.order_id;
 inp:=app_private.tuktuk_company_osm_input_v4(a,c,m.order_id,m.plan_id);
 if jsonb_array_length(public.service_tuktuk_company_osm_capacity_refs_v4(a,c,m.order_id,m.plan_id))<>1 then raise exception 'capacity route coverage';end if;
 if (inp->'pickup_review'->>'lat')::numeric<>23.1 then raise exception 'review not read back';end if;
 geo:=jsonb_build_array(jsonb_build_object('parcel_id',p,'lat',23.101,'lon',-82.371,'source','openstreetmap','label','Dirección exacta de prueba'));
 begin perform public.service_tuktuk_company_record_osm_geocodes_v4(a,c,m.order_id,m.plan_id,pick,geo,'wrong',gh);raise exception 'untrusted hash accepted';exception when invalid_parameter_value then null;end;
 begin perform public.service_tuktuk_company_record_osm_geocodes_v4(a,c,m.order_id,m.plan_id,jsonb_set(pick,'{lat}','23.12'),geo,ih,gh);raise exception 'reviewed point changed';exception when invalid_parameter_value then null;end;
 begin perform public.service_tuktuk_company_record_osm_geocodes_v4(a,c,m.order_id,m.plan_id,pick,jsonb_set(geo,'{0,source}','"operator_confirmed"'),ih,gh);raise exception 'unreviewed operator point accepted';exception when invalid_parameter_value then null;end;
 b:=public.service_tuktuk_company_record_osm_geocodes_v4(a,c,m.order_id,m.plan_id,pick,geo,ih,gh);
 if not exists(select 1 from app_private.tuktuk_company_geocode_batches x where x.id=b and x.expires_at>x.created_at+interval '15 minutes') then raise exception 'daily proof duration missing';end if;
 pr:=public.service_tuktuk_company_record_osm_route_proof_v4(a,c,m.order_id,m.plan_id,b,jsonb_build_array(jsonb_build_object('route_id',r,'capacity_reference_vehicle_id','fixture-tricycle','legs',jsonb_build_array(jsonb_build_object('parcel_id',p,'distance_m',220,'duration_seconds',60)),'geometry',jsonb_build_array(jsonb_build_object('lat',23.10,'lon',-82.37),jsonb_build_object('lat',23.101,'lon',-82.371)))));
 if public.service_tuktuk_company_existing_osm_proof_v4(a,c,m.order_id,m.plan_id) is distinct from pr then raise exception 'proof retry lookup failed';end if;
 if not exists(select 1 from app_private.tuktuk_company_route_proofs x where x.id=pr and x.provider='openstreetmap' and x.expires_at>x.created_at+interval '15 minutes') then raise exception 'osm proof missing';end if;
 perform app_private.tuktuk_company_verified_proof(a,c,m.order_id,m.plan_id,pr,true);
 if has_function_privilege('authenticated','public.service_tuktuk_company_record_osm_route_proof_v4(uuid,uuid,uuid,uuid,uuid,jsonb)','execute') or has_function_privilege('service_role','public.service_tuktuk_company_record_osm_route_proof_v4(uuid,uuid,uuid,uuid,uuid,jsonb)','execute') then raise exception 'premature caller grant';end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',true);
do $$begin
 begin perform app_private.tuktuk_company_review_osm_point_v4('00000000-0000-0000-0000-000000000100',current_setting('mat.intake')::uuid,current_setting('mat.draft')::uuid,'',23.102,-82.370,'Cambio tardío',gen_random_uuid());raise exception 'review changed after proof';exception when invalid_parameter_value then null;end;
end $$;


select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',true);
do $$
declare m app_private.tuktuk_company_intake_v4_materializations%rowtype; f uuid; c uuid:=current_setting('vquote.ca')::uuid; r jsonb; q uuid; x jsonb;
begin
 select * into strict m from app_private.tuktuk_company_intake_v4_materializations where intake_id=current_setting('mat.intake')::uuid;
 select id into strict f from app_private.tuktuk_company_route_proofs where order_id=m.order_id;
 r:=app_private.tuktuk_company_portal_progress_v5(c,25);
 if not exists(select 1 from jsonb_array_elements(r) a where a->>'id'=m.intake_id::text and a->>'state'='plan_confirmed' and a->>'order_id'=m.order_id::text) then raise exception 'plan progress unavailable';end if;
 x:=app_private.tuktuk_company_portal_quote_action_v5(c,m.intake_id,'quote',f,'00000000-0000-0000-0000-000000001983');
 q:=(x->>'quote_id')::uuid;
 if q is null or (x->>'cup_cents')::bigint<=0 or x ? 'driver_net_cup_cents' or x ? 'commission_cup_cents' then raise exception 'quote projection unsafe %',x;end if;
 if not exists(select 1 from jsonb_array_elements(app_private.tuktuk_company_portal_progress_v5(c,25)) a where a->>'quote_id'=q::text and a->>'state'='quote_ready') then raise exception 'quote not listed';end if;
 x:=app_private.tuktuk_company_portal_quote_action_v5(c,m.intake_id,'accept_quote',q,'00000000-0000-0000-0000-000000001993');
 if x->>'accepted'<>'true' then raise exception 'quote acceptance missing';end if;
 if not exists(select 1 from jsonb_array_elements(app_private.tuktuk_company_portal_progress_v5(c,25)) a where a->>'quote_id'=q::text and a->>'state'='quote_accepted') then raise exception 'acceptance not listed';end if;
 if public.tuktuk_company_portal_receipts_v5(c,m.intake_id)<>'[]'::jsonb then raise exception 'unexpected receipt';end if;
 if has_function_privilege('authenticated','public.tuktuk_company_portal_quote_action_v5(uuid,uuid,text,uuid,uuid)','execute') then raise exception 'premature grant';end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',true);
do $$declare m app_private.tuktuk_company_intake_v4_materializations%rowtype;r jsonb;begin
 select * into strict m from app_private.tuktuk_company_intake_v4_materializations where intake_id=current_setting('mat.intake')::uuid;
 r:=public.admin_tuktuk_company_dispatch_routes_v5('00000000-0000-0000-0000-000000000100',m.order_id);
 if jsonb_array_length(r->'routes')<>1 or r->'routes'->0->>'offer_id' is not null then raise exception 'unexpected admin route %',r;end if;
 begin perform app_private.tuktuk_company_portal_quote_action_v5(current_setting('vquote.ca')::uuid,m.intake_id,'quote',gen_random_uuid(),gen_random_uuid());raise exception 'admin impersonation';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',true);
do $$
declare m app_private.tuktuk_company_intake_v4_materializations%rowtype; va app_private.tuktuk_company_verified_acceptances%rowtype;
 p uuid:='00000000-0000-0000-0000-000000000100'; c uuid:=current_setting('vquote.ca')::uuid; r uuid; a uuid; rev uuid; offer uuid; inputs jsonb; day date;
begin
 select * into strict m from app_private.tuktuk_company_intake_v4_materializations where intake_id=current_setting('mat.intake')::uuid;
 select * into strict va from app_private.tuktuk_company_verified_acceptances where order_id=m.order_id;
 select id into strict r from public.tuktuk_company_routes where order_id=m.order_id;
 a:=app_private.tuktuk_company_dispatch_approve(c,m.order_id,va.plan_id,va.proof_id,va.quote_id,r,gen_random_uuid());
 inputs:=jsonb_build_array(jsonb_build_object('approval_id',a,'driver_id','00000000-0000-0000-0000-000000000803','vehicle_id','fixture-recovery'));
 rev:=(app_private.tuktuk_company_propose_revision_v2(p,m.order_id,inputs,gen_random_uuid())->>'revision_id')::uuid;
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',true);
 perform app_private.tuktuk_company_accept_revision_v2(c,rev,gen_random_uuid());
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',true);
 perform app_private.tuktuk_company_select_accepted_revision_v2(p,rev,gen_random_uuid());
 offer:=app_private.tuktuk_company_issue_private_offer_v2(p,a,gen_random_uuid());
 select service_day into strict day from app_private.tuktuk_company_dispatch_selections_v2 where approval_id=a;
 if day is distinct from current_setting('rec.fixture_service_anchor')::timestamp::date then raise exception 'fixture unexpectedly crossed Havana service day';end if;
 perform set_config('rec.order3',m.order_id::text,true);
 perform set_config('rec.intake3',m.intake_id::text,true);
 perform set_config('rec.approval3',a::text,true);
 perform set_config('rec.rev3',rev::text,true);
 perform set_config('rec.offer3',offer::text,true);
 perform set_config('rec.day',day::text,true);
end $$;

do $$declare p uuid:='00000000-0000-0000-0000-000000000100';d uuid:='00000000-0000-0000-0000-000000000803';day date:=current_setting('rec.day')::date;begin
 if (select count(*) from app_private.tuktuk_company_effective_helper_v7(p,d,day))<>1 or not exists(select 1 from app_private.tuktuk_company_effective_helper_v7(p,d,day) where first_approval_id=current_setting('rec.approval3')::uuid and helper_gross_cup_cents>0) then raise exception 'same-day helper not safely restored';end if;
 if (select count(*) from app_private.tuktuk_company_helper_reallocations_v7 where project_id=p and driver_id=d and service_day=day)<>1 or (select count(*) from app_private.tuktuk_company_daily_helper_candidates where project_id=p and driver_id=d and service_day=day)<>1 then raise exception 'helper ledger history not preserved';end if;
 if exists(select 1 from app_private.tuktuk_company_execution_links where order_id in (current_setting('rec.order1')::uuid,current_setting('rec.order2')::uuid,current_setting('rec.order3')::uuid)) then raise exception 'test activated real execution';end if;
end $$;
\if :{?isolated_recovery_concurrency}
-- This branch is only used by the disposable CI database; never run on production.
-- A fourth independent route provides the cancellation-first race, then the third
-- provides the acceptance-first race. Preserve the original assertions above.
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',true);
select app_private.tuktuk_company_submit_intake_v3(current_setting('vquote.ca')::uuid,gen_random_uuid(),'[{"parcel_key":"PX","recipient_name":"Persona prueba","address":"Calle prueba","phone":"55550000","reference":"Esquina","weight_g":2000,"length_mm":150,"width_mm":200,"height_mm":150}]') intake \gset
select set_config('mat.intake',:'intake',true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',true);
select app_private.tuktuk_company_review_intake_load_v3('00000000-0000-0000-0000-000000000100',:'intake',gen_random_uuid(),'[]');
select app_private.tuktuk_company_admin_save_route_draft_v4('00000000-0000-0000-0000-000000000100',:'intake',null,gen_random_uuid(),'Almacén ficticio',to_char(current_setting('rec.fixture_service_anchor')::timestamp+interval '120 minutes','YYYY-MM-DD"T"HH24:MI'),'[{"vehicle_type":"triciclo","parcel_keys":["PX"]}]')->>'id' draft \gset
select set_config('mat.draft',:'draft',true);
do $$begin
 begin perform app_private.tuktuk_company_materialize_latest_draft_v4(current_setting('vquote.ca')::uuid,current_setting('mat.intake')::uuid,current_setting('mat.draft')::uuid,gen_random_uuid());raise exception 'operator impersonated company';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',true);
do $$declare q jsonb; x jsonb;begin
 q:=app_private.tuktuk_company_portal_intake_progress_v4(current_setting('vquote.ca')::uuid,25);
 if not exists(select 1 from jsonb_array_elements(q) a where a->>'id'=current_setting('mat.intake') and a->>'draft_id'=current_setting('mat.draft') and a->>'state'='route_draft_ready' and a->>'route_count'='1') then raise exception 'draft not visible to company %',q;end if;
 x:=app_private.tuktuk_company_materialize_latest_draft_v4(current_setting('vquote.ca')::uuid,current_setting('mat.intake')::uuid,current_setting('mat.draft')::uuid,'00000000-0000-0000-0000-000000001764');
 if x<>app_private.tuktuk_company_materialize_latest_draft_v4(current_setting('vquote.ca')::uuid,current_setting('mat.intake')::uuid,current_setting('mat.draft')::uuid,'00000000-0000-0000-0000-000000001764') then raise exception 'request retry';end if;
 if not exists(select 1 from public.tuktuk_company_parcels p join public.tuktuk_company_route_plan_parcels l on l.parcel_id=p.id where p.order_id=(x->>'order_id')::uuid and l.plan_id=(x->>'plan_id')::uuid and p.parcel_key='PX' and p.recipient_name='Persona prueba' and l.weight_g=2000) then raise exception 'exact materialization missing';end if;
 if exists(select 1 from app_private.tuktuk_company_order_quotes where order_id=(x->>'order_id')::uuid) then raise exception 'premature quote';end if;
 q:=app_private.tuktuk_company_portal_intake_progress_v4(current_setting('vquote.ca')::uuid,25);
 if not exists(select 1 from jsonb_array_elements(q) a where a->>'id'=current_setting('mat.intake') and a->>'state'='plan_confirmed') then raise exception 'confirmed plan not reflected';end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',true);
do $$begin
 begin perform app_private.tuktuk_company_admin_save_route_draft_v4('00000000-0000-0000-0000-000000000100',current_setting('mat.intake')::uuid,current_setting('mat.draft')::uuid,gen_random_uuid(),'Otro almacén',to_char((clock_timestamp()+interval '40 minutes') at time zone 'America/Havana','YYYY-MM-DD"T"HH24:MI'),'[{"vehicle_type":"moto","parcel_keys":["PX"]}]');raise exception 'materialized route revised';exception when invalid_parameter_value then null;end;
end $$;

-- Synthetic SQL proof contract; distances are test fixtures only. The trusted Edge graph is tested separately.
select app_private.tuktuk_company_review_osm_point_v4('00000000-0000-0000-0000-000000000100',current_setting('mat.intake')::uuid,current_setting('mat.draft')::uuid,'',23.1000,-82.3700,'Punto confirmado en prueba',gen_random_uuid());
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',true);
do $$
declare m app_private.tuktuk_company_intake_v4_materializations%rowtype;p uuid;r uuid;b uuid;pr uuid;inp jsonb;geo jsonb;
 c uuid:=current_setting('vquote.ca')::uuid; a uuid:='00000000-0000-0000-0000-000000000240';
 ih text:='6d69c4a1b23f974cd94600b1373745eccaebee418659d8a7d6016394964ba40d';gh text:='44d6a9eca010ea655c257243ed04360050f688bb51f384abadff8a578c8eab4d';
 pick jsonb:='{"lat":23.10,"lon":-82.37,"source":"operator_confirmed","label":"Operador"}';
begin
 select * into strict m from app_private.tuktuk_company_intake_v4_materializations where intake_id=current_setting('mat.intake')::uuid;
 select id into strict p from public.tuktuk_company_parcels where order_id=m.order_id;
 select id into strict r from public.tuktuk_company_routes where order_id=m.order_id;
 inp:=app_private.tuktuk_company_osm_input_v4(a,c,m.order_id,m.plan_id);
 if jsonb_array_length(public.service_tuktuk_company_osm_capacity_refs_v4(a,c,m.order_id,m.plan_id))<>1 then raise exception 'capacity route coverage';end if;
 if (inp->'pickup_review'->>'lat')::numeric<>23.1 then raise exception 'review not read back';end if;
 geo:=jsonb_build_array(jsonb_build_object('parcel_id',p,'lat',23.101,'lon',-82.371,'source','openstreetmap','label','Dirección exacta de prueba'));
 begin perform public.service_tuktuk_company_record_osm_geocodes_v4(a,c,m.order_id,m.plan_id,pick,geo,'wrong',gh);raise exception 'untrusted hash accepted';exception when invalid_parameter_value then null;end;
 begin perform public.service_tuktuk_company_record_osm_geocodes_v4(a,c,m.order_id,m.plan_id,jsonb_set(pick,'{lat}','23.12'),geo,ih,gh);raise exception 'reviewed point changed';exception when invalid_parameter_value then null;end;
 begin perform public.service_tuktuk_company_record_osm_geocodes_v4(a,c,m.order_id,m.plan_id,pick,jsonb_set(geo,'{0,source}','"operator_confirmed"'),ih,gh);raise exception 'unreviewed operator point accepted';exception when invalid_parameter_value then null;end;
 b:=public.service_tuktuk_company_record_osm_geocodes_v4(a,c,m.order_id,m.plan_id,pick,geo,ih,gh);
 if not exists(select 1 from app_private.tuktuk_company_geocode_batches x where x.id=b and x.expires_at>x.created_at+interval '15 minutes') then raise exception 'daily proof duration missing';end if;
 pr:=public.service_tuktuk_company_record_osm_route_proof_v4(a,c,m.order_id,m.plan_id,b,jsonb_build_array(jsonb_build_object('route_id',r,'capacity_reference_vehicle_id','fixture-tricycle','legs',jsonb_build_array(jsonb_build_object('parcel_id',p,'distance_m',220,'duration_seconds',60)),'geometry',jsonb_build_array(jsonb_build_object('lat',23.10,'lon',-82.37),jsonb_build_object('lat',23.101,'lon',-82.371)))));
 if public.service_tuktuk_company_existing_osm_proof_v4(a,c,m.order_id,m.plan_id) is distinct from pr then raise exception 'proof retry lookup failed';end if;
 if not exists(select 1 from app_private.tuktuk_company_route_proofs x where x.id=pr and x.provider='openstreetmap' and x.expires_at>x.created_at+interval '15 minutes') then raise exception 'osm proof missing';end if;
 perform app_private.tuktuk_company_verified_proof(a,c,m.order_id,m.plan_id,pr,true);
 if has_function_privilege('authenticated','public.service_tuktuk_company_record_osm_route_proof_v4(uuid,uuid,uuid,uuid,uuid,jsonb)','execute') or has_function_privilege('service_role','public.service_tuktuk_company_record_osm_route_proof_v4(uuid,uuid,uuid,uuid,uuid,jsonb)','execute') then raise exception 'premature caller grant';end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',true);
do $$begin
 begin perform app_private.tuktuk_company_review_osm_point_v4('00000000-0000-0000-0000-000000000100',current_setting('mat.intake')::uuid,current_setting('mat.draft')::uuid,'',23.102,-82.370,'Cambio tardío',gen_random_uuid());raise exception 'review changed after proof';exception when invalid_parameter_value then null;end;
end $$;


select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',true);
do $$
declare m app_private.tuktuk_company_intake_v4_materializations%rowtype; f uuid; c uuid:=current_setting('vquote.ca')::uuid; r jsonb; q uuid; x jsonb;
begin
 select * into strict m from app_private.tuktuk_company_intake_v4_materializations where intake_id=current_setting('mat.intake')::uuid;
 select id into strict f from app_private.tuktuk_company_route_proofs where order_id=m.order_id;
 r:=app_private.tuktuk_company_portal_progress_v5(c,25);
 if not exists(select 1 from jsonb_array_elements(r) a where a->>'id'=m.intake_id::text and a->>'state'='plan_confirmed' and a->>'order_id'=m.order_id::text) then raise exception 'plan progress unavailable';end if;
 x:=app_private.tuktuk_company_portal_quote_action_v5(c,m.intake_id,'quote',f,'00000000-0000-0000-0000-000000001984');
 q:=(x->>'quote_id')::uuid;
 if q is null or (x->>'cup_cents')::bigint<=0 or x ? 'driver_net_cup_cents' or x ? 'commission_cup_cents' then raise exception 'quote projection unsafe %',x;end if;
 if not exists(select 1 from jsonb_array_elements(app_private.tuktuk_company_portal_progress_v5(c,25)) a where a->>'quote_id'=q::text and a->>'state'='quote_ready') then raise exception 'quote not listed';end if;
 x:=app_private.tuktuk_company_portal_quote_action_v5(c,m.intake_id,'accept_quote',q,'00000000-0000-0000-0000-000000001995');
 if x->>'accepted'<>'true' then raise exception 'quote acceptance missing';end if;
 if not exists(select 1 from jsonb_array_elements(app_private.tuktuk_company_portal_progress_v5(c,25)) a where a->>'quote_id'=q::text and a->>'state'='quote_accepted') then raise exception 'acceptance not listed';end if;
 if public.tuktuk_company_portal_receipts_v5(c,m.intake_id)<>'[]'::jsonb then raise exception 'unexpected receipt';end if;
 if has_function_privilege('authenticated','public.tuktuk_company_portal_quote_action_v5(uuid,uuid,text,uuid,uuid)','execute') then raise exception 'premature grant';end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',true);
do $$declare m app_private.tuktuk_company_intake_v4_materializations%rowtype;r jsonb;begin
 select * into strict m from app_private.tuktuk_company_intake_v4_materializations where intake_id=current_setting('mat.intake')::uuid;
 r:=public.admin_tuktuk_company_dispatch_routes_v5('00000000-0000-0000-0000-000000000100',m.order_id);
 if jsonb_array_length(r->'routes')<>1 or r->'routes'->0->>'offer_id' is not null then raise exception 'unexpected admin route %',r;end if;
 begin perform app_private.tuktuk_company_portal_quote_action_v5(current_setting('vquote.ca')::uuid,m.intake_id,'quote',gen_random_uuid(),gen_random_uuid());raise exception 'admin impersonation';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',true);
do $$
declare m app_private.tuktuk_company_intake_v4_materializations%rowtype; va app_private.tuktuk_company_verified_acceptances%rowtype;
 p uuid:='00000000-0000-0000-0000-000000000100'; c uuid:=current_setting('vquote.ca')::uuid; r uuid; a uuid; rev uuid; offer uuid; inputs jsonb; day date;
begin
 select * into strict m from app_private.tuktuk_company_intake_v4_materializations where intake_id=current_setting('mat.intake')::uuid;
 select * into strict va from app_private.tuktuk_company_verified_acceptances where order_id=m.order_id;
 select id into strict r from public.tuktuk_company_routes where order_id=m.order_id;
 a:=app_private.tuktuk_company_dispatch_approve(c,m.order_id,va.plan_id,va.proof_id,va.quote_id,r,gen_random_uuid());
 inputs:=jsonb_build_array(jsonb_build_object('approval_id',a,'driver_id','00000000-0000-0000-0000-000000000803','vehicle_id','fixture-recovery'));
 rev:=(app_private.tuktuk_company_propose_revision_v2(p,m.order_id,inputs,gen_random_uuid())->>'revision_id')::uuid;
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',true);
 perform app_private.tuktuk_company_accept_revision_v2(c,rev,gen_random_uuid());
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',true);
 perform app_private.tuktuk_company_select_accepted_revision_v2(p,rev,gen_random_uuid());
 offer:=app_private.tuktuk_company_issue_private_offer_v2(p,a,gen_random_uuid());
 select service_day into strict day from app_private.tuktuk_company_dispatch_selections_v2 where approval_id=a;
 if day is distinct from current_setting('rec.fixture_service_anchor')::timestamp::date then raise exception 'fixture unexpectedly crossed Havana service day';end if;
 perform set_config('rec.order4',m.order_id::text,true);
 perform set_config('rec.intake4',m.intake_id::text,true);
 perform set_config('rec.approval4',a::text,true);
 perform set_config('rec.rev4',rev::text,true);
 perform set_config('rec.offer4',offer::text,true);
 perform set_config('rec.day',day::text,true);
end $$;
create table app_private.fixture_recovery_race(label text primary key, order_id uuid not null, offer_id uuid not null);
insert into app_private.fixture_recovery_race values
 ('accept_first',current_setting('rec.order3')::uuid,current_setting('rec.offer3')::uuid),
 ('cancel_first',current_setting('rec.order4')::uuid,current_setting('rec.offer4')::uuid);
commit;
\else
rollback;
\endif
\echo PASS: exact intake to cancellation, dependent helper blocks, fresh cotization and append-only same-day reallocation, old snapshots unchanged, no custody/payments.
