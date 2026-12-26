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

\ir ../migrations/20261226224000_marketplace_comfort_review_draft.sql

-- Body functions may only be invoked by authenticated authorized owner/admin;
-- no ordinary table or direct private function access.
DO $$
BEGIN
 IF has_function_privilege('anon','public.admin_get_marketplace_comfort_settings(uuid)','execute')
  OR has_function_privilege('anon','public.admin_set_marketplace_vehicle_comfort(uuid,text,boolean,jsonb,text)','execute')
  OR has_function_privilege('service_role','public.admin_set_marketplace_vehicle_comfort(uuid,text,boolean,jsonb,text)','execute')
  OR has_table_privilege('authenticated','app_private.marketplace_comfort_vehicle_reviews','insert')
  OR has_table_privilege('authenticated','app_private.marketplace_comfort_tariff_drafts','select')
  OR has_table_privilege('service_role','app_private.marketplace_comfort_vehicle_reviews','update')
 THEN RAISE EXCEPTION 'private ACL failure'; END IF;
 IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid='app_private.marketplace_comfort_vehicle_reviews'::regclass)
  OR NOT (SELECT relrowsecurity FROM pg_class WHERE oid='app_private.marketplace_comfort_tariff_drafts'::regclass)
 THEN RAISE EXCEPTION 'RLS missing'; END IF;
END $$;

SET ROLE authenticated;
SET "request.jwt.claim.sub"='00000000-0000-4000-8000-000000000021';
DO $$
DECLARE p uuid:='00000000-0000-4000-8000-000000000001'; denied boolean:=false;
BEGIN
 BEGIN PERFORM public.admin_get_marketplace_comfort_settings(p); EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'nonmember read allowed'; END IF;
 denied:=false;
 BEGIN PERFORM public.admin_set_marketplace_vehicle_comfort(p,'car',false,'{}','fake revoke');
 EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'driver revoke allowed'; END IF;
 denied:=false;
 BEGIN PERFORM public.admin_publish_marketplace_comfort_tariff(p,1,2,1,0,0);
 EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'driver tariff allowed'; END IF;
END $$;

SET "request.jwt.claim.sub"='00000000-0000-4000-8000-000000000011';
DO $$
DECLARE p uuid:='00000000-0000-4000-8000-000000000001';
  other uuid:='00000000-0000-4000-8000-000000000002';
  c jsonb:='{"evidence_type":"visual_review","photo_reviewed":true,"model_year_reviewed":true,"visually_good_condition":true,"expected_brand":"Synthetic","expected_model":"Model A","expected_year":2020,"expected_photo_asset_id":"00000000-0000-4000-8000-000000000031","expected_owner_user_id":"00000000-0000-4000-8000-000000000021"}';
  a jsonb; denied boolean:=false; v text;
BEGIN
 a:=public.admin_get_marketplace_comfort_settings(p);
 IF a->>'enabled'<>'false' OR a->>'ready'<>'false' OR a->>'runtime_certified'<>'false'
  OR a->>'tariff_active'<>'false' OR a->>'tariff_configured'<>'false' OR a->>'eligible_count'<>'0'
 THEN RAISE EXCEPTION 'stage not dark by default'; END IF;
 BEGIN PERFORM public.admin_get_marketplace_comfort_settings(other); EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'cross project read allowed'; END IF;
 FOREACH v IN ARRAY ARRAY['tri','no-photo'] LOOP
   denied:=false;
   BEGIN PERFORM public.admin_set_marketplace_vehicle_comfort(p,v,true,c,'synthetic visual review');
   EXCEPTION WHEN SQLSTATE '22023' OR SQLSTATE 'P0002' THEN denied:=true; END;
   IF NOT denied THEN RAISE EXCEPTION 'non-light_car or no photo approved'; END IF;
 END LOOP;
 denied:=false;
 BEGIN PERFORM public.admin_set_marketplace_vehicle_comfort(p,'car',true,'{}','incomplete');
 EXCEPTION WHEN SQLSTATE '22023' THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'fake visual approval allowed'; END IF;
 denied:=false;
 BEGIN PERFORM public.admin_set_marketplace_vehicle_comfort(p,'car',true,
   c || jsonb_build_object('expected_photo_asset_id','00000000-0000-4000-8000-000000000039'),'old photo');
 EXCEPTION WHEN SQLSTATE '22023' THEN
   IF SQLERRM<>'COMFORT_VISUAL_REVIEW_STALE' THEN RAISE; END IF; denied:=true;
 END;
 IF NOT denied THEN RAISE EXCEPTION 'stale photo review allowed'; END IF;
 denied:=false;
 BEGIN PERFORM public.admin_set_marketplace_vehicle_comfort(p,'car',true,
   c || jsonb_build_object('expected_year',2019),'old model year');
 EXCEPTION WHEN SQLSTATE '22023' THEN
   IF SQLERRM<>'COMFORT_VISUAL_REVIEW_STALE' THEN RAISE; END IF; denied:=true;
 END;
 IF NOT denied THEN RAISE EXCEPTION 'stale model review allowed'; END IF;

 a:=public.admin_set_marketplace_vehicle_comfort(p,'car',true,c,'synthetic visual review');
 IF a->>'approved'<>'true' OR a->>'evidence_type'<>'visual_review' OR a->>'year'<>'2020'
  OR a->>'photo_asset_id'<>'00000000-0000-4000-8000-000000000031'
 THEN RAISE EXCEPTION 'review not recorded'; END IF;
 a:=public.admin_get_marketplace_comfort_settings(p);
 IF a->>'eligible_count'<>'1' OR a->>'ready'<>'false' THEN RAISE EXCEPTION 'count or gate incorrect'; END IF;
 denied:=false;
 BEGIN PERFORM public.admin_publish_marketplace_comfort_tariff(p,0,2,'NaN'::numeric,0,0);
 EXCEPTION WHEN SQLSTATE '22023' THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'invalid tariff accepted'; END IF;
 a:=public.admin_publish_marketplace_comfort_tariff(p,1,2,1,0,0);
 IF a->>'published'<>'false' OR a->>'status'<>'approved_draft' THEN RAISE EXCEPTION 'draft returned as active'; END IF;
 a:=public.admin_get_marketplace_comfort_settings(p);
 IF a->>'tariff_configured'<>'true' OR a->>'tariff_active'<>'false' OR a#>>'{tariff,per_km_price_usd}'<>'1'
 THEN RAISE EXCEPTION 'tariff draft not independently stored'; END IF;
 denied:=false;
 BEGIN PERFORM public.admin_set_marketplace_comfort_enabled(p,true);
 EXCEPTION WHEN SQLSTATE '22023' THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'dark stage enabled'; END IF;
END $$;

-- Existing admin can review; no fabricated physical inspection.
SET "request.jwt.claim.sub"='00000000-0000-4000-8000-000000000012';
DO $$
DECLARE p uuid:='00000000-0000-4000-8000-000000000001'; a jsonb;
BEGIN
 a:=public.admin_set_marketplace_vehicle_comfort(p,'car',false,'{}','synthetic revocation');
 IF a->>'approved'<>'false' OR a->>'evidence_type'<>'revocation'
   OR a->>'reviewed_by'<>'00000000-0000-4000-8000-000000000012' THEN RAISE EXCEPTION 'revocation missing'; END IF;
 a:=public.admin_get_marketplace_comfort_settings(p);
 IF a->>'eligible_count'<>'0' THEN RAISE EXCEPTION 'revoked vehicle still eligible'; END IF;
 a:=public.admin_set_marketplace_vehicle_comfort(p,'car',true,
 '{"evidence_type":"visual_review","photo_reviewed":true,"model_year_reviewed":true,"visually_good_condition":true,"expected_brand":"Synthetic","expected_model":"Model A","expected_year":2020,"expected_photo_asset_id":"00000000-0000-4000-8000-000000000031","expected_owner_user_id":"00000000-0000-4000-8000-000000000021"}','synthetic second review');
END $$;
RESET ROLE;
UPDATE public.vehicles SET year=2021 WHERE id='car';
DO $$
BEGIN
 IF app_private.marketplace_comfort_vehicle_approved('00000000-0000-4000-8000-000000000001','car') THEN
 RAISE EXCEPTION 'stale vehicle facts kept old approval'; END IF;
 IF (SELECT count(*) FROM app_private.marketplace_comfort_vehicle_reviews)<>3
  OR (SELECT count(*) FROM app_private.marketplace_comfort_tariff_drafts)<>1
  OR (SELECT count(*) FROM public.marketplace_pricing_tariffs)<>1
  OR (SELECT base_price_usd FROM public.marketplace_pricing_tariffs)<>1
  OR (SELECT count(*) FROM public.vehicle_categories)<>1
 THEN RAISE EXCEPTION 'audit or original Auto changed'; END IF;
END $$;
