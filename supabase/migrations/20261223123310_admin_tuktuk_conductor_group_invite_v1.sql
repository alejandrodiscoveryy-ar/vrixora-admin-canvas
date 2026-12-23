-- Retrieve the single private TukTuk Conductor invite for its project administrators.
-- Do not store the invite in this migration, in static assets, or in a public setting.
CREATE OR REPLACE FUNCTION app_private.admin_get_tuktuk_conductor_group_invite_v1(target_project_id uuid)
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT cfg.invite_url
  FROM app_private.tuktuk_conductor_group_config_v1 cfg
  JOIN public.projects p ON p.id = cfg.project_id AND p.slug = 'tuktuk-control'
  WHERE cfg.project_id = target_project_id AND cfg.enabled
    AND (SELECT auth.uid()) IS NOT NULL
    AND (app_private.is_project_owner(target_project_id)
         OR app_private.is_project_administrator(target_project_id))
$$;
REVOKE ALL ON FUNCTION app_private.admin_get_tuktuk_conductor_group_invite_v1(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION app_private.admin_get_tuktuk_conductor_group_invite_v1(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_get_tuktuk_conductor_group_invite_v1(target_project_id uuid)
RETURNS text
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT app_private.admin_get_tuktuk_conductor_group_invite_v1(target_project_id)
$$;
REVOKE ALL ON FUNCTION public.admin_get_tuktuk_conductor_group_invite_v1(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.admin_get_tuktuk_conductor_group_invite_v1(uuid) TO authenticated;
