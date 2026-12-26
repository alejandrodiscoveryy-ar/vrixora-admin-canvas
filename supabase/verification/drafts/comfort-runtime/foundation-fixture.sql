\set ON_ERROR_STOP on
-- Disposable database only, all test data synthetic.
CREATE ROLE anon NOLOGIN;
CREATE ROLE authenticated NOLOGIN;
CREATE ROLE service_role NOLOGIN;
CREATE SCHEMA auth;
CREATE SCHEMA app_private;
GRANT USAGE ON SCHEMA auth TO authenticated,anon;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$
  SELECT nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
$$;
CREATE TABLE public.projects(id uuid PRIMARY KEY,slug text UNIQUE);
CREATE TABLE public.vehicles(project_id uuid,id text, owner_user_id uuid NOT NULL,
 category_code text,marketplace_status text,deleted_at timestamptz,brand text,model text,
 year integer, main_photo_asset_id uuid,passenger_capacity integer,PRIMARY KEY(project_id,id));
CREATE TABLE public.media_assets(project_id uuid,id uuid,status text,PRIMARY KEY(project_id,id));
CREATE TABLE public.driver_profiles(project_id uuid,user_id uuid,status text,activated_at timestamptz,suspended_at timestamptz);
CREATE TABLE public.driver_vehicle_assignments(project_id uuid,vehicle_id text,driver_user_id uuid,is_active boolean);
CREATE TABLE public.vehicle_services(project_id uuid,vehicle_id text,service_code text,enabled boolean);
CREATE TABLE public.marketplace_pricing_tariffs(project_id uuid,service_code text,vehicle_category_code text,base_price_usd numeric);
CREATE TABLE public.vehicle_categories(project_id uuid,code text,active boolean);
CREATE FUNCTION app_private.is_project_owner(uuid) RETURNS boolean LANGUAGE sql STABLE AS $$
 SELECT auth.uid()='00000000-0000-4000-8000-000000000011'::uuid
$$;
CREATE FUNCTION app_private.is_project_administrator(uuid) RETURNS boolean LANGUAGE sql STABLE AS $$
 SELECT auth.uid()='00000000-0000-4000-8000-000000000012'::uuid
$$;
CREATE FUNCTION app_private.require_project_permission(uuid,text) RETURNS uuid LANGUAGE plpgsql STABLE AS $$
BEGIN
 IF NOT (app_private.is_project_owner($1) OR app_private.is_project_administrator($1))
   THEN RAISE EXCEPTION 'PERMISSION_DENIED' USING ERRCODE='42501'; END IF;
 RETURN auth.uid();
END $$;
CREATE FUNCTION app_private.marketplace_onboarding_requirements_complete(uuid,text)
RETURNS boolean LANGUAGE sql STABLE AS $$ SELECT true $$;
INSERT INTO public.projects VALUES ('00000000-0000-4000-8000-000000000001','tuktuk-control'),('00000000-0000-4000-8000-000000000002','other');
INSERT INTO public.vehicles VALUES
 ('00000000-0000-4000-8000-000000000001','car','00000000-0000-4000-8000-000000000021','light_car','active',NULL,'Synthetic','Model A',2020,'00000000-0000-4000-8000-000000000031',4),
 ('00000000-0000-4000-8000-000000000001','tri','00000000-0000-4000-8000-000000000021','tricycle','active',NULL,'Synthetic','Model B',2020,'00000000-0000-4000-8000-000000000031',2),
 ('00000000-0000-4000-8000-000000000001','no-photo','00000000-0000-4000-8000-000000000021','light_car','active',NULL,'Synthetic','Model A',2020,NULL,4);
INSERT INTO public.media_assets VALUES ('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000031','available');
INSERT INTO public.driver_profiles VALUES ('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000021','active',now(),NULL);
INSERT INTO public.driver_vehicle_assignments VALUES ('00000000-0000-4000-8000-000000000001','car','00000000-0000-4000-8000-000000000021',true);
INSERT INTO public.vehicle_services VALUES ('00000000-0000-4000-8000-000000000001','car','passenger',true);
INSERT INTO public.marketplace_pricing_tariffs VALUES ('00000000-0000-4000-8000-000000000001','passenger','light_car',1);
INSERT INTO public.vehicle_categories VALUES ('00000000-0000-4000-8000-000000000001','light_car',true);

\ir ../../../migrations/20261226224000_marketplace_comfort_review_draft.sql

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

\ir foundation-review.sql

DO $$ BEGIN BEGIN INSERT INTO app_private.marketplace_passenger_distance_curve_settings(project_id,vehicle_category_code) VALUES ('00000000-0000-4000-8000-000000000002','comfort'); RAISE EXCEPTION 'other-project curve accepted'; EXCEPTION WHEN SQLSTATE '22023' THEN IF SQLERRM<>'COMFORT_PROJECT_NOT_CONFIGURED' THEN RAISE; END IF; END; END $$;
INSERT INTO public.vehicle_categories(project_id,code,active) VALUES ('00000000-0000-4000-8000-000000000002','comfort',true);
INSERT INTO public.vehicles(project_id,id,owner_user_id,category_code) VALUES ('00000000-0000-4000-8000-000000000002','other-comfort','00000000-0000-4000-8000-000000000011','comfort');
INSERT INTO public.service_requests VALUES ('00000000-0000-4000-8000-000000000002',gen_random_uuid(),'comfort','passenger',NULL,1);
SET ROLE authenticated;
SET "request.jwt.claim.sub"='00000000-0000-4000-8000-000000000011';
DO $$ DECLARE value jsonb; BEGIN
 value:=public.admin_publish_marketplace_comfort_tariff('00000000-0000-4000-8000-000000000001',.8879,2.47,.832,0,0);
 IF value->>'published'<>'false' THEN RAISE EXCEPTION 'draft published while uncertified'; END IF;
 BEGIN PERFORM public.admin_set_marketplace_comfort_enabled('00000000-0000-4000-8000-000000000001',true); RAISE EXCEPTION 'enable unexpectedly allowed';
 EXCEPTION WHEN SQLSTATE '22023' THEN IF SQLERRM<>'COMFORT_NOT_AVAILABLE' THEN RAISE; END IF; END;
END $$;
RESET ROLE;
DO $$ BEGIN
 IF EXISTS(SELECT 1 FROM public.marketplace_pricing_tariffs WHERE vehicle_category_code='comfort') THEN RAISE EXCEPTION 'dark tariff leakage'; END IF;
 BEGIN INSERT INTO public.service_requests VALUES ('00000000-0000-4000-8000-000000000001',gen_random_uuid(),'comfort','passenger',NULL,1); RAISE EXCEPTION 'unexpected create';
 EXCEPTION WHEN SQLSTATE '22023' THEN IF SQLERRM<>'COMFORT_NOT_AVAILABLE' THEN RAISE; END IF; END;
END $$;


-- Only this disposable fixture temporarily simulates later independent certification.
CREATE OR REPLACE FUNCTION app_private.marketplace_comfort_runtime_certified() RETURNS boolean LANGUAGE sql IMMUTABLE SET search_path='' AS $$ SELECT true $$;
UPDATE public.marketplace_pricing_tariffs SET version='admin-20261122192538797000',status='active',currency='USD',base_price_usd=.683,minimum_price_usd=1.90,per_km_price_usd=.64,per_extra_passenger_price_usd=0,per_stop_price_usd=0,effective_from=now()-interval '1 day';
INSERT INTO public.project_marketplace_pricing_settings VALUES ('00000000-0000-4000-8000-000000000001',true,'USD','CUP',.35);
INSERT INTO public.service_types VALUES ('00000000-0000-4000-8000-000000000001','passenger',true);
INSERT INTO app_private.marketplace_passenger_distance_curve_settings VALUES ('00000000-0000-4000-8000-000000000001','light_car',true,5,9,12,.18,now());
INSERT INTO public.marketplace_pricing_adjustments(project_id,code,version,name,rule_kind,status,service_code,vehicle_category_codes,adjustment_type,adjustment_value,priority,stack_group,weekdays,local_time_start,local_time_end,effective_from,condition_config)
VALUES
 ('00000000-0000-4000-8000-000000000001','airport_destination_auto',1,'Airport','special_zone','active','passenger',ARRAY['light_car'],'fixed_usd',35,10,'destination_special_zone',ARRAY[]::integer[],NULL,NULL,now()-interval '1 day','{"direction":"destination","radius_km":3,"zone_name":"Aeropuerto Internacional José Martí","cap_exempt":true,"destination_lat":22.99737,"destination_lon":-82.40746}'),
 ('00000000-0000-4000-8000-000000000001','tuktuk_temporal_v3_passenger_evening',1,'Evening','peak_hour','active','passenger',ARRAY['light_car'],'percent',.1,30,'temporal_v3_time_window',ARRAY[]::integer[],'18:00','22:00',now()-interval '1 day','{"source":"published_from_existing_temporal_v3_drafts","max_combined_pct":35}'),
 ('00000000-0000-4000-8000-000000000001','tuktuk_temporal_v3_passenger_night',1,'Night','night','active','passenger',ARRAY['light_car'],'percent',.15,31,'temporal_v3_time_window',ARRAY[]::integer[],'22:00','00:00',now()-interval '1 day','{"source":"published_from_existing_temporal_v3_drafts","max_combined_pct":35}'),
 ('00000000-0000-4000-8000-000000000001','tuktuk_temporal_v3_passenger_dawn',1,'Dawn','late_night','active','passenger',ARRAY['light_car'],'percent',.2,32,'temporal_v3_time_window',ARRAY[]::integer[],'00:00','06:00',now()-interval '1 day','{"source":"published_from_existing_temporal_v3_drafts","max_combined_pct":35}'),
 ('00000000-0000-4000-8000-000000000001','tuktuk_temporal_v3_passenger_weekend',1,'Weekend','weekend','active','passenger',ARRAY['light_car'],'percent',.05,40,'temporal_v3_weekend',ARRAY[]::integer[],NULL,NULL,now()-interval '1 day','{"source":"published_from_existing_temporal_v3_drafts","max_combined_pct":35}'),
 ('00000000-0000-4000-8000-000000000001','tuktuk_temporal_v3_passenger_holiday',1,'Holiday','holiday','active','passenger',ARRAY['light_car'],'percent',.1,41,'temporal_v3_holiday',ARRAY[]::integer[],NULL,NULL,now()-interval '1 day','{"dates":["2026-12-25","2026-12-31","2027-01-01","2027-01-02","2027-03-26","2027-05-01","2027-07-25","2027-07-26","2027-07-27","2027-10-10","2027-10-11","2027-12-25","2027-12-31"],"source":"published_from_existing_temporal_v3_drafts","max_combined_pct":35}');
SET ROLE authenticated;
SET "request.jwt.claim.sub"='00000000-0000-4000-8000-000000000011';
SELECT public.admin_set_marketplace_vehicle_comfort('00000000-0000-4000-8000-000000000001','car',true,jsonb_build_object('evidence_type','visual_review','photo_reviewed',true,'model_year_reviewed',true,'visually_good_condition',true,'expected_brand','Synthetic','expected_model','Model A','expected_year',2020,'expected_photo_asset_id','00000000-0000-4000-8000-000000000031','expected_owner_user_id','00000000-0000-4000-8000-000000000021'),'synthetic reviewed');
RESET ROLE;
UPDATE public.marketplace_pricing_adjustments SET condition_config=condition_config||'{"fixture_unapproved_extra":true}'::jsonb
 WHERE code='tuktuk_temporal_v3_passenger_evening';
SET ROLE authenticated;
SET "request.jwt.claim.sub"='00000000-0000-4000-8000-000000000011';
DO $$ BEGIN
 BEGIN PERFORM public.admin_publish_marketplace_comfort_tariff('00000000-0000-4000-8000-000000000001',.8879,2.47,.832,0,0); RAISE EXCEPTION 'changed source was accepted';
 EXCEPTION WHEN SQLSTATE '22023' THEN IF SQLERRM<>'COMFORT_SOURCE_PRICING_CHANGED' THEN RAISE; END IF; END;
END $$;
RESET ROLE;
UPDATE public.marketplace_pricing_adjustments SET condition_config=condition_config-'fixture_unapproved_extra' WHERE code='tuktuk_temporal_v3_passenger_evening';
SET ROLE authenticated;
SET "request.jwt.claim.sub"='00000000-0000-4000-8000-000000000011';
SELECT public.admin_publish_marketplace_comfort_tariff('00000000-0000-4000-8000-000000000001',.8879,2.47,.832,0,0);
RESET ROLE;


SET ROLE authenticated;
SET "request.jwt.claim.sub"='00000000-0000-4000-8000-000000000011';
SELECT public.admin_set_marketplace_comfort_enabled('00000000-0000-4000-8000-000000000001',true);
RESET ROLE;
DO $$ BEGIN
 IF (SELECT COUNT(*) FROM public.marketplace_pricing_adjustments WHERE code LIKE 'comfort_initial_%')<>6 THEN RAISE EXCEPTION 'adjustment mismatch'; END IF;
 IF NOT EXISTS (SELECT 1 FROM public.marketplace_pricing_adjustments WHERE code='comfort_initial_airport_destination_auto' AND adjustment_value=45.50) THEN RAISE EXCEPTION 'airport mismatch'; END IF;
 IF NOT EXISTS (SELECT 1 FROM public.marketplace_pricing_tariffs WHERE vehicle_category_code='light_car' AND base_price_usd=.683) THEN RAISE EXCEPTION 'Auto modified'; END IF;
 IF NOT app_private.marketplace_comfort_driver_vehicle_eligible('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000021','car',4) THEN RAISE EXCEPTION 'eligible car rejected'; END IF;
 IF app_private.marketplace_comfort_driver_vehicle_eligible('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000021','car',5) OR app_private.marketplace_comfort_driver_vehicle_eligible('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000021','tri',1) THEN RAISE EXCEPTION 'ineligible vehicle accepted'; END IF;
END $$;
INSERT INTO public.service_requests VALUES ('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000041','comfort','passenger',NULL,4);
INSERT INTO public.jobs(project_id,id,service_request_id,pricing_vehicle_category_code,service_code,status,is_test,pricing_tariff_id)
SELECT '00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000051','00000000-0000-4000-8000-000000000041','comfort','passenger','requested',false,id FROM public.marketplace_pricing_tariffs WHERE vehicle_category_code='comfort';
UPDATE public.jobs SET status='published' WHERE id='00000000-0000-4000-8000-000000000051';
-- Same sequence as canonical current acceptance: assignment, status, vehicle unavailable.
INSERT INTO public.job_assignments VALUES ('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000051','00000000-0000-4000-8000-000000000021','car');
UPDATE public.jobs SET status='accepted',assigned_driver_user_id='00000000-0000-4000-8000-000000000021',assigned_vehicle_id='car' WHERE id='00000000-0000-4000-8000-000000000051';
UPDATE public.driver_vehicle_assignments SET is_available=false WHERE vehicle_id='car';
SET ROLE authenticated;
SET "request.jwt.claim.sub"='00000000-0000-4000-8000-000000000011';
SELECT public.admin_set_marketplace_vehicle_comfort('00000000-0000-4000-8000-000000000001','car',false,'{}','synthetic revoke');
RESET ROLE;
UPDATE public.jobs SET status='finished' WHERE id='00000000-0000-4000-8000-000000000051';
DO $$ BEGIN
 IF NOT EXISTS (SELECT 1 FROM public.jobs WHERE id='00000000-0000-4000-8000-000000000051' AND status='finished') THEN RAISE EXCEPTION 'completion blocked'; END IF;
 IF app_private.marketplace_comfort_driver_vehicle_eligible('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000021','car',1) THEN RAISE EXCEPTION 'revoked still eligible'; END IF;
END $$;

