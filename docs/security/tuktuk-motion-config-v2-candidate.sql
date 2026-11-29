-- Motion config V2 candidate. Isolated testing only; no production changes.
-- Runtime settings are public, non-sensitive, and never authoritative for authorization or money.
CREATE TABLE app_private.tuktuk_motion_config_versions_v2 (
  project_id uuid NOT NULL REFERENCES public.projects(id) ON DELETE CASCADE,
  app text NOT NULL CHECK (app IN ('conductor','cliente')),
  revision bigint NOT NULL CHECK (revision > 0),
  config jsonb NOT NULL CHECK (jsonb_typeof(config) = 'object'),
  changed_at timestamptz NOT NULL DEFAULT now(),
  changed_by uuid NOT NULL,
  PRIMARY KEY(project_id, app, revision)
);
ALTER TABLE app_private.tuktuk_motion_config_versions_v2 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON app_private.tuktuk_motion_config_versions_v2 FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION app_private.tuktuk_motion_policy_v2(target_app text)
RETURNS jsonb LANGUAGE plpgsql IMMUTABLE SET search_path TO ''
AS $$
BEGIN
  CASE target_app
    WHEN 'conductor' THEN RETURN '{"available_sample_seconds":{"default":120,"min":90,"max":150},"available_stream_seconds":{"default":60,"min":45,"max":75},"available_heartbeat_seconds":{"default":120,"min":90,"max":150},"available_distance_meters":{"default":75,"min":50,"max":100},"active_sample_seconds":{"default":15,"min":10,"max":15},"active_heartbeat_seconds":{"default":30,"min":20,"max":30},"active_distance_meters":{"default":15,"min":10,"max":15},"offer_recovery_seconds":{"default":30,"min":15,"max":30},"presence_heartbeat_seconds":{"default":120,"min":90,"max":180}}'::jsonb;
    WHEN 'cliente' THEN RETURN '{"tracking_poll_seconds":{"default":10,"min":5,"max":10}}'::jsonb;
    ELSE RAISE EXCEPTION 'RUNTIME_APP_INVALID' USING ERRCODE='22023';
  END CASE;
END;
$$;

CREATE FUNCTION app_private.tuktuk_motion_defaults_v2(target_app text)
RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path TO ''
AS $$
  SELECT jsonb_object_agg(key, value->'default')
  FROM jsonb_each(app_private.tuktuk_motion_policy_v2(target_app));
$$;

CREATE FUNCTION app_private.tuktuk_motion_validate_v2(target_app text, target_config jsonb)
RETURNS void LANGUAGE plpgsql IMMUTABLE SET search_path TO ''
AS $$
DECLARE policy jsonb := app_private.tuktuk_motion_policy_v2(target_app);
        param record;
        n numeric;
BEGIN
  IF jsonb_typeof(target_config) IS DISTINCT FROM 'object' THEN
    RAISE EXCEPTION 'RUNTIME_CONFIG_INVALID' USING ERRCODE='22023';
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_object_keys(target_config) k WHERE NOT (policy ? k))
    OR EXISTS (SELECT 1 FROM jsonb_object_keys(policy) k WHERE NOT (target_config ? k)) THEN
    RAISE EXCEPTION 'RUNTIME_CONFIG_KEYS_INVALID' USING ERRCODE='22023';
  END IF;
  FOR param IN SELECT key,value FROM jsonb_each(policy) LOOP
    IF jsonb_typeof(target_config->param.key) IS DISTINCT FROM 'number' THEN
      RAISE EXCEPTION 'RUNTIME_CONFIG_VALUE_INVALID: %',param.key USING ERRCODE='22023';
    END IF;
    n := (target_config->>param.key)::numeric;
    IF n <> trunc(n) OR n < (param.value->>'min')::numeric OR n > (param.value->>'max')::numeric THEN
      RAISE EXCEPTION 'RUNTIME_CONFIG_RANGE_INVALID: %',param.key USING ERRCODE='22023';
    END IF;
  END LOOP;
END;
$$;

-- Read-only endpoint: no personal data, credentials, or server-side permissions.
CREATE FUNCTION public.get_tuktuk_motion_config_v2(target_app text)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE pid uuid; defaults jsonb := app_private.tuktuk_motion_defaults_v2(target_app);
        current_config app_private.tuktuk_motion_config_versions_v2%ROWTYPE;
BEGIN
  SELECT id INTO pid FROM public.projects WHERE slug='tuktuk-control' AND status='active';
  IF pid IS NULL THEN RAISE EXCEPTION 'RUNTIME_PROJECT_UNAVAILABLE'; END IF;
  SELECT * INTO current_config FROM app_private.tuktuk_motion_config_versions_v2
    WHERE project_id=pid AND app=target_app ORDER BY revision DESC LIMIT 1;
  RETURN jsonb_build_object('schema_version',2,'app',target_app,'revision',coalesce(current_config.revision,0),
    'values',coalesce(current_config.config,defaults));
END;
$$;

-- Compare-and-set with serialization on existing project row; history is append-only.
CREATE FUNCTION public.admin_set_tuktuk_motion_config_v2(target_project_id uuid, target_app text, expected_revision bigint, target_config jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE actor uuid:=auth.uid(); current_revision bigint;
BEGIN
  IF actor IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED' USING ERRCODE='42501'; END IF;
  PERFORM app_private.require_project_permission(target_project_id,'settings.manage');
  PERFORM app_private.tuktuk_motion_validate_v2(target_app,target_config);
  PERFORM 1 FROM public.projects WHERE id=target_project_id AND slug='tuktuk-control' AND status='active' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'RUNTIME_PROJECT_UNAVAILABLE' USING ERRCODE='22023'; END IF;
  SELECT coalesce(max(revision),0) INTO current_revision FROM app_private.tuktuk_motion_config_versions_v2
    WHERE project_id=target_project_id AND app=target_app;
  IF expected_revision IS DISTINCT FROM current_revision THEN
    RAISE EXCEPTION 'RUNTIME_REVISION_CONFLICT' USING ERRCODE='40001';
  END IF;
  INSERT INTO app_private.tuktuk_motion_config_versions_v2(project_id,app,revision,config,changed_by)
    VALUES(target_project_id,target_app,current_revision+1,target_config,actor);
  RETURN public.get_tuktuk_motion_config_v2(target_app);
END;
$$;

CREATE FUNCTION public.admin_get_tuktuk_motion_history_v2(target_project_id uuid,target_app text)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO ''
AS $$
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED' USING ERRCODE='42501'; END IF;
  PERFORM app_private.require_project_permission(target_project_id,'settings.manage');
  PERFORM app_private.tuktuk_motion_policy_v2(target_app);
  IF NOT EXISTS(SELECT 1 FROM public.projects WHERE id=target_project_id AND slug='tuktuk-control' AND status='active') THEN
    RAISE EXCEPTION 'RUNTIME_PROJECT_UNAVAILABLE' USING ERRCODE='22023';
  END IF;
  RETURN jsonb_build_object('policy',app_private.tuktuk_motion_policy_v2(target_app),'current',public.get_tuktuk_motion_config_v2(target_app),
    'history',coalesce((SELECT jsonb_agg(to_jsonb(h) ORDER BY h.revision DESC)
      FROM (SELECT revision,config,changed_at,changed_by FROM app_private.tuktuk_motion_config_versions_v2
        WHERE project_id=target_project_id AND app=target_app ORDER BY revision DESC LIMIT 20) h),'[]'::jsonb));
END;
$$;

CREATE FUNCTION public.admin_restore_tuktuk_motion_config_v2(target_project_id uuid,target_app text,expected_revision bigint,restore_revision bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE restored jsonb;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED' USING ERRCODE='42501'; END IF;
  PERFORM app_private.require_project_permission(target_project_id,'settings.manage');
  IF restore_revision=0 THEN
    restored:=app_private.tuktuk_motion_defaults_v2(target_app);
  ELSE
    SELECT config INTO restored FROM app_private.tuktuk_motion_config_versions_v2
      WHERE project_id=target_project_id AND app=target_app AND revision=restore_revision;
    IF NOT FOUND THEN RAISE EXCEPTION 'RUNTIME_REVISION_NOT_FOUND' USING ERRCODE='22023'; END IF;
  END IF;
  RETURN public.admin_set_tuktuk_motion_config_v2(target_project_id,target_app,expected_revision,restored);
END;
$$;

REVOKE ALL ON FUNCTION app_private.tuktuk_motion_policy_v2(text),app_private.tuktuk_motion_defaults_v2(text),app_private.tuktuk_motion_validate_v2(text,jsonb) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.get_tuktuk_motion_config_v2(text),public.admin_set_tuktuk_motion_config_v2(uuid,text,bigint,jsonb),public.admin_get_tuktuk_motion_history_v2(uuid,text),public.admin_restore_tuktuk_motion_config_v2(uuid,text,bigint,bigint) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.get_tuktuk_motion_config_v2(text) TO anon,authenticated;
GRANT EXECUTE ON FUNCTION public.admin_set_tuktuk_motion_config_v2(uuid,text,bigint,jsonb),public.admin_get_tuktuk_motion_history_v2(uuid,text),public.admin_restore_tuktuk_motion_config_v2(uuid,text,bigint,bigint) TO authenticated;

-- One combined public read for future compatible applications; V1 remains unchanged.
CREATE FUNCTION public.get_tuktuk_runtime_bundle_v2(target_app text)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path TO ''
AS $$
 SELECT jsonb_build_object('schema_version',2,'app',target_app,
  'runtime',public.get_tuktuk_runtime_config_v1(target_app),
  'motion',public.get_tuktuk_motion_config_v2(target_app));
$$;
REVOKE ALL ON FUNCTION public.get_tuktuk_runtime_bundle_v2(text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.get_tuktuk_runtime_bundle_v2(text) TO anon,authenticated;
