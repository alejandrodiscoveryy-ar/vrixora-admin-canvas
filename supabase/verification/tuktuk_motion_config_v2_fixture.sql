\set ON_ERROR_STOP on
\ir tuktuk_runtime_config_v1_fixture.sql
\ir ../../docs/security/tuktuk-motion-config-v2-candidate.sql
DO $$
BEGIN
 IF has_table_privilege('anon','app_private.tuktuk_motion_config_versions_v2','SELECT')
 OR has_table_privilege('authenticated','app_private.tuktuk_motion_config_versions_v2','INSERT')
 OR has_function_privilege('anon','public.admin_set_tuktuk_motion_config_v2(uuid,text,bigint,jsonb)','EXECUTE')
 OR NOT has_function_privilege('anon','public.get_tuktuk_runtime_bundle_v2(text)','EXECUTE') THEN
   RAISE EXCEPTION 'invalid privileges';
 END IF;
END;
$$;
SET ROLE anon;
DO $$
DECLARE b jsonb:=public.get_tuktuk_runtime_bundle_v2('conductor');
BEGIN
 IF b->>'schema_version'<>'2' OR b->'runtime'->>'schema_version'<>'1'
 OR b->'motion'->>'schema_version'<>'2'
 OR b->'motion'->'values'->>'active_heartbeat_seconds'<>'30'
 OR b->'runtime'->>'revision'<>'2'
 OR b->'motion'->>'revision'<>'0' THEN
 RAISE EXCEPTION 'invalid bundle'; END IF;
END;
$$;
RESET ROLE;
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000098',false);
DO $$
BEGIN
 BEGIN
  PERFORM public.admin_set_tuktuk_motion_config_v2('00000000-0000-0000-0000-000000000001','conductor',0,public.get_tuktuk_motion_config_v2('conductor')->'values');
  RAISE EXCEPTION 'nonadmin accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END;
$$;
SELECT set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000099',false);
DO $$
DECLARE pid uuid:='00000000-0000-0000-0000-000000000001';
 defaults jsonb:=public.get_tuktuk_motion_config_v2('conductor')->'values';
 baseline jsonb:=public.get_tuktuk_runtime_config_v1('conductor');
 candidate jsonb:=defaults || '{"available_heartbeat_seconds":150}'::jsonb;
 bad jsonb; c jsonb;
BEGIN
 FOREACH bad IN ARRAY ARRAY[
 defaults || '{"active_heartbeat_seconds":31}',
 defaults || '{"active_sample_seconds":16}',
 defaults || '{"active_distance_meters":16}',
 defaults || '{"offer_recovery_seconds":31}',
 defaults || '{"available_heartbeat_seconds":151}',
 defaults || '{"presence_heartbeat_seconds":181}',
 defaults || '{"arrival_radius_meters":200}',
 defaults - 'active_sample_seconds'
 ] LOOP
  BEGIN
   PERFORM public.admin_set_tuktuk_motion_config_v2(pid,'conductor',0,bad);
   RAISE EXCEPTION 'unsafe value accepted';
  EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 END LOOP;
 c:=public.admin_set_tuktuk_motion_config_v2(pid,'conductor',0,candidate);
 IF c->>'revision'<>'1' OR c->'values' IS DISTINCT FROM candidate THEN RAISE EXCEPTION 'save mismatch'; END IF;
 IF public.get_tuktuk_runtime_config_v1('conductor') IS DISTINCT FROM baseline
 OR public.get_tuktuk_motion_config_v2('cliente')->>'revision'<>'0' THEN RAISE EXCEPTION 'scope leaked'; END IF;
 BEGIN
  PERFORM public.admin_set_tuktuk_motion_config_v2(pid,'conductor',0,candidate);
  RAISE EXCEPTION 'stale revision accepted';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 c:=public.admin_restore_tuktuk_motion_config_v2(pid,'conductor',1,0);
 IF c->>'revision'<>'2' OR c->'values' IS DISTINCT FROM defaults THEN RAISE EXCEPTION 'restore mismatch'; END IF;
 BEGIN
  PERFORM public.admin_set_tuktuk_motion_config_v2(pid,'cliente',0,'{"tracking_poll_seconds":11}');
  RAISE EXCEPTION 'slow tracking accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
END;
$$;
RESET ROLE;
SELECT 'MOTION_CONFIG_V2_DISPOSABLE_PASS' AS result;
