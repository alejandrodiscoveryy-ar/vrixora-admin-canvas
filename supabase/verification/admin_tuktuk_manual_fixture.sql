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
RESET ROLE;
\ir ../migrations/20261226193000_admin_tuktuk_ia_manual_catalog.sql
DO $$ BEGIN
  IF (SELECT count(*) FROM app_private.tuktuk_procedure_manual_versions)<>1 THEN RAISE EXCEPTION 'existing history altered'; END IF;
  IF (SELECT count(*) FROM app_private.tuktuk_ia_manual_versions)<>0 THEN RAISE EXCEPTION 'new table seeded'; END IF;
  IF has_table_privilege('authenticated','app_private.tuktuk_ia_manual_versions','select') OR has_table_privilege('authenticated','app_private.tuktuk_ia_manual_versions','insert') OR has_table_privilege('anon','app_private.tuktuk_ia_manual_versions','select') THEN RAISE EXCEPTION 'v2 table leaked'; END IF;
  IF has_function_privilege('anon','public.admin_get_tuktuk_manual_v2(uuid,text,text)','execute') OR has_function_privilege('anon','app_private.admin_get_tuktuk_manual_v2(uuid,text,text)','execute') OR has_function_privilege('anon','public.admin_list_tuktuk_manuals_v2(uuid)','execute') OR has_function_privilege('anon','app_private.admin_list_tuktuk_manuals_v2(uuid)','execute') THEN RAISE EXCEPTION 'anonymous v2 grant'; END IF;
END $$;
INSERT INTO app_private.tuktuk_procedure_manual_versions(project_id,version,updated_at,markdown,content_sha256,published_at)
VALUES ('00000000-0000-0000-0000-000000000001','1.1','2026-12-27','Synthetic admin newer',encode(sha256(convert_to('Synthetic admin newer','UTF8')),'hex'),now()+interval '1 hour');
INSERT INTO app_private.tuktuk_ia_manual_versions(project_id,manual_key,version,updated_at,markdown,content_sha256,published_at)
SELECT '00000000-0000-0000-0000-000000000001',manual_key,version,'2026-12-26',body,encode(sha256(convert_to(body,'UTF8')),'hex'),ts FROM (VALUES
 ('cliente','1.0','Synthetic client old',now()),
 ('cliente','1.1','Synthetic client new',now()+interval '1 minute'),
 ('conductor','1.0','Synthetic driver',now())
) s(manual_key,version,body,ts);
DO $$ BEGIN
 BEGIN
 INSERT INTO app_private.tuktuk_ia_manual_versions(project_id,manual_key,version,updated_at,markdown,content_sha256) VALUES ('00000000-0000-0000-0000-000000000001','cliente','bad','2026-12-26','Synthetic invalid','wrong');
 RAISE EXCEPTION 'hash accepted';
 EXCEPTION WHEN check_violation THEN NULL;
 END;
END $$;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000011',true);
DO $$
DECLARE project uuid := '00000000-0000-0000-0000-000000000001'; catalog jsonb := public.admin_list_tuktuk_manuals_v2(project);
BEGIN
 IF jsonb_array_length(catalog) IS DISTINCT FROM 3 THEN RAISE EXCEPTION 'catalog missing entries'; END IF;
 IF catalog::text LIKE '%Synthetic%' OR catalog::text LIKE '%markdown%' THEN RAISE EXCEPTION 'catalog leaked content'; END IF;
 IF jsonb_array_length(catalog->0->'versions') IS DISTINCT FROM 2 OR jsonb_array_length(catalog->1->'versions') IS DISTINCT FROM 2 OR jsonb_array_length(catalog->2->'versions') IS DISTINCT FROM 1 THEN RAISE EXCEPTION 'history independence failure'; END IF;
 IF public.admin_get_tuktuk_manual_v2(project,'administracion',NULL)->>'version' IS DISTINCT FROM '1.1' THEN RAISE EXCEPTION 'admin current wrong'; END IF;
 IF public.admin_get_tuktuk_manual_v2(project,'administracion','1.0')->>'markdown' IS DISTINCT FROM 'Synthetic fixture' THEN RAISE EXCEPTION 'admin history lost'; END IF;
 IF public.admin_get_tuktuk_manual_v2(project,'cliente',NULL)->>'markdown' IS DISTINCT FROM 'Synthetic client new' THEN RAISE EXCEPTION 'client current wrong'; END IF;
 IF public.admin_get_tuktuk_manual_v2(project,'cliente','1.0')->>'markdown' IS DISTINCT FROM 'Synthetic client old' THEN RAISE EXCEPTION 'client history wrong'; END IF;
 IF public.admin_get_tuktuk_manual_v2(project,'conductor','1.0')->>'markdown' IS DISTINCT FROM 'Synthetic driver' THEN RAISE EXCEPTION 'driver history wrong'; END IF;
 IF public.admin_get_tuktuk_manual_v2(project,'conductor','1.1') IS NOT NULL OR public.admin_get_tuktuk_manual_v2(project,'invalid',NULL) IS NOT NULL THEN RAISE EXCEPTION 'cross manual or nonexistent version leaked'; END IF;
 IF public.admin_get_tuktuk_manual_v1(project)->>'version' IS DISTINCT FROM '1.1' THEN RAISE EXCEPTION 'v1 compatibility lost'; END IF;
END $$;
SELECT set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000012',true);
DO $$ BEGIN
 IF public.admin_list_tuktuk_manuals_v2('00000000-0000-0000-0000-000000000001') IS NULL THEN RAISE EXCEPTION 'admin denied'; END IF;
END $$;
SELECT set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000013',true);
DO $$ BEGIN
 IF public.admin_list_tuktuk_manuals_v2('00000000-0000-0000-0000-000000000001') IS NOT NULL OR app_private.admin_get_tuktuk_manual_v2('00000000-0000-0000-0000-000000000001','cliente',NULL) IS NOT NULL THEN RAISE EXCEPTION 'support allowed'; END IF;
 IF public.admin_list_tuktuk_manuals_v2('00000000-0000-0000-0000-000000000002') IS NOT NULL THEN RAISE EXCEPTION 'other project allowed'; END IF;
END $$;
SELECT set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000019',true);
DO $$ BEGIN
 IF public.admin_get_tuktuk_manual_v2('00000000-0000-0000-0000-000000000001','conductor',NULL) IS NOT NULL THEN RAISE EXCEPTION 'nonmember allowed'; END IF;
END $$;
SELECT set_config('request.jwt.claim.sub','',true);
DO $$ BEGIN
 IF public.admin_list_tuktuk_manuals_v2('00000000-0000-0000-0000-000000000001') IS NOT NULL THEN RAISE EXCEPTION 'no identity allowed'; END IF;
END $$;
ROLLBACK;
