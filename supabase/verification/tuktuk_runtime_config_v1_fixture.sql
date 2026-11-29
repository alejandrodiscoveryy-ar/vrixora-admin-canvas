\set ON_ERROR_STOP on
CREATE ROLE anon;
CREATE ROLE authenticated;
CREATE ROLE service_role;
CREATE SCHEMA auth;
CREATE SCHEMA app_private;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$
 SELECT nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
$$;
CREATE TABLE public.projects(id uuid PRIMARY KEY,slug text UNIQUE,status text);
INSERT INTO public.projects VALUES
 ('00000000-0000-0000-0000-000000000001','tuktuk-control','active'),
 ('00000000-0000-0000-0000-000000000002','other','active');
-- Isolated permission fixture; real production helper is reused by candidate.
CREATE FUNCTION app_private.require_project_permission(uuid,text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
 IF auth.uid() IS DISTINCT FROM '00000000-0000-0000-0000-000000000099'::uuid OR $2 <> 'settings.manage' THEN
  RAISE EXCEPTION 'DENIED' USING ERRCODE='42501';
 END IF;
END;
$$;
\ir ../../docs/security/tuktuk-runtime-config-v1-candidate.sql
DO $$
BEGIN
 IF has_table_privilege('anon','app_private.tuktuk_runtime_config_versions_v1','SELECT')
 OR has_table_privilege('authenticated','app_private.tuktuk_runtime_config_versions_v1','INSERT')
 OR has_function_privilege('anon','public.admin_set_tuktuk_runtime_config_v1(uuid,text,bigint,jsonb)','EXECUTE')
 OR NOT has_function_privilege('anon','public.get_tuktuk_runtime_config_v1(text)','EXECUTE') THEN
  RAISE EXCEPTION 'incorrect privilege grants';
 END IF;
END;
$$;
SET ROLE anon;
DO $$
DECLARE c jsonb := public.get_tuktuk_runtime_config_v1('conductor');
BEGIN
 IF c->>'revision' <> '0' OR c->'values'->>'sync_interval_seconds' <> '1800' OR c ? 'changed_by' THEN RAISE EXCEPTION 'invalid defaults/public shape'; END IF;
 BEGIN
  PERFORM public.get_tuktuk_runtime_config_v1('unknown');
  RAISE EXCEPTION 'unknown app accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
END;
$$;
RESET ROLE;
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000098',false);
DO $$
BEGIN
 BEGIN
  PERFORM public.admin_set_tuktuk_runtime_config_v1('00000000-0000-0000-0000-000000000001','conductor',0,public.get_tuktuk_runtime_config_v1('conductor')->'values');
  RAISE EXCEPTION 'nonadmin write allowed';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END;
$$;
SELECT set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000099',false);
DO $$
DECLARE pid uuid:='00000000-0000-0000-0000-000000000001';
  defaults jsonb:=public.get_tuktuk_runtime_config_v1('conductor')->'values';
  candidate jsonb:=defaults || '{"sync_interval_seconds":2700}'::jsonb;
  bad jsonb; c jsonb; history jsonb;
BEGIN
 FOREACH bad IN ARRAY ARRAY[defaults - 'sync_interval_seconds',defaults || '{"unknown":1}',defaults || '{"sync_interval_seconds":1}',defaults || '{"sync_interval_seconds":3601}',defaults || '{"sync_interval_seconds":1800.5}',defaults || '{"sync_interval_seconds":"1800"}',defaults || '{"sync_interval_seconds":null}','null'::jsonb] LOOP
  BEGIN
   PERFORM public.admin_set_tuktuk_runtime_config_v1(pid,'conductor',0,bad);
   RAISE EXCEPTION 'invalid configuration accepted';
  EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 END LOOP;
 BEGIN
  PERFORM public.admin_set_tuktuk_runtime_config_v1('00000000-0000-0000-0000-000000000002','conductor',0,candidate);
  RAISE EXCEPTION 'wrong project accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 c:=public.admin_set_tuktuk_runtime_config_v1(pid,'conductor',0,candidate);
 IF c->>'revision'<>'1' OR c->'values' IS DISTINCT FROM candidate THEN RAISE EXCEPTION 'save mismatch'; END IF;
 IF public.get_tuktuk_runtime_config_v1('cliente')->>'revision'<>'0' THEN RAISE EXCEPTION 'client scope leaked'; END IF;
 BEGIN
  PERFORM public.admin_set_tuktuk_runtime_config_v1(pid,'conductor',0,candidate);
  RAISE EXCEPTION 'stale revision accepted';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 c:=public.admin_restore_tuktuk_runtime_config_v1(pid,'conductor',1,0);
 IF c->>'revision'<>'2' OR c->'values' IS DISTINCT FROM defaults THEN RAISE EXCEPTION 'restore mismatch'; END IF;
 history:=public.admin_get_tuktuk_runtime_history_v1(pid,'conductor');
 IF jsonb_array_length(history->'history')<>2 THEN RAISE EXCEPTION 'history not preserved'; END IF;
END;
$$;
RESET ROLE;
SELECT 'RUNTIME_CONFIG_V1_DISPOSABLE_PASS' AS result;
