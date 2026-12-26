-- CERTIFICATION PROPOSAL ONLY. Do not apply before root has verified exact
-- dark migration, all four edge deployments and three WebApp releases; no
-- active-service risk. Certification does not publish prices or enable service.
BEGIN;
SET LOCAL lock_timeout='3s';
SET LOCAL statement_timeout='60s';
DO $certificate_preflight$
DECLARE p uuid;
BEGIN
 SELECT id INTO STRICT p FROM public.projects WHERE slug='tuktuk-control';
 IF md5(pg_get_functiondef('app_private.marketplace_comfort_runtime_certified()'::regprocedure))
      IS DISTINCT FROM '679d71d8e994f03539f7fc8de3cf94ce'
       OR app_private.marketplace_comfort_runtime_certified() IS DISTINCT FROM false
 THEN RAISE EXCEPTION 'COMFORT_CERTIFICATE_SOURCE_DRIFT'; END IF;
 IF NOT EXISTS(SELECT 1 FROM app_private.marketplace_comfort_runtime_policy q WHERE q.project_id=p AND NOT q.enabled)
    OR EXISTS(SELECT 1 FROM public.marketplace_pricing_tariffs t WHERE t.project_id=p AND t.vehicle_category_code='comfort')
    OR EXISTS(SELECT 1 FROM public.list_marketplace_published_modalities_v2('tuktuk-control') WHERE vehicle_category_code='comfort')
 THEN RAISE EXCEPTION 'COMFORT_CERTIFICATE_GATE_NOT_DARK'; END IF;
 IF EXISTS(
  WITH expected(schema_name,function_name,body_md5) AS (VALUES
 ('app_private','guard_marketplace_comfort_category','ed956cfddd50545d8454d22121cb99b7'),
 ('app_private','guard_marketplace_comfort_vehicle_category','7ec5e5ed4cd9794808f5e738f93a4802'),
 ('app_private','guard_marketplace_comfort_curve_category','06d7d62eb13a92456d9afec21f4d174e'),
 ('app_private','marketplace_comfort_tariff_active','0a9990c0490d099fab01d0483d681b82'),
 ('app_private','marketplace_comfort_enabled','72a06e57346f1a5348855ebf6071a7e2'),
 ('app_private','marketplace_comfort_driver_vehicle_eligible','f70259a76f44d1c8208e41007922e877'),
 ('app_private','marketplace_comfort_has_capacity','f8dc29520ec38efa127eeba09f62df12'),
 ('app_private','marketplace_comfort_job_is_comfort','898d93ef6cba9f225ee8b9ba270501c1'),
 ('app_private','marketplace_comfort_job_eligible','dac7aca051c3e76df7ff320913ec709e'),
 ('app_private','guard_marketplace_comfort_service_request','bd1e5f3a2ab87ed2fe73a68cd79acc6f'),
 ('app_private','guard_marketplace_comfort_job','ffb76565ae20c81424186238a5652a32'),
 ('app_private','guard_marketplace_comfort_job_assignment','ec0c6ec067c7d46d2f0670917ef4ffe2'),
 ('app_private','marketplace_comfort_initial_adjustments','f35c324f486216e318d897c5134ee262'),
 ('public','admin_publish_marketplace_comfort_tariff','cb4e4b42a4ff75b390fcdce465dc0146'),
 ('public','admin_get_marketplace_comfort_settings','acaaa658413f19a9f9de5f001b92a616'),
 ('public','admin_set_marketplace_comfort_enabled','8e124ff9dd7b140970f0e4f6ad58963e'),
 ('public','list_marketplace_published_modalities_v2','f595b00490f871c488e4fac59e457bfd'),
 ('app_private','guard_marketplace_comfort_care','cc73dc108c7756dfcf63d919c258b351'),
 ('app_private','list_my_marketplace_available_jobs_comfort_core','2e17cb81fadecc73238ee5bc2c1251de'),
 ('app_private','accept_job_comfort_core','4006aa58a3717465d0f897a29271abbb'),
 ('app_private','calculate_marketplace_customer_quote_smart_v1','e2e365b20178ee4c99540c6e5d006c0a'),
 ('public','create_marketplace_customer_request_v2','6eefe380f5e9d9d7ae9c62b23e4a1c63'),
 ('app_private','marketplace_dispatch_candidate_state','6f0f31b1db6db4ac5ba80cd98d73a51b'),
 ('app_private','enqueue_marketplace_job_offer_wave','8b7ce500dba18ffb2379311e93ed726b'),
 ('app_private','dispatch_marketplace_offer_waves','e3cbfd3453eb53b81740e04ba1243b26'),
 ('app_private','enqueue_marketplace_job_reminders','49e324a031619ac33a12d53fcc922526'),
 ('public','marketplace_reminder_recipient_eligible','e5473c18329f8ca2760ef288b63a1c37'),
 ('app_private','marketplace_global_pricing_snapshot','ca3141315a26aeb2aef15766d1abbfeb'),
 ('public','create_marketplace_customer_request_promo_v1','ee4129f4d5bb2872c24bafc35e793d6b'),
 ('public','create_marketplace_customer_request_ally_v1','1f7192fb006afc7b3328e261052a9990'),
 ('public','list_my_marketplace_jobs_with_details','b0e44ca14d48184327fa388a39bdb1c7'),
 ('public','list_my_marketplace_available_jobs','b29f7ce7e507a01ae546baa39cb8e65a'),
 ('public','accept_job','8fca44d0689417489cf194b13613772c'),
 ('app_private','publish_marketplace_customer_job_comfort_core','f8a0efcf9bdc7c7583c2cbff9dc26c70'),
 ('public','publish_marketplace_customer_job_v2','0a44f70ccd2a28d46912610adb2c0220'),
 ('public','publish_marketplace_customer_job_v3','93140be0da5cc916565156af9ed4c5e1'),
 ('public','publish_marketplace_customer_job','3bc172c1a133f77044503b768107d82b'),
 ('public','admin_publish_marketplace_care_job','055994544d1958d97b4accb9f3a21036'),
 ('public','accept_job_v2','e20f3fa3533b9c108ce3c73367f0d7a1'),
 ('public','accept_and_start_my_marketplace_job_v2','5744a74a7f1fefef635e97aec5ffb396'),
 ('public','list_my_marketplace_available_jobs_with_details_v2','2ba1f403aac1a48e40349c7a67e1ae9d'),
 ('public','admin_apply_marketplace_global_adjustment','02a47a33326cb942dc7a91ea07398ff3'),
 ('public','admin_publish_marketplace_pricing_adjustment','e45590f8b32183f970d9252b5b91de5a'),
 ('public','admin_publish_marketplace_pricing_tariff','94b5fa25fd64082c23e5f12b2cf9d41f'),
 ('public','admin_revert_marketplace_global_adjustment','7b8c5580d39375429c7ac919d36b0ad6')
  )
 SELECT 1 FROM expected e LEFT JOIN pg_namespace n ON n.nspname=e.schema_name
 LEFT JOIN pg_proc f ON f.pronamespace=n.oid AND f.proname=e.function_name
 WHERE md5(f.prosrc) IS DISTINCT FROM e.body_md5
 ) THEN RAISE EXCEPTION 'COMFORT_CERTIFICATE_RUNTIME_DRIFT'; END IF;
 IF has_function_privilege('anon','app_private.marketplace_comfort_runtime_certified()','EXECUTE')
 OR has_function_privilege('authenticated','app_private.marketplace_comfort_runtime_certified()','EXECUTE')
 OR has_function_privilege('service_role','app_private.marketplace_comfort_runtime_certified()','EXECUTE')
 THEN RAISE EXCEPTION 'COMFORT_CERTIFICATE_ACL_DRIFT'; END IF;
END;
$certificate_preflight$;
CREATE OR REPLACE FUNCTION app_private.marketplace_comfort_runtime_certified()
RETURNS boolean LANGUAGE sql IMMUTABLE SET search_path='' AS $$ SELECT true $$;
REVOKE ALL ON FUNCTION app_private.marketplace_comfort_runtime_certified() FROM PUBLIC,anon,authenticated,service_role;
DO $certificate_postflight$
DECLARE p uuid;
BEGIN
 SELECT id INTO STRICT p FROM public.projects WHERE slug='tuktuk-control';
 IF app_private.marketplace_comfort_runtime_certified() IS DISTINCT FROM true
    OR app_private.marketplace_comfort_enabled(p)
    OR EXISTS(SELECT 1 FROM public.list_marketplace_published_modalities_v2('tuktuk-control') WHERE vehicle_category_code='comfort')
 THEN RAISE EXCEPTION 'COMFORT_CERTIFICATE_POSTFLIGHT_FAILED'; END IF;
END;
$certificate_postflight$;
COMMIT;
