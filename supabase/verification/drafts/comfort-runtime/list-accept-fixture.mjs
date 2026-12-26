const { PGlite } = await import(process.env.PGLITE_MODULE || '@electric-sql/pglite');
import { readFileSync } from 'node:fs';
const db=new PGlite();
const root=new URL('../../../',import.meta.url).pathname;
const src=readFileSync(root+'verification/marketplace_comfort_review_draft_fixture.sql','utf8');
await db.exec(src.split('\\ir')[0].replace(/^\\set[^\n]*\n/,''));
await db.exec(readFileSync(root+'migrations/20261226224000_marketplace_comfort_review_draft.sql','utf8'));
await db.exec(`
ALTER TABLE public.vehicle_categories ADD name text,ADD sort_order integer;
ALTER TABLE public.driver_vehicle_assignments ADD accepting_jobs boolean DEFAULT true,ADD is_available boolean DEFAULT true;
ALTER TABLE public.marketplace_pricing_tariffs ADD id uuid DEFAULT gen_random_uuid(), ADD version text,ADD status text,ADD currency text, ADD minimum_price_usd numeric,ADD per_km_price_usd numeric, ADD per_extra_passenger_price_usd numeric, ADD per_stop_price_usd numeric,ADD effective_from timestamptz,ADD effective_to timestamptz,ADD metadata jsonb,ADD created_by uuid,ADD updated_by uuid,ADD updated_at timestamptz;
CREATE TABLE public.project_marketplace_pricing_settings(project_id uuid,engine_enabled boolean,base_currency text,charge_currency text,max_dynamic_adjustment_ratio numeric);
CREATE TABLE public.service_types(project_id uuid,code text,active boolean);
CREATE TABLE public.service_requests(project_id uuid,id uuid,vehicle_category_code text,service_code text,scheduled_for timestamptz,passenger_count integer);
CREATE TABLE public.jobs(project_id uuid,id uuid,service_request_id uuid,pricing_vehicle_category_code text,service_code text,status text,is_test boolean,test_deleted_at timestamptz,expires_at timestamptz,pricing_tariff_id uuid,assigned_driver_user_id uuid,assigned_vehicle_id text);
CREATE TABLE public.job_assignments(project_id uuid,job_id uuid,driver_user_id uuid,vehicle_id text);
CREATE TABLE public.marketplace_pricing_adjustments(project_id uuid,id uuid default gen_random_uuid(),code text,version integer,name text,rule_kind text,status text,service_code text,vehicle_category_codes text[],adjustment_type text,adjustment_value numeric,priority integer,stack_group text,weekdays integer[],local_time_start time,local_time_end time,effective_from timestamptz,effective_to timestamptz,condition_config jsonb,created_by uuid,updated_by uuid);
CREATE TABLE app_private.marketplace_passenger_distance_curve_settings(project_id uuid,vehicle_category_code text,enabled boolean,start_km numeric,peak_km numeric,end_km numeric,discount_usd_per_km numeric,updated_at timestamptz);
ALTER TABLE app_private.marketplace_passenger_distance_curve_settings ADD CONSTRAINT marketplace_passenger_distance_curv_vehicle_category_code_check CHECK (vehicle_category_code = ANY (ARRAY['motorcycle'::text,'tricycle'::text,'light_car'::text]));
`);
await db.exec(readFileSync(new URL('./foundation-review.sql',import.meta.url),'utf8'));
const p='00000000-0000-4000-8000-000000000001', other='00000000-0000-4000-8000-000000000002', owner='00000000-0000-4000-8000-000000000011';
await db.exec(`
DO $$ BEGIN BEGIN INSERT INTO app_private.marketplace_passenger_distance_curve_settings(project_id,vehicle_category_code) VALUES ('${other}','comfort'); RAISE EXCEPTION 'other-project curve accepted'; EXCEPTION WHEN SQLSTATE '22023' THEN IF SQLERRM<>'COMFORT_PROJECT_NOT_CONFIGURED' THEN RAISE; END IF; END; END $$;
INSERT INTO public.vehicle_categories(project_id,code,active) VALUES ('${other}','comfort',true);
INSERT INTO public.vehicles(project_id,id,owner_user_id,category_code) VALUES ('${other}','other-comfort','${owner}','comfort');
INSERT INTO public.service_requests VALUES ('${other}',gen_random_uuid(),'comfort','passenger',NULL,1);
SET ROLE authenticated;
SET "request.jwt.claim.sub"='${owner}';
DO $$ DECLARE value jsonb; BEGIN
 value:=public.admin_publish_marketplace_comfort_tariff('${p}',.8879,2.47,.832,0,0);
 IF value->>'published'<>'false' THEN RAISE EXCEPTION 'draft published while uncertified'; END IF;
 BEGIN PERFORM public.admin_set_marketplace_comfort_enabled('${p}',true); RAISE EXCEPTION 'enable unexpectedly allowed';
 EXCEPTION WHEN SQLSTATE '22023' THEN IF SQLERRM<>'COMFORT_NOT_AVAILABLE' THEN RAISE; END IF; END;
END $$;
RESET ROLE;
DO $$ BEGIN
 IF EXISTS(SELECT 1 FROM public.marketplace_pricing_tariffs WHERE vehicle_category_code='comfort') THEN RAISE EXCEPTION 'dark tariff leakage'; END IF;
 BEGIN INSERT INTO public.service_requests VALUES ('${p}',gen_random_uuid(),'comfort','passenger',NULL,1); RAISE EXCEPTION 'unexpected create';
 EXCEPTION WHEN SQLSTATE '22023' THEN IF SQLERRM<>'COMFORT_NOT_AVAILABLE' THEN RAISE; END IF; END;
END $$;
`);
console.log('PASS: stage2 foundational DDL, dark tariff, disabled request/enable, other project compatibility');
const d='00000000-0000-4000-8000-000000000021', photo='00000000-0000-4000-8000-000000000031';
const req='00000000-0000-4000-8000-000000000041', job='00000000-0000-4000-8000-000000000051';
await db.exec(`
-- Only this disposable fixture temporarily simulates later independent certification.
CREATE OR REPLACE FUNCTION app_private.marketplace_comfort_runtime_certified() RETURNS boolean LANGUAGE sql IMMUTABLE SET search_path='' AS $$ SELECT true $$;
UPDATE public.marketplace_pricing_tariffs SET version='admin-20261122192538797000',status='active',currency='USD',base_price_usd=.683,minimum_price_usd=1.90,per_km_price_usd=.64,per_extra_passenger_price_usd=0,per_stop_price_usd=0,effective_from=now()-interval '1 day';
INSERT INTO public.project_marketplace_pricing_settings VALUES ('${p}',true,'USD','CUP',.35);
INSERT INTO public.service_types VALUES ('${p}','passenger',true);
INSERT INTO app_private.marketplace_passenger_distance_curve_settings VALUES ('${p}','light_car',true,5,9,12,.18,now());
INSERT INTO public.marketplace_pricing_adjustments(project_id,code,version,name,rule_kind,status,service_code,vehicle_category_codes,adjustment_type,adjustment_value,priority,stack_group,weekdays,local_time_start,local_time_end,effective_from,condition_config)
VALUES
 ('${p}','airport_destination_auto',1,'Airport','special_zone','active','passenger',ARRAY['light_car'],'fixed_usd',35,10,'destination_special_zone',ARRAY[]::integer[],NULL,NULL,now()-interval '1 day','{"direction":"destination","radius_km":3,"zone_name":"Aeropuerto Internacional José Martí","cap_exempt":true,"destination_lat":22.99737,"destination_lon":-82.40746}'),
 ('${p}','tuktuk_temporal_v3_passenger_evening',1,'Evening','peak_hour','active','passenger',ARRAY['light_car'],'percent',.1,30,'temporal_v3_time_window',ARRAY[]::integer[],'18:00','22:00',now()-interval '1 day','{"source":"published_from_existing_temporal_v3_drafts","max_combined_pct":35}'),
 ('${p}','tuktuk_temporal_v3_passenger_night',1,'Night','night','active','passenger',ARRAY['light_car'],'percent',.15,31,'temporal_v3_time_window',ARRAY[]::integer[],'22:00','00:00',now()-interval '1 day','{"source":"published_from_existing_temporal_v3_drafts","max_combined_pct":35}'),
 ('${p}','tuktuk_temporal_v3_passenger_dawn',1,'Dawn','late_night','active','passenger',ARRAY['light_car'],'percent',.2,32,'temporal_v3_time_window',ARRAY[]::integer[],'00:00','06:00',now()-interval '1 day','{"source":"published_from_existing_temporal_v3_drafts","max_combined_pct":35}'),
 ('${p}','tuktuk_temporal_v3_passenger_weekend',1,'Weekend','weekend','active','passenger',ARRAY['light_car'],'percent',.05,40,'temporal_v3_weekend',ARRAY[]::integer[],NULL,NULL,now()-interval '1 day','{"source":"published_from_existing_temporal_v3_drafts","max_combined_pct":35}'),
 ('${p}','tuktuk_temporal_v3_passenger_holiday',1,'Holiday','holiday','active','passenger',ARRAY['light_car'],'percent',.1,41,'temporal_v3_holiday',ARRAY[]::integer[],NULL,NULL,now()-interval '1 day','{"dates":["2026-12-25","2026-12-31","2027-01-01","2027-01-02","2027-03-26","2027-05-01","2027-07-25","2027-07-26","2027-07-27","2027-10-10","2027-10-11","2027-12-25","2027-12-31"],"source":"published_from_existing_temporal_v3_drafts","max_combined_pct":35}');
SET ROLE authenticated;
SET "request.jwt.claim.sub"='${owner}';
SELECT public.admin_set_marketplace_vehicle_comfort('${p}','car',true,jsonb_build_object('evidence_type','visual_review','photo_reviewed',true,'model_year_reviewed',true,'visually_good_condition',true,'expected_brand','Synthetic','expected_model','Model A','expected_year',2020,'expected_photo_asset_id','${photo}','expected_owner_user_id','${d}'),'synthetic reviewed');
RESET ROLE;
UPDATE public.marketplace_pricing_adjustments SET condition_config=condition_config||'{"fixture_unapproved_extra":true}'::jsonb
 WHERE code='tuktuk_temporal_v3_passenger_evening';
SET ROLE authenticated;
SET "request.jwt.claim.sub"='${owner}';
DO $$ BEGIN
 BEGIN PERFORM public.admin_publish_marketplace_comfort_tariff('${p}',.8879,2.47,.832,0,0); RAISE EXCEPTION 'changed source was accepted';
 EXCEPTION WHEN SQLSTATE '22023' THEN IF SQLERRM<>'COMFORT_SOURCE_PRICING_CHANGED' THEN RAISE; END IF; END;
END $$;
RESET ROLE;
UPDATE public.marketplace_pricing_adjustments SET condition_config=condition_config-'fixture_unapproved_extra' WHERE code='tuktuk_temporal_v3_passenger_evening';
SET ROLE authenticated;
SET "request.jwt.claim.sub"='${owner}';
SELECT public.admin_publish_marketplace_comfort_tariff('${p}',.8879,2.47,.832,0,0);
RESET ROLE;
`);
await db.exec(`
SET ROLE authenticated;
SET "request.jwt.claim.sub"='${owner}';
SELECT public.admin_set_marketplace_comfort_enabled('${p}',true);
RESET ROLE;
DO $$ BEGIN
 IF (SELECT COUNT(*) FROM public.marketplace_pricing_adjustments WHERE code LIKE 'comfort_initial_%')<>6 THEN RAISE EXCEPTION 'adjustment mismatch'; END IF;
 IF NOT EXISTS (SELECT 1 FROM public.marketplace_pricing_adjustments WHERE code='comfort_initial_airport_destination_auto' AND adjustment_value=45.50) THEN RAISE EXCEPTION 'airport mismatch'; END IF;
 IF NOT EXISTS (SELECT 1 FROM public.marketplace_pricing_tariffs WHERE vehicle_category_code='light_car' AND base_price_usd=.683) THEN RAISE EXCEPTION 'Auto modified'; END IF;
 IF NOT app_private.marketplace_comfort_driver_vehicle_eligible('${p}','${d}','car',4) THEN RAISE EXCEPTION 'eligible car rejected'; END IF;
 IF app_private.marketplace_comfort_driver_vehicle_eligible('${p}','${d}','car',5) OR app_private.marketplace_comfort_driver_vehicle_eligible('${p}','${d}','tri',1) THEN RAISE EXCEPTION 'ineligible vehicle accepted'; END IF;
END $$;
INSERT INTO public.service_requests VALUES ('${p}','${req}','comfort','passenger',NULL,4);
INSERT INTO public.jobs(project_id,id,service_request_id,pricing_vehicle_category_code,service_code,status,is_test,pricing_tariff_id)
SELECT '${p}','${job}','${req}','comfort','passenger','requested',false,id FROM public.marketplace_pricing_tariffs WHERE vehicle_category_code='comfort';
UPDATE public.jobs SET status='published' WHERE id='${job}';
`);

await db.exec(`
ALTER TABLE public.jobs ADD test_force_wallet_commission boolean DEFAULT false,ADD recommended_price numeric DEFAULT 1000,ADD final_price numeric DEFAULT 1000,ADD currency text DEFAULT 'CUP',ADD created_at timestamptz DEFAULT now(),ADD commission_rate_snapshot numeric DEFAULT .15,ADD state_version integer DEFAULT 0;
ALTER TABLE public.service_requests ADD origin_text text DEFAULT 'Synthetic zone A',ADD destination_text text DEFAULT 'Synthetic zone B',ADD cargo_weight_kg numeric,ADD cargo_volume_m3 numeric,ADD cargo_length_cm numeric,ADD cargo_width_cm numeric,ADD cargo_height_cm numeric,ADD required_body_type text,ADD notes text DEFAULT 'Synthetic contact name',ADD details jsonb DEFAULT '{}';
ALTER TABLE public.vehicles ADD cargo_capacity_kg numeric,ADD cargo_volume_m3 numeric,ADD cargo_length_cm numeric,ADD cargo_width_cm numeric,ADD cargo_height_cm numeric,ADD body_type text;
ALTER TABLE public.job_assignments ADD acceptance_idempotency_key uuid,ADD billing_mode text,ADD commission_amount_snapshot numeric,ADD trial_started_at_snapshot timestamptz,ADD trial_ends_at_snapshot timestamptz;
CREATE TABLE public.job_events(project_id uuid,job_id uuid,from_status text,to_status text,action text,actor_kind text,actor_user_id uuid,operation_idempotency_key uuid,metadata jsonb);
CREATE TABLE public.marketplace_work_trials(project_id uuid,user_id uuid,started_at timestamptz,ends_at timestamptz);
CREATE TABLE public.commission_reservations(id uuid default gen_random_uuid(),project_id uuid,job_id uuid,user_id uuid,final_price_snapshot numeric,commission_rate_snapshot numeric,amount numeric);
CREATE TABLE public.wallets(project_id uuid,user_id uuid,currency text,PRIMARY KEY(project_id,user_id));
CREATE TABLE public.project_marketplace_financial_settings(project_id uuid,commission_enabled boolean,wallet_currency text);
INSERT INTO public.project_marketplace_financial_settings VALUES ('${p}',true,'CUP');
-- Isolated dependency stand-ins: exact list and acceptance bodies are tested;
-- no claim of dispatch/GPS/wallet implementation certification.
CREATE FUNCTION app_private.marketplace_wallet_available_balance(uuid,uuid) RETURNS numeric LANGUAGE sql AS $$ SELECT 2000::numeric $$;
CREATE FUNCTION app_private.marketplace_wallet_total_balance(uuid,uuid) RETURNS numeric LANGUAGE sql AS $$ SELECT 2000::numeric $$;
CREATE FUNCTION app_private.marketplace_wallet_reserved_balance(uuid,uuid) RETURNS numeric LANGUAGE sql AS $$ SELECT 0::numeric $$;
CREATE FUNCTION app_private.marketplace_test_job_targets_driver(uuid,uuid,uuid) RETURNS boolean LANGUAGE sql AS $$ SELECT false $$;
CREATE FUNCTION app_private.wallet_job_charge_enabled(uuid,uuid,boolean) RETURNS boolean LANGUAGE sql AS $$ SELECT $3 $$;
CREATE FUNCTION app_private.has_active_marketplace_work_trial(uuid) RETURNS boolean LANGUAGE sql AS $$ SELECT false $$;
CREATE FUNCTION app_private.impulsa_effective_rate(uuid,uuid,uuid,numeric) RETURNS numeric LANGUAGE sql AS $$ SELECT $4 $$;
CREATE FUNCTION app_private.wallet_transition_active(uuid) RETURNS boolean LANGUAGE sql AS $$ SELECT true $$;
CREATE FUNCTION app_private.has_confirmed_marketplace_initial_deposit(uuid) RETURNS boolean LANGUAGE sql AS $$ SELECT true $$;
CREATE FUNCTION app_private.wallet_debt(uuid,uuid) RETURNS numeric LANGUAGE sql AS $$ SELECT 0::numeric $$;
CREATE FUNCTION app_private.wallet_can_finance(uuid,uuid,uuid,numeric) RETURNS boolean LANGUAGE sql AS $$ SELECT current_setting('fixture.funded',true) IS DISTINCT FROM 'no' $$;
CREATE FUNCTION app_private.marketplace_dispatch_policy_allows(uuid,uuid,text,uuid) RETURNS boolean LANGUAGE sql AS $$ SELECT true $$;
CREATE FUNCTION app_private.marketplace_job_transition_allowed(text,text,text) RETURNS boolean LANGUAGE sql AS $$ SELECT $1='published' AND $2='accepted' $$;
`);
const runtime=readFileSync(new URL('./runtime-review.sql',import.meta.url),'utf8');
for(const fn of ['app_private.list_my_marketplace_available_jobs_comfort_core','app_private.accept_job_comfort_core','public.list_my_marketplace_available_jobs','public.accept_job','public.accept_job_v2','public.list_my_marketplace_available_jobs_with_details_v2']) {
 const i=runtime.indexOf(fn+'(');
 // Locate declaration, not earlier references.
 const regex=new RegExp('CREATE (?:OR REPLACE )?FUNCTION '+fn.replace('.','\\.')+'\\(');
 const m=regex.exec(runtime);
 if(!m)throw Error('missing '+fn);
 const j=runtime.indexOf('$function$',m.index);
 const k=runtime.indexOf('$function$',j+10);
 await db.exec(runtime.slice(m.index,k+10)+';');
}
await db.exec(`
REVOKE ALL ON FUNCTION app_private.list_my_marketplace_available_jobs_comfort_core(text,integer,timestamptz,uuid,boolean),app_private.accept_job_comfort_core(uuid,text,uuid,boolean) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.list_my_marketplace_available_jobs_with_details_v2(text,integer,timestamptz,uuid),public.accept_job_v2(uuid,text,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.list_my_marketplace_available_jobs_with_details_v2(text,integer,timestamptz,uuid),public.accept_job_v2(uuid,text,uuid) TO authenticated;
-- Two additional synthetic comparators: unreviewed car/driver and ordinary Auto job.
INSERT INTO public.vehicles(project_id,id,owner_user_id,category_code,marketplace_status,brand,model,year,main_photo_asset_id,passenger_capacity)
 VALUES ('${p}','unreviewed','00000000-0000-4000-8000-000000000022','light_car','active','Synthetic','Other',2022,'${photo}',4);
INSERT INTO public.driver_profiles VALUES ('${p}','00000000-0000-4000-8000-000000000022','active',now(),NULL);
INSERT INTO public.driver_vehicle_assignments(project_id,vehicle_id,driver_user_id,is_active) VALUES ('${p}','unreviewed','00000000-0000-4000-8000-000000000022',true);
INSERT INTO public.vehicle_services VALUES ('${p}','unreviewed','passenger',true);
INSERT INTO public.service_requests(project_id,id,vehicle_category_code,service_code,passenger_count)
 VALUES ('${p}','00000000-0000-4000-8000-000000000042','light_car','passenger',1);
INSERT INTO public.jobs(project_id,id,service_request_id,pricing_vehicle_category_code,service_code,status,is_test)
 VALUES ('${p}','00000000-0000-4000-8000-000000000052','00000000-0000-4000-8000-000000000042','light_car','passenger','published',false);
SET ROLE authenticated;
SET "request.jwt.claim.sub"='00000000-0000-4000-8000-000000000022';
DO $$ BEGIN
 IF EXISTS(SELECT 1 FROM public.list_my_marketplace_available_jobs_with_details_v2('unreviewed') v WHERE v->>'commercial_tier'='comfort') THEN RAISE EXCEPTION 'unreviewed car saw Confort'; END IF;
 BEGIN PERFORM public.accept_job_v2('${job}','unreviewed','00000000-0000-4000-8000-000000000072'); RAISE EXCEPTION 'unreviewed acceptance allowed';
 EXCEPTION WHEN SQLSTATE '22023' THEN IF SQLERRM<>'COMFORT_VEHICLE_NOT_APPROVED' THEN RAISE; END IF; END;
END $$;
SET "request.jwt.claim.sub"='${d}';
DO $$ DECLARE x jsonb; BEGIN
 IF EXISTS(SELECT 1 FROM public.list_my_marketplace_available_jobs('car') WHERE job_id='${job}') OR NOT EXISTS(SELECT 1 FROM public.list_my_marketplace_available_jobs('car') WHERE job_id='00000000-0000-4000-8000-000000000052') THEN RAISE EXCEPTION 'legacy Comfort visible or ordinary Auto missing'; END IF;
 SELECT v INTO x FROM public.list_my_marketplace_available_jobs_with_details_v2('car') v WHERE v->>'commercial_tier'='comfort';
 IF x IS NULL OR x->>'commercial_tier'<>'comfort' OR x->>'customer_notes' IS NOT NULL OR x->>'can_accept'<>'true' THEN RAISE EXCEPTION 'v2 payload incorrect'; END IF;
 BEGIN PERFORM public.accept_job('${job}','car','00000000-0000-4000-8000-000000000071'); RAISE EXCEPTION 'legacy acceptance allowed';
 EXCEPTION WHEN SQLSTATE '22023' THEN IF SQLERRM<>'COMFORT_CLIENT_VERSION_REQUIRED' THEN RAISE; END IF; END;
 SET LOCAL fixture.funded='no';
 BEGIN PERFORM public.accept_job_v2('${job}','car','00000000-0000-4000-8000-000000000071'); RAISE EXCEPTION 'insufficient funds accepted';
 EXCEPTION WHEN SQLSTATE '22023' THEN IF SQLERRM<>'INSUFFICIENT_MARKETPLACE_WALLET_BALANCE' THEN RAISE; END IF; END;
 SET LOCAL fixture.funded='yes';
 PERFORM public.accept_job_v2('${job}','car','00000000-0000-4000-8000-000000000071');
 PERFORM public.accept_job_v2('${job}','car','00000000-0000-4000-8000-000000000071');
END $$;
RESET ROLE;
DO $$ BEGIN
 IF (SELECT count(*) FROM public.job_assignments WHERE job_id='${job}')<>1 THEN RAISE EXCEPTION 'duplicate assignment'; END IF;
 IF (SELECT count(*) FROM public.commission_reservations WHERE job_id='${job}' AND amount=150)<>1 THEN RAISE EXCEPTION 'commission reservation invalid'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.jobs WHERE id='${job}' AND status='accepted' AND assigned_driver_user_id='${d}') THEN RAISE EXCEPTION 'accept failed'; END IF;
END $$;
`);
console.log('PASS: actual patched list/accept bodies with isolated stub dependencies: legacy denial, tier/privacy, insufficient funds, idempotent actual accept and precise retained commission');
await db.close();
