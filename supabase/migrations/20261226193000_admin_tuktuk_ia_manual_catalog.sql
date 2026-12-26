-- Additive private knowledge catalog. Existing administration versions and v1 RPC stay unchanged.
-- No knowledge-base content belongs in this public migration.
CREATE TABLE IF NOT EXISTS app_private.tuktuk_ia_manual_versions (
  project_id uuid NOT NULL REFERENCES public.projects(id),
  manual_key text NOT NULL CHECK (manual_key IN ('cliente','conductor')),
  version text NOT NULL CHECK (length(version) BETWEEN 1 AND 40),
  updated_at date NOT NULL,
  markdown text NOT NULL CHECK (length(markdown) BETWEEN 1 AND 150000),
  content_sha256 text NOT NULL CHECK (content_sha256 = encode(sha256(convert_to(markdown,'UTF8')),'hex')),
  published_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (project_id, manual_key, version)
);
ALTER TABLE app_private.tuktuk_ia_manual_versions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE app_private.tuktuk_ia_manual_versions FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION app_private.admin_list_tuktuk_manuals_v2(target_project_id uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT CASE WHEN app_private.admin_can_read_tuktuk_manual_v1(target_project_id) THEN (
    SELECT jsonb_agg(jsonb_build_object(
      'manual_key',k.manual_key,
      'versions', COALESCE((SELECT jsonb_agg(jsonb_build_object('version',v.version,'updated_at',v.updated_at,'published_at',v.published_at) ORDER BY v.published_at DESC,v.version DESC)
        FROM (
          SELECT 'administracion'::text AS manual_key, a.version,a.updated_at,a.published_at
          FROM app_private.tuktuk_procedure_manual_versions a WHERE a.project_id=target_project_id
          UNION ALL
          SELECT b.manual_key,b.version,b.updated_at,b.published_at
          FROM app_private.tuktuk_ia_manual_versions b WHERE b.project_id=target_project_id
        ) v WHERE v.manual_key=k.manual_key), '[]'::jsonb)
    ) ORDER BY k.position)
    FROM (VALUES ('administracion'::text,1),('cliente'::text,2),('conductor'::text,3)) k(manual_key,position)
  ) ELSE NULL END
$$;
REVOKE ALL ON FUNCTION app_private.admin_list_tuktuk_manuals_v2(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION app_private.admin_list_tuktuk_manuals_v2(uuid) TO authenticated;
CREATE OR REPLACE FUNCTION public.admin_list_tuktuk_manuals_v2(target_project_id uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path = '' AS $$
  SELECT app_private.admin_list_tuktuk_manuals_v2(target_project_id)
$$;
REVOKE ALL ON FUNCTION public.admin_list_tuktuk_manuals_v2(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.admin_list_tuktuk_manuals_v2(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION app_private.admin_get_tuktuk_manual_v2(target_project_id uuid,target_manual_key text,target_version text DEFAULT NULL)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT jsonb_build_object('manual_key',v.manual_key,'version',v.version,'updated_at',v.updated_at,'markdown',v.markdown,'content_sha256',v.content_sha256)
  FROM (
    SELECT 'administracion'::text AS manual_key,a.version,a.updated_at,a.markdown,a.content_sha256,a.published_at
    FROM app_private.tuktuk_procedure_manual_versions a
    WHERE a.project_id=target_project_id AND target_manual_key='administracion'
    UNION ALL
    SELECT b.manual_key,b.version,b.updated_at,b.markdown,b.content_sha256,b.published_at
    FROM app_private.tuktuk_ia_manual_versions b
    WHERE b.project_id=target_project_id AND b.manual_key=target_manual_key
  ) v
  WHERE app_private.admin_can_read_tuktuk_manual_v1(target_project_id)
    AND (target_version IS NULL OR v.version=target_version)
  ORDER BY v.published_at DESC,v.version DESC LIMIT 1
$$;
REVOKE ALL ON FUNCTION app_private.admin_get_tuktuk_manual_v2(uuid,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION app_private.admin_get_tuktuk_manual_v2(uuid,text,text) TO authenticated;
CREATE OR REPLACE FUNCTION public.admin_get_tuktuk_manual_v2(target_project_id uuid,target_manual_key text,target_version text DEFAULT NULL)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path = '' AS $$
  SELECT app_private.admin_get_tuktuk_manual_v2(target_project_id,target_manual_key,target_version)
$$;
REVOKE ALL ON FUNCTION public.admin_get_tuktuk_manual_v2(uuid,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.admin_get_tuktuk_manual_v2(uuid,text,text) TO authenticated;
