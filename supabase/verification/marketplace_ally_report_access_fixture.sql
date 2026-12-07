\set ON_ERROR_STOP on
-- Disposable PostgreSQL only; never run this on a live TukTuk database.
DO $$ BEGIN
  IF current_database()<>'ally_security_fixture' OR to_regclass('public.jobs') IS NOT NULL THEN
    RAISE EXCEPTION 'A fresh ally_security_fixture database is required';
  END IF;
END $$;
BEGIN;
CREATE ROLE anon;
CREATE ROLE authenticated;
CREATE ROLE service_role;
CREATE SCHEMA extensions;
CREATE EXTENSION pgcrypto WITH SCHEMA extensions;
CREATE SCHEMA app_private;
CREATE TABLE app_private.marketplace_allies (
  id uuid PRIMARY KEY, project_id uuid NOT NULL, name text NOT NULL, slug text NOT NULL,
  rate numeric NOT NULL, status text NOT NULL, report_secret_hash bytea,
  report_expires_at timestamptz, updated_at timestamptz
);
CREATE TABLE app_private.marketplace_ally_payments (ally_id uuid, amount numeric);
CREATE TABLE app_private.marketplace_ally_events (ally_id uuid, event_type text, created_at timestamptz);
CREATE TABLE app_private.marketplace_ally_attributions (ally_id uuid, job_id uuid);
CREATE TABLE app_private.marketplace_driver_promo_attribution (job_id uuid);
CREATE TABLE public.jobs (id uuid, status text, is_test boolean, test_deleted_at timestamptz);
CREATE FUNCTION app_private.marketplace_ally_earned_v1(uuid) RETURNS numeric
  LANGUAGE sql STABLE AS $$ SELECT 0::numeric $$;
CREATE FUNCTION app_private.require_project_permission(p uuid, permission text) RETURNS void
  LANGUAGE plpgsql AS $$
BEGIN
  IF p::text IS DISTINCT FROM current_setting('test.project',true)
      OR permission IS DISTINCT FROM 'commercial.manage' THEN
    RAISE EXCEPTION 'permission denied' USING ERRCODE='42501';
  END IF;
END;
$$;
-- Loads only the unchanged rotation/report functions extracted from the repo.
\i /tmp/ally-report-under-test.sql
\ir ../migrations/20261207151000_marketplace_ally_pause_report_access.sql
\ir ../migrations/20261207154000_marketplace_ally_report_suspended_message.sql
DO $$
DECLARE
  p uuid := '10000000-0000-0000-0000-000000000001';
  p_other uuid := '10000000-0000-0000-0000-000000000002';
  ally uuid := '20000000-0000-0000-0000-000000000001';
  ally_other uuid := '20000000-0000-0000-0000-000000000002';
  prior_key text := encode(extensions.gen_random_bytes(32),'hex');
  next_key text;
  report jsonb;
  allowed text[] := ARRAY['attributed','completed','earned','name','paid','pending',
    'quotes','rate','requests','slug','status','trend','visits'];
BEGIN
  INSERT INTO app_private.marketplace_allies VALUES
    (ally,p,'Ally fixture','fixture',0.05,'active',extensions.digest(decode(prior_key,'hex'),'sha256'),now()+interval '1 day',now()),
    (ally_other,p_other,'Other project fixture','other-fixture',0.05,'active',NULL,NULL,now());
  IF NOT has_function_privilege('anon','public.get_marketplace_ally_report_v1(text)','EXECUTE')
    OR has_function_privilege('anon','public.admin_rotate_marketplace_ally_key_v1(uuid,uuid)','EXECUTE') THEN
    RAISE EXCEPTION 'unexpected grants';
  END IF;
  IF public.get_marketplace_ally_report_v1(NULL) IS NOT NULL
    OR public.get_marketplace_ally_report_v1('invalid') IS NOT NULL THEN
    RAISE EXCEPTION 'malformed key should not yield a report';
  END IF;
  report := public.get_marketplace_ally_report_v1(prior_key);
  IF report IS NULL OR (SELECT array_agg(key ORDER BY key) FROM jsonb_object_keys(report) k(key)) <> allowed THEN
    RAISE EXCEPTION 'unexpected private report fields';
  END IF;
  UPDATE app_private.marketplace_allies SET status='paused' WHERE id=ally;
  BEGIN
    PERFORM public.get_marketplace_ally_report_v1(prior_key);
    RAISE EXCEPTION 'paused ally unexpectedly received a response';
  EXCEPTION WHEN SQLSTATE 'PT403' THEN
    IF SQLERRM <> 'ALLY_REPORT_SUSPENDED' THEN RAISE; END IF;
  END;
  IF public.get_marketplace_ally_report_v1(repeat('0',64)) IS NOT NULL THEN
    RAISE EXCEPTION 'unknown key must not reveal ally status';
  END IF;
  UPDATE app_private.marketplace_allies SET report_expires_at=now()-interval '1 second' WHERE id=ally;
  IF public.get_marketplace_ally_report_v1(prior_key) IS NOT NULL THEN
    RAISE EXCEPTION 'expired paused key must not reveal ally status';
  END IF;
  UPDATE app_private.marketplace_allies SET report_expires_at=now()+interval '1 day' WHERE id=ally;
  UPDATE app_private.marketplace_allies SET status='active' WHERE id=ally;
  IF public.get_marketplace_ally_report_v1(prior_key) IS NULL THEN
    RAISE EXCEPTION 'reactivated ally must be able to use the still-valid link';
  END IF;
  PERFORM set_config('test.project',p::text,true);
  BEGIN
    PERFORM public.admin_rotate_marketplace_ally_key_v1(p,ally_other);
    RAISE EXCEPTION 'cross-project change unexpectedly succeeded';
  EXCEPTION WHEN invalid_parameter_value THEN
    IF SQLERRM<>'ALLY_NOT_FOUND' THEN RAISE; END IF;
  END;
  PERFORM set_config('test.project',p_other::text,true);
  BEGIN
    PERFORM public.admin_rotate_marketplace_ally_key_v1(p,ally);
    RAISE EXCEPTION 'unauthorized rotation unexpectedly succeeded';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  PERFORM set_config('test.project',p::text,true);
  next_key := public.admin_rotate_marketplace_ally_key_v1(p,ally)->>'report_key';
  IF next_key IS NULL OR next_key=prior_key
    OR public.get_marketplace_ally_report_v1(prior_key) IS NOT NULL
    OR public.get_marketplace_ally_report_v1(next_key) IS NULL THEN
    RAISE EXCEPTION 'rotation must invalidate the old key and allow the new one';
  END IF;
  UPDATE app_private.marketplace_allies SET report_expires_at=now()-interval '1 second' WHERE id=ally;
  IF public.get_marketplace_ally_report_v1(next_key) IS NOT NULL THEN
    RAISE EXCEPTION 'expired key should not yield a report';
  END IF;
END $$;
ROLLBACK;
