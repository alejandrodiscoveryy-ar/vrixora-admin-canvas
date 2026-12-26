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
INSERT INTO public.project_marketplace_pricing_settings VALUES ('${p}',true,'USD','CUP',.40);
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
DO $$ BEGIN
 BEGIN PERFORM public.admin_publish_marketplace_comfort_tariff('${p}',.8879,2.47,.832,0,0); RAISE EXCEPTION 'old .35 guard unexpectedly accepted live .40 cap';
 EXCEPTION WHEN SQLSTATE '22023' THEN IF SQLERRM<>'COMFORT_SOURCE_PRICING_CHANGED' THEN RAISE; END IF; END;
END $$;
RESET ROLE;
`);
await db.exec(readFileSync(root+'migrations/20261226234600_marketplace_comfort_source_cap_guard.sql','utf8'));
console.log('PASS exact cap guard migration, no tariff publication or setting mutation');
await db.exec(`
DO $$ BEGIN
 IF (SELECT max_dynamic_adjustment_ratio FROM public.project_marketplace_pricing_settings WHERE project_id='${p}') IS DISTINCT FROM .40
  OR EXISTS(SELECT 1 FROM public.marketplace_pricing_tariffs WHERE vehicle_category_code='comfort')
  OR app_private.marketplace_comfort_enabled('${p}') THEN RAISE EXCEPTION 'guard migration mutated commercial state'; END IF;
END $$;
UPDATE public.project_marketplace_pricing_settings SET max_dynamic_adjustment_ratio=.41 WHERE project_id='${p}';
SET ROLE authenticated;
SET "request.jwt.claim.sub"='${owner}';
DO $$ BEGIN
 BEGIN PERFORM public.admin_publish_marketplace_comfort_tariff('${p}',.8879,2.47,.832,0,0); RAISE EXCEPTION 'new unapproved cap drift accepted';
 EXCEPTION WHEN SQLSTATE '22023' THEN IF SQLERRM<>'COMFORT_SOURCE_PRICING_CHANGED' THEN RAISE; END IF; END;
END $$;
RESET ROLE;
UPDATE public.project_marketplace_pricing_settings SET max_dynamic_adjustment_ratio=.35 WHERE project_id='${p}';
SET ROLE authenticated;
SET "request.jwt.claim.sub"='${owner}';
DO $$ BEGIN
 BEGIN PERFORM public.admin_publish_marketplace_comfort_tariff('${p}',.8879,2.47,.832,0,0); RAISE EXCEPTION 'unapproved prior cap accepted';
 EXCEPTION WHEN SQLSTATE '22023' THEN IF SQLERRM<>'COMFORT_SOURCE_PRICING_CHANGED' THEN RAISE; END IF; END;
END $$;
RESET ROLE;
UPDATE public.project_marketplace_pricing_settings SET max_dynamic_adjustment_ratio=.40 WHERE project_id='${p}';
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
`);

await db.exec(`
ALTER TABLE public.marketplace_pricing_tariffs ADD created_at timestamptz DEFAULT now();
ALTER TABLE public.project_marketplace_pricing_settings ADD timezone text DEFAULT 'America/Havana',ADD engine_version text DEFAULT 'fixture',ADD rounding_mode text DEFAULT 'up',ADD rounding_increment numeric DEFAULT 10,ADD passenger_no_upward_rounding_enabled boolean DEFAULT true,ADD passenger_no_upward_rounding_increment numeric DEFAULT 10,ADD cargo_courier_no_upward_rounding_enabled boolean DEFAULT false,ADD whole_cup_prices_enabled boolean DEFAULT true,ADD exact_cup_centavos_enabled boolean DEFAULT false;
CREATE TABLE public.project_exchange_settings(project_id uuid,base_currency text,charge_currency text,rate_mode text,current_rate numeric,rate_source text,rate_updated_at timestamptz,pricing_moving_average_7d_enabled boolean,pricing_moving_average_7d_rate numeric,pricing_moving_average_7d_day date,pricing_moving_average_7d_calculated_at timestamptz,last_auto_sync_status text,fallback_rate numeric,updated_at timestamptz);
INSERT INTO public.project_exchange_settings(project_id,base_currency,charge_currency,rate_mode,current_rate,rate_source,rate_updated_at) VALUES ('${p}','USD','CUP','manual',400,'fixture',now());
CREATE TABLE public.marketplace_pricing_rules(project_id uuid,service_code text,active boolean,publication_ttl_minutes integer);
CREATE FUNCTION app_private.marketplace_passenger_distance_curve_discount_v1(target_project_id uuid,target_service_code text,target_category text,target_distance_km numeric) RETURNS numeric LANGUAGE sql STABLE SET search_path='' AS $$
 SELECT coalesce((SELECT c.discount_usd_per_km * (CASE WHEN target_distance_km <= c.start_km THEN 0 WHEN target_distance_km <= c.peak_km THEN target_distance_km - c.start_km WHEN target_distance_km < c.end_km THEN (c.peak_km - c.start_km) * (c.end_km - target_distance_km)/(c.end_km - c.peak_km) ELSE 0 END) FROM app_private.marketplace_passenger_distance_curve_settings c WHERE c.project_id=target_project_id AND c.vehicle_category_code=target_category AND c.enabled AND target_service_code='passenger'),0)::numeric
$$;
CREATE FUNCTION app_private.smart_pricing_special_zone_matches(condition_config jsonb, details_value jsonb)
RETURNS boolean LANGUAGE plpgsql STABLE SET search_path='' AS $$
declare center_lat double precision; center_lon double precision; radius_km double precision; dest_lat double precision; dest_lon double precision; a double precision; distance_km double precision;
begin
 if coalesce((condition_config->>'apply_globally')::boolean,false) then return true; end if;
 if not coalesce((condition_config ? 'destination_lat' and condition_config ? 'destination_lon' and condition_config ? 'radius_km' and jsonb_typeof(details_value->'route_destination')='object' and (details_value->'route_destination') ? 'lat' and (details_value->'route_destination') ? 'lon'),false) then return false; end if;
 begin center_lat := (condition_config->>'destination_lat')::double precision; center_lon := (condition_config->>'destination_lon')::double precision; radius_km := (condition_config->>'radius_km')::double precision; dest_lat := (details_value->'route_destination'->>'lat')::double precision; dest_lon := (details_value->'route_destination'->>'lon')::double precision; exception when others then return false; end;
 if radius_km is null or center_lat is null or center_lon is null or dest_lat is null or dest_lon is null or radius_km <= 0 or abs(center_lat) > 90 or abs(dest_lat) > 90 or abs(center_lon) > 180 or abs(dest_lon) > 180 then return false; end if;
 a := power(sin(radians(dest_lat-center_lat)/2),2) + cos(radians(center_lat))*cos(radians(dest_lat))*power(sin(radians(dest_lon-center_lon)/2),2);
 distance_km := 2 * 6371.0088 * asin(least(1.0,sqrt(greatest(0.0,a))));
 return coalesce(distance_km <= radius_km,false); end;
$$;
-- Test clock hook for deterministic time conditions. Actual calculation engine
-- remains byte-for-byte in the review SQL; time helper is synthetic in tests.
CREATE FUNCTION app_private.marketplace_havana_official_time(target_at timestamptz,timezone_name text) RETURNS timestamp LANGUAGE sql STABLE AS $$
 SELECT coalesce(nullif(current_setting('fixture.local_time',true),'')::timestamp,target_at at time zone timezone_name)
$$;
`);
const runtime=readFileSync(new URL('./runtime-review.sql',import.meta.url),'utf8');
const start=runtime.indexOf('CREATE OR REPLACE FUNCTION app_private.calculate_marketplace_customer_quote_smart_v1(');
const body=runtime.indexOf('$function$',start),end=runtime.indexOf('$function$',body+10);
await db.exec(runtime.slice(start,end+10)+';');
for(const [when,km,airport] of [['2026-12-23 12:00',2,false],['2026-12-23 12:00',9,false],['2026-12-23 23:00',9,false],['2026-12-26 23:00',9,false],['2026-12-25 05:00',9,true],['2027-01-02 05:00',9,false]]) {
 const d={estimated_distance_km:km,distance_source:'provider',route_destination:airport?{lat:22.99737,lon:-82.40746}:{lat:23.13,lon:-82.39}};
 await db.query("select set_config('fixture.local_time',$1,false)",[when]);
 const {rows}=await db.query("SELECT app_private.calculate_marketplace_customer_quote_smart_v1($1,'passenger','light_car',1,null,$2::jsonb) auto,app_private.calculate_marketplace_customer_quote_smart_v1($1,'passenger','comfort',1,null,$2::jsonb) comfort",[p,JSON.stringify(d)]);
 const {auto,comfort}=rows[0];
 if(Math.abs(Number(auto.pricing_total_usd)*1.3-Number(comfort.pricing_total_usd))>0.00001) throw Error('quote ratio drift '+when+' '+km);
 if(Math.abs(Number(auto.recommended_price)*1.3-Number(comfort.recommended_price))>1.3)throw Error('rounding drift');
 if(comfort.pricing_vehicle_category_code!=='comfort'||comfort.currency!=='CUP')throw Error('tier/currency invalid');
 if(airport && !comfort.pricing_breakdown.adjustments.some(a=>a.code==='comfort_initial_airport_destination_auto'&&Number(a.adjustment_value)===45.5))throw Error('airport not applied');
 if(km===9 && Number(comfort.pricing_breakdown.components_usd.medium_trip_discount_usd)!==.936)throw Error('curve not applied');
 if(when==='2027-01-02 05:00' && (Math.abs(Number(comfort.pricing_breakdown.dynamic_adjustment_applied_usd)/Number(comfort.pricing_breakdown.components_usd.structural_subtotal)-.35)>0.000001 || Number(comfort.pricing_breakdown.dynamic_adjustment_cap_ratio)!==.40))throw Error('approved max temporal stack changed');
 console.log('PASS quote',when,km,airport,'Auto',auto.recommended_price,'Confort',comfort.recommended_price);
}

await db.exec(`
ALTER TABLE public.service_requests ALTER id SET DEFAULT gen_random_uuid(),ADD customer_id uuid,ADD origin_text text,ADD destination_text text,ADD cargo_weight_kg numeric,ADD cargo_volume_m3 numeric,ADD cargo_length_cm numeric,ADD cargo_width_cm numeric,ADD cargo_height_cm numeric,ADD required_body_type text,ADD notes text,ADD details jsonb;
ALTER TABLE public.jobs ALTER id SET DEFAULT gen_random_uuid(),ALTER is_test SET DEFAULT false,ADD recommended_price numeric,ADD final_price numeric,ADD currency text,ADD price_warning_acknowledged boolean,ADD pricing_version text,ADD pricing_breakdown jsonb,ADD commission_rate_snapshot numeric,ADD pricing_engine_version text,ADD pricing_total_usd numeric,ADD exchange_rate_snapshot numeric,ADD exchange_rate_source_snapshot text,ADD exchange_rate_updated_at_snapshot timestamptz,ADD exchange_rate_fallback_used boolean,ADD cup_before_rounding numeric,ADD rounding_mode_snapshot text,ADD rounding_increment_snapshot numeric,ADD published_at timestamptz,ADD state_version integer DEFAULT 0;
CREATE TABLE public.project_marketplace_financial_settings(project_id uuid,commission_rate numeric);
INSERT INTO public.project_marketplace_financial_settings VALUES ('${p}',.15);
CREATE TABLE public.marketplace_customer_request_operations(project_id uuid,customer_id uuid,operation_kind text,idempotency_key uuid,payload_hash text,job_id uuid,PRIMARY KEY(project_id,customer_id,idempotency_key));
CREATE TABLE public.job_events(project_id uuid,job_id uuid,from_status text,to_status text,action text,actor_kind text,customer_id uuid,operation_idempotency_key uuid,metadata jsonb);
CREATE SCHEMA extensions;
CREATE FUNCTION extensions.digest(bytea,text) RETURNS bytea LANGUAGE sql IMMUTABLE AS $$ SELECT CASE WHEN $2='sha256' THEN sha256($1) END $$;
-- Synthetic session resolver; actual project session/auth compatibility separately reviewed.
CREATE FUNCTION app_private.resolve_marketplace_customer_session(uuid,text) RETURNS uuid LANGUAGE plpgsql AS $$
BEGIN
 IF $2='fixture-owner' THEN RETURN '00000000-0000-4000-8000-000000000091'::uuid; END IF;
 IF $2='fixture-other' THEN RETURN '00000000-0000-4000-8000-000000000092'::uuid; END IF;
 RAISE EXCEPTION 'CUSTOMER_SESSION_NOT_FOUND';
END $$;
CREATE FUNCTION app_private.marketplace_job_transition_allowed(text,text,text) RETURNS boolean LANGUAGE sql AS $$ SELECT $1='requested' AND $2='published' AND $3='customer' $$;
`);
for(const fn of ['public.create_marketplace_customer_request_v2','app_private.publish_marketplace_customer_job_comfort_core','public.publish_marketplace_customer_job_v2','public.publish_marketplace_customer_job_v3','public.publish_marketplace_customer_job']) {
 const m=new RegExp('CREATE (?:OR REPLACE )?FUNCTION '+fn.replace('.','\\.')+'\\(').exec(runtime);
 if(!m)throw Error('missing '+fn);
 const j=runtime.indexOf('$function$',m.index),k=runtime.indexOf('$function$',j+10);
 await db.exec(runtime.slice(m.index,k+10)+';');
}
await db.exec(`
REVOKE ALL ON FUNCTION public.create_marketplace_customer_request_v2(uuid,text,text,text,text,timestamptz,integer,numeric,numeric,numeric,numeric,numeric,text,text,jsonb,text,uuid),public.publish_marketplace_customer_job_v3(uuid,text,uuid,numeric,boolean,uuid),app_private.publish_marketplace_customer_job_comfort_core(uuid,text,uuid,numeric,boolean,uuid,boolean) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.create_marketplace_customer_request_v2(uuid,text,text,text,text,timestamptz,integer,numeric,numeric,numeric,numeric,numeric,text,text,jsonb,text,uuid),public.publish_marketplace_customer_job_v3(uuid,text,uuid,numeric,boolean,uuid) TO service_role;
SET fixture.local_time='2026-12-23 12:00';
SET ROLE service_role;
DO $$ DECLARE x record; y record; k uuid:='00000000-0000-4000-8000-000000000081'; pk uuid:='00000000-0000-4000-8000-000000000082'; sid uuid:='00000000-0000-4000-8000-000000000083'; detail jsonb:='{"estimated_distance_km":9,"distance_source":"provider","route_destination":{"lat":23.13,"lon":-82.39}}'; BEGIN
 SELECT * INTO x FROM public.create_marketplace_customer_request_v2(sid,'fixture-owner','passenger','Synthetic A','Synthetic B',NULL,1,NULL,NULL,NULL,NULL,NULL,NULL,NULL,detail,'comfort',k);
 IF x.status<>'requested' THEN RAISE EXCEPTION 'create failed'; END IF;
 SELECT * INTO y FROM public.create_marketplace_customer_request_v2(sid,'fixture-owner','passenger','Synthetic A','Synthetic B',NULL,1,NULL,NULL,NULL,NULL,NULL,NULL,NULL,detail,'comfort',k);
 IF x.job_id IS DISTINCT FROM y.job_id THEN RAISE EXCEPTION 'duplicate create'; END IF;
 BEGIN PERFORM public.publish_marketplace_customer_job_v2(sid,'fixture-owner',x.job_id,x.recommended_price,false,pk); RAISE EXCEPTION 'legacy v2 published';
 EXCEPTION WHEN SQLSTATE '22023' THEN IF SQLERRM<>'COMFORT_CLIENT_VERSION_REQUIRED' THEN RAISE; END IF; END;
 BEGIN PERFORM public.publish_marketplace_customer_job(sid,'fixture-owner',x.job_id,x.recommended_price,false,pk); RAISE EXCEPTION 'legacy v1 published';
 EXCEPTION WHEN SQLSTATE '22023' THEN IF SQLERRM<>'COMFORT_CLIENT_VERSION_REQUIRED' THEN RAISE; END IF; END;
 BEGIN PERFORM public.publish_marketplace_customer_job_v3(sid,'fixture-other',x.job_id,x.recommended_price,false,pk); RAISE EXCEPTION 'other customer published';
 EXCEPTION WHEN insufficient_privilege THEN IF SQLERRM<>'ACCESS_DENIED' THEN RAISE; END IF; END;
 BEGIN PERFORM public.publish_marketplace_customer_job_v3(sid,'fixture-owner',x.job_id,x.recommended_price-1,false,pk); RAISE EXCEPTION 'stale price allowed';
 EXCEPTION WHEN SQLSTATE '22023' THEN IF SQLERRM<>'COMFORT_PRICE_CHANGED' THEN RAISE; END IF; END;
 SELECT * INTO y FROM public.publish_marketplace_customer_job_v3(sid,'fixture-owner',x.job_id,x.recommended_price,false,pk);
 IF y.status<>'published' OR y.final_price IS DISTINCT FROM x.recommended_price THEN RAISE EXCEPTION 'publish failed'; END IF;
 SELECT * INTO y FROM public.publish_marketplace_customer_job_v3(sid,'fixture-owner',x.job_id,x.recommended_price,false,pk);
 IF y.status<>'published' OR y.job_id IS DISTINCT FROM x.job_id THEN RAISE EXCEPTION 'repeat publish invalid'; END IF;
END $$;
RESET ROLE;
DO $$ BEGIN
 IF (SELECT count(*) FROM public.jobs)<>1 OR (SELECT count(*) FROM public.job_events WHERE action='publish')<>1 OR (SELECT count(*) FROM public.marketplace_customer_request_operations)<>2 THEN RAISE EXCEPTION 'duplicate publication'; END IF;
 IF has_function_privilege('anon','public.publish_marketplace_customer_job_v3(uuid,text,uuid,numeric,boolean,uuid)','execute') OR has_function_privilege('authenticated','public.publish_marketplace_customer_job_v3(uuid,text,uuid,numeric,boolean,uuid)','execute') THEN RAISE EXCEPTION 'publish ACL'; END IF;
END $$;
`);
console.log('PASS: actual create and publish bodies with synthetic session: idempotency, ownership, stale price, legacy v1/v2 denial, v3 publication and service role ACL');

await db.exec(`
CREATE TABLE public.audit_events(id bigint GENERATED ALWAYS AS IDENTITY,project_id uuid,actor_id uuid,action text,entity_type text,entity_id text,metadata jsonb);
ALTER TABLE public.marketplace_pricing_adjustments ADD updated_at timestamptz;
`);
for(const fn of ['app_private.marketplace_global_pricing_snapshot','public.admin_apply_marketplace_global_adjustment','public.admin_revert_marketplace_global_adjustment','public.admin_publish_marketplace_pricing_tariff','public.admin_publish_marketplace_pricing_adjustment']) {
 const m=new RegExp('CREATE (?:OR REPLACE )?FUNCTION '+fn.replace('.','\\.')+'\\(').exec(runtime);
 if(!m)throw Error('missing '+fn);
 const j=runtime.indexOf('$function$',m.index),k=runtime.indexOf('$function$',j+10);
 await db.exec(runtime.slice(m.index,k+10)+';');
}
const getComfort=async()=> (await db.query("SELECT id,base_price_usd,minimum_price_usd,per_km_price_usd,status,metadata FROM public.marketplace_pricing_tariffs WHERE vehicle_category_code='comfort'")).rows;
const beforeComfort=JSON.stringify(await getComfort());
const fp=(await db.query("SELECT app_private.marketplace_global_pricing_snapshot($1,'all') AS snap",[p])).rows[0].snap;
if(fp.count!==1)throw Error('global preview count includes Comfort');
await db.exec(`SET ROLE authenticated; SET "request.jwt.claim.sub"='${owner}';`);
const batch=(await db.query("SELECT public.admin_apply_marketplace_global_adjustment($1,'all',10,$2) AS result",[p,fp.fingerprint])).rows[0].result;
await db.exec('RESET ROLE');
if(batch.count!==1||JSON.stringify(await getComfort())!==beforeComfort)throw Error('global apply altered Comfort');
if(Number((await db.query("SELECT base_price_usd FROM public.marketplace_pricing_tariffs WHERE vehicle_category_code='light_car' AND status='active'")).rows[0].base_price_usd)!==.6147)throw Error('Auto global adjustment failed');
await db.exec(`SET ROLE authenticated; SET "request.jwt.claim.sub"='${owner}';`);
const rev=(await db.query("SELECT public.admin_revert_marketplace_global_adjustment($1,$2) AS result",[p,batch.batch_id])).rows[0].result;
await db.exec('RESET ROLE');
if(rev.count!==1||JSON.stringify(await getComfort())!==beforeComfort)throw Error('global reversal altered Comfort');
if(Number((await db.query("SELECT base_price_usd FROM public.marketplace_pricing_tariffs WHERE vehicle_category_code='light_car' AND status='active'")).rows[0].base_price_usd)!==.683)throw Error('Auto global reversal failed');
await db.exec(`
SET ROLE authenticated;
SET "request.jwt.claim.sub"='${owner}';
DO $$ BEGIN
 BEGIN PERFORM public.admin_publish_marketplace_pricing_tariff('${p}','passenger','comfort',1,2,1,0,0); RAISE EXCEPTION 'generic tariff mutated comfort';
 EXCEPTION WHEN SQLSTATE '22023' THEN IF SQLERRM<>'COMFORT_DEDICATED_PRICING_REQUIRED' THEN RAISE; END IF; END;
 BEGIN PERFORM public.admin_publish_marketplace_pricing_adjustment('${p}','comfort_initial_airport_destination_auto',1,true); RAISE EXCEPTION 'generic adjustment mutated comfort';
 EXCEPTION WHEN SQLSTATE '22023' THEN IF SQLERRM<>'COMFORT_DEDICATED_PRICING_REQUIRED' THEN RAISE; END IF; END;
END $$;
RESET ROLE;
`);
if(JSON.stringify(await getComfort())!==beforeComfort)throw Error('generic tariff mutated comfort');
console.log('PASS: actual generic global preview/apply/reversal affect only ordinary Auto; generic tariff and adjustment writers reject Comfort');

await db.exec(`
CREATE TABLE public.customers(project_id uuid,id uuid);
CREATE TABLE public.marketplace_admin_test_customers(project_id uuid,customer_id uuid);
CREATE TABLE public.marketplace_admin_care_jobs(project_id uuid,customer_id uuid,job_id uuid,actor_user_id uuid,idempotency_key uuid,payload_hash text);
CREATE TABLE public.marketplace_admin_care_verified_routes(project_id uuid,id uuid,actor_user_id uuid,service_code text,vehicle_category_code text,origin_point jsonb,destination_point jsonb,distance_km numeric,duration_seconds integer,recommended_price numeric,care_immediate_v2 boolean,passenger_count integer,cargo_weight_kg numeric,expires_at timestamptz,consumed_at timestamptz);
CREATE TABLE public.marketplace_admin_whatsapp_quotes(project_id uuid,id uuid,request_key uuid,customer_id uuid,service_code text,vehicle_category_code text,origin_text text,destination_text text,origin_point jsonb,destination_point jsonb,passenger_count integer,cargo_weight_kg numeric,notes text,price_mode text,expected_price numeric,platform_price numeric,manual_reason text,distance_km numeric,duration_seconds integer,status text,accepted_at timestamptz,accepted_by uuid,confirmation_channel text,confirmation_evidence text,acceptance_facts jsonb,sent_at timestamptz,sent_by uuid,acceptance_excerpt text,care_immediate_v2 boolean,quote_expires_at timestamptz,job_id uuid,published_at timestamptz);
CREATE TABLE public.marketplace_customer_sessions(project_id uuid,customer_id uuid,id uuid DEFAULT gen_random_uuid(),token_hash text,start_idempotency_key uuid,expires_at timestamptz,status text DEFAULT 'active');
CREATE TABLE app_private.marketplace_care_immediate_v2_policy(project_id uuid,enabled boolean);
INSERT INTO app_private.marketplace_care_immediate_v2_policy VALUES ('${p}',true);
CREATE FUNCTION app_private.require_marketplace_care_manual_admin(uuid) RETURNS uuid LANGUAGE sql AS $$ SELECT app_private.require_project_permission($1,'marketplace.manage') $$;
CREATE FUNCTION extensions.gen_random_bytes(integer) RETURNS bytea LANGUAGE sql AS $$ SELECT sha256(convert_to(gen_random_uuid()::text,'UTF8')) $$;
-- Session double uses the same SHA256 token hash rule for generated ephemeral session.
CREATE OR REPLACE FUNCTION app_private.resolve_marketplace_customer_session(uuid,text) RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE cid uuid; BEGIN SELECT s.customer_id INTO cid FROM public.marketplace_customer_sessions s WHERE s.id=$1 AND s.status='active' AND s.expires_at>now() AND s.token_hash=encode(sha256(convert_to($2,'UTF8')),'hex'); IF cid IS NULL THEN RAISE EXCEPTION 'CUSTOMER_SESSION_NOT_FOUND'; END IF; RETURN cid; END $$;
`);
const careSrc=readFileSync(root+'migrations/20261226163000_marketplace_care_immediate_passengers_attestation.sql','utf8');
for(const fn of ['app_private.require_care_immediate_v2_admin','app_private.care_immediate_quote_facts','app_private.care_immediate_quote_confirmed']) {
 const m=new RegExp('create function '+fn.replace('.','\\.')+'\\(').exec(careSrc);
 const j=careSrc.indexOf('$fn$',m.index),k=careSrc.indexOf('$fn$',j+4);
 await db.exec(careSrc.slice(m.index,k+4)+';');
}
const si=runtime.indexOf('CREATE FUNCTION app_private.guard_marketplace_comfort_care()'),sj=runtime.indexOf('-- One canonical offer list',si);
await db.exec(runtime.slice(si,sj));
const ci=runtime.indexOf('CREATE OR REPLACE FUNCTION public.admin_publish_marketplace_care_job(');
const cj=runtime.indexOf('$function$',ci),ck=runtime.indexOf('$function$',cj+10);
await db.exec(runtime.slice(ci,ck+10)+';');
const careCustomer='00000000-0000-4000-8000-000000000099',careKey='00000000-0000-4000-8000-000000000094',careProof='00000000-0000-4000-8000-000000000095',careQuote='00000000-0000-4000-8000-000000000096';
const origin={lat:23.1,lon:-82.4},destination={lat:23.13,lon:-82.39};
const carePrice=(await db.query("SELECT app_private.calculate_marketplace_customer_quote_smart_v1($1,'passenger','comfort',3,NULL,$2) AS quote",[p,JSON.stringify({estimated_distance_km:9,distance_source:'provider',route_destination:destination})])).rows[0].quote.recommended_price;
await db.query("INSERT INTO public.customers VALUES ($1,$2)",[p,careCustomer]);
await db.query("INSERT INTO public.marketplace_admin_care_verified_routes VALUES ($1,$2,$3,'passenger','comfort',$4,$5,9,1200,$6,true,3,NULL,now()+interval '10 minutes',NULL)",[p,careProof,owner,origin,destination,carePrice]);
await db.query("INSERT INTO public.marketplace_admin_whatsapp_quotes(project_id,id,request_key,customer_id,service_code,vehicle_category_code,origin_text,destination_text,origin_point,destination_point,passenger_count,price_mode,expected_price,platform_price,distance_km,duration_seconds,status,care_immediate_v2,quote_expires_at) VALUES ($1,$2,$3,$4,'passenger','comfort','Synthetic A','Synthetic B',$5,$6,3,'platform',$7,$7,9,1200,'quoted',true,now()+interval '10 minutes')",[p,careQuote,careKey,careCustomer,origin,destination,carePrice]);
await db.exec(`SET ROLE authenticated; SET "request.jwt.claim.sub"='${owner}';`);
const callCare=()=>db.query("SELECT public.admin_publish_marketplace_care_job($1,$2,$3,'passenger','comfort','Synthetic A','Synthetic B',$4,$5,9,1200,$6,NULL,NULL,'whatsapp',$7) AS result",[p,careCustomer,careKey,origin,destination,carePrice,careProof]);
let refused=false;try{await callCare()}catch(e){if(e.message!=='CARE_IMMEDIATE_V2_ACCEPTANCE_REQUIRED')throw e;refused=true}if(!refused)throw Error('unaccepted care published');
await db.exec('RESET ROLE');
await db.query("UPDATE public.marketplace_admin_whatsapp_quotes q SET status='accepted',accepted_at=now(),accepted_by=$1,confirmation_channel='whatsapp',confirmation_evidence='Synthetic confirmed',acceptance_facts=app_private.care_immediate_quote_facts(q) WHERE id=$2",[owner,careQuote]);
await db.exec(`SET ROLE authenticated; SET "request.jwt.claim.sub"='${owner}';`);
const care=(await callCare()).rows[0].result;
const repeat=(await callCare()).rows[0].result;
await db.exec('RESET ROLE');
if(care.status!=='published'||repeat.repeated!==true||care.job_id!==repeat.job_id)throw Error('care publication/idempotency');
const careFacts=(await db.query("SELECT r.passenger_count,r.vehicle_category_code,q.status,q.job_id,s.status AS session_status FROM public.jobs j JOIN public.service_requests r ON r.id=j.service_request_id JOIN public.marketplace_admin_whatsapp_quotes q ON q.job_id=j.id JOIN public.marketplace_customer_sessions s ON s.customer_id=r.customer_id WHERE j.id=$1",[care.job_id])).rows[0];
if(careFacts?.passenger_count!==3||careFacts.vehicle_category_code!=='comfort'||careFacts.status!=='published'||careFacts.session_status!=='revoked')throw Error('care facts or session lifecycle');
console.log('PASS: actual Admin care SQL refuses unaccepted quote, then verified proof+accepted facts uses v3 once, 3 passengers preserved, ephemeral session revoked');
await db.close();
