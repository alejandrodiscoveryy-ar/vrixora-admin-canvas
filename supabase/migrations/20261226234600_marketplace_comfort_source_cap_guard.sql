-- Correct the source guard to the verified existing project cap (40%).
-- Temporal rule metadata remains 35%; no commercial amount or setting changes.
BEGIN;
SET LOCAL lock_timeout='3s';
SET LOCAL statement_timeout='60s';
DO $comfort_source_cap_guard$
DECLARE
 original text;
 patched text;
 pid uuid;
 needle constant text := 's.max_dynamic_adjustment_ratio=.35';
 replacement constant text := 's.max_dynamic_adjustment_ratio=.40';
BEGIN
 SELECT id INTO STRICT pid FROM public.projects WHERE slug='tuktuk-control';
 IF md5(pg_get_functiondef('app_private.marketplace_comfort_runtime_certified()'::regprocedure)) IS DISTINCT FROM '890640405920ddc1aed9139ae54c3844'
  OR app_private.marketplace_comfort_runtime_certified() IS DISTINCT FROM true
  OR NOT EXISTS(SELECT 1 FROM app_private.marketplace_comfort_runtime_policy q WHERE q.project_id=pid AND NOT q.enabled)
  OR EXISTS(SELECT 1 FROM public.marketplace_pricing_tariffs t WHERE t.project_id=pid AND t.vehicle_category_code='comfort')
  OR NOT EXISTS(SELECT 1 FROM public.project_marketplace_pricing_settings s WHERE s.project_id=pid AND s.max_dynamic_adjustment_ratio=.40)
 THEN RAISE EXCEPTION 'COMFORT_CAP_GUARD_PREFLIGHT_DRIFT'; END IF;
 SELECT pg_get_functiondef('app_private.marketplace_comfort_initial_adjustments(uuid,uuid,timestamptz)'::regprocedure) INTO original;
 IF md5(original) IS DISTINCT FROM '9df6405f3b1890395e06067da269c82d'
  OR length(original)-length(replace(original,needle,'')) IS DISTINCT FROM length(needle)
 THEN RAISE EXCEPTION 'COMFORT_CAP_GUARD_SOURCE_DRIFT'; END IF;
 patched:=replace(original,needle,replacement);
 IF md5(patched) IS DISTINCT FROM '76caf6ee4219c75f38164e9c324d58bb'
 THEN RAISE EXCEPTION 'COMFORT_CAP_GUARD_PATCH_DRIFT'; END IF;
 EXECUTE patched;
 IF md5(pg_get_functiondef('app_private.marketplace_comfort_initial_adjustments(uuid,uuid,timestamptz)'::regprocedure)) IS DISTINCT FROM '76caf6ee4219c75f38164e9c324d58bb'
  OR (SELECT md5(prosrc) FROM pg_proc WHERE oid='app_private.marketplace_comfort_initial_adjustments(uuid,uuid,timestamptz)'::regprocedure) IS DISTINCT FROM 'd5048c2900276983fad55a4c7ac44205'
  OR has_function_privilege('anon','app_private.marketplace_comfort_initial_adjustments(uuid,uuid,timestamptz)','EXECUTE')
  OR has_function_privilege('authenticated','app_private.marketplace_comfort_initial_adjustments(uuid,uuid,timestamptz)','EXECUTE')
  OR has_function_privilege('service_role','app_private.marketplace_comfort_initial_adjustments(uuid,uuid,timestamptz)','EXECUTE')
  OR app_private.marketplace_comfort_enabled(pid)
 THEN RAISE EXCEPTION 'COMFORT_CAP_GUARD_POSTFLIGHT_FAILED'; END IF;
END;
$comfort_source_cap_guard$;
COMMIT;
