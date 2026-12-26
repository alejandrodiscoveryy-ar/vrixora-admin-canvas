-- Dedicated disposable DB only; never execute fixture in production.
BEGIN;
CREATE ROLE anon NOLOGIN;
CREATE ROLE authenticated NOLOGIN;
CREATE SCHEMA auth;
CREATE SCHEMA app_private;
GRANT USAGE ON SCHEMA auth, app_private TO authenticated;
CREATE TABLE public.projects (id uuid PRIMARY KEY, slug text NOT NULL);
INSERT INTO public.projects VALUES ('00000000-0000-0000-0000-000000000001','tuktuk-control'), ('00000000-0000-0000-0000-000000000002','other');
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
CREATE FUNCTION app_private.is_project_owner(uuid) RETURNS boolean LANGUAGE sql STABLE AS $$ SELECT auth.uid() = '00000000-0000-0000-0000-000000000011'::uuid $$;
CREATE FUNCTION app_private.is_project_administrator(uuid) RETURNS boolean LANGUAGE sql STABLE AS $$ SELECT auth.uid() = '00000000-0000-0000-0000-000000000012'::uuid $$;
\ir ../migrations/20261226181000_admin_tuktuk_procedure_manual.sql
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
