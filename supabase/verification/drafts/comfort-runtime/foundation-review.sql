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
