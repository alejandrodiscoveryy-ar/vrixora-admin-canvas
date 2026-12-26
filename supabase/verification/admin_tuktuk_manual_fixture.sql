-- Dedicated disposable DB only; never execute fixture in production.
BEGIN;
CREATE ROLE anon NOLOGIN;
CREATE ROLE authenticated NOLOGIN;
CREATE SCHEMA auth;
CREATE SCHEMA app_private;
GRANT USAGE ON SCHEMA auth, app_private TO authenticated;
CREATE TABLE public.projects (id uuid PRIMARY KEY, slug text NOT NULL, owner_id uuid NOT NULL);
CREATE TABLE public.project_members (project_id uuid NOT NULL, user_id uuid NOT NULL, role text NOT NULL);
INSERT INTO public.projects VALUES ('00000000-0000-0000-0000-000000000001','tuktuk-control','00000000-0000-0000-0000-000000000011'), ('00000000-0000-0000-0000-000000000002','other','00000000-0000-0000-0000-000000000013');
INSERT INTO public.project_members VALUES ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000012','admin'), ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000013','support');
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
-- Same authorization predicates as the observed production helpers; fixture data only.
CREATE FUNCTION app_private.is_project_owner(target_project_id uuid) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$ SELECT (SELECT auth.uid()) IS NOT NULL AND EXISTS (SELECT 1 FROM public.projects WHERE id = target_project_id AND owner_id = (SELECT auth.uid())) $$;
CREATE FUNCTION app_private.is_project_administrator(target_project_id uuid) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$ SELECT (SELECT auth.uid()) IS NOT NULL AND EXISTS (SELECT 1 FROM public.project_members m WHERE m.project_id = target_project_id AND m.user_id = (SELECT auth.uid()) AND m.role = 'admin') $$;
REVOKE ALL ON FUNCTION app_private.is_project_administrator(uuid) FROM PUBLIC,anon,authenticated;
\ir ../migrations/20261226181000_admin_tuktuk_procedure_manual.sql
INSERT INTO app_private.tuktuk_procedure_manual_versions (project_id,version,updated_at,markdown,content_sha256)
VALUES ('00000000-0000-0000-0000-000000000001','1.0','2026-12-26','Synthetic fixture',encode(sha256(convert_to('Synthetic fixture','UTF8')),'hex'));
DO $$ BEGIN
 IF has_table_privilege('authenticated','app_private.tuktuk_procedure_manual_versions','select') OR has_table_privilege('authenticated','app_private.tuktuk_procedure_manual_versions','insert') OR has_table_privilege('anon','app_private.tuktuk_procedure_manual_versions','select') THEN RAISE EXCEPTION 'manual table leaked'; END IF;
 BEGIN
 INSERT INTO app_private.tuktuk_procedure_manual_versions (project_id,version,updated_at,markdown,content_sha256)
 VALUES ('00000000-0000-0000-0000-000000000001','bad','2026-12-26','Synthetic fixture','incorrect');
 RAISE EXCEPTION 'wrong hash accepted';
 EXCEPTION WHEN check_violation THEN NULL;
 END;
END $$;
DO $$ BEGIN
 IF has_function_privilege('anon','public.admin_get_tuktuk_manual_v1(uuid)','execute') OR has_function_privilege('anon','app_private.admin_get_tuktuk_manual_v1(uuid)','execute') THEN RAISE EXCEPTION 'anonymous execute grant'; END IF;
END $$;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000011',true);
DO $$ BEGIN
 IF public.admin_get_tuktuk_manual_v1('00000000-0000-0000-0000-000000000001') ->> 'version' IS DISTINCT FROM '1.0' THEN RAISE EXCEPTION 'owner denied'; END IF;
 IF public.admin_get_tuktuk_manual_v1('00000000-0000-0000-0000-000000000002') IS NOT NULL THEN RAISE EXCEPTION 'wrong project allowed'; END IF;
END $$;
SELECT set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000012',true);
DO $$ BEGIN
 IF NOT public.admin_can_read_tuktuk_manual_v1('00000000-0000-0000-0000-000000000001') THEN RAISE EXCEPTION 'administrator denied'; END IF;
END $$;
SELECT set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000013',true);
DO $$ BEGIN
 IF public.admin_can_read_tuktuk_manual_v1('00000000-0000-0000-0000-000000000001') OR app_private.admin_get_tuktuk_manual_v1('00000000-0000-0000-0000-000000000001') IS NOT NULL THEN RAISE EXCEPTION 'nonadmin allowed'; END IF;
END $$;
SELECT set_config('request.jwt.claim.sub','',true);
DO $$ BEGIN
 IF public.admin_get_tuktuk_manual_v1('00000000-0000-0000-0000-000000000001') IS NOT NULL THEN RAISE EXCEPTION 'no identity allowed'; END IF;
END $$;
ROLLBACK;
