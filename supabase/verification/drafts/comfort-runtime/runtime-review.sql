BEGIN;
SET LOCAL lock_timeout='3s';
SET LOCAL statement_timeout='60s';
-- Exact current production source contracts verified read-only. Abort on drift.
DO $preflight$
BEGIN
 IF md5(pg_get_functiondef('app_private.calculate_marketplace_customer_quote_smart_v1(uuid,text,text,integer,timestamptz,jsonb)'::regprocedure)) IS DISTINCT FROM 'befcd38de6f2a64f862a13af4e388449' THEN
   RAISE EXCEPTION 'COMFORT_RUNTIME_CONTRACT_DRIFT: calculate_marketplace_customer_quote_smart_v1'; END IF;
 IF md5(pg_get_functiondef('public.create_marketplace_customer_request_v2(uuid,text,text,text,text,timestamptz,integer,numeric,numeric,numeric,numeric,numeric,text,text,jsonb,text,uuid)'::regprocedure)) IS DISTINCT FROM '8111972410314f8cfa2a1187094c7a2d' THEN
   RAISE EXCEPTION 'COMFORT_RUNTIME_CONTRACT_DRIFT: create_marketplace_customer_request_v2'; END IF;
 IF md5(pg_get_functiondef('app_private.marketplace_driver_can_receive_job(uuid,uuid,text,uuid)'::regprocedure)) IS DISTINCT FROM '4b74a397cc8ba620692326b9001fe414' THEN
   RAISE EXCEPTION 'COMFORT_RUNTIME_CONTRACT_DRIFT: marketplace_driver_can_receive_job'; END IF;
 IF md5(pg_get_functiondef('app_private.marketplace_driver_can_view_job(uuid,uuid,text,uuid)'::regprocedure)) IS DISTINCT FROM 'c37ca701d18895b8b2494101b23500e1' THEN
   RAISE EXCEPTION 'COMFORT_RUNTIME_CONTRACT_DRIFT: marketplace_driver_can_view_job'; END IF;
 IF md5(pg_get_functiondef('app_private.marketplace_dispatch_candidate_state(uuid,uuid,text,uuid)'::regprocedure)) IS DISTINCT FROM '210617a701ab80a79a2294f32c96bc2f' THEN
   RAISE EXCEPTION 'COMFORT_RUNTIME_CONTRACT_DRIFT: marketplace_dispatch_candidate_state'; END IF;
 IF md5(pg_get_functiondef('app_private.enqueue_marketplace_job_offer_wave(uuid)'::regprocedure)) IS DISTINCT FROM 'a6bc964d1189b38dd2e3be054da2629f' THEN
   RAISE EXCEPTION 'COMFORT_RUNTIME_CONTRACT_DRIFT: enqueue_marketplace_job_offer_wave'; END IF;
 IF md5(pg_get_functiondef('app_private.dispatch_marketplace_offer_waves()'::regprocedure)) IS DISTINCT FROM '92f426741e8e159420163706ecdab764' THEN
   RAISE EXCEPTION 'COMFORT_RUNTIME_CONTRACT_DRIFT: dispatch_marketplace_offer_waves'; END IF;
 IF md5(pg_get_functiondef('app_private.enqueue_marketplace_job_reminders()'::regprocedure)) IS DISTINCT FROM '230f1c0f16202c6b365c79dc6d747d55' THEN
   RAISE EXCEPTION 'COMFORT_RUNTIME_CONTRACT_DRIFT: enqueue_marketplace_job_reminders'; END IF;
 IF md5(pg_get_functiondef('public.marketplace_reminder_recipient_eligible(uuid,uuid,uuid)'::regprocedure)) IS DISTINCT FROM 'f44d322be58f8f0323279791879e7bd5' THEN
   RAISE EXCEPTION 'COMFORT_RUNTIME_CONTRACT_DRIFT: marketplace_reminder_recipient_eligible'; END IF;
 IF md5(pg_get_functiondef('app_private.marketplace_global_pricing_snapshot(uuid,text)'::regprocedure)) IS DISTINCT FROM '3d4e4529affda0ebb7522a766648ce8a' THEN
   RAISE EXCEPTION 'COMFORT_RUNTIME_CONTRACT_DRIFT: marketplace_global_pricing_snapshot'; END IF;
 IF md5(pg_get_functiondef('public.create_marketplace_customer_request_promo_v1(uuid,text,text,text,text,timestamptz,integer,numeric,numeric,numeric,numeric,numeric,text,text,jsonb,text,uuid,text)'::regprocedure)) IS DISTINCT FROM 'bfe64e1147ae01e6bca4d534345cbd18' THEN
   RAISE EXCEPTION 'COMFORT_RUNTIME_CONTRACT_DRIFT: create_marketplace_customer_request_promo_v1'; END IF;
 IF md5(pg_get_functiondef('public.create_marketplace_customer_request_ally_v1(uuid,text,text,text,text,timestamptz,integer,numeric,numeric,numeric,numeric,numeric,text,text,jsonb,text,uuid,text)'::regprocedure)) IS DISTINCT FROM '2cf455c7ab63317a47bd621893419145' THEN
   RAISE EXCEPTION 'COMFORT_RUNTIME_CONTRACT_DRIFT: create_marketplace_customer_request_ally_v1'; END IF;
 IF md5(pg_get_functiondef('public.list_my_marketplace_jobs_with_details(text,integer,timestamptz,uuid)'::regprocedure)) IS DISTINCT FROM '009c58f24d1ef9f5c38717fb0e704d00' THEN
   RAISE EXCEPTION 'COMFORT_RUNTIME_CONTRACT_DRIFT: list_my_marketplace_jobs_with_details'; END IF;
 IF md5(pg_get_functiondef('public.list_my_marketplace_available_jobs(text,integer,timestamptz,uuid)'::regprocedure)) IS DISTINCT FROM 'dc81f861799c88de6587e85771eca519' THEN
   RAISE EXCEPTION 'COMFORT_RUNTIME_CONTRACT_DRIFT: list_my_marketplace_available_jobs'; END IF;
 IF md5(pg_get_functiondef('public.accept_job(uuid,text,uuid)'::regprocedure)) IS DISTINCT FROM '7073012ef947182179cea75842e28a48' THEN
   RAISE EXCEPTION 'COMFORT_RUNTIME_CONTRACT_DRIFT: accept_job'; END IF;
 IF md5(pg_get_functiondef('public.publish_marketplace_customer_job_v2(uuid,text,uuid,numeric,boolean,uuid)'::regprocedure)) IS DISTINCT FROM '28f4ee448f3dfcf06df7d87c388a40b5' THEN
   RAISE EXCEPTION 'COMFORT_RUNTIME_CONTRACT_DRIFT: publish_marketplace_customer_job_v2'; END IF;
 IF md5(pg_get_functiondef('public.admin_publish_marketplace_care_job(uuid,uuid,uuid,text,text,text,text,jsonb,jsonb,numeric,integer,numeric,text,numeric,text,uuid)'::regprocedure)) IS DISTINCT FROM '5021f6b4efbe6c2665c6795cbfd10381' THEN
   RAISE EXCEPTION 'COMFORT_RUNTIME_CONTRACT_DRIFT: admin_publish_marketplace_care_job'; END IF;
 IF md5(pg_get_functiondef('public.publish_marketplace_customer_job(uuid,text,uuid,numeric,boolean,uuid)'::regprocedure)) IS DISTINCT FROM '16e4b47b5e865982be589a4ff565a9d5' THEN
   RAISE EXCEPTION 'COMFORT_RUNTIME_CONTRACT_DRIFT: publish_marketplace_customer_job'; END IF;
 IF md5(pg_get_functiondef('public.publish_marketplace_customer_job_protected(uuid,text,uuid,numeric,boolean,uuid)'::regprocedure)) IS DISTINCT FROM 'db3fc8ec1f409c748eca9308c4b53801' THEN
   RAISE EXCEPTION 'COMFORT_RUNTIME_CONTRACT_DRIFT: publish_marketplace_customer_job_protected'; END IF;
  IF md5(pg_get_functiondef('public.admin_apply_marketplace_global_adjustment(uuid,text,integer,text)'::regprocedure)) IS DISTINCT FROM '6ec593be61c042ce066d6f6af62dfaa8' THEN
   RAISE EXCEPTION 'COMFORT_RUNTIME_CONTRACT_DRIFT: admin_apply_marketplace_global_adjustment'; END IF;
 IF md5(pg_get_functiondef('public.admin_publish_marketplace_pricing_adjustment(uuid,text,numeric,boolean)'::regprocedure)) IS DISTINCT FROM '351747e9e7a4c53548b335e3b7521ef9' THEN
   RAISE EXCEPTION 'COMFORT_RUNTIME_CONTRACT_DRIFT: admin_publish_marketplace_pricing_adjustment'; END IF;
 IF md5(pg_get_functiondef('public.admin_publish_marketplace_pricing_tariff(uuid,text,text,numeric,numeric,numeric,numeric,numeric)'::regprocedure)) IS DISTINCT FROM 'e06491865207274a9ced59ff705a9501' THEN
   RAISE EXCEPTION 'COMFORT_RUNTIME_CONTRACT_DRIFT: admin_publish_marketplace_pricing_tariff'; END IF;
 IF md5(pg_get_functiondef('public.admin_revert_marketplace_global_adjustment(uuid,uuid)'::regprocedure)) IS DISTINCT FROM 'af89748fcbd24ebb4ee1dfab8c317824' THEN
   RAISE EXCEPTION 'COMFORT_RUNTIME_CONTRACT_DRIFT: admin_revert_marketplace_global_adjustment'; END IF;
END;
$preflight$;
-- Deployment dependency and effective ACL preflight, metadata-only.
DO $dependency_preflight$
DECLARE dep record;
BEGIN
  FOR dep IN SELECT * FROM (VALUES
    ('app_private.accept_marketplace_job_core_v_schedule(uuid,text,uuid,uuid)'::regprocedure, '44e24df0985d3f9152fc59d2ac15ab44'::text, false, false, false),
    ('app_private.calculate_marketplace_customer_quote_smart_v1(uuid,text,text,integer,timestamp with time zone,jsonb)'::regprocedure, 'befcd38de6f2a64f862a13af4e388449'::text, false, false, false),
    ('app_private.care_immediate_quote_confirmed(public.marketplace_admin_whatsapp_quotes)'::regprocedure, '01d101b6c42420397f39292961c712ac'::text, false, false, false),
    ('app_private.care_immediate_quote_facts(public.marketplace_admin_whatsapp_quotes)'::regprocedure, '9cbb858a244a8ada008a803ea513afc2'::text, false, false, false),
    ('app_private.dispatch_marketplace_offer_waves()'::regprocedure, '92f426741e8e159420163706ecdab764'::text, false, false, false),
    ('app_private.enqueue_marketplace_job_offer_wave(uuid)'::regprocedure, 'a6bc964d1189b38dd2e3be054da2629f'::text, false, false, false),
    ('app_private.enqueue_marketplace_job_reminders()'::regprocedure, '230f1c0f16202c6b365c79dc6d747d55'::text, false, false, false),
    ('app_private.marketplace_comfort_eligible_count(uuid)'::regprocedure, 'f99c444a1bccb13933332c6e0c4ce3bc'::text, false, false, false),
    ('app_private.marketplace_comfort_runtime_certified()'::regprocedure, '679d71d8e994f03539f7fc8de3cf94ce'::text, false, false, false),
    ('app_private.marketplace_comfort_vehicle_approved(uuid,text)'::regprocedure, '918c9088234d15df759b6b984d2c26f1'::text, false, false, false),
    ('app_private.marketplace_dispatch_candidate_state(uuid,uuid,text,uuid)'::regprocedure, '210617a701ab80a79a2294f32c96bc2f'::text, false, false, false),
    ('app_private.marketplace_dispatch_policy_allows(uuid,uuid,text,uuid)'::regprocedure, '98758bf9be5621c171eebf45edb8a818'::text, false, false, false),
    ('app_private.marketplace_driver_can_receive_job(uuid,uuid,text,uuid)'::regprocedure, '4b74a397cc8ba620692326b9001fe414'::text, false, false, false),
    ('app_private.marketplace_driver_can_view_job(uuid,uuid,text,uuid)'::regprocedure, 'c37ca701d18895b8b2494101b23500e1'::text, false, false, false),
    ('app_private.marketplace_global_pricing_snapshot(uuid,text)'::regprocedure, '3d4e4529affda0ebb7522a766648ce8a'::text, false, false, false),
    ('app_private.marketplace_havana_official_time(timestamp with time zone,text)'::regprocedure, '0431a952f7bf1bb003b87d85cf53504b'::text, false, false, false),
    ('app_private.marketplace_passenger_distance_curve_discount_v1(uuid,text,text,numeric)'::regprocedure, '1161fbbe99160f713b5b0ffff7d01ec2'::text, false, false, false),
    ('app_private.marketplace_promo_base_candidate_state(uuid,uuid,text,uuid)'::regprocedure, 'b38edf94eba0b85215406143a5941c68'::text, false, false, false),
    ('app_private.require_care_immediate_v2_admin(uuid)'::regprocedure, 'cdc14b29faa94bdf53176937bc9d8bcd'::text, false, false, false),
    ('app_private.require_comfort_admin(uuid,text)'::regprocedure, '39500d1bd999645dbfffd77374725961'::text, false, false, false),
    ('app_private.smart_pricing_special_zone_matches(jsonb,jsonb)'::regprocedure, '0415a394906fef1ea0693e69d2a4326f'::text, false, false, false),
    ('public.accept_and_start_my_marketplace_job(uuid,text,uuid)'::regprocedure, 'b68d91c205af4c0c0811152ff2ed4f2c'::text, false, true, false),
    ('public.accept_job(uuid,text,uuid)'::regprocedure, '7073012ef947182179cea75842e28a48'::text, false, true, false),
    ('public.admin_apply_marketplace_global_adjustment(uuid,text,integer,text)'::regprocedure, '6ec593be61c042ce066d6f6af62dfaa8'::text, false, true, false),
    ('public.admin_get_marketplace_comfort_settings(uuid)'::regprocedure, '8ae9498b519c74d21b6e9535f4f40a7f'::text, false, true, false),
    ('public.admin_publish_marketplace_care_job(uuid,uuid,uuid,text,text,text,text,jsonb,jsonb,numeric,integer,numeric,text,numeric,text,uuid)'::regprocedure, '5021f6b4efbe6c2665c6795cbfd10381'::text, false, true, false),
    ('public.admin_publish_marketplace_comfort_tariff(uuid,numeric,numeric,numeric,numeric,numeric)'::regprocedure, '7e074d348c2ee4d676d6ec87fac2cdfc'::text, false, true, false),
    ('public.admin_publish_marketplace_pricing_adjustment(uuid,text,numeric,boolean)'::regprocedure, '351747e9e7a4c53548b335e3b7521ef9'::text, false, true, false),
    ('public.admin_publish_marketplace_pricing_tariff(uuid,text,text,numeric,numeric,numeric,numeric,numeric)'::regprocedure, 'e06491865207274a9ced59ff705a9501'::text, false, true, false),
    ('public.admin_revert_marketplace_global_adjustment(uuid,uuid)'::regprocedure, 'af89748fcbd24ebb4ee1dfab8c317824'::text, false, true, false),
    ('public.admin_set_marketplace_comfort_enabled(uuid,boolean)'::regprocedure, '5b7298d7dc5c6442f5d44ad1c6a6358f'::text, false, true, false),
    ('public.create_marketplace_customer_request_ally_v1(uuid,text,text,text,text,timestamp with time zone,integer,numeric,numeric,numeric,numeric,numeric,text,text,jsonb,text,uuid,text)'::regprocedure, '2cf455c7ab63317a47bd621893419145'::text, false, false, true),
    ('public.create_marketplace_customer_request_promo_v1(uuid,text,text,text,text,timestamp with time zone,integer,numeric,numeric,numeric,numeric,numeric,text,text,jsonb,text,uuid,text)'::regprocedure, 'bfe64e1147ae01e6bca4d534345cbd18'::text, false, false, true),
    ('public.create_marketplace_customer_request_v2(uuid,text,text,text,text,timestamp with time zone,integer,numeric,numeric,numeric,numeric,numeric,text,text,jsonb,text,uuid)'::regprocedure, '8111972410314f8cfa2a1187094c7a2d'::text, false, false, true),
    ('public.list_marketplace_published_modalities(text)'::regprocedure, '8e74139b0ccdb871d110cd631b689ddd'::text, true, true, true),
    ('public.list_my_marketplace_available_jobs(text,integer,timestamp with time zone,uuid)'::regprocedure, 'dc81f861799c88de6587e85771eca519'::text, false, true, false),
    ('public.list_my_marketplace_available_jobs_with_details(text,integer,timestamp with time zone,uuid)'::regprocedure, '9427ed338093558dfc42d484c4be9f4a'::text, false, true, false),
    ('public.list_my_marketplace_available_jobs_with_payment(text,integer,timestamp with time zone,uuid)'::regprocedure, '23f8519a01534d98e47695bb97f68a55'::text, false, true, false),
    ('public.list_my_marketplace_jobs_with_details(text,integer,timestamp with time zone,uuid)'::regprocedure, '009c58f24d1ef9f5c38717fb0e704d00'::text, false, true, false),
    ('public.marketplace_reminder_recipient_eligible(uuid,uuid,uuid)'::regprocedure, 'f44d322be58f8f0323279791879e7bd5'::text, false, false, true),
    ('public.preview_marketplace_customer_quote_v3(text,text,integer,numeric,integer,numeric,numeric,timestamp with time zone)'::regprocedure, '42599bf85dd7d5a9198c2980a7d29841'::text, false, false, true),
    ('public.publish_marketplace_customer_job(uuid,text,uuid,numeric,boolean,uuid)'::regprocedure, '16e4b47b5e865982be589a4ff565a9d5'::text, false, false, true),
    ('public.publish_marketplace_customer_job_protected(uuid,text,uuid,numeric,boolean,uuid)'::regprocedure, 'db3fc8ec1f409c748eca9308c4b53801'::text, false, false, false),
    ('public.publish_marketplace_customer_job_v2(uuid,text,uuid,numeric,boolean,uuid)'::regprocedure, '28f4ee448f3dfcf06df7d87c388a40b5'::text, false, false, true)
  ) AS v(fn, fingerprint, anon_exec, authenticated_exec, service_exec)
  LOOP
    IF md5(pg_get_functiondef(dep.fn)) IS DISTINCT FROM dep.fingerprint
       OR has_function_privilege('anon',dep.fn,'EXECUTE') IS DISTINCT FROM dep.anon_exec
       OR has_function_privilege('authenticated',dep.fn,'EXECUTE') IS DISTINCT FROM dep.authenticated_exec
       OR has_function_privilege('service_role',dep.fn,'EXECUTE') IS DISTINCT FROM dep.service_exec
    THEN RAISE EXCEPTION 'COMFORT_DEPENDENCY_OR_ACL_DRIFT: %',dep.fn; END IF;
  END LOOP;
  IF app_private.marketplace_comfort_runtime_certified() IS DISTINCT FROM false
     OR to_regclass('app_private.marketplace_comfort_runtime_policy') IS NOT NULL
     OR to_regclass('app_private.marketplace_comfort_runtime_events') IS NOT NULL
  THEN RAISE EXCEPTION 'COMFORT_STAGE_NOT_DARK'; END IF;
  IF EXISTS(SELECT 1 FROM public.vehicle_categories c JOIN public.projects p ON p.id=c.project_id WHERE p.slug='tuktuk-control' AND c.code='comfort')
  THEN RAISE EXCEPTION 'COMFORT_ALIAS_ALREADY_EXISTS'; END IF;
  IF EXISTS(SELECT 1 FROM public.marketplace_pricing_tariffs t JOIN public.projects p ON p.id=t.project_id WHERE p.slug='tuktuk-control' AND t.vehicle_category_code='comfort')
  THEN RAISE EXCEPTION 'COMFORT_TARIFF_ALREADY_EXISTS'; END IF;
  -- Do not widen table-level write access. Existing narrow service-role care-proof INSERT remains.
  IF EXISTS (
    SELECT 1 FROM (VALUES ('app_private.marketplace_comfort_tariff_drafts'::regclass), ('app_private.marketplace_comfort_vehicle_reviews'::regclass), ('app_private.marketplace_passenger_distance_curve_settings'::regclass), ('public.job_assignments'::regclass), ('public.jobs'::regclass), ('public.marketplace_admin_whatsapp_quotes'::regclass), ('public.marketplace_customer_request_operations'::regclass), ('public.marketplace_pricing_adjustments'::regclass), ('public.marketplace_pricing_tariffs'::regclass), ('public.service_requests'::regclass), ('public.vehicle_categories'::regclass), ('public.vehicles'::regclass)) AS tbl(rel)
      CROSS JOIN (VALUES ('anon'),('authenticated'),('service_role')) AS roles(role_name)
      CROSS JOIN (VALUES ('INSERT'),('UPDATE'),('DELETE')) AS operations(op)
    WHERE has_table_privilege(roles.role_name,tbl.rel,operations.op)
  ) THEN RAISE EXCEPTION 'COMFORT_TABLE_WRITE_ACL_DRIFT'; END IF;
END;
$dependency_preflight$;
-- REVIEW DRAFT ONLY UNTIL runtime fixtures, gateway tests and all call paths
-- pass. Stage 1 review catalog must exist. Nothing is enabled by migration.
-- Commercial code comfort is an inactive FK alias. Physical category remains
-- light_car and no public vehicle list should expose comfort as a type.
INSERT INTO public.vehicle_categories(project_id,code,name,active,sort_order)
SELECT id,'comfort','Auto Confort (nivel comercial)',false,999 FROM public.projects WHERE slug='tuktuk-control';
CREATE FUNCTION app_private.guard_marketplace_comfort_category()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
  IF NEW.code='comfort' AND NEW.active AND EXISTS (SELECT 1 FROM public.projects p WHERE p.id=NEW.project_id AND p.slug='tuktuk-control') THEN
    RAISE EXCEPTION 'COMFORT_IS_COMMERCIAL_NOT_PHYSICAL' USING ERRCODE='22023';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER comfort_category_never_physical BEFORE INSERT OR UPDATE OF code,active
  ON public.vehicle_categories FOR EACH ROW EXECUTE FUNCTION app_private.guard_marketplace_comfort_category();
CREATE FUNCTION app_private.guard_marketplace_comfort_vehicle_category()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
  IF NEW.category_code='comfort' AND EXISTS (SELECT 1 FROM public.projects p WHERE p.id=NEW.project_id AND p.slug='tuktuk-control') THEN
    RAISE EXCEPTION 'COMFORT_IS_COMMERCIAL_NOT_PHYSICAL' USING ERRCODE='22023';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER comfort_vehicle_never_physical BEFORE INSERT OR UPDATE OF category_code
  ON public.vehicles FOR EACH ROW EXECUTE FUNCTION app_private.guard_marketplace_comfort_vehicle_category();

CREATE TABLE app_private.marketplace_comfort_runtime_policy (
  project_id uuid PRIMARY KEY REFERENCES public.projects(id) ON DELETE RESTRICT,
  enabled boolean NOT NULL DEFAULT false,
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  updated_by uuid
);
ALTER TABLE app_private.marketplace_comfort_runtime_policy ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE app_private.marketplace_comfort_runtime_policy FROM PUBLIC,anon,authenticated,service_role;
INSERT INTO app_private.marketplace_comfort_runtime_policy(project_id) SELECT id FROM public.projects WHERE slug='tuktuk-control';

-- Existing distance curve table is private (no direct client writes). Preserve
-- original three categories, allow the commercial alias only for TukTuk.
DO $curve_preflight$
BEGIN
 IF (SELECT pg_get_constraintdef(c.oid) FROM pg_constraint c
     WHERE c.conrelid='app_private.marketplace_passenger_distance_curve_settings'::regclass
       AND c.conname='marketplace_passenger_distance_curv_vehicle_category_code_check'
       AND c.convalidated) IS DISTINCT FROM
    'CHECK ((vehicle_category_code = ANY (ARRAY[''motorcycle''::text, ''tricycle''::text, ''light_car''::text])))'
 THEN RAISE EXCEPTION 'COMFORT_CURVE_CONSTRAINT_DRIFT'; END IF;
END;
$curve_preflight$;
ALTER TABLE app_private.marketplace_passenger_distance_curve_settings
 DROP CONSTRAINT marketplace_passenger_distance_curv_vehicle_category_code_check,
 ADD CONSTRAINT marketplace_passenger_distance_curv_vehicle_category_code_check
 CHECK (vehicle_category_code IN ('motorcycle','tricycle','light_car','comfort'));
CREATE FUNCTION app_private.guard_marketplace_comfort_curve_category()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF NEW.vehicle_category_code='comfort' AND NOT EXISTS (
   SELECT 1 FROM public.projects p WHERE p.id=NEW.project_id AND p.slug='tuktuk-control')
 THEN RAISE EXCEPTION 'COMFORT_PROJECT_NOT_CONFIGURED' USING ERRCODE='22023'; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER comfort_curve_category_guard BEFORE INSERT OR UPDATE OF project_id,vehicle_category_code
 ON app_private.marketplace_passenger_distance_curve_settings FOR EACH ROW
 EXECUTE FUNCTION app_private.guard_marketplace_comfort_curve_category();
REVOKE ALL ON FUNCTION app_private.guard_marketplace_comfort_curve_category() FROM PUBLIC,anon,authenticated,service_role;

-- Record each enable/disable; preserve previous prices and reviews.
CREATE TABLE app_private.marketplace_comfort_runtime_events (
  event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  project_id uuid NOT NULL REFERENCES public.projects(id) ON DELETE RESTRICT,
  enabled boolean NOT NULL,
  actor uuid NOT NULL,
  occurred_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
ALTER TABLE app_private.marketplace_comfort_runtime_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE app_private.marketplace_comfort_runtime_events FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON SEQUENCE app_private.marketplace_comfort_runtime_events_event_id_seq FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION app_private.marketplace_comfort_tariff_active(p_project uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
  SELECT EXISTS (SELECT 1 FROM public.marketplace_pricing_tariffs t
    JOIN public.projects p ON p.id=t.project_id AND p.slug='tuktuk-control'
    JOIN public.project_marketplace_pricing_settings cfg ON cfg.project_id=p.id AND cfg.engine_enabled
       AND cfg.base_currency='USD' AND cfg.charge_currency='CUP'
    JOIN public.service_types s ON s.project_id=p.id AND s.code='passenger' AND s.active
    WHERE t.project_id=p_project AND t.service_code='passenger' AND t.vehicle_category_code='comfort'
      AND t.status='active' AND t.currency='USD' AND t.effective_from<=now()
      AND (t.effective_to IS NULL OR t.effective_to>now())
      -- Only the explicit dedicated tariff path may mark this commercial row.
      AND EXISTS (SELECT 1 FROM app_private.marketplace_comfort_tariff_drafts d
        WHERE d.project_id=t.project_id AND d.revision_id::text=t.metadata->>'comfort_approval_revision'
         AND d.base_price_usd=t.base_price_usd AND d.minimum_price_usd=t.minimum_price_usd
         AND d.per_km_price_usd=t.per_km_price_usd AND d.per_extra_passenger_price_usd=t.per_extra_passenger_price_usd
         AND d.per_stop_price_usd=t.per_stop_price_usd)
      AND t.minimum_price_usd>0 AND t.per_km_price_usd>0)
$$;

CREATE FUNCTION app_private.marketplace_comfort_enabled(p_project uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
  SELECT EXISTS(SELECT 1 FROM app_private.marketplace_comfort_runtime_policy p
    WHERE p.project_id=p_project AND p.enabled)
    AND app_private.marketplace_comfort_runtime_certified()
    AND app_private.marketplace_comfort_tariff_active(p_project)
$$;

CREATE FUNCTION app_private.marketplace_comfort_driver_vehicle_eligible(
  p_project uuid,p_driver uuid,p_vehicle text,p_passengers integer
) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT coalesce(p_passengers,0)>0 AND EXISTS(
    SELECT 1 FROM public.vehicles v
    JOIN public.driver_vehicle_assignments a ON a.project_id=v.project_id AND a.vehicle_id=v.id
       AND a.driver_user_id=v.owner_user_id AND a.is_active AND a.accepting_jobs AND a.is_available
    JOIN public.driver_profiles d ON d.project_id=a.project_id AND d.user_id=a.driver_user_id
       AND d.status='active' AND d.activated_at IS NOT NULL AND d.suspended_at IS NULL
    JOIN public.vehicle_services s ON s.project_id=v.project_id AND s.vehicle_id=v.id
       AND s.service_code='passenger' AND s.enabled
    WHERE v.project_id=p_project AND v.id=p_vehicle AND v.owner_user_id=p_driver
      AND v.category_code='light_car' AND v.marketplace_status='active' AND v.deleted_at IS NULL
      AND v.passenger_capacity>=p_passengers
      AND app_private.marketplace_onboarding_requirements_complete(d.user_id,v.id)
      AND app_private.marketplace_comfort_vehicle_approved(p_project,v.id)
  )
$$;
CREATE FUNCTION app_private.marketplace_comfort_has_capacity(p_project uuid,p_passengers integer)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
  SELECT app_private.marketplace_comfort_enabled(p_project)
   AND EXISTS(SELECT 1 FROM public.vehicles v WHERE v.project_id=p_project AND v.category_code='light_car'
     AND app_private.marketplace_comfort_driver_vehicle_eligible(p_project,v.owner_user_id,v.id,p_passengers))
$$;

CREATE FUNCTION app_private.marketplace_comfort_job_is_comfort(p_project uuid,p_job uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT EXISTS(SELECT 1 FROM app_private.marketplace_comfort_runtime_policy p WHERE p.project_id=p_project) AND EXISTS(SELECT 1 FROM public.jobs j JOIN public.service_requests r
  ON r.project_id=j.project_id AND r.id=j.service_request_id
  WHERE j.project_id=p_project AND j.id=p_job
    AND (j.pricing_vehicle_category_code='comfort' OR r.vehicle_category_code='comfort'))
$$;
CREATE FUNCTION app_private.marketplace_comfort_job_eligible(p_project uuid,p_driver uuid,p_vehicle text,p_job uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT app_private.marketplace_comfort_enabled(p_project) AND EXISTS (
   SELECT 1 FROM public.jobs j JOIN public.service_requests r
   ON r.project_id=j.project_id AND r.id=j.service_request_id
   WHERE j.project_id=p_project AND j.id=p_job AND j.service_code='passenger'
      AND r.service_code='passenger' AND r.vehicle_category_code='comfort'
      AND j.pricing_vehicle_category_code='comfort'
      AND r.scheduled_for IS NULL AND j.status='published' AND NOT j.is_test AND j.test_deleted_at IS NULL
      AND (j.expires_at IS NULL OR j.expires_at>now())
      AND app_private.marketplace_comfort_driver_vehicle_eligible(p_project,p_driver,p_vehicle,r.passenger_count)
 )
$$;

-- Defense in depth: direct request writes cannot use comfort while closed;
-- no late change or scheduled/test fallback may silently turn into Auto.
CREATE FUNCTION app_private.guard_marketplace_comfort_service_request()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
  IF NEW.vehicle_category_code IS DISTINCT FROM 'comfort' AND (TG_OP='INSERT' OR OLD.vehicle_category_code IS DISTINCT FROM 'comfort') THEN RETURN NEW; END IF;
  IF NOT EXISTS(SELECT 1 FROM app_private.marketplace_comfort_runtime_policy p WHERE p.project_id=NEW.project_id OR (TG_OP='UPDATE' AND p.project_id=OLD.project_id)) THEN RETURN NEW; END IF;
  IF TG_OP='UPDATE' AND NEW.project_id IS DISTINCT FROM OLD.project_id THEN RAISE EXCEPTION 'COMFORT_TIER_IMMUTABLE' USING ERRCODE='22023'; END IF;
  IF TG_OP='UPDATE' AND NEW.vehicle_category_code IS DISTINCT FROM OLD.vehicle_category_code
    AND (NEW.vehicle_category_code='comfort' OR OLD.vehicle_category_code='comfort')
    THEN RAISE EXCEPTION 'COMFORT_TIER_IMMUTABLE' USING ERRCODE='22023'; END IF;
  IF NEW.vehicle_category_code='comfort' AND (TG_OP='INSERT'
    OR NEW.service_code IS DISTINCT FROM OLD.service_code OR NEW.scheduled_for IS DISTINCT FROM OLD.scheduled_for
    OR NEW.passenger_count IS DISTINCT FROM OLD.passenger_count)
  THEN
    IF NEW.service_code IS DISTINCT FROM 'passenger' THEN
      RAISE EXCEPTION 'COMFORT_PASSENGER_ONLY' USING ERRCODE='22023'; END IF;
    IF NEW.scheduled_for IS NOT NULL THEN RAISE EXCEPTION 'COMFORT_SCHEDULED_UNAVAILABLE' USING ERRCODE='22023'; END IF;
    IF NOT app_private.marketplace_comfort_has_capacity(NEW.project_id,NEW.passenger_count)
      THEN RAISE EXCEPTION 'COMFORT_NOT_AVAILABLE' USING ERRCODE='22023'; END IF;
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER comfort_service_request_guard BEFORE INSERT OR UPDATE OF project_id,vehicle_category_code,service_code,scheduled_for,passenger_count
 ON public.service_requests FOR EACH ROW EXECUTE FUNCTION app_private.guard_marketplace_comfort_service_request();

-- Check pricing snapshot and new publication. Cancel/finish/settle and
-- already assigned rides remain operable even after an approval is revoked.
CREATE FUNCTION app_private.guard_marketplace_comfort_job()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE req public.service_requests%rowtype;
BEGIN
  IF NEW.pricing_vehicle_category_code IS DISTINCT FROM 'comfort' AND (TG_OP='UPDATE' AND OLD.pricing_vehicle_category_code IS DISTINCT FROM 'comfort' AND NEW.service_request_id IS NOT DISTINCT FROM OLD.service_request_id) THEN RETURN NEW; END IF;
  IF NOT EXISTS(SELECT 1 FROM app_private.marketplace_comfort_runtime_policy p WHERE p.project_id=NEW.project_id OR (TG_OP='UPDATE' AND p.project_id=OLD.project_id)) THEN RETURN NEW; END IF;
  IF TG_OP='UPDATE' AND OLD.pricing_vehicle_category_code='comfort' AND
      (NEW.project_id IS DISTINCT FROM OLD.project_id OR NEW.service_request_id IS DISTINCT FROM OLD.service_request_id OR
       (OLD.assigned_driver_user_id IS NOT NULL AND NEW.assigned_driver_user_id IS DISTINCT FROM OLD.assigned_driver_user_id) OR
       (OLD.assigned_vehicle_id IS NOT NULL AND NEW.assigned_vehicle_id IS DISTINCT FROM OLD.assigned_vehicle_id))
     THEN RAISE EXCEPTION 'COMFORT_TIER_IMMUTABLE' USING ERRCODE='22023'; END IF;
  IF TG_OP='UPDATE' AND NEW.pricing_vehicle_category_code IS DISTINCT FROM OLD.pricing_vehicle_category_code
    AND (NEW.pricing_vehicle_category_code='comfort' OR OLD.pricing_vehicle_category_code='comfort')
    THEN RAISE EXCEPTION 'COMFORT_TIER_IMMUTABLE' USING ERRCODE='22023'; END IF;
  -- Ordinary jobs already validated on insert need no additional query.
  IF TG_OP='UPDATE' AND NEW.pricing_vehicle_category_code IS DISTINCT FROM 'comfort'
    AND OLD.pricing_vehicle_category_code IS DISTINCT FROM 'comfort' AND NEW.service_request_id IS NOT DISTINCT FROM OLD.service_request_id THEN RETURN NEW; END IF;
  SELECT * INTO req FROM public.service_requests r WHERE r.project_id=NEW.project_id AND r.id=NEW.service_request_id;
  IF req.vehicle_category_code IS DISTINCT FROM 'comfort' AND NEW.pricing_vehicle_category_code IS DISTINCT FROM 'comfort' THEN
    RETURN NEW;
  END IF;
  IF req.vehicle_category_code IS DISTINCT FROM 'comfort' OR NEW.pricing_vehicle_category_code IS DISTINCT FROM 'comfort'
    OR NEW.service_code IS DISTINCT FROM 'passenger' OR NEW.is_test IS DISTINCT FROM false OR req.scheduled_for IS NOT NULL THEN
    RAISE EXCEPTION 'COMFORT_JOB_TIER_MISMATCH' USING ERRCODE='22023'; END IF;
  IF TG_OP='INSERT' OR (NEW.status='published' AND OLD.status IS DISTINCT FROM NEW.status) THEN
    IF TG_OP='INSERT' AND NEW.status IS DISTINCT FROM 'requested' THEN
      RAISE EXCEPTION 'COMFORT_REQUEST_ONLY' USING ERRCODE='22023'; END IF;
    IF NOT app_private.marketplace_comfort_has_capacity(NEW.project_id,req.passenger_count)
      OR NOT EXISTS(SELECT 1 FROM public.marketplace_pricing_tariffs t
        WHERE t.id=NEW.pricing_tariff_id AND t.project_id=NEW.project_id
          AND t.service_code='passenger' AND t.vehicle_category_code='comfort'
          AND t.status='active' AND t.currency='USD' AND t.metadata->>'comfort_approval_revision' IS NOT NULL
          AND t.effective_from<=now() AND (t.effective_to IS NULL OR t.effective_to>now()))
      THEN RAISE EXCEPTION 'COMFORT_NOT_AVAILABLE' USING ERRCODE='22023'; END IF;
  END IF;
  -- A caller cannot manufacture assigned status without the prior guarded
  -- canonical assignment row. Existing assigned routes are not revalidated.
  IF TG_OP='UPDATE' AND NEW.status='accepted' AND OLD.status IS DISTINCT FROM NEW.status
    AND NOT EXISTS (SELECT 1 FROM public.job_assignments a WHERE a.project_id=NEW.project_id
      AND a.job_id=NEW.id AND a.driver_user_id=NEW.assigned_driver_user_id AND a.vehicle_id=NEW.assigned_vehicle_id)
  THEN RAISE EXCEPTION 'COMFORT_ASSIGNMENT_REQUIRED' USING ERRCODE='22023'; END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER comfort_job_guard BEFORE INSERT OR UPDATE OF project_id,service_request_id,is_test,status,pricing_vehicle_category_code,service_code,assigned_driver_user_id,assigned_vehicle_id
 ON public.jobs FOR EACH ROW EXECUTE FUNCTION app_private.guard_marketplace_comfort_job();

-- Serializes acceptance with revocation (review RPC locks physical vehicle)
-- and disablement (policy row lock). Existing assigned jobs remain valid.
CREATE FUNCTION app_private.guard_marketplace_comfort_job_assignment()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
  IF NOT EXISTS(SELECT 1 FROM app_private.marketplace_comfort_runtime_policy p WHERE p.project_id=NEW.project_id OR (TG_OP='UPDATE' AND p.project_id=OLD.project_id)) THEN RETURN NEW; END IF;
  IF TG_OP='UPDATE' THEN
    IF (NEW.project_id,NEW.job_id,NEW.driver_user_id,NEW.vehicle_id) IS DISTINCT FROM (OLD.project_id,OLD.job_id,OLD.driver_user_id,OLD.vehicle_id)
      AND (app_private.marketplace_comfort_job_is_comfort(OLD.project_id,OLD.job_id) OR app_private.marketplace_comfort_job_is_comfort(NEW.project_id,NEW.job_id))
      THEN RAISE EXCEPTION 'COMFORT_ASSIGNMENT_IMMUTABLE' USING ERRCODE='22023'; END IF;
    RETURN NEW;
  END IF;
  IF app_private.marketplace_comfort_job_is_comfort(NEW.project_id,NEW.job_id) THEN
    PERFORM 1 FROM app_private.marketplace_comfort_runtime_policy p
      WHERE p.project_id=NEW.project_id FOR SHARE;
    PERFORM 1 FROM public.vehicles v WHERE v.project_id=NEW.project_id AND v.id=NEW.vehicle_id FOR SHARE;
    IF NOT app_private.marketplace_comfort_job_eligible(NEW.project_id,NEW.driver_user_id,NEW.vehicle_id,NEW.job_id)
      THEN RAISE EXCEPTION 'COMFORT_VEHICLE_NOT_APPROVED' USING ERRCODE='22023'; END IF;
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER comfort_job_assignment_guard BEFORE INSERT OR UPDATE OF project_id,job_id,driver_user_id,vehicle_id ON public.job_assignments
 FOR EACH ROW EXECUTE FUNCTION app_private.guard_marketplace_comfort_job_assignment();

-- Snapshot the six explicitly authorized initial Auto rules into independent
-- comfort rules at the first explicit tariff publication. Guard drift in the
-- exact approved Auto baseline; future standard price edits do not propagate.
CREATE FUNCTION app_private.marketplace_comfort_initial_adjustments(p_project uuid,p_actor uuid,p_at timestamptz)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE r public.marketplace_pricing_adjustments%rowtype; n integer:=0; new_amount numeric;
BEGIN
  IF EXISTS(SELECT 1 FROM public.marketplace_pricing_adjustments a WHERE a.project_id=p_project
      AND a.code LIKE 'comfort_initial_%') OR EXISTS(
        SELECT 1 FROM app_private.marketplace_passenger_distance_curve_settings c
        WHERE c.project_id=p_project AND c.vehicle_category_code='comfort')
  THEN RAISE EXCEPTION 'COMFORT_INITIAL_RULE_CONFLICT' USING ERRCODE='22023'; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.marketplace_pricing_tariffs t
    WHERE t.project_id=p_project AND t.service_code='passenger' AND t.vehicle_category_code='light_car'
      AND t.status='active' AND t.version='admin-20261122192538797000'
      AND t.effective_from<=p_at AND (t.effective_to IS NULL OR t.effective_to>p_at)
      AND t.base_price_usd=.683 AND t.minimum_price_usd=1.90 AND t.per_km_price_usd=.64
      AND t.per_extra_passenger_price_usd=0 AND t.per_stop_price_usd=0)
  OR NOT EXISTS(SELECT 1 FROM public.project_marketplace_pricing_settings s
      WHERE s.project_id=p_project AND s.max_dynamic_adjustment_ratio=.35)
  OR NOT EXISTS(SELECT 1 FROM app_private.marketplace_passenger_distance_curve_settings c
      WHERE c.project_id=p_project AND c.vehicle_category_code='light_car' AND c.enabled
       AND c.start_km=5 AND c.peak_km=9 AND c.end_km=12 AND c.discount_usd_per_km=.18)
  THEN RAISE EXCEPTION 'COMFORT_SOURCE_PRICING_CHANGED' USING ERRCODE='22023'; END IF;
  FOR r IN SELECT * FROM public.marketplace_pricing_adjustments a WHERE a.project_id=p_project
    AND a.service_code='passenger' AND a.status='active' AND a.effective_from<=p_at
    AND (a.effective_to IS NULL OR a.effective_to>p_at)
    AND 'light_car'=ANY(a.vehicle_category_codes)
    AND a.code IN ('airport_destination_auto','tuktuk_temporal_v3_passenger_evening',
     'tuktuk_temporal_v3_passenger_night','tuktuk_temporal_v3_passenger_dawn',
     'tuktuk_temporal_v3_passenger_weekend','tuktuk_temporal_v3_passenger_holiday')
    ORDER BY a.priority,a.code
  LOOP
    n:=n+1;
    IF cardinality(r.weekdays) IS DISTINCT FROM 0 THEN RAISE EXCEPTION 'COMFORT_SOURCE_PRICING_CHANGED' USING ERRCODE='22023'; END IF;
    -- Guard source value, slot identity, local windows, stacking and airport facts.
    IF r.code='airport_destination_auto' THEN
      IF r.rule_kind IS DISTINCT FROM 'special_zone' OR r.adjustment_type IS DISTINCT FROM 'fixed_usd'
       OR r.adjustment_value<>35 OR r.priority<>10 OR r.stack_group IS DISTINCT FROM 'destination_special_zone'
       OR r.local_time_start IS NOT NULL OR r.local_time_end IS NOT NULL
       OR r.condition_config IS DISTINCT FROM '{"direction":"destination","radius_km":3,"zone_name":"Aeropuerto Internacional José Martí","cap_exempt":true,"destination_lat":22.99737,"destination_lon":-82.40746}'::jsonb
       THEN RAISE EXCEPTION 'COMFORT_SOURCE_PRICING_CHANGED' USING ERRCODE='22023'; END IF;
      new_amount:=45.50;
    ELSE
      IF r.adjustment_type IS DISTINCT FROM 'percent'
       OR r.condition_config IS DISTINCT FROM (CASE WHEN r.code='tuktuk_temporal_v3_passenger_holiday' THEN '{"dates":["2026-12-25","2026-12-31","2027-01-01","2027-01-02","2027-03-26","2027-05-01","2027-07-25","2027-07-26","2027-07-27","2027-10-10","2027-10-11","2027-12-25","2027-12-31"],"source":"published_from_existing_temporal_v3_drafts","max_combined_pct":35}'::jsonb ELSE '{"source":"published_from_existing_temporal_v3_drafts","max_combined_pct":35}'::jsonb END)
       OR COALESCE(CASE r.code
       WHEN 'tuktuk_temporal_v3_passenger_evening' THEN NOT (r.rule_kind='peak_hour' AND r.adjustment_value=.1
            AND r.priority=30 AND r.stack_group='temporal_v3_time_window' AND r.local_time_start='18:00'::time AND r.local_time_end='22:00'::time)
       WHEN 'tuktuk_temporal_v3_passenger_night' THEN NOT (r.rule_kind='night' AND r.adjustment_value=.15
            AND r.priority=31 AND r.stack_group='temporal_v3_time_window' AND r.local_time_start='22:00'::time AND r.local_time_end='00:00'::time)
       WHEN 'tuktuk_temporal_v3_passenger_dawn' THEN NOT (r.rule_kind='late_night' AND r.adjustment_value=.2
            AND r.priority=32 AND r.stack_group='temporal_v3_time_window' AND r.local_time_start='00:00'::time AND r.local_time_end='06:00'::time)
       WHEN 'tuktuk_temporal_v3_passenger_weekend' THEN NOT (r.rule_kind='weekend' AND r.adjustment_value=.05
            AND r.priority=40 AND r.stack_group='temporal_v3_weekend' AND r.local_time_start IS NULL AND r.local_time_end IS NULL)
       WHEN 'tuktuk_temporal_v3_passenger_holiday' THEN NOT (r.rule_kind='holiday' AND r.adjustment_value=.1
            AND r.priority=41 AND r.stack_group='temporal_v3_holiday' AND r.local_time_start IS NULL AND r.local_time_end IS NULL)
       ELSE true END,true)
       THEN RAISE EXCEPTION 'COMFORT_SOURCE_PRICING_CHANGED' USING ERRCODE='22023'; END IF;
      new_amount:=r.adjustment_value;
    END IF;
    INSERT INTO public.marketplace_pricing_adjustments(project_id,code,version,name,rule_kind,status,service_code,
      vehicle_category_codes,adjustment_type,adjustment_value,priority,stack_group,weekdays,local_time_start,local_time_end,
      effective_from,effective_to,condition_config,created_by,updated_by)
    VALUES(p_project,'comfort_initial_'||r.code,1,r.name||' (Confort)',r.rule_kind,'active','passenger',
      ARRAY['comfort']::text[],r.adjustment_type,new_amount,r.priority,r.stack_group,r.weekdays,r.local_time_start,r.local_time_end,
      p_at,NULL,r.condition_config||jsonb_build_object('comfort_source_code',r.code,'comfort_source_version',r.version,
        'comfort_source_id',r.id,'comfort_price_policy','approved_auto_plus_30'),p_actor,p_actor);
  END LOOP;
  IF n<>6 THEN RAISE EXCEPTION 'COMFORT_SOURCE_PRICING_CHANGED' USING ERRCODE='22023'; END IF;
  INSERT INTO app_private.marketplace_passenger_distance_curve_settings(project_id,vehicle_category_code,
    enabled,start_km,peak_km,end_km,discount_usd_per_km,updated_at)
  VALUES(p_project,'comfort',true,5,9,12,.234,p_at);
END $$;

-- Dedicated commercial price action. An old stage-1 draft never becomes active
-- on migration. Admin must explicitly publish it after review with flag off.
CREATE OR REPLACE FUNCTION public.admin_publish_marketplace_comfort_tariff(
  target_project_id uuid,target_base_price_usd numeric,target_minimum_price_usd numeric,
  target_per_km_price_usd numeric,target_per_extra_passenger_price_usd numeric,target_per_stop_price_usd numeric
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid; result app_private.marketplace_comfort_tariff_drafts%rowtype;
  published public.marketplace_pricing_tariffs%rowtype; gate boolean; effective_at timestamptz;
BEGIN
  actor:=app_private.require_comfort_admin(target_project_id,'marketplace.pricing.manage');
  SELECT enabled INTO gate FROM app_private.marketplace_comfort_runtime_policy WHERE project_id=target_project_id FOR UPDATE;
  IF NOT FOUND OR gate THEN RAISE EXCEPTION 'COMFORT_DISABLE_BEFORE_PRICE_CHANGE' USING ERRCODE='22023'; END IF;
  IF EXISTS (SELECT 1 FROM unnest(ARRAY[target_base_price_usd,target_minimum_price_usd,
    target_per_km_price_usd,target_per_extra_passenger_price_usd,target_per_stop_price_usd]) AS n(v)
    WHERE v IS NULL OR v<0 OR v::text IN ('NaN','Infinity','-Infinity'))
    OR target_minimum_price_usd<=0 OR target_per_km_price_usd<=0
  THEN RAISE EXCEPTION 'COMFORT_TARIFF_INVALID' USING ERRCODE='22023'; END IF;
  INSERT INTO app_private.marketplace_comfort_tariff_drafts(project_id,base_price_usd,minimum_price_usd,
    per_km_price_usd,per_extra_passenger_price_usd,per_stop_price_usd,approved_by)
  VALUES(target_project_id,target_base_price_usd,target_minimum_price_usd,target_per_km_price_usd,
    target_per_extra_passenger_price_usd,target_per_stop_price_usd,actor) RETURNING * INTO result;
  IF NOT app_private.marketplace_comfort_runtime_certified() THEN
    RETURN to_jsonb(result)||jsonb_build_object('status','draft','published',false);
  END IF;
  effective_at:=clock_timestamp();
  IF NOT EXISTS(SELECT 1 FROM public.marketplace_pricing_tariffs t
      WHERE t.project_id=target_project_id AND t.service_code='passenger' AND t.vehicle_category_code='comfort')
  THEN
    IF target_base_price_usd<>.88790 OR target_minimum_price_usd<>2.4700 OR target_per_km_price_usd<>.8320
       OR target_per_extra_passenger_price_usd<>0 OR target_per_stop_price_usd<>0
       THEN RAISE EXCEPTION 'COMFORT_INITIAL_PRICING_MISMATCH' USING ERRCODE='22023'; END IF;
    PERFORM app_private.marketplace_comfort_initial_adjustments(target_project_id,actor,effective_at);
  END IF;
  UPDATE public.marketplace_pricing_tariffs SET status='retired',effective_to=effective_at,updated_at=effective_at,updated_by=actor
   WHERE project_id=target_project_id AND service_code='passenger' AND vehicle_category_code='comfort'
   AND status='active' AND effective_from<=effective_at AND (effective_to IS NULL OR effective_to>effective_at);
  INSERT INTO public.marketplace_pricing_tariffs(project_id,service_code,vehicle_category_code,version,status,currency,
    base_price_usd,minimum_price_usd,per_km_price_usd,per_extra_passenger_price_usd,per_stop_price_usd,
    effective_from,effective_to,metadata,created_by,updated_by)
  VALUES(target_project_id,'passenger','comfort','comfort-'||result.revision_id,'active','USD',
    result.base_price_usd,result.minimum_price_usd,result.per_km_price_usd,result.per_extra_passenger_price_usd,result.per_stop_price_usd,
    effective_at,NULL,jsonb_build_object('comfort_approval_revision',result.revision_id),actor,actor)
  RETURNING * INTO published;
  RETURN to_jsonb(result)||jsonb_build_object('status','active','published',true,'tariff_id',published.id);
END $$;

CREATE OR REPLACE FUNCTION public.admin_get_marketplace_comfort_settings(target_project_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE draft jsonb; gate boolean; active_tariff boolean; fleet integer;
BEGIN
  PERFORM app_private.require_comfort_admin(target_project_id,'marketplace.view');
  SELECT to_jsonb(t) INTO draft FROM app_private.marketplace_comfort_tariff_drafts t
    WHERE t.project_id=target_project_id ORDER BY t.revision_id DESC LIMIT 1;
  SELECT enabled INTO gate FROM app_private.marketplace_comfort_runtime_policy WHERE project_id=target_project_id;
  active_tariff:=app_private.marketplace_comfort_tariff_active(target_project_id);
  fleet:=app_private.marketplace_comfort_eligible_count(target_project_id);
  RETURN jsonb_build_object('enabled',coalesce(gate,false),'ready',app_private.marketplace_comfort_runtime_certified() AND active_tariff AND fleet>0,
    'runtime_certified',app_private.marketplace_comfort_runtime_certified(),
    'tariff_active',active_tariff,'tariff_configured',draft IS NOT NULL,'tariff',draft,'eligible_count',fleet);
END $$;

CREATE OR REPLACE FUNCTION public.admin_set_marketplace_comfort_enabled(target_project_id uuid,target_enabled boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid;
BEGIN
  actor:=app_private.require_comfort_admin(target_project_id,'marketplace.pricing.manage');
  IF target_enabled IS NULL THEN RAISE EXCEPTION 'COMFORT_ENABLEMENT_INVALID' USING ERRCODE='22023'; END IF;
  PERFORM 1 FROM app_private.marketplace_comfort_runtime_policy WHERE project_id=target_project_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'COMFORT_PROJECT_NOT_CONFIGURED' USING ERRCODE='22023'; END IF;
  IF target_enabled AND (
    NOT app_private.marketplace_comfort_runtime_certified()
    OR NOT app_private.marketplace_comfort_tariff_active(target_project_id)
    OR app_private.marketplace_comfort_eligible_count(target_project_id)<1
  ) THEN RAISE EXCEPTION 'COMFORT_NOT_AVAILABLE' USING ERRCODE='22023'; END IF;
  UPDATE app_private.marketplace_comfort_runtime_policy SET enabled=target_enabled,updated_by=actor,updated_at=clock_timestamp()
    WHERE project_id=target_project_id AND enabled IS DISTINCT FROM target_enabled;
  IF FOUND THEN INSERT INTO app_private.marketplace_comfort_runtime_events(project_id,enabled,actor)
    VALUES(target_project_id,target_enabled,actor); END IF;
  RETURN public.admin_get_marketplace_comfort_settings(target_project_id);
END $$;

REVOKE ALL ON FUNCTION app_private.guard_marketplace_comfort_category(),
 app_private.guard_marketplace_comfort_vehicle_category(),
 app_private.marketplace_comfort_initial_adjustments(uuid,uuid,timestamptz),
 app_private.marketplace_comfort_tariff_active(uuid),
 app_private.marketplace_comfort_enabled(uuid),
 app_private.marketplace_comfort_driver_vehicle_eligible(uuid,uuid,text,integer),
 app_private.marketplace_comfort_has_capacity(uuid,integer),
 app_private.marketplace_comfort_job_is_comfort(uuid,uuid),
 app_private.marketplace_comfort_job_eligible(uuid,uuid,text,uuid),
 app_private.guard_marketplace_comfort_service_request(),
 app_private.guard_marketplace_comfort_job(),
 app_private.guard_marketplace_comfort_job_assignment()
FROM PUBLIC,anon,authenticated,service_role;
-- Runtime certification remains FALSE in draft. Do not change to true before
-- SQL paths, customer gateway, driver UI and push sender checks are proven.

-- Confort public catalog versioned: old APKs still use original four categories.
CREATE FUNCTION public.list_marketplace_published_modalities_v2(target_project_slug text)
RETURNS TABLE(service_code text,vehicle_category_code text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
  SELECT * FROM public.list_marketplace_published_modalities(target_project_slug)
  UNION ALL
  SELECT 'passenger'::text,'comfort'::text FROM public.projects p
    WHERE p.slug=target_project_slug AND p.slug='tuktuk-control'
      AND app_private.marketplace_comfort_has_capacity(p.id,1)
$$;
REVOKE ALL ON FUNCTION public.list_marketplace_published_modalities_v2(text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.list_marketplace_published_modalities_v2(text) TO anon,authenticated,service_role;

-- Care restrictions apply only to the TukTuk commercial tier, not other projects.
CREATE FUNCTION app_private.guard_marketplace_comfort_care() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF NEW.vehicle_category_code IS DISTINCT FROM 'comfort' THEN RETURN NEW; END IF;
 IF NOT EXISTS (SELECT 1 FROM app_private.marketplace_comfort_runtime_policy p WHERE p.project_id=NEW.project_id) THEN RETURN NEW; END IF;
 IF NOT ((NEW.service_code='passenger' AND NEW.care_immediate_v2 AND NEW.passenger_count>0) IS TRUE) THEN
   RAISE EXCEPTION 'COMFORT_CARE_V2_REQUIRED' USING ERRCODE='22023'; END IF;
 IF TG_TABLE_NAME='marketplace_admin_whatsapp_quotes' AND (to_jsonb(NEW)->>'price_mode') IS DISTINCT FROM 'platform' THEN
   RAISE EXCEPTION 'COMFORT_MANUAL_PRICE_UNAVAILABLE' USING ERRCODE='22023'; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER comfort_care_proof_guard BEFORE INSERT OR UPDATE ON public.marketplace_admin_care_verified_routes
 FOR EACH ROW EXECUTE FUNCTION app_private.guard_marketplace_comfort_care();
CREATE TRIGGER comfort_care_quote_guard BEFORE INSERT OR UPDATE ON public.marketplace_admin_whatsapp_quotes
 FOR EACH ROW EXECUTE FUNCTION app_private.guard_marketplace_comfort_care();
REVOKE ALL ON FUNCTION app_private.guard_marketplace_comfort_care() FROM PUBLIC,anon,authenticated,service_role;

-- One canonical offer list and accept core. Legacy endpoints use false,
-- versioned WebApp entry points use true; wrappers preserve signatures/ACL.
CREATE FUNCTION app_private.list_my_marketplace_available_jobs_comfort_core(target_vehicle_id text, target_limit integer DEFAULT 50, target_before_created_at timestamp with time zone DEFAULT NULL::timestamp with time zone, target_before_job_id uuid DEFAULT NULL::uuid, target_comfort_capable boolean DEFAULT false)
 RETURNS TABLE(job_id uuid, service_code text, origin_text text, destination_text text, scheduled_for timestamp with time zone, passenger_count integer, cargo_weight_kg numeric, cargo_volume_m3 numeric, cargo_length_cm numeric, cargo_width_cm numeric, cargo_height_cm numeric, required_body_type text, recommended_price numeric, final_price numeric, currency text, expires_at timestamp with time zone, created_at timestamp with time zone, billing_mode text, commission_rate numeric, commission_amount numeric, available_balance numeric, missing_balance numeric, can_accept boolean, is_test boolean)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  actor uuid:=auth.uid();
  pid uuid;
  safe_limit integer:=least(greatest(coalesce(target_limit,50),1),100);
  balance numeric;
  commission_charge_enabled boolean;
begin
  if actor is null then raise exception 'AUTHENTICATION_REQUIRED' using errcode='42501'; end if;

  if (target_before_created_at is null)<>(target_before_job_id is null) then
    raise exception 'INVALID_PAGINATION_CURSOR' using errcode='22023';
  end if;

  select id into pid from public.projects where slug='tuktuk-control';

  if not exists(
    select 1 from public.driver_profiles d
    where d.project_id=pid and d.user_id=actor
      and d.status='active' and d.activated_at is not null and d.suspended_at is null
  )
  or not app_private.marketplace_onboarding_requirements_complete(actor,target_vehicle_id)
  or not exists(
    select 1
    from public.driver_vehicle_assignments a
    join public.vehicles v
      on v.project_id=a.project_id and v.id=a.vehicle_id
    where a.project_id=pid and a.driver_user_id=actor
      and a.vehicle_id=target_vehicle_id
      and a.is_active and a.is_available
      and v.marketplace_status='active' and v.deleted_at is null
  )
  then
    raise exception 'MARKETPLACE_WORK_ACCESS_DENIED' using errcode='42501';
  end if;

  select s.commission_enabled into commission_charge_enabled from public.project_marketplace_financial_settings s where s.project_id=pid;
  if commission_charge_enabled is null then raise exception 'MARKETPLACE_FINANCIAL_SETTINGS_NOT_FOUND'; end if;
  balance:=coalesce(app_private.marketplace_wallet_available_balance(pid,actor),0);

  return query
  select
    j.id,
    j.service_code,
    r.origin_text,
    r.destination_text,
    r.scheduled_for,
    r.passenger_count,
    r.cargo_weight_kg,
    r.cargo_volume_m3,
    r.cargo_length_cm,
    r.cargo_width_cm,
    r.cargo_height_cm,
    r.required_body_type,
    j.recommended_price,
    j.final_price,
    j.currency,
    j.expires_at,
    j.created_at,
    case
      when j.is_test and not j.test_force_wallet_commission then 'platform_free'
      when not app_private.wallet_job_charge_enabled(j.project_id,j.id,commission_charge_enabled)
       and not (j.is_test and j.test_force_wallet_commission)
       and app_private.has_active_marketplace_work_trial(actor) then 'trial_free'
      when not app_private.wallet_job_charge_enabled(j.project_id,j.id,commission_charge_enabled) then 'platform_free'
      when j.is_test and j.test_force_wallet_commission then 'wallet_commission'
      when app_private.has_active_marketplace_work_trial(actor) then 'trial_free'
      when app_private.wallet_transition_active(pid) or app_private.has_confirmed_marketplace_initial_deposit(actor) then 'wallet_commission'
      else null
    end,
    case
      when j.is_test and not j.test_force_wallet_commission then 0::numeric
      when not app_private.wallet_job_charge_enabled(j.project_id,j.id,commission_charge_enabled) then 0::numeric
      when j.is_test and j.test_force_wallet_commission then app_private.impulsa_effective_rate(j.project_id,j.id,actor,j.commission_rate_snapshot)
      when app_private.has_active_marketplace_work_trial(actor) then 0::numeric
      when app_private.wallet_transition_active(pid) or app_private.has_confirmed_marketplace_initial_deposit(actor) then app_private.impulsa_effective_rate(j.project_id,j.id,actor,j.commission_rate_snapshot)
      else app_private.impulsa_effective_rate(j.project_id,j.id,actor,j.commission_rate_snapshot)
    end,
    case
      when j.is_test and not j.test_force_wallet_commission then 0::numeric
      when not app_private.wallet_job_charge_enabled(j.project_id,j.id,commission_charge_enabled) then 0::numeric
      when j.is_test and j.test_force_wallet_commission then round(j.final_price*app_private.impulsa_effective_rate(j.project_id,j.id,actor,j.commission_rate_snapshot),2)
      when app_private.has_active_marketplace_work_trial(actor) then 0::numeric
      when app_private.wallet_transition_active(pid) or app_private.has_confirmed_marketplace_initial_deposit(actor) then round(j.final_price*app_private.impulsa_effective_rate(j.project_id,j.id,actor,j.commission_rate_snapshot),2)
      else round(j.final_price*app_private.impulsa_effective_rate(j.project_id,j.id,actor,j.commission_rate_snapshot),2)
    end,
    balance,
    greatest(
      0::numeric,
      (case
        when j.is_test and not j.test_force_wallet_commission then 0::numeric
      when not app_private.wallet_job_charge_enabled(j.project_id,j.id,commission_charge_enabled) then 0::numeric
        when j.is_test and j.test_force_wallet_commission then round(j.final_price*app_private.impulsa_effective_rate(j.project_id,j.id,actor,j.commission_rate_snapshot),2)
        when app_private.has_active_marketplace_work_trial(actor) then 0::numeric
        when app_private.wallet_transition_active(pid) or app_private.has_confirmed_marketplace_initial_deposit(actor) then round(j.final_price*app_private.impulsa_effective_rate(j.project_id,j.id,actor,j.commission_rate_snapshot),2)
        else round(j.final_price*app_private.impulsa_effective_rate(j.project_id,j.id,actor,j.commission_rate_snapshot),2)
      end)-balance
    ),
    case
      when j.is_test and not j.test_force_wallet_commission then true
      when app_private.wallet_debt(pid,actor)>0 then false
      when not app_private.wallet_job_charge_enabled(j.project_id,j.id,commission_charge_enabled) then true
      when j.is_test and j.test_force_wallet_commission
        then balance>=round(j.final_price*app_private.impulsa_effective_rate(j.project_id,j.id,actor,j.commission_rate_snapshot),2)
      when app_private.has_active_marketplace_work_trial(actor) then true
      when app_private.wallet_transition_active(pid) or app_private.has_confirmed_marketplace_initial_deposit(actor)
        then app_private.wallet_can_finance(pid,actor,j.id,round(j.final_price*app_private.impulsa_effective_rate(j.project_id,j.id,actor,j.commission_rate_snapshot),2))
      else false
    end,
    j.is_test
  from public.jobs j
  join public.service_requests r
    on r.project_id=j.project_id and r.id=j.service_request_id
  where j.project_id=pid
    and j.status='published'
    AND (target_comfort_capable OR (r.vehicle_category_code IS DISTINCT FROM 'comfort' AND j.pricing_vehicle_category_code IS DISTINCT FROM 'comfort'))
    and j.test_deleted_at is null
    and (not j.is_test or app_private.marketplace_test_job_targets_driver(j.project_id,j.id,actor))
    and (j.expires_at is null or j.expires_at>now())
    and app_private.marketplace_dispatch_policy_allows(
      pid,
      actor,
      target_vehicle_id,
      j.id
    )
    and (
      not app_private.wallet_job_charge_enabled(j.project_id,j.id,commission_charge_enabled)
      or (j.is_test and not j.test_force_wallet_commission)
      or app_private.has_active_marketplace_work_trial(actor)
      or app_private.wallet_transition_active(pid)
      or app_private.has_confirmed_marketplace_initial_deposit(actor)
      or (j.is_test and app_private.marketplace_test_job_targets_driver(j.project_id,j.id,actor) and j.test_force_wallet_commission)
    )
    and exists(
      select 1 from public.vehicle_services s
      where s.project_id=pid and s.vehicle_id=target_vehicle_id
        and s.service_code=j.service_code and s.enabled
    )
    and exists(
      select 1
      from public.vehicles v
      where v.project_id=pid and v.id=target_vehicle_id
        and (
          coalesce(r.vehicle_category_code,j.pricing_vehicle_category_code) is null
          or (v.category_code=coalesce(r.vehicle_category_code,j.pricing_vehicle_category_code) AND coalesce(r.vehicle_category_code,j.pricing_vehicle_category_code) IS DISTINCT FROM 'comfort')
          or (target_comfort_capable AND coalesce(r.vehicle_category_code,j.pricing_vehicle_category_code)='comfort' AND app_private.marketplace_comfort_job_eligible(pid,actor,v.id,j.id))
        )
        and (r.passenger_count is null or v.passenger_capacity>=r.passenger_count)
        and (r.cargo_weight_kg is null or v.cargo_capacity_kg>=r.cargo_weight_kg)
        and (r.cargo_volume_m3 is null or v.cargo_volume_m3>=r.cargo_volume_m3)
        and (r.cargo_length_cm is null or v.cargo_length_cm>=r.cargo_length_cm)
        and (r.cargo_width_cm is null or v.cargo_width_cm>=r.cargo_width_cm)
        and (r.cargo_height_cm is null or v.cargo_height_cm>=r.cargo_height_cm)
        and (r.required_body_type is null or lower(btrim(v.body_type))=lower(btrim(r.required_body_type)))
    )
    and (target_before_created_at is null or (j.created_at,j.id)<(target_before_created_at,target_before_job_id))
  order by j.created_at desc,j.id desc
  limit safe_limit;
end;
$function$
;
CREATE FUNCTION app_private.accept_job_comfort_core(target_job_id uuid, target_vehicle_id text, target_idempotency_key uuid, target_comfort_capable boolean)
 RETURNS jobs
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  actor uuid:=auth.uid();
  pid uuid;
  j public.jobs%rowtype;
  e public.job_events%rowtype;
  a public.driver_vehicle_assignments%rowtype;
  t public.marketplace_work_trials%rowtype;
  trial_active boolean;
  force_test_commission boolean;
  commission_charge_enabled boolean;
  amount numeric(14,2);
  effective_rate numeric;
  reservation_id uuid;
  total numeric;
  reserved numeric;
  wallet_currency text;
begin
  if actor is null then raise exception 'AUTHENTICATION_REQUIRED' using errcode='42501'; end if;
  if target_idempotency_key is null then raise exception 'IDEMPOTENCY_KEY_REQUIRED' using errcode='22023'; end if;

  select id into pid from public.projects where slug='tuktuk-control';
  select s.commission_enabled into commission_charge_enabled
    from public.project_marketplace_financial_settings s
    where s.project_id=pid for share;
  if commission_charge_enabled is null then raise exception 'MARKETPLACE_FINANCIAL_SETTINGS_NOT_FOUND'; end if;
  select * into j from public.jobs where project_id=pid and id=target_job_id for update;
  if not found then raise exception 'JOB_NOT_FOUND'; end if;
  if j.test_deleted_at is not null then raise exception 'JOB_NOT_AVAILABLE'; end if;
  if j.is_test and not app_private.marketplace_test_job_targets_driver(pid,j.id,actor) then raise exception 'JOB_NOT_AVAILABLE'; end if;

  select * into e
  from public.job_events
  where project_id=pid and operation_idempotency_key=target_idempotency_key;

  if found then
    if e.job_id=j.id and e.actor_user_id=actor and e.action='accept'
       and (
         (e.metadata->>'billing_mode'='trial_free'
          and exists(
            select 1 from public.job_assignments x
            where x.project_id=pid and x.job_id=j.id
              and x.driver_user_id=actor and x.vehicle_id=target_vehicle_id
              and x.acceptance_idempotency_key=target_idempotency_key
              and x.billing_mode='trial_free' and x.commission_amount_snapshot=0
          )
          and not exists(select 1 from public.commission_reservations r where r.project_id=pid and r.job_id=j.id))
         or
         (e.metadata->>'billing_mode'='platform_free'
          and exists(select 1 from public.job_assignments x
            where x.project_id=pid and x.job_id=j.id and x.driver_user_id=actor
              and x.vehicle_id=target_vehicle_id
              and x.acceptance_idempotency_key=target_idempotency_key
              and x.billing_mode='platform_free' and x.commission_amount_snapshot=0)
          and not exists(select 1 from public.commission_reservations r
            where r.project_id=pid and r.job_id=j.id))
         or
         (e.metadata->>'billing_mode'='wallet_commission'
          and exists(
            select 1
            from public.job_assignments x
            join public.commission_reservations r
              on r.project_id=x.project_id and r.job_id=x.job_id
             and r.user_id=actor and r.amount=x.commission_amount_snapshot
            where x.project_id=pid and x.job_id=j.id
              and x.driver_user_id=actor and x.vehicle_id=target_vehicle_id
              and x.acceptance_idempotency_key=target_idempotency_key
              and x.billing_mode='wallet_commission'
          ))
       )
    then return j; end if;
    raise exception 'IDEMPOTENCY_KEY_REUSED_WITH_DIFFERENT_OPERATION';
  end if;

  IF app_private.marketplace_comfort_job_is_comfort(pid,j.id) THEN
    IF NOT target_comfort_capable THEN RAISE EXCEPTION 'COMFORT_CLIENT_VERSION_REQUIRED' USING ERRCODE='22023'; END IF;
    IF NOT app_private.marketplace_comfort_job_eligible(pid,actor,target_vehicle_id,j.id) THEN
      RAISE EXCEPTION 'COMFORT_VEHICLE_NOT_APPROVED' USING ERRCODE='22023'; END IF;
  END IF;

  if j.status<>'published'
     or not app_private.marketplace_job_transition_allowed('published','accepted','driver')
     or (j.expires_at is not null and j.expires_at<=now())
     or j.assigned_driver_user_id is not null
     or j.assigned_vehicle_id is not null
  then
    raise exception 'JOB_NOT_AVAILABLE';
  end if;

  IF NOT j.is_test AND app_private.wallet_debt(pid,actor)>0 THEN RAISE EXCEPTION 'MARKETPLACE_DEBT_PENDING' USING ERRCODE='22023'; END IF;
  commission_charge_enabled:=app_private.wallet_job_charge_enabled(pid,j.id,commission_charge_enabled);
  force_test_commission:=j.is_test and j.test_force_wallet_commission and app_private.marketplace_test_job_targets_driver(pid,j.id,actor);
  trial_active:=app_private.has_active_marketplace_work_trial(actor) and not force_test_commission and not (j.is_test and not j.test_force_wallet_commission);

  if not exists(
    select 1 from public.driver_profiles d
    where d.project_id=pid and d.user_id=actor
      and d.status='active' and d.activated_at is not null and d.suspended_at is null
  ) then raise exception 'DRIVER_NOT_ACTIVE'; end if;

  if not app_private.marketplace_onboarding_requirements_complete(actor,target_vehicle_id) then
    raise exception 'MARKETPLACE_ONBOARDING_INCOMPLETE' using errcode='22023';
  end if;

  select * into a
  from public.driver_vehicle_assignments
  where project_id=pid and driver_user_id=actor and vehicle_id=target_vehicle_id
  for update;

  if not found or not a.is_active or not a.is_available then
    raise exception 'VEHICLE_ASSIGNMENT_NOT_AVAILABLE';
  end if;

  if not exists(
    select 1
    from public.vehicles v
    join public.service_requests r
      on r.project_id=j.project_id and r.id=j.service_request_id
    where v.project_id=pid and v.id=target_vehicle_id
      and v.deleted_at is null and v.marketplace_status='active'
      and (
        coalesce(r.vehicle_category_code,j.pricing_vehicle_category_code) is null
        or (v.category_code=coalesce(r.vehicle_category_code,j.pricing_vehicle_category_code) AND coalesce(r.vehicle_category_code,j.pricing_vehicle_category_code) IS DISTINCT FROM 'comfort')
        or (target_comfort_capable AND coalesce(r.vehicle_category_code,j.pricing_vehicle_category_code)='comfort' AND app_private.marketplace_comfort_job_eligible(pid,actor,v.id,j.id))
      )
      and (r.passenger_count is null or v.passenger_capacity>=r.passenger_count)
      and (r.cargo_weight_kg is null or v.cargo_capacity_kg>=r.cargo_weight_kg)
      and (r.cargo_volume_m3 is null or v.cargo_volume_m3>=r.cargo_volume_m3)
      and (r.cargo_length_cm is null or v.cargo_length_cm>=r.cargo_length_cm)
      and (r.cargo_width_cm is null or v.cargo_width_cm>=r.cargo_width_cm)
      and (r.cargo_height_cm is null or v.cargo_height_cm>=r.cargo_height_cm)
      and (r.required_body_type is null or lower(btrim(v.body_type))=lower(btrim(r.required_body_type)))
  ) then raise exception 'VEHICLE_INCOMPATIBLE_WITH_SERVICE_REQUEST'; end if;

  if not exists(
    select 1 from public.vehicle_services s
    where s.project_id=pid and s.vehicle_id=target_vehicle_id
      and s.service_code=j.service_code and s.enabled
  ) then raise exception 'VEHICLE_SERVICE_NOT_ENABLED'; end if;

  if j.is_test and not j.test_force_wallet_commission then
    insert into public.job_assignments(
      project_id,job_id,driver_user_id,vehicle_id,acceptance_idempotency_key,
      billing_mode,commission_amount_snapshot
    ) values(pid,j.id,actor,target_vehicle_id,target_idempotency_key,'platform_free',0);
  elsif trial_active then
    select * into t from public.marketplace_work_trials where project_id=pid and user_id=actor;
    insert into public.job_assignments(
      project_id,job_id,driver_user_id,vehicle_id,acceptance_idempotency_key,
      billing_mode,commission_amount_snapshot,trial_started_at_snapshot,trial_ends_at_snapshot
    )
    values(
      pid,j.id,actor,target_vehicle_id,target_idempotency_key,
      'trial_free',0,t.started_at,t.ends_at
    );
  elsif commission_charge_enabled is false then
    insert into public.job_assignments(
      project_id,job_id,driver_user_id,vehicle_id,acceptance_idempotency_key,
      billing_mode,commission_amount_snapshot
    ) values(pid,j.id,actor,target_vehicle_id,target_idempotency_key,'platform_free',0);
  else
    select f.wallet_currency into wallet_currency
    from public.project_marketplace_financial_settings f
    where f.project_id=pid;

    insert into public.wallets(project_id,user_id,currency)
    values(pid,actor,wallet_currency)
    on conflict (project_id,user_id) do nothing;

    perform 1 from public.wallets where project_id=pid and user_id=actor for update;

    effective_rate:=app_private.impulsa_effective_rate(pid,j.id,actor,j.commission_rate_snapshot);
    amount:=round(j.final_price*effective_rate,2);
    if amount<=0 then raise exception 'INVALID_COMMISSION_AMOUNT'; end if;

    total:=app_private.marketplace_wallet_total_balance(pid,actor);
    reserved:=app_private.marketplace_wallet_reserved_balance(pid,actor);

    if not app_private.wallet_can_finance(pid,actor,j.id,amount) then
      raise exception 'INSUFFICIENT_MARKETPLACE_WALLET_BALANCE' using errcode='22023';
    end if;

    insert into public.job_assignments(
      project_id,job_id,driver_user_id,vehicle_id,acceptance_idempotency_key,
      billing_mode,commission_amount_snapshot
    )
    values(
      pid,j.id,actor,target_vehicle_id,target_idempotency_key,
      'wallet_commission',amount
    );

    insert into public.commission_reservations(
      project_id,job_id,user_id,final_price_snapshot,commission_rate_snapshot,amount
    )
    values(pid,j.id,actor,j.final_price,effective_rate,amount)
    returning id into reservation_id;
  end if;

  update public.jobs
  set status='accepted',
      assigned_driver_user_id=actor,
      assigned_vehicle_id=target_vehicle_id,
      state_version=state_version+1
  where project_id=pid and id=j.id
  returning * into j;

  update public.driver_vehicle_assignments
  set is_available=false
  where project_id=pid and driver_user_id=actor and vehicle_id=target_vehicle_id;

  insert into public.job_events(
    project_id,job_id,from_status,to_status,action,actor_kind,actor_user_id,
    operation_idempotency_key,metadata
  )
  values(
    pid,j.id,'published','accepted','accept','driver',actor,target_idempotency_key,
    jsonb_build_object(
      'vehicle_id',target_vehicle_id,
      'billing_mode',case when trial_active then 'trial_free'
                          when j.is_test and not j.test_force_wallet_commission then 'platform_free'
                          when not commission_charge_enabled then 'platform_free'
                          else 'wallet_commission' end,
      'commission_amount',coalesce(amount,0),
      'trial_ends_at',case when trial_active then t.ends_at else null end,
      'reservation_id',reservation_id,
      'test_mode',j.is_test
    )
  );

  return j;
end;
$function$
;

-- Exact scoped replacement: calculate_marketplace_customer_quote_smart_v1
CREATE OR REPLACE FUNCTION app_private.calculate_marketplace_customer_quote_smart_v1(target_project_id uuid, target_service_code text, target_vehicle_category_code text, target_passenger_count integer, target_scheduled_for timestamp with time zone, target_details jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare
  cfg public.project_marketplace_pricing_settings%rowtype;
  tariff public.marketplace_pricing_tariffs%rowtype;
  exchange_cfg public.project_exchange_settings%rowtype;
  rule record;
  details_value jsonb := coalesce(target_details,'{}'::jsonb);
  distance_text text;
  distance_km numeric;
  distance_source text;
  stop_text text;
  stop_count integer := 0;
  effective_at timestamptz := coalesce(target_scheduled_for,now());
  local_effective timestamp;
  local_date date;
  local_time time;
  local_dow smallint;
  base_component numeric;
  distance_component numeric;
  passenger_component numeric;
  stop_component numeric;
  structural_before_min numeric;
  medium_trip_discount_usd numeric := 0;
  structural_subtotal numeric;
  raw_dynamic_usd numeric := 0;
  capped_dynamic_raw_usd numeric := 0;
  exempt_dynamic_usd numeric := 0;
  dynamic_cap_usd numeric := 0;
  capped_dynamic_applied_usd numeric := 0;
  applied_dynamic_usd numeric := 0;
  cap_factor numeric := 1;
  raw_amount numeric;
  rule_cap_exempt boolean;
  adjustments_raw jsonb := '[]'::jsonb;
  adjustments_applied jsonb := '[]'::jsonb;
  used_stack_groups text[] := '{}'::text[];
  rule_eligible boolean;
  selected_rate numeric;
  selected_source text;
  selected_rate_updated_at timestamptz;
  fallback_used boolean := false;
  fallback_reason text;
  rate_selected_at timestamptz := now();
  total_usd numeric;
  cup_before_rounding numeric;
  final_cup numeric;
  minimum_cup numeric;
  ttl_minutes integer := 30;
  pricing_version text;
  effective_rounding_mode text;
  effective_rounding_increment numeric;
begin
  if target_service_code not in ('passenger','cargo','courier') then
    raise exception 'SMART_PRICING_SERVICE_UNSUPPORTED' using errcode='22023';
  end if;

  if target_service_code = 'passenger'
     and target_vehicle_category_code not in ('motorcycle','bicitaxi','tricycle','light_car','comfort') then
    raise exception 'PASSENGER_VEHICLE_CATEGORY_INVALID' using errcode='22023';
  end if;

  if target_vehicle_category_code='comfort' then
    if target_service_code IS DISTINCT FROM 'passenger' then raise exception 'COMFORT_PASSENGER_ONLY' using errcode='22023'; end if;
    if target_scheduled_for is not null then raise exception 'COMFORT_SCHEDULED_UNAVAILABLE' using errcode='22023'; end if;
    if not app_private.marketplace_comfort_has_capacity(target_project_id,target_passenger_count) then
      raise exception 'COMFORT_NOT_AVAILABLE' using errcode='22023'; end if;
  end if;

  if target_service_code in ('cargo','courier')
     and not exists (
       select 1
       from public.vehicle_categories c
       where c.project_id=target_project_id
         and c.code=target_vehicle_category_code
         and c.active
     ) then
    raise exception 'VEHICLE_CATEGORY_NOT_FOUND' using errcode='P0002';
  end if;

  if target_service_code = 'passenger'
     and coalesce(target_passenger_count,0) <= 0 then
    raise exception 'PASSENGER_COUNT_REQUIRED' using errcode='22023';
  end if;

  if jsonb_typeof(details_value) <> 'object' then
    raise exception 'CUSTOMER_REQUEST_DETAILS_MUST_BE_OBJECT' using errcode='22023';
  end if;

  if octet_length(details_value::text) > 16384 then
    raise exception 'CUSTOMER_REQUEST_DETAILS_TOO_LARGE' using errcode='22023';
  end if;

  if not exists (
    select 1 from public.service_types s
    where s.project_id=target_project_id
      and s.code=target_service_code
      and s.active
  ) then
    raise exception 'MARKETPLACE_SERVICE_NOT_AVAILABLE' using errcode='22023';
  end if;

  select * into cfg
  from public.project_marketplace_pricing_settings s
  where s.project_id=target_project_id;

  if not found or not cfg.engine_enabled then
    raise exception 'SMART_PRICING_ENGINE_DISABLED' using errcode='22023';
  end if;

  if cfg.base_currency <> 'USD' or cfg.charge_currency <> 'CUP' then
    raise exception 'SMART_PRICING_CURRENCY_CONFIG_INVALID' using errcode='22023';
  end if;

  distance_text := nullif(btrim(details_value->>'estimated_distance_km'),'');
  distance_source := nullif(btrim(details_value->>'distance_source'),'');

  if distance_text is null or distance_text !~ '^[0-9]+([.][0-9]+)?$' then
    raise exception 'SMART_PRICING_DISTANCE_REQUIRED' using errcode='22023';
  end if;

  distance_km := distance_text::numeric;
  if distance_km <= 0 or distance_km > 5000 then
    raise exception 'ESTIMATED_DISTANCE_INVALID' using errcode='22023';
  end if;

  if distance_source <> 'provider' then
    raise exception 'SMART_PRICING_VERIFIED_DISTANCE_REQUIRED' using errcode='22023';
  end if;

  stop_text := nullif(btrim(details_value->>'stop_count'),'');
  if stop_text is not null then
    if stop_text !~ '^[0-9]+$' then
      raise exception 'STOP_COUNT_INVALID' using errcode='22023';
    end if;
    stop_count := stop_text::integer;
    if stop_count > 20 then
      raise exception 'STOP_COUNT_INVALID' using errcode='22023';
    end if;
  end if;

  select * into tariff
  from public.marketplace_pricing_tariffs t
  where t.project_id=target_project_id
    and t.service_code=target_service_code
    and t.vehicle_category_code=target_vehicle_category_code
    and t.status='active'
    and t.currency='USD'
    and t.effective_from <= effective_at
    and (t.effective_to is null or t.effective_to > effective_at)
  order by t.effective_from desc,t.created_at desc
  limit 1;

  if not found then
    raise exception 'SMART_PRICING_TARIFF_NOT_CONFIGURED' using errcode='P0002';
  end if;

  local_effective := app_private.marketplace_havana_official_time(effective_at,cfg.timezone);
  local_date := local_effective::date;
  local_time := local_effective::time;
  local_dow := extract(dow from local_effective)::smallint;

  base_component := tariff.base_price_usd;
  distance_component := distance_km * tariff.per_km_price_usd;
  passenger_component :=
    case
      when target_service_code='passenger'
        then greatest(coalesce(target_passenger_count,0)-1,0) * tariff.per_extra_passenger_price_usd
      else 0
    end;
  stop_component := stop_count * tariff.per_stop_price_usd;

  structural_before_min :=
    base_component + distance_component + passenger_component + stop_component;

  structural_subtotal := greatest(tariff.minimum_price_usd,structural_before_min);
  -- Approved distance-based correction, identical for all propulsion types.
  if EXISTS (SELECT 1 FROM public.projects p WHERE p.id=target_project_id AND p.slug='tuktuk-control')
     and target_service_code='passenger'
     and target_vehicle_category_code in ('motorcycle','tricycle','light_car','comfort')
  then
    medium_trip_discount_usd :=
      app_private.marketplace_passenger_distance_curve_discount_v1(
        target_project_id,target_service_code,target_vehicle_category_code,distance_km
      );
    -- Respect minimum fare, and do not change courier, cargo or bicitaxi.
    medium_trip_discount_usd := least(
      greatest(medium_trip_discount_usd,0),
      greatest(structural_subtotal - tariff.minimum_price_usd,0)
    );
    structural_subtotal := structural_subtotal - medium_trip_discount_usd;
  end if;

  for rule in
    select r.*
    from public.marketplace_pricing_adjustments r
    where r.project_id=target_project_id
      and r.service_code=target_service_code
      and r.status='active'
      and r.effective_from <= effective_at
      and (r.effective_to is null or r.effective_to > effective_at)
      and (
        (target_vehicle_category_code IS DISTINCT FROM 'comfort' AND cardinality(r.vehicle_category_codes)=0)
        or target_vehicle_category_code=any(r.vehicle_category_codes)
      )
    order by r.priority asc,r.code asc,r.version desc
  loop
    rule_eligible := true;

    if cardinality(rule.weekdays)>0 and not (local_dow=any(rule.weekdays)) then
      rule_eligible := false;
    elsif cardinality(rule.weekdays)=0 and rule.rule_kind='weekend' and local_dow not in (0,6) then
      rule_eligible := false;
    end if;

    if rule_eligible then
      if rule.local_time_start is null and rule.local_time_end is null then
        null;
      elsif rule.local_time_start is null or rule.local_time_end is null then
        rule_eligible := false;
      elsif rule.local_time_start = rule.local_time_end then
        null;
      elsif rule.local_time_start < rule.local_time_end then
        if not (local_time >= rule.local_time_start and local_time < rule.local_time_end) then
          rule_eligible := false;
        end if;
      else
        if not (local_time >= rule.local_time_start or local_time < rule.local_time_end) then
          rule_eligible := false;
        end if;
      end if;
    end if;

    if rule_eligible and rule.rule_kind='holiday' then
      if not (
        rule.condition_config ? 'dates'
        and jsonb_typeof(rule.condition_config->'dates')='array'
        and (rule.condition_config->'dates') ? local_date::text
      ) then
        rule_eligible := false;
      end if;
    end if;

    if rule_eligible and rule.rule_kind='distance_band' then
      if rule.condition_config ? 'min_distance_km'
         and distance_km < (rule.condition_config->>'min_distance_km')::numeric then
        rule_eligible := false;
      end if;
      if rule.condition_config ? 'max_distance_km'
         and distance_km >= (rule.condition_config->>'max_distance_km')::numeric then
        rule_eligible := false;
      end if;
    end if;

    if rule_eligible and rule.rule_kind='high_demand' then
      if not coalesce((rule.condition_config->>'manual_active')::boolean,false) then
        rule_eligible := false;
      end if;
    end if;

    if rule_eligible and rule.rule_kind='special_zone' then
      if not app_private.smart_pricing_special_zone_matches(rule.condition_config,details_value) then
        rule_eligible := false;
      end if;
    elsif rule_eligible and rule.rule_kind='custom' then
      if not coalesce((rule.condition_config->>'apply_globally')::boolean,false) then
        rule_eligible := false;
      end if;
    end if;

    if rule_eligible and rule.stack_group is not null then
      if rule.stack_group=any(used_stack_groups) then
        rule_eligible := false;
      else
        used_stack_groups := array_append(used_stack_groups,rule.stack_group);
      end if;
    end if;

    if rule_eligible then
      raw_amount :=
        case rule.adjustment_type
          when 'percent' then structural_subtotal * rule.adjustment_value
          when 'fixed_usd' then rule.adjustment_value
          else 0
        end;

      rule_cap_exempt := coalesce((rule.condition_config->>'cap_exempt')::boolean,false);

      raw_dynamic_usd := raw_dynamic_usd + raw_amount;
      if rule_cap_exempt then
        exempt_dynamic_usd := exempt_dynamic_usd + raw_amount;
      else
        capped_dynamic_raw_usd := capped_dynamic_raw_usd + raw_amount;
      end if;

      adjustments_raw := adjustments_raw || jsonb_build_array(
        jsonb_build_object(
          'id',rule.id,
          'code',rule.code,
          'version',rule.version,
          'name',rule.name,
          'rule_kind',rule.rule_kind,
          'adjustment_type',rule.adjustment_type,
          'adjustment_value',rule.adjustment_value,
          'priority',rule.priority,
          'stack_group',rule.stack_group,
          'cap_exempt',rule_cap_exempt,
          'raw_amount_usd',round(raw_amount,6)
        )
      );
    end if;
  end loop;

  dynamic_cap_usd := structural_subtotal * cfg.max_dynamic_adjustment_ratio;
  capped_dynamic_applied_usd := least(capped_dynamic_raw_usd,dynamic_cap_usd);
  applied_dynamic_usd := capped_dynamic_applied_usd + exempt_dynamic_usd;

  if capped_dynamic_raw_usd > 0 then
    cap_factor := capped_dynamic_applied_usd / capped_dynamic_raw_usd;
  end if;

  if jsonb_array_length(adjustments_raw)>0 then
    select coalesce(
      jsonb_agg(
        elem || jsonb_build_object(
          'applied_amount_usd',
          round(
            case
              when coalesce((elem->>'cap_exempt')::boolean,false)
                then (elem->>'raw_amount_usd')::numeric
              else (elem->>'raw_amount_usd')::numeric * cap_factor
            end,
            6
          )
        )
      ),
      '[]'::jsonb
    )
    into adjustments_applied
    from jsonb_array_elements(adjustments_raw) elem;
  end if;

  total_usd := structural_subtotal + applied_dynamic_usd;

  select * into exchange_cfg
  from public.project_exchange_settings e
  where e.project_id=target_project_id;

  if not found
     or exchange_cfg.base_currency <> 'USD'
     or exchange_cfg.charge_currency <> 'CUP' then
    raise exception 'USD_CUP_EXCHANGE_SETTINGS_INVALID' using errcode='22023';
  end if;

  if exchange_cfg.rate_mode='manual' then
    if exchange_cfg.current_rate is null or exchange_cfg.current_rate <= 0 then
      raise exception 'USD_CUP_EXCHANGE_RATE_INVALID' using errcode='22023';
    end if;
    selected_rate := exchange_cfg.current_rate;
    selected_source := exchange_cfg.rate_source;
    selected_rate_updated_at := exchange_cfg.rate_updated_at;
  elsif exchange_cfg.rate_mode='automatic' then
    if target_service_code in ('passenger','cargo','courier')
       and exchange_cfg.pricing_moving_average_7d_enabled
       and coalesce(exchange_cfg.pricing_moving_average_7d_rate,0)>0
       and exchange_cfg.pricing_moving_average_7d_day >=
         (app_private.marketplace_havana_official_time(now(),'America/Havana')::date - 2)
    then
      selected_rate := exchange_cfg.pricing_moving_average_7d_rate;
      selected_source := 'elTOQUE_7d_moving_average';
      selected_rate_updated_at := exchange_cfg.pricing_moving_average_7d_calculated_at;
    elsif exchange_cfg.last_auto_sync_status='ok' then
      if exchange_cfg.current_rate is null or exchange_cfg.current_rate <= 0 then
        raise exception 'USD_CUP_EXCHANGE_RATE_INVALID' using errcode='22023';
      end if;
      selected_rate := exchange_cfg.current_rate;
      selected_source := exchange_cfg.rate_source;
      selected_rate_updated_at := exchange_cfg.rate_updated_at;
    else
      if exchange_cfg.fallback_rate is null or exchange_cfg.fallback_rate <= 0 then
        raise exception 'USD_CUP_EXCHANGE_FALLBACK_RATE_INVALID' using errcode='22023';
      end if;
      selected_rate := exchange_cfg.fallback_rate;
      selected_source := 'fallback';
      selected_rate_updated_at := exchange_cfg.updated_at;
      fallback_used := true;
      fallback_reason := 'automatic_sync_unavailable';
    end if;
  else
    raise exception 'USD_CUP_EXCHANGE_MODE_INVALID' using errcode='22023';
  end if;

  cup_before_rounding := total_usd * selected_rate;

  if cfg.rounding_mode <> 'up' or cfg.rounding_increment <= 0 then
    raise exception 'SMART_PRICING_ROUNDING_CONFIG_INVALID' using errcode='22023';
  end if;

  effective_rounding_mode := cfg.rounding_mode;
  effective_rounding_increment := cfg.rounding_increment;

  -- Approved no-upward rounding at 10 CUP increments.
  -- Passenger bicitaxi remains untouched; cargo/courier use their own flag.
  if target_service_code='passenger'
     and target_vehicle_category_code in ('motorcycle','tricycle','light_car','comfort')
     and cfg.passenger_no_upward_rounding_enabled
  then
    effective_rounding_mode := 'down';
    effective_rounding_increment := cfg.passenger_no_upward_rounding_increment;
  elsif target_service_code in ('cargo','courier')
        and cfg.cargo_courier_no_upward_rounding_enabled
  then
    effective_rounding_mode := 'down';
    effective_rounding_increment := cfg.passenger_no_upward_rounding_increment;
  end if;

  -- All three services keep monetary precision to the centavo. The
  -- legacy 10/100-CUP rounding stays available only as a disabled fallback.
  if cfg.whole_cup_prices_enabled then
    -- All marketplace service types: omit fractional CUP without inflating
    -- the customer-facing quote. Keep commission precision unchanged.
    effective_rounding_mode := 'down';
    effective_rounding_increment := 1;
  elsif cfg.exact_cup_centavos_enabled then
    effective_rounding_mode := 'exact_centavos';
    effective_rounding_increment := 0.01;
  end if;

  if effective_rounding_increment is null or effective_rounding_increment<=0 then
    raise exception 'SMART_PRICING_ROUNDING_CONFIG_INVALID' using errcode='22023';
  end if;

  if effective_rounding_mode='exact_centavos' then
    final_cup := round(cup_before_rounding,2);
  elsif effective_rounding_mode='down' then
    final_cup := floor(cup_before_rounding/effective_rounding_increment)*effective_rounding_increment;
  else
    final_cup := ceil(cup_before_rounding/effective_rounding_increment)*effective_rounding_increment;
  end if;
  minimum_cup := final_cup;
  pricing_version := cfg.engine_version||':'||tariff.version;

  select coalesce(r.publication_ttl_minutes,30)
  into ttl_minutes
  from public.marketplace_pricing_rules r
  where r.project_id=target_project_id
    and r.service_code=target_service_code
    and r.active
  limit 1;

  ttl_minutes := coalesce(ttl_minutes,30);

  return jsonb_build_object(
    'recommended_price',final_cup,
    'minimum_price',minimum_cup,
    'low_price_warning_threshold',minimum_cup,
    'currency','CUP',
    'pricing_version',pricing_version,
    'publication_ttl_minutes',ttl_minutes,
    'pricing_engine_version',cfg.engine_version,
    'pricing_tariff_id',tariff.id,
    'pricing_vehicle_category_code',target_vehicle_category_code,
    'pricing_total_usd',total_usd,
    'exchange_rate_snapshot',selected_rate,
    'exchange_rate_source_snapshot',selected_source,
    'exchange_rate_updated_at_snapshot',selected_rate_updated_at,
    'exchange_rate_fallback_used',fallback_used,
    'cup_before_rounding',cup_before_rounding,
    'rounding_mode_snapshot',effective_rounding_mode,
    'rounding_increment_snapshot',effective_rounding_increment,
    'pricing_breakdown',jsonb_build_object(
      'engine_version',cfg.engine_version,
      'pricing_version',pricing_version,
      'tariff_id',tariff.id,
      'tariff_version',tariff.version,
      'service_code',target_service_code,
      'vehicle_category_code',target_vehicle_category_code,
      'pricing_effective_at',effective_at,
      'timezone',cfg.timezone,
      'local_effective_at',local_effective,
      'distance_km',distance_km,
      'distance_source',distance_source,
      'passenger_count',target_passenger_count,
      'stop_count',stop_count,
      'components_usd',jsonb_build_object(
        'base',round(base_component,6),
        'distance',round(distance_component,6),
        'extra_passengers',round(passenger_component,6),
        'stops',round(stop_component,6),
        'structural_before_minimum',round(structural_before_min,6),
        'medium_trip_discount_usd',round(medium_trip_discount_usd,6),
        'minimum_price_usd',tariff.minimum_price_usd,
        'structural_subtotal',round(structural_subtotal,6)
      ),
      'adjustments',adjustments_applied,
      'dynamic_adjustment_raw_usd',round(raw_dynamic_usd,6),
      'dynamic_adjustment_capped_raw_usd',round(capped_dynamic_raw_usd,6),
      'dynamic_adjustment_exempt_usd',round(exempt_dynamic_usd,6),
      'dynamic_adjustment_cap_ratio',cfg.max_dynamic_adjustment_ratio,
      'dynamic_adjustment_cap_usd',round(dynamic_cap_usd,6),
      'dynamic_adjustment_applied_usd',round(applied_dynamic_usd,6),
      'dynamic_cap_applied',capped_dynamic_raw_usd>capped_dynamic_applied_usd,
      'total_usd',round(total_usd,6),
      'exchange_rate',selected_rate,
      'exchange_rate_source',selected_source,
      'exchange_rate_updated_at',selected_rate_updated_at,
      'exchange_rate_fallback_used',fallback_used,
      'exchange_rate_fallback_reason',fallback_reason,
      'last_auto_sync_status',exchange_cfg.last_auto_sync_status,
      'exchange_rate_selected_at',rate_selected_at,
      'cup_before_rounding',round(cup_before_rounding,6),
      'rounding_mode',effective_rounding_mode,
      'rounding_increment',effective_rounding_increment,
      'final_cup',final_cup,
      'minimum_price',minimum_cup,
      'low_price_warning_threshold',minimum_cup
    )
  );
end;
$function$
;

-- Exact scoped replacement: create_marketplace_customer_request_v2
CREATE OR REPLACE FUNCTION public.create_marketplace_customer_request_v2(target_session_id uuid, target_session_token text, target_service_code text, target_origin_text text, target_destination_text text, target_scheduled_for timestamp with time zone, target_passenger_count integer, target_cargo_weight_kg numeric, target_cargo_volume_m3 numeric, target_cargo_length_cm numeric, target_cargo_width_cm numeric, target_cargo_height_cm numeric, target_required_body_type text, target_notes text, target_details jsonb, target_vehicle_category_code text, target_idempotency_key uuid)
 RETURNS TABLE(job_id uuid, service_request_id uuid, status text, recommended_price numeric, minimum_price numeric, low_price_warning_threshold numeric, currency text, pricing_version text, pricing_breakdown jsonb, server_time timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  pid uuid;
  cid uuid;
  normalized_service text := nullif(btrim(target_service_code),'');
  normalized_origin text := nullif(btrim(target_origin_text),'');
  normalized_destination text := nullif(btrim(target_destination_text),'');
  normalized_body_type text := nullif(btrim(target_required_body_type),'');
  normalized_notes text := nullif(btrim(target_notes),'');
  normalized_category text := nullif(btrim(target_vehicle_category_code),'');
  details_value jsonb := coalesce(target_details,'{}'::jsonb);
  quote jsonb;
  payload jsonb;
  payload_digest text;
  op public.marketplace_customer_request_operations%rowtype;
  request_row public.service_requests%rowtype;
  job_row public.jobs%rowtype;
  commission_rate numeric(8,6);
begin
  if target_idempotency_key is null then
    raise exception 'IDEMPOTENCY_KEY_REQUIRED' using errcode='22023';
  end if;

  if normalized_service not in ('passenger','cargo','courier') then
    raise exception 'SMART_PRICING_SERVICE_UNSUPPORTED' using errcode='22023';
  end if;

  if normalized_service='passenger'
     and normalized_category not in ('motorcycle','bicitaxi','tricycle','light_car','comfort') then
    raise exception 'PASSENGER_VEHICLE_CATEGORY_INVALID' using errcode='22023';
  end if;

  cid := app_private.resolve_marketplace_customer_session(
    target_session_id,target_session_token
  );

  select p.id
  into pid
  from public.projects p
  where p.slug='tuktuk-control';

  if pid is null then
    raise exception 'MARKETPLACE_PROJECT_NOT_FOUND' using errcode='P0002';
  end if;

  if normalized_service in ('cargo','courier')
     and not exists(
       select 1
       from public.vehicle_categories c
       where c.project_id=pid
         and c.code=normalized_category
         and c.active
     ) then
    raise exception 'VEHICLE_CATEGORY_NOT_FOUND' using errcode='P0002';
  end if;

  if normalized_origin is null or char_length(normalized_origin)>240 then
    raise exception 'ORIGIN_INVALID' using errcode='22023';
  end if;

  if normalized_destination is null or char_length(normalized_destination)>240 then
    raise exception 'DESTINATION_INVALID' using errcode='22023';
  end if;

  if normalized_notes is not null and char_length(normalized_notes)>1000 then
    raise exception 'NOTES_TOO_LONG' using errcode='22023';
  end if;

  if target_scheduled_for is not null
     and target_scheduled_for < now()-interval '5 minutes' then
    raise exception 'SCHEDULED_TIME_INVALID' using errcode='22023';
  end if;

  if target_passenger_count is not null
     and target_passenger_count<=0 then
    raise exception 'PASSENGER_COUNT_INVALID' using errcode='22023';
  end if;

  if normalized_service='passenger'
     and coalesce(target_passenger_count,0)<=0 then
    raise exception 'PASSENGER_COUNT_REQUIRED' using errcode='22023';
  end if;

  if normalized_service='cargo'
     and greatest(
       coalesce(target_cargo_weight_kg,0),
       coalesce(target_cargo_volume_m3,0),
       coalesce(target_cargo_length_cm,0),
       coalesce(target_cargo_width_cm,0),
       coalesce(target_cargo_height_cm,0)
     )<=0 then
    raise exception 'CARGO_REQUIREMENTS_REQUIRED' using errcode='22023';
  end if;

  if coalesce(target_cargo_weight_kg,0)<0
     or coalesce(target_cargo_volume_m3,0)<0
     or coalesce(target_cargo_length_cm,0)<0
     or coalesce(target_cargo_width_cm,0)<0
     or coalesce(target_cargo_height_cm,0)<0 then
    raise exception 'CARGO_REQUIREMENTS_INVALID' using errcode='22023';
  end if;

  payload := jsonb_build_object(
    'service_code',normalized_service,
    'vehicle_category_code',normalized_category,
    'origin_text',normalized_origin,
    'destination_text',normalized_destination,
    'scheduled_for',target_scheduled_for,
    'passenger_count',target_passenger_count,
    'cargo_weight_kg',target_cargo_weight_kg,
    'cargo_volume_m3',target_cargo_volume_m3,
    'cargo_length_cm',target_cargo_length_cm,
    'cargo_width_cm',target_cargo_width_cm,
    'cargo_height_cm',target_cargo_height_cm,
    'required_body_type',normalized_body_type,
    'notes',normalized_notes,
    'details',details_value
  );

  payload_digest := encode(
    extensions.digest(convert_to(payload::text,'UTF8'),'sha256'),'hex'
  );

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(
      'tuktuk:customer-request:'||pid::text||':'||cid::text||':'||
      target_idempotency_key::text,
      0
    )
  );

  select *
  into op
  from public.marketplace_customer_request_operations o
  where o.project_id=pid
    and o.customer_id=cid
    and o.idempotency_key=target_idempotency_key
  for update;

  if found then
    if op.operation_kind <> 'create_request'
       or op.payload_hash <> payload_digest then
      raise exception 'IDEMPOTENCY_KEY_REUSED_WITH_DIFFERENT_REQUEST'
        using errcode='22023';
    end if;

    select *
    into job_row
    from public.jobs j
    where j.project_id=pid
      and j.id=op.job_id;

    if not found then
      raise exception 'IDEMPOTENCY_RESULT_NOT_FOUND';
    end if;

    return query
    select
      job_row.id,
      job_row.service_request_id,
      job_row.status,
      job_row.recommended_price,
      (job_row.pricing_breakdown->>'minimum_price')::numeric,
      (job_row.pricing_breakdown->>'low_price_warning_threshold')::numeric,
      job_row.currency,
      job_row.pricing_version,
      job_row.pricing_breakdown,
      now();

    return;
  end if;

  quote := app_private.calculate_marketplace_customer_quote_smart_v1(
    pid,
    normalized_service,
    normalized_category,
    target_passenger_count,
    target_scheduled_for,
    details_value
  );

  select s.commission_rate
  into commission_rate
  from public.project_marketplace_financial_settings s
  where s.project_id=pid;

  if commission_rate is null then
    raise exception 'MARKETPLACE_FINANCIAL_SETTINGS_NOT_FOUND' using errcode='P0002';
  end if;

  insert into public.service_requests(
    project_id,customer_id,service_code,origin_text,destination_text,
    scheduled_for,passenger_count,cargo_weight_kg,cargo_volume_m3,
    cargo_length_cm,cargo_width_cm,cargo_height_cm,required_body_type,
    notes,details,vehicle_category_code
  )
  values(
    pid,cid,normalized_service,normalized_origin,normalized_destination,
    target_scheduled_for,target_passenger_count,target_cargo_weight_kg,
    target_cargo_volume_m3,target_cargo_length_cm,target_cargo_width_cm,
    target_cargo_height_cm,normalized_body_type,normalized_notes,details_value,
    normalized_category
  )
  returning *
  into request_row;

  insert into public.jobs(
    project_id,service_request_id,service_code,status,
    recommended_price,final_price,currency,price_warning_acknowledged,
    pricing_version,pricing_breakdown,commission_rate_snapshot,
    pricing_engine_version,pricing_tariff_id,pricing_vehicle_category_code,
    pricing_total_usd,exchange_rate_snapshot,exchange_rate_source_snapshot,
    exchange_rate_updated_at_snapshot,exchange_rate_fallback_used,
    cup_before_rounding,rounding_mode_snapshot,rounding_increment_snapshot
  )
  values(
    pid,request_row.id,normalized_service,'requested',
    (quote->>'recommended_price')::numeric,
    (quote->>'recommended_price')::numeric,
    quote->>'currency',
    false,
    quote->>'pricing_version',
    quote->'pricing_breakdown',
    commission_rate,
    quote->>'pricing_engine_version',
    (quote->>'pricing_tariff_id')::uuid,
    quote->>'pricing_vehicle_category_code',
    (quote->>'pricing_total_usd')::numeric,
    (quote->>'exchange_rate_snapshot')::numeric,
    quote->>'exchange_rate_source_snapshot',
    (quote->>'exchange_rate_updated_at_snapshot')::timestamptz,
    (quote->>'exchange_rate_fallback_used')::boolean,
    (quote->>'cup_before_rounding')::numeric,
    quote->>'rounding_mode_snapshot',
    (quote->>'rounding_increment_snapshot')::numeric
  )
  returning *
  into job_row;

  insert into public.marketplace_customer_request_operations(
    project_id,customer_id,operation_kind,idempotency_key,payload_hash,job_id
  )
  values(
    pid,cid,'create_request',target_idempotency_key,payload_digest,job_row.id
  );

  return query
  select
    job_row.id,
    request_row.id,
    job_row.status,
    job_row.recommended_price,
    (quote->>'minimum_price')::numeric,
    (quote->>'low_price_warning_threshold')::numeric,
    job_row.currency,
    job_row.pricing_version,
    job_row.pricing_breakdown,
    now();
end;
$function$
;

-- Legacy generic receive/view helpers deliberately remain unchanged: the
-- commercial alias is not a physical category, so their original exact
-- category checks deny Confort. Only the versioned offer listing may opt in.
-- Exact scoped replacement: marketplace_dispatch_candidate_state
CREATE OR REPLACE FUNCTION app_private.marketplace_dispatch_candidate_state(target_project_id uuid, target_driver_user_id uuid, target_vehicle_id text, target_job_id uuid)
 RETURNS TABLE(policy_enabled boolean, allowed boolean, distance_km numeric, radius_stage integer, radius_limit_km numeric, rating_average numeric, rating_count bigint, rating_preferred boolean, eligible_from timestamp with time zone, rating_score numeric, tie_breaker text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT b.policy_enabled,
    CASE WHEN app_private.marketplace_comfort_job_is_comfort(target_project_id,target_job_id)
      AND NOT app_private.marketplace_comfort_job_eligible(target_project_id,target_driver_user_id,target_vehicle_id,target_job_id) THEN false
      WHEN app_private.marketplace_retry_excludes_driver(target_project_id,target_job_id,target_driver_user_id) THEN false WHEN EXISTS (
      SELECT 1 FROM app_private.marketplace_driver_promo_attribution a
      JOIN app_private.marketplace_driver_promo_settings s ON s.project_id=a.project_id
        AND s.profiles_enabled AND s.priority_enabled
      WHERE a.project_id=target_project_id AND a.job_id=target_job_id
        AND a.phase='preferred' AND a.priority_until>now()
    ) THEN EXISTS (
      SELECT 1 FROM app_private.marketplace_driver_promo_attribution a
      WHERE a.project_id=target_project_id AND a.job_id=target_job_id
        AND a.driver_user_id=target_driver_user_id AND a.phase='preferred'
        AND a.priority_until>now()
        AND app_private.marketplace_promo_preferred_eligible(a.job_id,a.driver_user_id,a.source_code)
    ) ELSE b.allowed OR (b.policy_enabled AND b.eligible_from IS NOT NULL AND b.eligible_from <= now() + make_interval(secs => coalesce(t.acceleration_seconds,0))) END,
    b.distance_km,b.radius_stage,b.radius_limit_km,b.rating_average,b.rating_count,b.rating_preferred,case when app_private.marketplace_comfort_job_is_comfort(target_project_id,target_job_id)
      AND NOT app_private.marketplace_comfort_job_eligible(target_project_id,target_driver_user_id,target_vehicle_id,target_job_id) THEN NULL::timestamptz
      WHEN b.policy_enabled and b.eligible_from is not null then greatest(coalesce(j.published_at,j.created_at),b.eligible_from - make_interval(secs => coalesce(t.acceleration_seconds,0))) else b.eligible_from end,b.rating_score,b.tie_breaker
  FROM app_private.marketplace_promo_base_candidate_state(target_project_id,target_driver_user_id,target_vehicle_id,target_job_id) b
  LEFT JOIN public.jobs j ON j.project_id=target_project_id AND j.id=target_job_id
  LEFT JOIN public.project_marketplace_dispatch_settings cfg ON cfg.project_id=j.project_id
  LEFT JOIN public.marketplace_job_radar_trace t ON t.project_id=j.project_id AND t.job_id=j.id
    AND t.acceleration_published_at=coalesce(j.published_at,j.created_at)
    AND t.acceleration_settings_updated_at=cfg.updated_at
$function$
;

-- Exact scoped replacement: enqueue_marketplace_job_offer_wave
CREATE OR REPLACE FUNCTION app_private.enqueue_marketplace_job_offer_wave(target_job_id uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_project_id uuid;
  v_base_time timestamptz;
  v_settings_updated_at timestamptz;
  v_candidates jsonb := '[]'::jsonb;
  v_promo_active boolean;
  v_offset integer := 0;
  v_skip integer := 0;
  v_interval integer;
  v_radius_count integer;
  v_elapsed integer;
  v_current_stage integer;
  v_next_stage integer;
  candidate record;
  inserted_rows integer;
  enqueued_count integer := 0;
  v_dispatch_eligible_count integer := 0;
  v_radar_used boolean := false;
  v_radar_snapshot jsonb := '{}'::jsonb;
begin
  select j.project_id, coalesce(j.published_at,j.created_at)
    into v_project_id,v_base_time
  from public.jobs j
  where j.id = target_job_id
    and j.status = 'published'
    AND NOT (
      (j.pricing_vehicle_category_code IS NOT DISTINCT FROM 'comfort' OR EXISTS (
        SELECT 1 FROM public.service_requests comfort_request
        WHERE comfort_request.project_id=j.project_id AND comfort_request.id=j.service_request_id
          AND comfort_request.vehicle_category_code='comfort'))
      AND EXISTS (SELECT 1 FROM app_private.marketplace_comfort_runtime_policy p WHERE p.project_id=j.project_id)
    )
    and j.test_deleted_at is null
    and (j.expires_at is null or j.expires_at > now());

  if not found then
    return 0;
  end if;
  begin
    select coalesce(cfg.enabled,false) and coalesce(cfg.radius_search_enabled,false)
      and (not j.is_test or coalesce(cfg.apply_to_test_jobs,false)),
      jsonb_build_object(
        'r1',case when cfg.radius_1_enabled then cfg.radius_1_km end,
        'r2',case when cfg.radius_2_enabled then cfg.radius_2_km end,
        'r3',case when cfg.radius_3_enabled then cfg.radius_3_km end,
        'expansion_seconds',cfg.expansion_seconds,
        'expansion_enabled',cfg.expansion_enabled,
        'outside_radius_allowed',cfg.allow_outside_max_radius
      ), cfg.updated_at into v_radar_used,v_radar_snapshot,v_settings_updated_at
    from public.jobs j
    left join public.project_marketplace_dispatch_settings cfg
       on cfg.project_id=j.project_id
    where j.project_id=v_project_id and j.id=target_job_id;
    v_radar_used:=coalesce(v_radar_used,false);
    v_radar_snapshot:=coalesce(v_radar_snapshot,'{}'::jsonb);
    insert into public.marketplace_job_radar_trace(
      project_id,job_id,first_evaluation_at,last_evaluation_at,
      evaluation_count,radar_used,first_radar_at,radar_settings
    ) values(
      v_project_id,target_job_id,clock_timestamp(),clock_timestamp(),
      1,v_radar_used,case when v_radar_used then clock_timestamp() end,v_radar_snapshot
    ) on conflict(project_id,job_id) do update set
      last_evaluation_at=excluded.last_evaluation_at,
      evaluation_count=public.marketplace_job_radar_trace.evaluation_count+1,
      radar_used=public.marketplace_job_radar_trace.radar_used or excluded.radar_used,
      first_radar_at=coalesce(public.marketplace_job_radar_trace.first_radar_at,excluded.first_radar_at),
      radar_settings=case
        when public.marketplace_job_radar_trace.first_radar_at is null
          and excluded.radar_used then excluded.radar_settings
        else public.marketplace_job_radar_trace.radar_settings end;
  exception when others then
    raise warning 'MARKETPLACE_RADAR_TRACE_SKIPPED: %',sqlstate;
  end;

  -- Evaluate candidates once, then reuse the snapshot for enqueue.
  select exists (
    select 1 from app_private.marketplace_driver_promo_attribution a
    join app_private.marketplace_driver_promo_settings s on s.project_id=a.project_id
      and s.profiles_enabled and s.priority_enabled
    where a.project_id=v_project_id and a.job_id=target_job_id
      and a.phase='preferred' and a.priority_until>now()
  ) into v_promo_active;
  with eligible_assignments as materialized (
    select a.driver_user_id,a.vehicle_id
    from public.driver_vehicle_assignments a
    where a.project_id=v_project_id
      and a.is_active and a.is_available and a.accepting_jobs
      and app_private.marketplace_driver_can_view_job(v_project_id,a.driver_user_id,a.vehicle_id,target_job_id)
      and not app_private.marketplace_retry_excludes_driver(v_project_id,target_job_id,a.driver_user_id)
  )
  select coalesce(jsonb_agg(to_jsonb(c)), '[]'::jsonb) into v_candidates
  from (
    select a.driver_user_id,s.allowed,s.distance_km,s.radius_stage,s.radius_limit_km,
      s.rating_score,s.tie_breaker,s.eligible_from
    from eligible_assignments a
    cross join lateral app_private.marketplace_dispatch_candidate_state(
      v_project_id,a.driver_user_id,a.vehicle_id,target_job_id
    ) s
    where s.allowed or s.eligible_from is not null
  ) c;

  if v_radar_used and not v_promo_active
     and coalesce((v_radar_snapshot->>'expansion_enabled')::boolean,false) then
    v_interval := (v_radar_snapshot->>'expansion_seconds')::integer;
    v_radius_count := (case when v_radar_snapshot->>'r1' is not null then 1 else 0 end)
      + (case when v_radar_snapshot->>'r2' is not null then 1 else 0 end)
      + (case when v_radar_snapshot->>'r3' is not null then 1 else 0 end);
    select case when t.acceleration_published_at=v_base_time and t.acceleration_settings_updated_at=v_settings_updated_at then t.acceleration_seconds else 0 end
      into v_offset from public.marketplace_job_radar_trace t
      where t.project_id=v_project_id and t.job_id=target_job_id for update;
    if found and v_interval>0 and v_radius_count>0 then
      v_elapsed := greatest(0,floor(extract(epoch from now()-v_base_time))::integer);
      v_current_stage := 1+(v_elapsed+v_offset)/v_interval;
      -- Preserve an occupied phase and earlier pending rating windows.
      if v_current_stage<=v_radius_count and not exists (
        select 1 from jsonb_to_recordset(v_candidates)
          as c(radius_stage integer, eligible_from timestamptz)
        where c.eligible_from is not null and (
          c.radius_stage=v_current_stage or
          (c.radius_stage<v_current_stage and c.eligible_from >= v_base_time + make_interval(secs => (v_current_stage-1)*v_interval-v_offset))
        )
      ) then
        select min(c.radius_stage) into v_next_stage
        from jsonb_to_recordset(v_candidates) as c(radius_stage integer,eligible_from timestamptz)
        where c.eligible_from is not null and c.radius_stage>v_current_stage;
        if v_next_stage is not null then
          v_skip := greatest(0,(v_next_stage-1)*v_interval-v_elapsed-v_offset);
          if v_skip>0 then
            update public.marketplace_job_radar_trace
              set acceleration_seconds=v_offset+v_skip,acceleration_published_at=v_base_time,
                  acceleration_settings_updated_at=v_settings_updated_at
              where project_id=v_project_id and job_id=target_job_id;
          end if;
        end if;
      end if;
    end if;
  end if;

  for candidate in
    with candidate_rows as (
      select c.driver_user_id,c.distance_km,c.radius_stage,c.radius_limit_km,c.rating_score,c.tie_breaker
      from jsonb_to_recordset(v_candidates) as c(
        driver_user_id uuid, allowed boolean, distance_km numeric, radius_stage integer,
        radius_limit_km numeric, rating_score numeric, tie_breaker text, eligible_from timestamptz
      )
      where c.allowed or (v_skip>0 and not v_promo_active
        and c.eligible_from<=now()+make_interval(secs=>v_skip))
    ),
    candidates as (
      select
        c.driver_user_id,
        min(c.distance_km) as distance_km,
        (array_agg(c.radius_stage order by c.distance_km nulls last))[1] as radius_stage,
        (array_agg(c.radius_limit_km order by c.distance_km nulls last))[1] as radius_limit_km,
        max(c.rating_score) as rating_score,
        max(c.tie_breaker) as tie_breaker
      from candidate_rows c
      group by c.driver_user_id
    )
    select c.*
    from candidates c
    order by
      case
        when c.tie_breaker = 'rating_then_distance'
          then c.rating_score
      end desc nulls last,
      case
        when c.tie_breaker = 'rating_then_distance'
          then c.distance_km
      end asc nulls last,
      case
        when c.tie_breaker = 'distance_then_rating'
          then c.distance_km
      end asc nulls last,
      case
        when c.tie_breaker = 'distance_then_rating'
          then c.rating_score
      end desc nulls last,
      c.driver_user_id
  loop
    v_dispatch_eligible_count := v_dispatch_eligible_count + 1;
    insert into public.notification_outbox(
      project_id,
      user_id,
      kind,
      notification_date,
      dedupe_key,
      title,
      body,
      data
    )
    values(
      v_project_id,
      candidate.driver_user_id,
      'marketplace_job_available',
      current_date,
      app_private.marketplace_job_offer_key(v_project_id,target_job_id),
      'Nueva solicitud disponible',
      'Abre Trabajos para ver una solicitud disponible.',
      jsonb_build_object(
        'event_type',
        'marketplace_job_available',
        'job_id',
        target_job_id,
        'radar_stage',candidate.radius_stage,
        'radar_radius_km',candidate.radius_limit_km,
        'radar_distance_km_at_selection',candidate.distance_km
      )
    )
    on conflict (project_id, user_id, kind, dedupe_key)
    do nothing;

    get diagnostics inserted_rows = row_count;
    enqueued_count := enqueued_count + inserted_rows;
  end loop;

  begin
    update public.marketplace_job_radar_trace
    set total_offers_enqueued=total_offers_enqueued+enqueued_count,
        last_dispatch_outcome=case
          when enqueued_count>0 then 'enqueued'
          when v_dispatch_eligible_count>0 then 'already_enqueued'
          when jsonb_array_length(v_candidates)>0 then 'not_yet_eligible'
          else 'no_eligible_candidates'
        end,
        last_dispatch_outcome_at=clock_timestamp(),
        last_dispatch_outcome_publication_at=v_base_time
    where project_id=v_project_id and job_id=target_job_id;
  exception when others then
    raise warning 'MARKETPLACE_RADAR_COUNT_SKIPPED: %',sqlstate;
  end;

  if enqueued_count > 0 then
    begin
      perform net.http_post(
        url :=
          'https://vvxvnywzgtqhlaqpxyqh.supabase.co/functions/v1/send-push-notifications',
        headers := jsonb_build_object(
          'Content-Type',
          'application/json',
          'x-tuktuk-dispatch-secret',
          (
            select decrypted_secret
            from vault.decrypted_secrets
            where name = 'tuktuk_push_dispatch_secret'
            limit 1
          )
        ),
        body := jsonb_build_object(
          'limit',
          100,
          'max_batches',
          10,
          'concurrency',
          8,
          'time_budget_ms',
          45000
        ),
        timeout_milliseconds := 5000
      );
    exception
      when others then
        null;
    end;
  end if;

  return enqueued_count;
end;
$function$
;

-- Exact scoped replacement: dispatch_marketplace_offer_waves
CREATE OR REPLACE FUNCTION app_private.dispatch_marketplace_offer_waves()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  pending_job record;
  inserted_count integer;
  total_inserted integer := 0;
begin
  perform app_private.marketplace_promo_release_due();
  for pending_job in
    select j.id
    from public.jobs j
    join public.project_marketplace_dispatch_settings settings
      on settings.project_id = j.project_id
     and settings.enabled
    where j.status = 'published'
      AND NOT (
        (j.pricing_vehicle_category_code IS NOT DISTINCT FROM 'comfort' OR EXISTS (
          SELECT 1 FROM public.service_requests comfort_request
          WHERE comfort_request.project_id=j.project_id AND comfort_request.id=j.service_request_id
            AND comfort_request.vehicle_category_code='comfort'))
        AND EXISTS (SELECT 1 FROM app_private.marketplace_comfort_runtime_policy p WHERE p.project_id=j.project_id)
      )
      and j.test_deleted_at is null
      and (j.expires_at is null or j.expires_at > now())
      and (
        not j.is_test
        or (settings.apply_to_test_jobs and not (
          -- Only skip single-recipient parallel drills already queued for
          -- this publication. Push delivery retries remain in the outbox.
          coalesce(j.pricing_breakdown->>'test_parallel_cycle','false') = 'true'
          and j.test_driver_user_id is not null
          and not exists (
            select 1 from public.marketplace_test_job_recipients r
            where r.project_id=j.project_id and r.job_id=j.id
              and r.driver_user_id<>j.test_driver_user_id
          )
          -- The parallel creation RPC queues the notification atomically
          -- with this admin row. The outbox can be cleaned up separately.
          and exists (
            select 1 from public.marketplace_admin_test_jobs t
            where t.project_id=j.project_id and t.job_id=j.id
              and t.destination_mode='individual' and t.recipient_count=1
          )
          and exists (
            select 1 from public.marketplace_test_job_recipients r
            where r.project_id=j.project_id and r.job_id=j.id
              and r.driver_user_id=j.test_driver_user_id
          )
          and not exists (
            select 1 from public.job_events e
            where e.project_id=j.project_id and e.job_id=j.id and e.action='admin_republish'
          )
        ))
      )
    order by
      j.is_test, coalesce(j.published_at, j.created_at),
      j.id
  loop
    inserted_count :=
      app_private.enqueue_marketplace_job_offer_wave(pending_job.id);

    total_inserted :=
      total_inserted + coalesce(inserted_count, 0);
  end loop;

  return total_inserted;
end;
$function$
;

-- Exact scoped replacement: enqueue_marketplace_job_reminders
CREATE OR REPLACE FUNCTION app_private.enqueue_marketplace_job_reminders()
 RETURNS integer
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  inserted_rows integer := 0;
  dispatch_secret text;
begin
  insert into public.notification_outbox
    (project_id, user_id, kind, notification_date, dedupe_key, title, body, data)
  select j.project_id, initial.user_id, 'marketplace_job_available', current_date,
    app_private.marketplace_job_offer_key(j.project_id,j.id) || ':reminder:' || stage.n::text,
    'Carrera disponible - recordatorio',
    case when stage.n=1 then 'La carrera sigue disponible. Abre Trabajos para aceptarla.'
         when stage.n=2 then 'Todavia tienes una carrera disponible en Trabajos.'
         else 'Ultimo recordatorio: hay una carrera disponible.' end,
    jsonb_build_object(
      'event_type','marketplace_job_available', 'job_id',j.id,
      'reminder_index',stage.n,
      'reminder_expires_at', initial.sent_at + make_interval(
        secs=>stage.n*cfg.interval_seconds + least(45,cfg.interval_seconds - 1)
      )
    )
  from public.notification_outbox initial
  join public.jobs j
    on j.project_id=initial.project_id
   and j.id::text=(initial.data->>'job_id')
  join public.project_marketplace_job_reminder_settings cfg
    on cfg.project_id=j.project_id and cfg.enabled
  cross join lateral generate_series(1,cfg.max_reminders) stage(n)
  where initial.kind='marketplace_job_available'
    and initial.delivery_status='sent' and initial.sent_at is not null
    and initial.dedupe_key=app_private.marketplace_job_offer_key(j.project_id,j.id)
    and cfg.activated_at is not null and initial.sent_at >= cfg.activated_at
    and initial.sent_at >= clock_timestamp() - make_interval(
      secs=>cfg.max_reminders*cfg.interval_seconds + 45
    )
    and j.status='published' and j.assigned_driver_user_id is null
    AND NOT (
      (j.pricing_vehicle_category_code IS NOT DISTINCT FROM 'comfort' OR EXISTS (
        SELECT 1 FROM public.service_requests comfort_request
        WHERE comfort_request.project_id=j.project_id AND comfort_request.id=j.service_request_id
          AND comfort_request.vehicle_category_code='comfort'))
      AND EXISTS (SELECT 1 FROM app_private.marketplace_comfort_runtime_policy p WHERE p.project_id=j.project_id)
    )
    and not exists (
      select 1 from public.job_assignments ja
      where ja.project_id=j.project_id and ja.job_id=j.id
    )
    and not j.is_test and j.test_deleted_at is null
    and (j.expires_at is null or j.expires_at > clock_timestamp())
    and clock_timestamp() >= initial.sent_at + make_interval(secs=>stage.n*cfg.interval_seconds)
    and clock_timestamp() < initial.sent_at + make_interval(secs=>stage.n*cfg.interval_seconds + least(45, cfg.interval_seconds - 1))
    and exists (
      select 1 from public.driver_vehicle_assignments a
      where a.project_id=j.project_id and a.driver_user_id=initial.user_id
        and app_private.marketplace_driver_can_view_job(
          j.project_id, a.driver_user_id, a.vehicle_id, j.id
        )
        and exists (
          select 1 from app_private.marketplace_dispatch_candidate_state(
            j.project_id,a.driver_user_id,a.vehicle_id,j.id
          ) c where c.allowed
        )
    )
    and not exists (
      select 1 from public.notification_outbox active_notice
      where active_notice.project_id=j.project_id
        and active_notice.user_id=initial.user_id
        and active_notice.kind='marketplace_job_available'
        and active_notice.dedupe_key like app_private.marketplace_job_offer_key(j.project_id,j.id) || ':reminder:%'
        and active_notice.delivery_status in ('pending','processing')
    )
  on conflict (project_id,user_id,kind,dedupe_key) do nothing;

  get diagnostics inserted_rows = row_count;
  if inserted_rows > 0 then
    -- Reutilizar FCM existente: el cron general cada 5 min es solo respaldo.
    select decrypted_secret into dispatch_secret
    from vault.decrypted_secrets
    where name='tuktuk_push_dispatch_secret' limit 1;
    if nullif(dispatch_secret,'') is not null then
      begin
        perform net.http_post(
          url:='https://vvxvnywzgtqhlaqpxyqh.supabase.co/functions/v1/send-push-notifications',
          headers:=jsonb_build_object(
            'Content-Type','application/json',
            'x-tuktuk-dispatch-secret',dispatch_secret
          ),
          body:='{"limit":100,"max_batches":5,"concurrency":8,"time_budget_ms":30000}'::jsonb,
          timeout_milliseconds:=5000
        );
      exception when others then
        raise warning 'TUKTUK_JOB_REMINDER_PUSH_DISPATCH_FAILED';
      end;
    else
      raise warning 'TUKTUK_JOB_REMINDER_PUSH_SECRET_MISSING';
    end if;
  end if;
  return inserted_rows;
end;
$function$
;

-- Exact scoped replacement: marketplace_reminder_recipient_eligible
CREATE OR REPLACE FUNCTION public.marketplace_reminder_recipient_eligible(target_project_id uuid, target_job_id uuid, target_driver_user_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists (
    select 1
    from public.jobs j
    join public.driver_vehicle_assignments a on a.project_id=j.project_id
      and a.driver_user_id=target_driver_user_id
    where j.project_id=target_project_id
      and j.id=target_job_id
      and j.status='published'
      AND NOT (
        (j.pricing_vehicle_category_code IS NOT DISTINCT FROM 'comfort' OR EXISTS (
          SELECT 1 FROM public.service_requests comfort_request
          WHERE comfort_request.project_id=j.project_id AND comfort_request.id=j.service_request_id
            AND comfort_request.vehicle_category_code='comfort'))
        AND EXISTS (SELECT 1 FROM app_private.marketplace_comfort_runtime_policy p WHERE p.project_id=j.project_id)
      )
      and j.assigned_driver_user_id is null
      and not j.is_test
      and j.test_deleted_at is null
      and (j.expires_at is null or j.expires_at>clock_timestamp())
      and not exists (
        select 1 from public.job_assignments ja
        where ja.project_id=j.project_id and ja.job_id=j.id
      )
      and app_private.marketplace_driver_can_view_job(
        j.project_id,a.driver_user_id,a.vehicle_id,j.id
      )
      and exists (
        select 1 from app_private.marketplace_dispatch_candidate_state(
          j.project_id,a.driver_user_id,a.vehicle_id,j.id
        ) c where c.allowed
      )
  );
$function$
;

-- Exact scoped replacement: marketplace_global_pricing_snapshot
CREATE OR REPLACE FUNCTION app_private.marketplace_global_pricing_snapshot(target_project_id uuid, target_scope text)
 RETURNS jsonb
 LANGUAGE sql
 SET search_path TO ''
AS $function$
  with eligible as (
    select t.id,t.service_code,t.vehicle_category_code,t.version,
           t.base_price_usd,t.minimum_price_usd,t.per_km_price_usd,
           t.per_extra_passenger_price_usd,t.per_stop_price_usd,t.updated_at
    from public.marketplace_pricing_tariffs t
    where t.project_id = target_project_id
      and t.status = 'active'
      AND (t.vehicle_category_code IS DISTINCT FROM 'comfort' OR NOT EXISTS(SELECT 1 FROM public.projects p WHERE p.id=target_project_id AND p.slug='tuktuk-control'))
      and t.effective_from <= clock_timestamp()
      and (t.effective_to is null or t.effective_to > clock_timestamp())
      and t.service_code in ('passenger','cargo','courier')
      and (target_scope = 'all' or t.service_code = target_scope)
  ), snapshot as (
    select coalesce(jsonb_agg(
      jsonb_build_array(id,service_code,vehicle_category_code,version,
        base_price_usd,minimum_price_usd,per_km_price_usd,
        per_extra_passenger_price_usd,per_stop_price_usd,updated_at)
      order by service_code,vehicle_category_code
    ),'[]'::jsonb) as rows from eligible
  )
  select jsonb_build_object('fingerprint',md5(rows::text),
    'count',jsonb_array_length(rows), 'entries',rows) from snapshot;
$function$
;

-- Exact scoped replacement: create_marketplace_customer_request_promo_v1
CREATE OR REPLACE FUNCTION public.create_marketplace_customer_request_promo_v1(target_session_id uuid, target_session_token text, target_service_code text, target_origin_text text, target_destination_text text, target_scheduled_for timestamp with time zone, target_passenger_count integer, target_cargo_weight_kg numeric, target_cargo_volume_m3 numeric, target_cargo_length_cm numeric, target_cargo_width_cm numeric, target_cargo_height_cm numeric, target_required_body_type text, target_notes text, target_details jsonb, target_vehicle_category_code text, target_idempotency_key uuid, target_promo_code text)
 RETURNS TABLE(job_id uuid, service_request_id uuid, status text, recommended_price numeric, minimum_price numeric, low_price_warning_threshold numeric, currency text, pricing_version text, pricing_breakdown jsonb, server_time timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE pid uuid; cid uuid; existing_job uuid; p record; created record;
BEGIN
  IF btrim(target_vehicle_category_code)='comfort' THEN RAISE EXCEPTION 'COMFORT_PROMO_UNAVAILABLE' USING ERRCODE='22023'; END IF;
  IF target_idempotency_key IS NULL THEN RAISE EXCEPTION 'IDEMPOTENCY_KEY_REQUIRED'; END IF;
  cid:=app_private.resolve_marketplace_customer_session(target_session_id,target_session_token);
  SELECT id INTO pid FROM public.projects WHERE slug='tuktuk-control';
  IF pid IS NULL THEN RAISE EXCEPTION 'MARKETPLACE_PROJECT_NOT_FOUND'; END IF;
  -- Same advisory lock as v2: retries or legacy callers cannot attach attribution to an old job.
  PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('tuktuk:customer-request:'||pid::text||':'||cid::text||':'||target_idempotency_key::text,0));
  SELECT o.job_id INTO existing_job FROM public.marketplace_customer_request_operations o
  WHERE o.project_id=pid AND o.customer_id=cid AND o.idempotency_key=target_idempotency_key;
  SELECT * INTO created FROM public.create_marketplace_customer_request_v2(
    target_session_id,target_session_token,target_service_code,target_origin_text,target_destination_text,target_scheduled_for,
    target_passenger_count,target_cargo_weight_kg,target_cargo_volume_m3,target_cargo_length_cm,target_cargo_width_cm,target_cargo_height_cm,
    target_required_body_type,target_notes,target_details,target_vehicle_category_code,target_idempotency_key);
  IF existing_job IS NOT NULL THEN
    IF EXISTS(SELECT 1 FROM app_private.marketplace_driver_promo_attribution a WHERE a.job_id=existing_job AND a.source_code IS DISTINCT FROM target_promo_code)
    THEN RAISE EXCEPTION 'IDEMPOTENCY_KEY_REUSED_WITH_DIFFERENT_PROMO' USING ERRCODE='22023'; END IF;
  ELSE
    SELECT * INTO p FROM app_private.resolve_marketplace_promo_profile(target_promo_code);
    IF FOUND AND p.project_id=pid AND p.category_code=target_vehicle_category_code AND target_service_code=ANY(p.service_codes) THEN
      INSERT INTO app_private.marketplace_driver_promo_attribution(project_id,job_id,service_request_id,driver_user_id,source_code)
      VALUES(pid,created.job_id,created.service_request_id,p.driver_user_id,target_promo_code);
    END IF;
  END IF;
  RETURN QUERY SELECT created.job_id,created.service_request_id,created.status,created.recommended_price,created.minimum_price,
    created.low_price_warning_threshold,created.currency,created.pricing_version,created.pricing_breakdown,created.server_time;
END $function$
;

-- Exact scoped replacement: create_marketplace_customer_request_ally_v1
CREATE OR REPLACE FUNCTION public.create_marketplace_customer_request_ally_v1(target_session_id uuid, target_session_token text, target_service_code text, target_origin_text text, target_destination_text text, target_scheduled_for timestamp with time zone, target_passenger_count integer, target_cargo_weight_kg numeric, target_cargo_volume_m3 numeric, target_cargo_length_cm numeric, target_cargo_width_cm numeric, target_cargo_height_cm numeric, target_required_body_type text, target_notes text, target_details jsonb, target_vehicle_category_code text, target_idempotency_key uuid, target_ally_slug text)
 RETURNS TABLE(job_id uuid, service_request_id uuid, status text, recommended_price numeric, minimum_price numeric, low_price_warning_threshold numeric, currency text, pricing_version text, pricing_breakdown jsonb, server_time timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare pid uuid; cid uuid; existing_job uuid; partner record; made record;
begin
  IF btrim(target_vehicle_category_code)='comfort' THEN RAISE EXCEPTION 'COMFORT_PROMO_UNAVAILABLE' USING ERRCODE='22023'; END IF;
  if target_idempotency_key is null then raise exception 'IDEMPOTENCY_KEY_REQUIRED'; end if;
  cid:=app_private.resolve_marketplace_customer_session(target_session_id,target_session_token);
  select p.id into pid from public.projects p where p.slug='tuktuk-control';
  if pid is null then raise exception 'MARKETPLACE_PROJECT_NOT_FOUND'; end if;
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('tuktuk:customer-request:'||pid::text||':'||cid::text||':'||target_idempotency_key::text,0));
  select o.job_id into existing_job from public.marketplace_customer_request_operations o
    where o.project_id=pid and o.customer_id=cid and o.idempotency_key=target_idempotency_key;
  select * into made from public.create_marketplace_customer_request_v2(
    target_session_id,target_session_token,target_service_code,target_origin_text,target_destination_text,target_scheduled_for,
    target_passenger_count,target_cargo_weight_kg,target_cargo_volume_m3,target_cargo_length_cm,target_cargo_width_cm,target_cargo_height_cm,
    target_required_body_type,target_notes,target_details,target_vehicle_category_code,target_idempotency_key);
  if existing_job is not null then
    if exists(select 1 from app_private.marketplace_ally_attributions aa
      join app_private.marketplace_allies al on al.id=aa.ally_id
      where aa.job_id=existing_job and al.slug is distinct from target_ally_slug) then
      raise exception 'IDEMPOTENCY_KEY_REUSED_WITH_DIFFERENT_ALLY' using errcode='22023';
    end if;
  elsif target_ally_slug ~ '^[a-z0-9][a-z0-9-]{1,23}$' then
    select al.id,al.rate into partner from app_private.marketplace_allies al
      where al.project_id=pid and al.slug=target_ally_slug and al.status='active';
    if found and not exists(select 1 from app_private.marketplace_driver_promo_attribution pa where pa.job_id=made.job_id) then
      insert into app_private.marketplace_ally_attributions
       (job_id,project_id,service_request_id,ally_id,rate_snapshot)
      values(made.job_id,pid,made.service_request_id,partner.id,partner.rate);
    end if;
  end if;
  return query select made.job_id,made.service_request_id,made.status,made.recommended_price,made.minimum_price,
    made.low_price_warning_threshold,made.currency,made.pricing_version,made.pricing_breakdown,made.server_time;
end $function$
;

-- Exact scoped replacement: list_my_marketplace_jobs_with_details
CREATE OR REPLACE FUNCTION public.list_my_marketplace_jobs_with_details(target_scope text, target_limit integer DEFAULT 50, target_before_created_at timestamp with time zone DEFAULT NULL::timestamp with time zone, target_before_job_id uuid DEFAULT NULL::uuid)
 RETURNS SETOF jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if auth.uid() is null then raise exception 'AUTHENTICATION_REQUIRED' using errcode='42501'; end if;
 return query select to_jsonb(a) || jsonb_build_object(
   'commercial_tier',case when r.service_code='passenger' and r.vehicle_category_code='comfort' then 'comfort' else null end,
   'customer_notes',nullif(btrim(concat_ws(E'\n',nullif(btrim(r.notes),''),
      (select string_agg('Parada ' || ord || ': ' || (stop->>'label'),E'\n' order by ord)
       from jsonb_array_elements(case when jsonb_typeof(r.details->'route_waypoints')='array'
         then r.details->'route_waypoints' else '[]'::jsonb end) with ordinality as w(stop,ord)
       where ord<=20 and jsonb_typeof(stop->'label')='string'
         and char_length(stop->>'label') between 1 and 240))), ''),
   'route_waypoints',case when jsonb_typeof(r.details->'route_waypoints')='array'
      then r.details->'route_waypoints' else '[]'::jsonb end,
   'load_help',case when r.details->'load_help'='true'::jsonb then true else false end,
   'unload_help',case when r.details->'unload_help'='true'::jsonb then true else false end,
   'urgent',case when r.details->'urgent'='true'::jsonb then true else false end,
   'stop_count',case when r.details->>'stop_count' ~ '^[0-9]{1,3}$' then (r.details->>'stop_count')::integer end
 )
 from public.list_my_marketplace_jobs_with_payment(
   target_scope,target_limit,target_before_created_at,target_before_job_id
 ) a
 join public.jobs j on j.id=a.job_id
 join public.service_requests r on r.id=j.service_request_id and r.project_id=j.project_id
 -- Defense in depth: only the assigned driver's own historical/active rows.
 where exists(select 1 from public.job_assignments x where x.project_id=j.project_id
   and x.job_id=j.id and x.driver_user_id=auth.uid())
 order by a.created_at desc,a.job_id desc;
end $function$
;

-- Exact scoped replacement: list_my_marketplace_available_jobs
CREATE OR REPLACE FUNCTION public.list_my_marketplace_available_jobs(target_vehicle_id text, target_limit integer DEFAULT 50, target_before_created_at timestamp with time zone DEFAULT NULL::timestamp with time zone, target_before_job_id uuid DEFAULT NULL::uuid)
 RETURNS TABLE(job_id uuid, service_code text, origin_text text, destination_text text, scheduled_for timestamp with time zone, passenger_count integer, cargo_weight_kg numeric, cargo_volume_m3 numeric, cargo_length_cm numeric, cargo_width_cm numeric, cargo_height_cm numeric, required_body_type text, recommended_price numeric, final_price numeric, currency text, expires_at timestamp with time zone, created_at timestamp with time zone, billing_mode text, commission_rate numeric, commission_amount numeric, available_balance numeric, missing_balance numeric, can_accept boolean, is_test boolean)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  RETURN QUERY SELECT * FROM app_private.list_my_marketplace_available_jobs_comfort_core(target_vehicle_id,target_limit,target_before_created_at,target_before_job_id,false);
end;
$function$;

-- Exact scoped replacement: accept_job
CREATE OR REPLACE FUNCTION public.accept_job(target_job_id uuid, target_vehicle_id text, target_idempotency_key uuid)
 RETURNS jobs
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  return app_private.accept_job_comfort_core(target_job_id,target_vehicle_id,target_idempotency_key,false);
end;
$function$;

-- Publish capability core and legacy wrappers
CREATE OR REPLACE FUNCTION app_private.publish_marketplace_customer_job_comfort_core(target_session_id uuid, target_session_token text, target_job_id uuid, target_final_price numeric, target_price_warning_acknowledged boolean, target_idempotency_key uuid, target_comfort_capable boolean)
 RETURNS TABLE(job_id uuid, status text, recommended_price numeric, final_price numeric, minimum_price numeric, low_price_warning_threshold numeric, price_warning_required boolean, price_warning_acknowledged boolean, currency text, pricing_version text, pricing_breakdown jsonb, published_at timestamp with time zone, expires_at timestamp with time zone, server_time timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  pid uuid;
  cid uuid;
  job_row public.jobs%rowtype;
  request_row public.service_requests%rowtype;
  op public.marketplace_customer_request_operations%rowtype;
  quote jsonb;
  final_value numeric(14,2);
  minimum_value numeric(14,2);
  warning_threshold numeric(14,2);
  warning_required boolean;
  warning_ack boolean := coalesce(target_price_warning_acknowledged,false);
  ttl_minutes integer;
  commission_rate numeric(8,6);
  payload jsonb;
  payload_digest text;
  smart_service boolean := false;
begin
  if target_job_id is null then
    raise exception 'JOB_ID_REQUIRED' using errcode='22023';
  end if;

  if target_idempotency_key is null then
    raise exception 'IDEMPOTENCY_KEY_REQUIRED' using errcode='22023';
  end if;

  cid := app_private.resolve_marketplace_customer_session(
    target_session_id,target_session_token
  );

  select p.id
  into pid
  from public.projects p
  where p.slug='tuktuk-control';

  if pid is null then
    raise exception 'MARKETPLACE_PROJECT_NOT_FOUND' using errcode='P0002';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(
      'tuktuk:customer-publish:'||pid::text||':'||cid::text||':'||
      target_idempotency_key::text,
      0
    )
  );

  select *
  into op
  from public.marketplace_customer_request_operations o
  where o.project_id=pid
    and o.customer_id=cid
    and o.idempotency_key=target_idempotency_key
  for update;

  if found then
    select *
    into job_row
    from public.jobs j
    where j.project_id=pid
      and j.id=op.job_id;

    if not found then
      raise exception 'IDEMPOTENCY_RESULT_NOT_FOUND';
    end if;

    if op.operation_kind <> 'publish_job'
       or op.job_id <> target_job_id then
      raise exception 'IDEMPOTENCY_KEY_REUSED_WITH_DIFFERENT_REQUEST'
        using errcode='22023';
    end if;

    minimum_value := (job_row.pricing_breakdown->>'minimum_price')::numeric;
    warning_threshold :=
      (job_row.pricing_breakdown->>'low_price_warning_threshold')::numeric;
    warning_required := job_row.final_price < warning_threshold;

    return query
    select
      job_row.id,job_row.status,job_row.recommended_price,job_row.final_price,
      minimum_value,warning_threshold,warning_required,
      job_row.price_warning_acknowledged,job_row.currency,job_row.pricing_version,
      job_row.pricing_breakdown,job_row.published_at,job_row.expires_at,now();

    return;
  end if;

  select *
  into job_row
  from public.jobs j
  where j.project_id=pid
    and j.id=target_job_id
  for update;

  if not found then
    raise exception 'JOB_NOT_FOUND' using errcode='P0002';
  end if;

  select *
  into request_row
  from public.service_requests r
  where r.project_id=pid
    and r.id=job_row.service_request_id;

  if not found or request_row.customer_id <> cid then
    raise exception 'ACCESS_DENIED' using errcode='42501';
  end if;

  if request_row.scheduled_for is not null
     and request_row.scheduled_for < now()-interval '5 minutes' then
    raise exception 'SCHEDULED_TIME_EXPIRED' using errcode='22023';
  end if;

  IF request_row.vehicle_category_code='comfort' AND NOT coalesce(target_comfort_capable,false) THEN RAISE EXCEPTION 'COMFORT_CLIENT_VERSION_REQUIRED' USING ERRCODE='22023'; END IF;
  if job_row.status <> 'requested' then
    raise exception 'JOB_NOT_REQUESTED' using errcode='22023';
  end if;

  if not app_private.marketplace_job_transition_allowed(
    'requested','published','customer'
  ) then
    raise exception 'INVALID_JOB_TRANSITION' using errcode='22023';
  end if;

  smart_service := request_row.service_code in ('passenger','cargo','courier');

  if smart_service then
    if request_row.vehicle_category_code is null then
      if request_row.service_code='passenger' then
        raise exception 'PASSENGER_VEHICLE_CATEGORY_REQUIRED' using errcode='22023';
      else
        raise exception 'VEHICLE_CATEGORY_REQUIRED' using errcode='22023';
      end if;
    end if;

    quote := app_private.calculate_marketplace_customer_quote_smart_v1(
      pid,
      request_row.service_code,
      request_row.vehicle_category_code,
      request_row.passenger_count,
      request_row.scheduled_for,
      request_row.details
    );

    final_value := (quote->>'recommended_price')::numeric;
    IF request_row.vehicle_category_code='comfort' AND (
      job_row.pricing_version IS DISTINCT FROM (quote->>'pricing_version')
      OR job_row.recommended_price IS DISTINCT FROM final_value
      OR target_final_price IS DISTINCT FROM final_value
    ) THEN RAISE EXCEPTION 'COMFORT_PRICE_CHANGED' USING ERRCODE='22023'; END IF;
    minimum_value := final_value;
    warning_threshold := final_value;
    warning_required := false;
    warning_ack := false;
  else
    if target_final_price is null or target_final_price <= 0 then
      raise exception 'FINAL_PRICE_INVALID' using errcode='22023';
    end if;

    final_value := round(target_final_price,2);

    quote := app_private.calculate_marketplace_customer_quote(
      pid,
      request_row.service_code,
      request_row.passenger_count,
      request_row.cargo_weight_kg,
      request_row.cargo_volume_m3,
      request_row.details
    );

    if job_row.pricing_version is distinct from (quote->>'pricing_version') then
      raise exception 'PRICE_QUOTE_STALE' using errcode='22023';
    end if;

    minimum_value := (quote->>'minimum_price')::numeric;
    warning_threshold := (quote->>'low_price_warning_threshold')::numeric;

    if final_value < minimum_value then
      raise exception 'FINAL_PRICE_BELOW_MINIMUM' using errcode='22023';
    end if;

    warning_required := final_value < warning_threshold;

    if warning_required and not warning_ack then
      raise exception 'PRICE_WARNING_ACKNOWLEDGEMENT_REQUIRED' using errcode='22023';
    end if;
  end if;

  ttl_minutes := (quote->>'publication_ttl_minutes')::integer;

  select s.commission_rate
  into commission_rate
  from public.project_marketplace_financial_settings s
  where s.project_id=pid;

  if commission_rate is null then
    raise exception 'MARKETPLACE_FINANCIAL_SETTINGS_NOT_FOUND' using errcode='P0002';
  end if;

  payload := jsonb_build_object(
    'job_id',target_job_id,
    'final_price',
      case when smart_service then final_value else round(target_final_price,2) end,
    'price_warning_acknowledged',warning_ack
  );

  payload_digest := encode(
    extensions.digest(convert_to(payload::text,'UTF8'),'sha256'),'hex'
  );

  update public.jobs
  set
    status='published',
    recommended_price=(quote->>'recommended_price')::numeric,
    final_price=final_value,
    currency=quote->>'currency',
    pricing_version=quote->>'pricing_version',
    pricing_breakdown=quote->'pricing_breakdown',
    commission_rate_snapshot=commission_rate,
    price_warning_acknowledged=
      case when warning_required then warning_ack else false end,
    pricing_engine_version=
      case when smart_service then quote->>'pricing_engine_version'
           else pricing_engine_version end,
    pricing_tariff_id=
      case when smart_service then (quote->>'pricing_tariff_id')::uuid
           else pricing_tariff_id end,
    pricing_vehicle_category_code=
      case when smart_service then quote->>'pricing_vehicle_category_code'
           else pricing_vehicle_category_code end,
    pricing_total_usd=
      case when smart_service then (quote->>'pricing_total_usd')::numeric
           else pricing_total_usd end,
    exchange_rate_snapshot=
      case when smart_service then (quote->>'exchange_rate_snapshot')::numeric
           else exchange_rate_snapshot end,
    exchange_rate_source_snapshot=
      case when smart_service then quote->>'exchange_rate_source_snapshot'
           else exchange_rate_source_snapshot end,
    exchange_rate_updated_at_snapshot=
      case when smart_service
           then (quote->>'exchange_rate_updated_at_snapshot')::timestamptz
           else exchange_rate_updated_at_snapshot end,
    exchange_rate_fallback_used=
      case when smart_service then (quote->>'exchange_rate_fallback_used')::boolean
           else exchange_rate_fallback_used end,
    cup_before_rounding=
      case when smart_service then (quote->>'cup_before_rounding')::numeric
           else cup_before_rounding end,
    rounding_mode_snapshot=
      case when smart_service then quote->>'rounding_mode_snapshot'
           else rounding_mode_snapshot end,
    rounding_increment_snapshot=
      case when smart_service then (quote->>'rounding_increment_snapshot')::numeric
           else rounding_increment_snapshot end,
    published_at=now(),
    expires_at=now()+make_interval(mins=>ttl_minutes),
    state_version=state_version+1
  where project_id=pid
    and id=target_job_id
  returning *
  into job_row;

  insert into public.job_events(
    project_id,job_id,from_status,to_status,action,actor_kind,
    customer_id,operation_idempotency_key,metadata
  )
  values(
    pid,job_row.id,'requested','published','publish','customer',
    cid,target_idempotency_key,
    jsonb_build_object(
      'recommended_price',job_row.recommended_price,
      'final_price',job_row.final_price,
      'currency',job_row.currency,
      'pricing_version',job_row.pricing_version,
      'pricing_engine_version',job_row.pricing_engine_version,
      'pricing_vehicle_category_code',job_row.pricing_vehicle_category_code,
      'price_warning_required',warning_required,
      'price_warning_acknowledged',job_row.price_warning_acknowledged
    )
  );

  insert into public.marketplace_customer_request_operations(
    project_id,customer_id,operation_kind,idempotency_key,payload_hash,job_id
  )
  values(
    pid,cid,'publish_job',target_idempotency_key,payload_digest,job_row.id
  );

  return query
  select
    job_row.id,job_row.status,job_row.recommended_price,job_row.final_price,
    minimum_value,warning_threshold,warning_required,
    job_row.price_warning_acknowledged,job_row.currency,job_row.pricing_version,
    job_row.pricing_breakdown,job_row.published_at,job_row.expires_at,now();
end;
$function$
;
CREATE OR REPLACE FUNCTION public.publish_marketplace_customer_job_v2(target_session_id uuid, target_session_token text, target_job_id uuid, target_final_price numeric, target_price_warning_acknowledged boolean, target_idempotency_key uuid)
 RETURNS TABLE(job_id uuid, status text, recommended_price numeric, final_price numeric, minimum_price numeric, low_price_warning_threshold numeric, price_warning_required boolean, price_warning_acknowledged boolean, currency text, pricing_version text, pricing_breakdown jsonb, published_at timestamp with time zone, expires_at timestamp with time zone, server_time timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN RETURN QUERY SELECT * FROM app_private.publish_marketplace_customer_job_comfort_core(target_session_id,target_session_token,target_job_id,target_final_price,target_price_warning_acknowledged,target_idempotency_key,false); END;
$function$;
;
CREATE OR REPLACE FUNCTION public.publish_marketplace_customer_job_v3(target_session_id uuid, target_session_token text, target_job_id uuid, target_final_price numeric, target_price_warning_acknowledged boolean, target_idempotency_key uuid)
 RETURNS TABLE(job_id uuid, status text, recommended_price numeric, final_price numeric, minimum_price numeric, low_price_warning_threshold numeric, price_warning_required boolean, price_warning_acknowledged boolean, currency text, pricing_version text, pricing_breakdown jsonb, published_at timestamp with time zone, expires_at timestamp with time zone, server_time timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN RETURN QUERY SELECT * FROM app_private.publish_marketplace_customer_job_comfort_core(target_session_id,target_session_token,target_job_id,target_final_price,target_price_warning_acknowledged,target_idempotency_key,true); END;
$function$;

REVOKE ALL ON FUNCTION app_private.publish_marketplace_customer_job_comfort_core(uuid,text,uuid,numeric,boolean,uuid,boolean) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.publish_marketplace_customer_job_v3(uuid,text,uuid,numeric,boolean,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.publish_marketplace_customer_job_v3(uuid,text,uuid,numeric,boolean,uuid) TO service_role;
CREATE OR REPLACE FUNCTION public.publish_marketplace_customer_job(target_session_id uuid, target_session_token text, target_job_id uuid, target_final_price numeric, target_price_warning_acknowledged boolean, target_idempotency_key uuid)
 RETURNS TABLE(job_id uuid, status text, recommended_price numeric, final_price numeric, minimum_price numeric, low_price_warning_threshold numeric, price_warning_required boolean, price_warning_acknowledged boolean, currency text, pricing_version text, pricing_breakdown jsonb, published_at timestamp with time zone, expires_at timestamp with time zone, server_time timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  pid uuid;
  cid uuid;

  job_row public.jobs%rowtype;
  request_row public.service_requests%rowtype;
  op public.marketplace_customer_request_operations%rowtype;

  quote jsonb;

  final_value numeric(14,2);
  minimum_value numeric(14,2);
  warning_threshold numeric(14,2);
  warning_required boolean;
  warning_ack boolean :=
    coalesce(target_price_warning_acknowledged, false);

  ttl_minutes integer;
  commission_rate numeric(8,6);

  payload jsonb;
  payload_digest text;
begin
  if target_job_id is null then
    raise exception 'JOB_ID_REQUIRED'
      using errcode = '22023';
  end if;

  if target_idempotency_key is null then
    raise exception 'IDEMPOTENCY_KEY_REQUIRED'
      using errcode = '22023';
  end if;

  if target_final_price is null
    or target_final_price <= 0
  then
    raise exception 'FINAL_PRICE_INVALID'
      using errcode = '22023';
  end if;

  final_value := round(target_final_price, 2);

  cid :=
    app_private.resolve_marketplace_customer_session(
      target_session_id,
      target_session_token
    );

  select project.id
  into pid
  from public.projects project
  where project.slug = 'tuktuk-control';

  if pid is null then
    raise exception 'MARKETPLACE_PROJECT_NOT_FOUND'
      using errcode = 'P0002';
  end if;

  payload :=
    jsonb_build_object(
      'job_id', target_job_id,
      'final_price', final_value,
      'price_warning_acknowledged', warning_ack
    );

  payload_digest :=
    encode(
      extensions.digest(
        convert_to(payload::text, 'UTF8'),
        'sha256'
      ),
      'hex'
    );

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(
      'tuktuk:customer-publish:'
      || pid::text
      || ':'
      || cid::text
      || ':'
      || target_idempotency_key::text,
      0
    )
  );

  select *
  into op
  from public.marketplace_customer_request_operations operation
  where operation.project_id = pid
    and operation.customer_id = cid
    and operation.idempotency_key = target_idempotency_key
  for update;

  if found then
    if op.operation_kind <> 'publish_job'
      or op.job_id <> target_job_id
      or op.payload_hash <> payload_digest
    then
      raise exception
        'IDEMPOTENCY_KEY_REUSED_WITH_DIFFERENT_REQUEST'
        using errcode = '22023';
    end if;

    select *
    into job_row
    from public.jobs job
    where job.project_id = pid
      and job.id = op.job_id;

    if not found then
      raise exception 'IDEMPOTENCY_RESULT_NOT_FOUND';
    end if;

    minimum_value :=
      (job_row.pricing_breakdown ->> 'minimum_price')::numeric;

    warning_threshold :=
      (
        job_row.pricing_breakdown
          ->> 'low_price_warning_threshold'
      )::numeric;

    warning_required :=
      job_row.final_price < warning_threshold;

    return query
    select
      job_row.id,
      job_row.status,
      job_row.recommended_price,
      job_row.final_price,
      minimum_value,
      warning_threshold,
      warning_required,
      job_row.price_warning_acknowledged,
      job_row.currency,
      job_row.pricing_version,
      job_row.pricing_breakdown,
      job_row.published_at,
      job_row.expires_at,
      now();

    return;
  end if;

  select *
  into job_row
  from public.jobs job
  where job.project_id = pid
    and job.id = target_job_id
  for update;

  if not found then
    raise exception 'JOB_NOT_FOUND'
      using errcode = 'P0002';
  end if;

  select *
  into request_row
  from public.service_requests request
  where request.project_id = pid
    and request.id = job_row.service_request_id;

  if not found or request_row.customer_id <> cid then
    raise exception 'ACCESS_DENIED'
      using errcode = '42501';
  end if;

  if request_row.scheduled_for is not null
    and request_row.scheduled_for < now() - interval '5 minutes'
  then
    raise exception 'SCHEDULED_TIME_EXPIRED'
      using errcode = '22023';
  end if;

  IF request_row.vehicle_category_code='comfort' THEN RAISE EXCEPTION 'COMFORT_CLIENT_VERSION_REQUIRED' USING ERRCODE='22023'; END IF;
  if job_row.status <> 'requested' then
    raise exception 'JOB_NOT_REQUESTED'
      using errcode = '22023';
  end if;

  if not app_private.marketplace_job_transition_allowed(
    'requested',
    'published',
    'customer'
  ) then
    raise exception 'INVALID_JOB_TRANSITION'
      using errcode = '22023';
  end if;

  quote :=
    app_private.calculate_marketplace_customer_quote(
      pid,
      request_row.service_code,
      request_row.passenger_count,
      request_row.cargo_weight_kg,
      request_row.cargo_volume_m3,
      request_row.details
    );

  if job_row.pricing_version
    is distinct from (quote ->> 'pricing_version')
  then
    raise exception 'PRICE_QUOTE_STALE'
      using errcode = '22023';
  end if;

  minimum_value :=
    (quote ->> 'minimum_price')::numeric;

  warning_threshold :=
    (quote ->> 'low_price_warning_threshold')::numeric;

  if final_value < minimum_value then
    raise exception 'FINAL_PRICE_BELOW_MINIMUM'
      using errcode = '22023';
  end if;

  warning_required :=
    final_value < warning_threshold;

  if warning_required and not warning_ack then
    raise exception 'PRICE_WARNING_ACKNOWLEDGEMENT_REQUIRED'
      using errcode = '22023';
  end if;

  ttl_minutes :=
    (quote ->> 'publication_ttl_minutes')::integer;

  select settings.commission_rate
  into commission_rate
  from public.project_marketplace_financial_settings settings
  where settings.project_id = pid;

  if commission_rate is null then
    raise exception 'MARKETPLACE_FINANCIAL_SETTINGS_NOT_FOUND'
      using errcode = 'P0002';
  end if;

  update public.jobs
  set
    status = 'published',
    recommended_price =
      (quote ->> 'recommended_price')::numeric,
    final_price = final_value,
    currency = quote ->> 'currency',
    pricing_version = quote ->> 'pricing_version',
    pricing_breakdown = quote -> 'pricing_breakdown',
    commission_rate_snapshot = commission_rate,
    price_warning_acknowledged =
      case when warning_required then warning_ack else false end,
    published_at = now(),
    expires_at =
      now() + make_interval(mins => ttl_minutes),
    state_version = state_version + 1
  where project_id = pid
    and id = target_job_id
  returning *
  into job_row;

  insert into public.job_events(
    project_id,
    job_id,
    from_status,
    to_status,
    action,
    actor_kind,
    customer_id,
    operation_idempotency_key,
    metadata
  )
  values (
    pid,
    job_row.id,
    'requested',
    'published',
    'publish',
    'customer',
    cid,
    target_idempotency_key,
    jsonb_build_object(
      'recommended_price', job_row.recommended_price,
      'final_price', job_row.final_price,
      'currency', job_row.currency,
      'pricing_version', job_row.pricing_version,
      'price_warning_required', warning_required,
      'price_warning_acknowledged',
        job_row.price_warning_acknowledged
    )
  );

  insert into public.marketplace_customer_request_operations(
    project_id,
    customer_id,
    operation_kind,
    idempotency_key,
    payload_hash,
    job_id
  )
  values (
    pid,
    cid,
    'publish_job',
    target_idempotency_key,
    payload_digest,
    job_row.id
  );

  return query
  select
    job_row.id,
    job_row.status,
    job_row.recommended_price,
    job_row.final_price,
    minimum_value,
    warning_threshold,
    warning_required,
    job_row.price_warning_acknowledged,
    job_row.currency,
    job_row.pricing_version,
    job_row.pricing_breakdown,
    job_row.published_at,
    job_row.expires_at,
    now();
end;
$function$
;
-- Exact scoped replacement: admin_publish_marketplace_care_job
CREATE OR REPLACE FUNCTION public.admin_publish_marketplace_care_job(target_project_id uuid, target_customer_id uuid, target_idempotency_key uuid, target_service_code text, target_vehicle_category_code text, target_origin_text text, target_destination_text text, target_origin_point jsonb, target_destination_point jsonb, target_distance_km numeric, target_route_duration_seconds integer, target_expected_price numeric, target_notes text DEFAULT NULL::text, target_cargo_weight_kg numeric DEFAULT NULL::numeric, target_contact_preference text DEFAULT 'phone'::text, target_verified_route_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_actor uuid;
  v_customer public.customers%rowtype;
  v_details jsonb;
  v_payload jsonb;
  v_digest text;
  v_previous public.marketplace_admin_care_jobs%rowtype;
  v_proof public.marketplace_admin_care_verified_routes%rowtype;
  v_quote public.marketplace_admin_whatsapp_quotes%rowtype;
  v_care_v2 boolean:=false;
  v_passengers integer;
  v_token text;
  v_token_hash text;
  v_session_id uuid;
  v_create record;
  v_publish record;
  v_service text:=nullif(btrim(target_service_code),'');
  v_category text:=nullif(btrim(target_vehicle_category_code),'');
  v_origin text:=nullif(btrim(target_origin_text),'');
  v_destination text:=nullif(btrim(target_destination_text),'');
  v_notes text:=nullif(btrim(target_notes),'');
  v_origin_lat numeric;
  v_origin_lon numeric;
  v_dest_lat numeric;
  v_dest_lon numeric;
begin
  v_actor:=app_private.require_project_permission(target_project_id,'marketplace.manage');
  perform app_private.require_project_permission(target_project_id,'customers.view');
  if target_idempotency_key is null or target_customer_id is null then
    raise exception 'CARE_IDEMPOTENCY_OR_CUSTOMER_REQUIRED' using errcode='22023';
  end if;
  if not exists(select 1 from public.projects p where p.id=target_project_id and p.slug='tuktuk-control') then
    raise exception 'CARE_PROJECT_INVALID' using errcode='22023';
  end if;
  if v_service not in ('passenger','courier','cargo') or v_category is null then
    raise exception 'CARE_SERVICE_INVALID' using errcode='22023';
  end if;
  if v_origin is null or v_destination is null or char_length(v_origin)>240 or char_length(v_destination)>240 then
    raise exception 'CARE_ROUTE_TEXT_INVALID' using errcode='22023';
  end if;
  if target_contact_preference not in ('phone','whatsapp','sms') then
    raise exception 'CARE_CONTACT_PREFERENCE_INVALID' using errcode='22023';
  end if;
  if v_notes is not null and char_length(v_notes)>500 then
    raise exception 'CARE_NOTES_TOO_LONG' using errcode='22023';
  end if;
  if target_distance_km is null or target_distance_km<=0 or target_distance_km>500
    or target_route_duration_seconds is null or target_route_duration_seconds<=0 or target_route_duration_seconds>86400
    or target_expected_price is null or target_expected_price<=0 or target_expected_price>100000 then
    raise exception 'CARE_ROUTE_PRICE_INVALID' using errcode='22023';
  end if;
  if target_origin_point is null or jsonb_typeof(target_origin_point)<>'object'
    or target_destination_point is null or jsonb_typeof(target_destination_point)<>'object'
    or coalesce(target_origin_point->>'lat','') !~ '^-?[0-9]+([.][0-9]+)?$'
    or coalesce(target_origin_point->>'lon','') !~ '^-?[0-9]+([.][0-9]+)?$'
    or coalesce(target_destination_point->>'lat','') !~ '^-?[0-9]+([.][0-9]+)?$'
    or coalesce(target_destination_point->>'lon','') !~ '^-?[0-9]+([.][0-9]+)?$' then
    raise exception 'CARE_COORDINATES_INVALID' using errcode='22023';
  end if;
  v_origin_lat:=(target_origin_point->>'lat')::numeric;
  v_origin_lon:=(target_origin_point->>'lon')::numeric;
  v_dest_lat:=(target_destination_point->>'lat')::numeric;
  v_dest_lon:=(target_destination_point->>'lon')::numeric;
  if v_origin_lat not between 18 and 24.5 or v_dest_lat not between 18 and 24.5
    or v_origin_lon not between -85.5 and -73 or v_dest_lon not between -85.5 and -73
    or (v_origin_lat=v_dest_lat and v_origin_lon=v_dest_lon) then
    raise exception 'CARE_COORDINATES_OUTSIDE_CUBA' using errcode='22023';
  end if;
  if v_service='cargo' and (target_cargo_weight_kg is null or target_cargo_weight_kg<=0 or target_cargo_weight_kg>10000) then
    raise exception 'CARE_CARGO_WEIGHT_REQUIRED' using errcode='22023';
  end if;
  if target_cargo_weight_kg is not null and (target_cargo_weight_kg<0 or target_cargo_weight_kg>10000) then
    raise exception 'CARE_CARGO_WEIGHT_INVALID' using errcode='22023';
  end if;
  select * into v_customer from public.customers c
    where c.project_id=target_project_id and c.id=target_customer_id;
  if not found or exists(select 1 from public.marketplace_admin_test_customers tc
    where tc.project_id=target_project_id and tc.customer_id=target_customer_id) then
    raise exception 'CARE_CUSTOMER_NOT_FOUND' using errcode='P0002';
  end if;
  -- Pre-read only to construct the idempotency digest. The proof is locked,
  -- revalidated and matched to the accepted quote below before any creation.
  select r.care_immediate_v2,r.passenger_count into v_care_v2,v_passengers
  from public.marketplace_admin_care_verified_routes r
  where r.project_id=target_project_id and r.id=target_verified_route_id;
  v_care_v2:=coalesce(v_care_v2,false);
  IF v_category='comfort' AND (NOT v_care_v2 OR v_service IS DISTINCT FROM 'passenger') THEN
    RAISE EXCEPTION 'COMFORT_CARE_V2_REQUIRED' USING ERRCODE='22023'; END IF;
  v_passengers:=case when v_service='passenger' then coalesce(v_passengers,1) else null end;
  v_details:=jsonb_build_object(
    'estimated_distance_km',target_distance_km,
    'distance_source','provider',
    'stop_count',0,
    'route_origin',jsonb_build_object('lat',v_origin_lat,'lon',v_origin_lon),
    'route_destination',jsonb_build_object('lat',v_dest_lat,'lon',v_dest_lon),
    'route_duration_seconds',target_route_duration_seconds,
    'booking_channel','admin_customer_care',
    'contact_preference',target_contact_preference,
    'booked_by_user_id',v_actor
  );
  v_payload:=jsonb_build_object(
    'customer',target_customer_id,'service',v_service,'vehicle',v_category,
    'origin',v_origin,'destination',v_destination,
    'origin_point',target_origin_point,'destination_point',target_destination_point,
    'distance_km',target_distance_km,'duration_seconds',target_route_duration_seconds,
    'expected_price',target_expected_price,'notes',v_notes,'cargo_weight_kg',target_cargo_weight_kg,
    'contact_preference',target_contact_preference
  );
  if v_care_v2 then
    v_payload:=v_payload||jsonb_build_object('care_immediate_v2',true,'passenger_count',v_passengers);
  end if;
  v_digest:=encode(extensions.digest(convert_to(v_payload::text,'UTF8'),'sha256'),'hex');
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('care:publish:'||target_project_id::text||':'||target_idempotency_key::text,0));
  select * into v_previous from public.marketplace_admin_care_jobs c
    where c.project_id=target_project_id and c.idempotency_key=target_idempotency_key;
  if found then
    if v_previous.payload_hash<>v_digest or v_previous.actor_user_id<>v_actor then
      raise exception 'CARE_IDEMPOTENCY_REUSED' using errcode='22023';
    end if;
    return jsonb_build_object('job_id',v_previous.job_id,'customer_id',v_previous.customer_id,
      'status',(select status from public.jobs where id=v_previous.job_id and project_id=target_project_id),
      'repeated',true);
  end if;

  if target_verified_route_id is null then
    raise exception 'CARE_VERIFIED_ROUTE_REQUIRED' using errcode='42501';
  end if;
  select * into v_proof from public.marketplace_admin_care_verified_routes q
  where q.id=target_verified_route_id and q.project_id=target_project_id for update;
  if not found or v_proof.consumed_at is not null or v_proof.expires_at<=now() then
    raise exception 'CARE_VERIFIED_ROUTE_EXPIRED' using errcode='42501';
  end if;
  if v_proof.actor_user_id<>v_actor or v_proof.service_code<>v_service
    or v_proof.vehicle_category_code<>v_category
    or v_proof.origin_point<>jsonb_build_object('lat',v_origin_lat,'lon',v_origin_lon)
    or v_proof.destination_point<>jsonb_build_object('lat',v_dest_lat,'lon',v_dest_lon)
    or round(v_proof.distance_km,5)<>round(target_distance_km,5)
    or v_proof.duration_seconds<>target_route_duration_seconds
    or round(v_proof.recommended_price,2)<>round(target_expected_price,2)
    or v_proof.care_immediate_v2 is distinct from v_care_v2
    or (v_care_v2 and v_proof.passenger_count is distinct from v_passengers)
    or v_proof.cargo_weight_kg is distinct from
       (case when v_service='cargo' then target_cargo_weight_kg else null end)
  then
    raise exception 'CARE_VERIFIED_ROUTE_MISMATCH' using errcode='42501';
  end if;
  if v_care_v2 then
    perform app_private.require_care_immediate_v2_admin(target_project_id);
    select * into v_quote from public.marketplace_admin_whatsapp_quotes q
      where q.project_id=target_project_id and q.request_key=target_idempotency_key for update;
    if not found or not v_quote.care_immediate_v2 or v_quote.price_mode<>'platform'
      or not app_private.care_immediate_quote_confirmed(v_quote) or v_quote.quote_expires_at<=now()
      or v_quote.customer_id<>target_customer_id or v_quote.service_code<>v_service
      or v_quote.vehicle_category_code<>v_category or v_quote.passenger_count is distinct from v_proof.passenger_count
      or v_quote.origin_text<>v_origin or v_quote.destination_text<>v_destination
      or v_quote.origin_point<>v_proof.origin_point or v_quote.destination_point<>v_proof.destination_point
      or v_quote.notes is distinct from v_notes or v_quote.cargo_weight_kg is distinct from v_proof.cargo_weight_kg
      or round(v_quote.expected_price,2)<>round(target_expected_price,2)
      or target_contact_preference is distinct from (case when v_quote.confirmation_channel in ('phone','in_person') then 'phone' else 'whatsapp' end)
    then raise exception 'CARE_IMMEDIATE_V2_ACCEPTANCE_REQUIRED' using errcode='42501'; end if;
  end if;
  -- Credencial transitoria generada en el servidor, nunca entregada al operador.
  -- Se revoca en la misma transaccion tras reutilizar los contratos de Cliente.
  v_token:=encode(extensions.gen_random_bytes(32),'hex');
  v_token_hash:=encode(extensions.digest(convert_to(v_token,'UTF8'),'sha256'),'hex');
  insert into public.marketplace_customer_sessions(project_id,customer_id,token_hash,start_idempotency_key,expires_at)
  values(target_project_id,target_customer_id,v_token_hash,gen_random_uuid(),now()+interval '2 minutes')
  returning id into v_session_id;
  select * into v_create from public.create_marketplace_customer_request_v2(
    v_session_id,v_token,v_service,v_origin,v_destination,null::timestamptz,
    v_passengers,
    case when v_service='cargo' then target_cargo_weight_kg else null end,
    null::numeric,null::numeric,null::numeric,null::numeric,
    null::text,v_notes,v_details,v_category,gen_random_uuid());
  if not found or v_create.job_id is null then
    raise exception 'CARE_REQUEST_CREATION_FAILED';
  end if;
  if round(v_create.recommended_price,2)<>round(target_expected_price,2) then
    raise exception 'CARE_PRICE_CHANGED' using errcode='22023';
  end if;
  IF v_category='comfort' THEN
  select * into v_publish from public.publish_marketplace_customer_job_v3(
    v_session_id,v_token,v_create.job_id,target_expected_price,false,gen_random_uuid());
  ELSE
  select * into v_publish from public.publish_marketplace_customer_job_v2(
    v_session_id,v_token,v_create.job_id,target_expected_price,false,gen_random_uuid());
  END IF;
  if not found or v_publish.status<>'published' then
    raise exception 'CARE_PUBLICATION_FAILED';
  end if;
  update public.marketplace_customer_sessions set status='revoked' where id=v_session_id and project_id=target_project_id;
  if v_care_v2 then
    update public.marketplace_admin_whatsapp_quotes q set status='published',published_at=now(),job_id=v_create.job_id
      where q.project_id=target_project_id and q.id=v_quote.id;
  end if;
  insert into public.marketplace_admin_care_jobs(project_id,customer_id,job_id,actor_user_id,idempotency_key,payload_hash)
  values(target_project_id,target_customer_id,v_create.job_id,v_actor,target_idempotency_key,v_digest);
  update public.marketplace_admin_care_verified_routes set consumed_at=now() where id=target_verified_route_id;
  return jsonb_build_object('job_id',v_create.job_id,'customer_id',target_customer_id,
    'status',v_publish.status,'recommended_price',v_publish.recommended_price,
    'final_price',v_publish.final_price,'expires_at',v_publish.expires_at,
    'repeated',false);
end;
$function$

;
CREATE FUNCTION public.accept_job_v2(target_job_id uuid, target_vehicle_id text, target_idempotency_key uuid)
 RETURNS jobs
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  return app_private.accept_job_comfort_core(target_job_id,target_vehicle_id,target_idempotency_key,true);
end;
$function$;

CREATE FUNCTION public.accept_and_start_my_marketplace_job_v2(target_job_id uuid, target_vehicle_id text, target_idempotency_key uuid)
 RETURNS jobs
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    accepted_job public.jobs%rowtype;
    requested_at timestamptz;
    route_key uuid;
begin
    if auth.uid() is null then
        raise exception 'AUTHENTICATION_REQUIRED'
            using errcode = '42501';
    end if;

    if target_idempotency_key is null then
        raise exception 'IDEMPOTENCY_KEY_REQUIRED'
            using errcode = '22023';
    end if;

    accepted_job := public.accept_job_v2(
        target_job_id,
        target_vehicle_id,
        target_idempotency_key
    );

    select r.scheduled_for
      into requested_at
      from public.service_requests r
     where r.project_id = accepted_job.project_id
       and r.id = accepted_job.service_request_id;

    if not found then
        raise exception 'SERVICE_REQUEST_NOT_FOUND'
            using errcode = 'P0002';
    end if;

    if accepted_job.status = 'accepted'
       and (requested_at is null or requested_at <= now()) then

        route_key := md5(
            target_idempotency_key::text || ':start_en_route'
        )::uuid;

        accepted_job := public.advance_my_marketplace_job(
            target_job_id,
            'start_en_route',
            route_key
        );
    end if;

    return accepted_job;
end;
$function$
;

CREATE FUNCTION public.list_my_marketplace_available_jobs_with_details_v2(target_vehicle_id text, target_limit integer DEFAULT 50, target_before_created_at timestamp with time zone DEFAULT NULL::timestamp with time zone, target_before_job_id uuid DEFAULT NULL::uuid)
 RETURNS SETOF jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if auth.uid() is null then raise exception 'AUTHENTICATION_REQUIRED' using errcode='42501'; end if;
 return query select to_jsonb(a) || jsonb_build_object(
   'ride_payment_method',case when r.details->>'ride_payment_method' in ('cash','transfer') then r.details->>'ride_payment_method' else null end,
   'commercial_tier',case when r.service_code='passenger' and r.vehicle_category_code='comfort' then 'comfort' else null end,
   -- Before acceptance, remove common phone/email strings from free-text notes.
   'customer_notes',case when r.vehicle_category_code='comfort' then null else nullif(btrim(regexp_replace(regexp_replace(coalesce(r.notes,''),
       '[[:alnum:]_.+%-]+@[[:alnum:].-]+\.[[:alpha:]]{2,}', '[contacto reservado]', 'gi'),
       '(\+?[0-9][0-9 ().-]{6,}[0-9])', '[contacto reservado]', 'g')),'') end,
   'load_help',case when r.details->'load_help'='true'::jsonb then true else false end,
   'unload_help',case when r.details->'unload_help'='true'::jsonb then true else false end,
   'urgent',case when r.details->'urgent'='true'::jsonb then true else false end,
   'stop_count',case when r.details->>'stop_count' ~ '^[0-9]{1,3}$' then (r.details->>'stop_count')::integer end
 )
 from app_private.list_my_marketplace_available_jobs_comfort_core(
   target_vehicle_id,target_limit,target_before_created_at,target_before_job_id,true
 ) a
 join public.jobs j on j.id=a.job_id
 join public.service_requests r on r.id=j.service_request_id and r.project_id=j.project_id
 order by a.created_at desc,a.job_id desc;
end $function$
;

REVOKE ALL ON FUNCTION app_private.list_my_marketplace_available_jobs_comfort_core(text,integer,timestamptz,uuid,boolean),
 app_private.accept_job_comfort_core(uuid,text,uuid,boolean) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.list_my_marketplace_available_jobs_with_details_v2(text,integer,timestamptz,uuid),
 public.accept_job_v2(uuid,text,uuid),
 public.accept_and_start_my_marketplace_job_v2(uuid,text,uuid)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.list_my_marketplace_available_jobs_with_details_v2(text,integer,timestamptz,uuid),
 public.accept_job_v2(uuid,text,uuid),
 public.accept_and_start_my_marketplace_job_v2(uuid,text,uuid)
 TO authenticated;
-- Generic pricing writers leave the dedicated Confort tier intact.
CREATE OR REPLACE FUNCTION public.admin_apply_marketplace_global_adjustment(target_project_id uuid, target_scope text, target_reduction_percent integer, expected_fingerprint text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  actor uuid;
  batch_id uuid := gen_random_uuid();
  current_row public.marketplace_pricing_tariffs%rowtype;
  new_id uuid;
  effective_at timestamptz;
  snapshot jsonb;
  affected integer := 0;
begin
  actor := app_private.require_project_permission(target_project_id,'marketplace.pricing.manage');
  if target_scope not in ('all','passenger','cargo','courier') or target_scope is null
     or target_reduction_percent is null or target_reduction_percent < 1 or target_reduction_percent > 40
     or (target_reduction_percent % 5) <> 0
     or expected_fingerprint is null or expected_fingerprint !~ '^[0-9a-f]{32}$' then
    raise exception 'GLOBAL_PRICING_INVALID_INPUT' using errcode='22023';
  end if;

  -- Bloqueo breve de escritura de tarifas, sin bloquear las lecturas de cotizaciones.
  perform pg_catalog.set_config('lock_timeout','5000',true);
  lock table public.marketplace_pricing_tariffs in share row exclusive mode;
  snapshot := app_private.marketplace_global_pricing_snapshot(target_project_id,target_scope);
  if (snapshot->>'count')::integer = 0 then
    raise exception 'GLOBAL_PRICING_NO_ACTIVE_TARIFFS' using errcode='P0002';
  end if;
  if snapshot->>'fingerprint' is distinct from expected_fingerprint then
    raise exception 'GLOBAL_PRICING_STALE_PREVIEW' using errcode='40001';
  end if;

  effective_at := clock_timestamp();
  for current_row in
    select * from public.marketplace_pricing_tariffs t
    where t.project_id=target_project_id and t.status='active'
      AND (t.vehicle_category_code IS DISTINCT FROM 'comfort' OR NOT EXISTS(SELECT 1 FROM public.projects p WHERE p.id=target_project_id AND p.slug='tuktuk-control'))
      and t.effective_from<=clock_timestamp() and (t.effective_to is null or t.effective_to>clock_timestamp())
      and t.service_code in ('passenger','cargo','courier')
      and (target_scope='all' or t.service_code=target_scope)
    order by t.service_code,t.vehicle_category_code for update
  loop
    if current_row.base_price_usd is null or current_row.minimum_price_usd is null
       or current_row.per_km_price_usd is null or current_row.per_extra_passenger_price_usd is null
       or current_row.per_stop_price_usd is null then
      raise exception 'GLOBAL_PRICING_TARIFF_INCOMPLETE' using errcode='22023';
    end if;
    update public.marketplace_pricing_tariffs
      set status='retired',effective_to=effective_at,
          updated_at=effective_at,updated_by=actor
    where id=current_row.id;

    insert into public.marketplace_pricing_tariffs(
      project_id,service_code,vehicle_category_code,version,status,currency,
      base_price_usd,minimum_price_usd,per_km_price_usd,
      per_extra_passenger_price_usd,per_stop_price_usd,
      effective_from,effective_to,metadata,created_by,updated_by
    ) values (
      target_project_id,current_row.service_code,current_row.vehicle_category_code,
      'global-'||batch_id::text,'active','USD',
      round(current_row.base_price_usd*(100-target_reduction_percent)/100,6),
      round(current_row.minimum_price_usd*(100-target_reduction_percent)/100,6),
      round(current_row.per_km_price_usd*(100-target_reduction_percent)/100,6),
      round(current_row.per_extra_passenger_price_usd*(100-target_reduction_percent)/100,6),
      round(current_row.per_stop_price_usd*(100-target_reduction_percent)/100,6),
      effective_at,null,
      coalesce(current_row.metadata,'{}'::jsonb) || jsonb_build_object(
        'global_batch_id',batch_id::text,'global_action','apply',
        'global_previous_tariff_id',current_row.id::text,
        'global_reduction_percent',target_reduction_percent),
      actor,actor
    ) returning id into new_id;
    affected := affected + 1;
  end loop;
  if affected <> (snapshot->>'count')::integer then
    raise exception 'GLOBAL_PRICING_COUNT_MISMATCH' using errcode='40001';
  end if;
  insert into public.audit_events(project_id,actor_id,action,entity_type,entity_id,metadata)
  values(target_project_id,actor,'marketplace_global_apply','marketplace_pricing_batch',batch_id::text,
    jsonb_build_object('scope',target_scope,'reduction_percent',target_reduction_percent,
      'count',affected,'fingerprint_before',expected_fingerprint));
  return jsonb_build_object('batch_id',batch_id,'count',affected,'action','apply');
end;
$function$
;

CREATE OR REPLACE FUNCTION public.admin_publish_marketplace_pricing_adjustment(target_project_id uuid, target_code text, target_adjustment_value numeric, target_enabled boolean)
 RETURNS marketplace_pricing_adjustments
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid; previous public.marketplace_pricing_adjustments%rowtype; result public.marketplace_pricing_adjustments%rowtype; effective_at timestamptz;
begin
  actor := app_private.require_project_permission(target_project_id, 'marketplace.pricing.manage');
  if target_adjustment_value is null or target_adjustment_value < 0 then raise exception 'INVALID_USD_ADJUSTMENT_VALUE' using errcode='22023'; end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('smart-pricing-adjustment:' || target_project_id::text || ':' || target_code, 0));
  select * into previous from public.marketplace_pricing_adjustments where project_id=target_project_id and code=target_code order by version desc limit 1 for update;
  if not found then raise exception 'MARKETPLACE_PRICING_ADJUSTMENT_NOT_FOUND' using errcode='P0002'; end if;
  IF (previous.code LIKE 'comfort_initial_%' OR 'comfort'=ANY(previous.vehicle_category_codes)) AND EXISTS(SELECT 1 FROM public.projects p WHERE p.id=target_project_id AND p.slug='tuktuk-control') THEN RAISE EXCEPTION 'COMFORT_DEDICATED_PRICING_REQUIRED' USING ERRCODE='22023'; END IF;
  effective_at := now();
  update public.marketplace_pricing_adjustments set status='retired',effective_to=effective_at,updated_by=actor,updated_at=effective_at where project_id=target_project_id and code=target_code and status='active' and effective_from<=effective_at and (effective_to is null or effective_to>effective_at);
  insert into public.marketplace_pricing_adjustments(project_id,code,version,name,rule_kind,status,service_code,vehicle_category_codes,adjustment_type,adjustment_value,priority,stack_group,weekdays,local_time_start,local_time_end,effective_from,effective_to,condition_config,created_by,updated_by)
  values(target_project_id,previous.code,previous.version+1,previous.name,previous.rule_kind,case when target_enabled then 'active' else 'retired' end,previous.service_code,previous.vehicle_category_codes,previous.adjustment_type,target_adjustment_value,previous.priority,previous.stack_group,previous.weekdays,previous.local_time_start,previous.local_time_end,effective_at,null,previous.condition_config,actor,actor) returning * into result;
  return result;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.admin_publish_marketplace_pricing_tariff(target_project_id uuid, target_service_code text, target_vehicle_category_code text, target_base_price_usd numeric, target_minimum_price_usd numeric, target_per_km_price_usd numeric, target_per_extra_passenger_price_usd numeric, target_per_stop_price_usd numeric)
 RETURNS marketplace_pricing_tariffs
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  actor uuid;
  previous public.marketplace_pricing_tariffs%rowtype;
  result public.marketplace_pricing_tariffs%rowtype;
  effective_at timestamptz;
  next_version text;
  normalized_extra_passenger numeric;
begin
  actor := app_private.require_project_permission(target_project_id, 'marketplace.pricing.manage');
  IF target_vehicle_category_code='comfort' AND EXISTS(SELECT 1 FROM public.projects p WHERE p.id=target_project_id AND p.slug='tuktuk-control') THEN RAISE EXCEPTION 'COMFORT_DEDICATED_PRICING_REQUIRED' USING ERRCODE='22023'; END IF;

  if target_service_code not in ('passenger','cargo','courier') then
    raise exception 'MARKETPLACE_PRICING_SERVICE_UNSUPPORTED' using errcode='22023';
  end if;

  normalized_extra_passenger :=
    case when target_service_code='passenger'
      then target_per_extra_passenger_price_usd
      else 0
    end;

  if target_base_price_usd is null
     or target_minimum_price_usd is null
     or target_per_km_price_usd is null
     or normalized_extra_passenger is null
     or target_per_stop_price_usd is null
     or target_base_price_usd < 0
     or target_minimum_price_usd < 0
     or target_per_km_price_usd < 0
     or normalized_extra_passenger < 0
     or target_per_stop_price_usd < 0 then
    raise exception 'INVALID_USD_TARIFF_AMOUNT' using errcode='22023';
  end if;

  if not exists(
    select 1
    from public.service_types
    where project_id=target_project_id
      and code=target_service_code
      and active
  ) then
    raise exception 'MARKETPLACE_SERVICE_NOT_FOUND' using errcode='P0002';
  end if;

  if not exists(
    select 1
    from public.vehicle_categories
    where project_id=target_project_id
      and code=target_vehicle_category_code
      and active
  ) then
    raise exception 'VEHICLE_CATEGORY_NOT_FOUND' using errcode='P0002';
  end if;

  if target_service_code='passenger'
     and target_vehicle_category_code not in ('motorcycle','bicitaxi','tricycle','light_car') then
    raise exception 'PASSENGER_VEHICLE_CATEGORY_INVALID' using errcode='22023';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(
      'smart-pricing-tariff:'||target_project_id::text||':'||target_service_code||':'||target_vehicle_category_code,
      0
    )
  );

  effective_at := now();

  select * into previous
  from public.marketplace_pricing_tariffs
  where project_id=target_project_id
    and service_code=target_service_code
    and vehicle_category_code=target_vehicle_category_code
    and status='active'
    and effective_from<=effective_at
    and (effective_to is null or effective_to>effective_at)
  order by effective_from desc,created_at desc
  limit 1
  for update;

  if found then
    update public.marketplace_pricing_tariffs
    set status='retired',
        effective_to=effective_at,
        updated_by=actor,
        updated_at=effective_at
    where id=previous.id;
  end if;

  next_version := 'admin-' || to_char(effective_at at time zone 'UTC', 'YYYYMMDDHH24MISSUS');

  insert into public.marketplace_pricing_tariffs(
    project_id,service_code,vehicle_category_code,version,status,currency,
    base_price_usd,minimum_price_usd,per_km_price_usd,
    per_extra_passenger_price_usd,per_stop_price_usd,
    effective_from,effective_to,metadata,created_by,updated_by
  )
  values(
    target_project_id,target_service_code,target_vehicle_category_code,
    next_version,'active','USD',
    target_base_price_usd,target_minimum_price_usd,target_per_km_price_usd,
    normalized_extra_passenger,target_per_stop_price_usd,
    effective_at,null,
    coalesce(previous.metadata,'{}'::jsonb)||jsonb_build_object('admin_origin','vrixora_admin'),
    actor,actor
  )
  returning * into result;

  return result;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.admin_revert_marketplace_global_adjustment(target_project_id uuid, target_batch_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  actor uuid;
  summary_event public.audit_events%rowtype;
  adjustment public.marketplace_pricing_tariffs%rowtype;
  original public.marketplace_pricing_tariffs%rowtype;
  current_id uuid;
  affected integer := 0;
  effective_at timestamptz;
begin
  actor := app_private.require_project_permission(target_project_id,'marketplace.pricing.manage');
  if target_batch_id is null then
    raise exception 'GLOBAL_PRICING_INVALID_BATCH' using errcode='22023';
  end if;
  perform pg_catalog.set_config('lock_timeout','5000',true);
  lock table public.marketplace_pricing_tariffs in share row exclusive mode;
  select * into summary_event from public.audit_events
    where project_id=target_project_id and entity_type='marketplace_pricing_batch'
      and entity_id=target_batch_id::text and action='marketplace_global_apply'
    order by id desc limit 1;
  if not found then raise exception 'GLOBAL_PRICING_BATCH_NOT_FOUND' using errcode='P0002'; end if;
  if exists(select 1 from public.audit_events
    where project_id=target_project_id and entity_type='marketplace_pricing_batch'
      and entity_id=target_batch_id::text and action='marketplace_global_revert') then
    raise exception 'GLOBAL_PRICING_ALREADY_REVERTED' using errcode='22023';
  end if;
  effective_at := clock_timestamp();
  for adjustment in
    select * from public.marketplace_pricing_tariffs t
    where t.project_id=target_project_id and t.metadata->>'global_batch_id'=target_batch_id::text
      AND (t.vehicle_category_code IS DISTINCT FROM 'comfort' OR NOT EXISTS(SELECT 1 FROM public.projects p WHERE p.id=target_project_id AND p.slug='tuktuk-control'))
      and t.metadata->>'global_action'='apply'
      and t.version='global-'||target_batch_id::text
    order by t.service_code,t.vehicle_category_code
  loop
    select t.id into current_id from public.marketplace_pricing_tariffs t
    where t.project_id=target_project_id and t.service_code=adjustment.service_code
      and t.vehicle_category_code=adjustment.vehicle_category_code
      and t.status='active' and t.effective_from<=now()
      and (t.effective_to is null or t.effective_to>now())
    order by t.effective_from desc limit 1 for update;
    if current_id is distinct from adjustment.id then
      raise exception 'GLOBAL_PRICING_REVERT_CONFLICT' using errcode='40001';
    end if;
    select * into original from public.marketplace_pricing_tariffs
      where id=(adjustment.metadata->>'global_previous_tariff_id')::uuid
        and project_id=target_project_id and service_code=adjustment.service_code
        and vehicle_category_code=adjustment.vehicle_category_code;
    if not found then
      raise exception 'GLOBAL_PRICING_ORIGINAL_NOT_FOUND' using errcode='P0002';
    end if;
    update public.marketplace_pricing_tariffs
      set status='retired',effective_to=effective_at,
          updated_at=effective_at,updated_by=actor
    where id=adjustment.id;
    insert into public.marketplace_pricing_tariffs(
      project_id,service_code,vehicle_category_code,version,status,currency,
      base_price_usd,minimum_price_usd,per_km_price_usd,
      per_extra_passenger_price_usd,per_stop_price_usd,
      effective_from,effective_to,metadata,created_by,updated_by
    ) values (
      target_project_id,original.service_code,original.vehicle_category_code,
      'revert-'||target_batch_id::text,'active','USD',
      original.base_price_usd,original.minimum_price_usd,original.per_km_price_usd,
      original.per_extra_passenger_price_usd,original.per_stop_price_usd,
      effective_at,null,
      coalesce(original.metadata,'{}'::jsonb) - 'global_batch_id' - 'global_action'
        - 'global_previous_tariff_id' - 'global_reduction_percent'
        || jsonb_build_object('global_reversal_of',target_batch_id::text),
      actor,actor
    );
    affected := affected+1;
  end loop;
  if affected=0 or affected<>(summary_event.metadata->>'count')::integer then
    raise exception 'GLOBAL_PRICING_REVERT_COUNT_MISMATCH' using errcode='40001';
  end if;
  insert into public.audit_events(project_id,actor_id,action,entity_type,entity_id,metadata)
  values(target_project_id,actor,'marketplace_global_revert','marketplace_pricing_batch',target_batch_id::text,
    jsonb_build_object('count',affected,'applied_event_id',summary_event.id));
  return jsonb_build_object('batch_id',target_batch_id,'count',affected,'action','revert');
end;
$function$
;

-- Fail the transaction if the runtime is not dark, the protected catalog
-- changed prematurely, or an opt-in mutation became available to the wrong role.
DO $dark_postflight$
DECLARE p uuid;
BEGIN
 SELECT id INTO STRICT p FROM public.projects WHERE slug='tuktuk-control';
 IF app_private.marketplace_comfort_runtime_certified() IS DISTINCT FROM false
    OR app_private.marketplace_comfort_enabled(p)
    OR NOT EXISTS(SELECT 1 FROM app_private.marketplace_comfort_runtime_policy q WHERE q.project_id=p AND NOT q.enabled)
    OR EXISTS(SELECT 1 FROM public.vehicle_categories c WHERE c.project_id=p AND c.code='comfort' AND c.active)
    OR EXISTS(SELECT 1 FROM public.marketplace_pricing_tariffs t WHERE t.project_id=p AND t.vehicle_category_code='comfort')
    OR EXISTS(SELECT 1 FROM public.list_marketplace_published_modalities('tuktuk-control') WHERE vehicle_category_code='comfort')
    OR EXISTS(SELECT 1 FROM public.list_marketplace_published_modalities_v2('tuktuk-control') WHERE vehicle_category_code='comfort')
 THEN RAISE EXCEPTION 'COMFORT_POSTFLIGHT_NOT_DARK'; END IF;
 IF has_function_privilege('anon','public.publish_marketplace_customer_job_v3(uuid,text,uuid,numeric,boolean,uuid)','EXECUTE')
    OR has_function_privilege('authenticated','public.publish_marketplace_customer_job_v3(uuid,text,uuid,numeric,boolean,uuid)','EXECUTE')
    OR NOT has_function_privilege('service_role','public.publish_marketplace_customer_job_v3(uuid,text,uuid,numeric,boolean,uuid)','EXECUTE')
    OR has_function_privilege('anon','public.accept_and_start_my_marketplace_job_v2(uuid,text,uuid)','EXECUTE')
    OR has_function_privilege('service_role','public.accept_and_start_my_marketplace_job_v2(uuid,text,uuid)','EXECUTE')
    OR NOT has_function_privilege('authenticated','public.accept_and_start_my_marketplace_job_v2(uuid,text,uuid)','EXECUTE')
    OR has_function_privilege('anon','public.list_my_marketplace_available_jobs_with_details_v2(text,integer,timestamptz,uuid)','EXECUTE')
    OR NOT has_function_privilege('authenticated','public.list_my_marketplace_available_jobs_with_details_v2(text,integer,timestamptz,uuid)','EXECUTE')
    OR has_function_privilege('service_role','public.list_my_marketplace_available_jobs_with_details_v2(text,integer,timestamptz,uuid)','EXECUTE')
 THEN RAISE EXCEPTION 'COMFORT_POSTFLIGHT_ACL_DRIFT'; END IF;
 IF EXISTS(SELECT 1 FROM pg_class c WHERE c.oid IN ('app_private.marketplace_comfort_runtime_policy'::regclass,'app_private.marketplace_comfort_runtime_events'::regclass) AND NOT c.relrowsecurity)
    OR EXISTS(SELECT 1 FROM (VALUES ('anon'),('authenticated'),('service_role')) AS r(role_name)
       CROSS JOIN (VALUES ('app_private.marketplace_comfort_runtime_policy'::regclass),('app_private.marketplace_comfort_runtime_events'::regclass)) AS t(rel)
       CROSS JOIN (VALUES ('SELECT'),('INSERT'),('UPDATE'),('DELETE')) AS op(privilege)
       WHERE has_table_privilege(r.role_name,t.rel,op.privilege))
 THEN RAISE EXCEPTION 'COMFORT_POSTFLIGHT_PRIVATE_TABLES'; END IF;
END;
$dark_postflight$;

COMMIT;
