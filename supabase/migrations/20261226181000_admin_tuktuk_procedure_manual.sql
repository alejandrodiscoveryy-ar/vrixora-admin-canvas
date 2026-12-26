-- No manual content is committed here. The protected Library document is canonical.
CREATE TABLE IF NOT EXISTS app_private.tuktuk_procedure_manual_versions (
  project_id uuid NOT NULL REFERENCES public.projects(id),
  version text NOT NULL CHECK (length(version) BETWEEN 1 AND 40),
  updated_at date NOT NULL,
  markdown text NOT NULL CHECK (length(markdown) BETWEEN 1 AND 150000),
  content_sha256 text NOT NULL CHECK (content_sha256 = encode(sha256(convert_to(markdown,'UTF8')),'hex')),
  published_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (project_id, version)
);
ALTER TABLE app_private.tuktuk_procedure_manual_versions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE app_private.tuktuk_procedure_manual_versions FROM PUBLIC, anon, authenticated;
-- No policies for ordinary clients and no authenticated write RPC.

CREATE OR REPLACE FUNCTION app_private.admin_can_read_tuktuk_manual_v1(target_project_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT (SELECT auth.uid()) IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.projects p
    WHERE p.id = target_project_id AND p.slug = 'tuktuk-control'
      AND (app_private.is_project_owner(target_project_id)
           OR app_private.is_project_administrator(target_project_id))
  )
$$;
REVOKE ALL ON FUNCTION app_private.admin_can_read_tuktuk_manual_v1(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION app_private.admin_can_read_tuktuk_manual_v1(uuid) TO authenticated;
CREATE OR REPLACE FUNCTION public.admin_can_read_tuktuk_manual_v1(target_project_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path = '' AS $$
  SELECT app_private.admin_can_read_tuktuk_manual_v1(target_project_id)
$$;
REVOKE ALL ON FUNCTION public.admin_can_read_tuktuk_manual_v1(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.admin_can_read_tuktuk_manual_v1(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION app_private.admin_get_tuktuk_manual_v1(target_project_id uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT jsonb_build_object('version',v.version,'updated_at',v.updated_at,'markdown',v.markdown,'content_sha256',v.content_sha256)
  FROM app_private.tuktuk_procedure_manual_versions v
  WHERE v.project_id = target_project_id
    AND app_private.admin_can_read_tuktuk_manual_v1(target_project_id)
  ORDER BY v.published_at DESC, v.version DESC
  LIMIT 1
$$;
REVOKE ALL ON FUNCTION app_private.admin_get_tuktuk_manual_v1(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION app_private.admin_get_tuktuk_manual_v1(uuid) TO authenticated;
CREATE OR REPLACE FUNCTION public.admin_get_tuktuk_manual_v1(target_project_id uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path = '' AS $$
  SELECT app_private.admin_get_tuktuk_manual_v1(target_project_id)
$$;
REVOKE ALL ON FUNCTION public.admin_get_tuktuk_manual_v1(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.admin_get_tuktuk_manual_v1(uuid) TO authenticated;
