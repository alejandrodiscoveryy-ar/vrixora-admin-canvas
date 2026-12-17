-- Five minutes to accept new admin test offers. Do not rewrite existing
-- rows or the real-job expiry/sweeper. Accepted trips keep their normal flow.
DO $migration$
DECLARE
  target record;
  existing pg_catalog.pg_proc%ROWTYPE;
  changed pg_catalog.pg_proc%ROWTYPE;
  definition text;
  matched text[];
BEGIN
  FOR target IN SELECT * FROM (VALUES
    ('public.admin_create_marketplace_test_job(uuid,uuid,uuid[],text,text,text,text,numeric,text,boolean)', 20, '78d73a21584f11f777be8d3528aeb02a', '162b98ed0d8c5e2d2678a7c2c7536e0a'),
    ('public.admin_create_marketplace_test_job_v3(uuid,uuid,uuid[],text,text,text,text,jsonb,jsonb,numeric,integer,text,numeric,text,boolean)', 20, '0ed5dfab4d10db3a5f220a7c75631b92', '53686ffde6758ba3d5b95819f3c3b4f2'),
    ('public.admin_create_marketplace_test_broadcast_v1(uuid,uuid,text,text,text,text,jsonb,jsonb,numeric,integer,numeric,text)', 20, '94d539e89b26a0e71885bc42135fc054', 'ac9264a36f506e6daa68fc81ff8dca51'),
    ('public.admin_create_marketplace_parallel_test_v1(uuid,uuid,text,text,text,text,jsonb,jsonb,numeric,integer,numeric,text)', 15, '3559ca562eb91d7672223b5cc1b12e12', '98de0e6ab4566311de26749b6df3bb97')
  ) AS guarded(signature, minutes_before, hash_before, hash_after)
  LOOP
    SELECT * INTO STRICT existing FROM pg_catalog.pg_proc
      WHERE oid = pg_catalog.to_regprocedure(target.signature);
    IF pg_catalog.md5(existing.prosrc) = target.hash_after THEN
      CONTINUE;
    END IF;
    IF pg_catalog.md5(existing.prosrc) <> target.hash_before THEN
      RAISE EXCEPTION 'Unexpected definition for %', target.signature;
    END IF;
    definition := pg_catalog.pg_get_functiondef(existing.oid);
    matched := pg_catalog.regexp_match(definition, 'expires_at=now\(\)\+interval ''([0-9]+) minutes''');
    IF matched IS NULL OR matched[1]::integer <> target.minutes_before THEN
      RAISE EXCEPTION 'Unexpected test-offer duration for %', target.signature;
    END IF;
    definition := pg_catalog.replace(definition,
      pg_catalog.format('expires_at=now()+interval %L', target.minutes_before || ' minutes'),
      'expires_at=now()+interval ''5 minutes''');
    EXECUTE definition;
    SELECT * INTO STRICT changed FROM pg_catalog.pg_proc WHERE oid = existing.oid;
    IF pg_catalog.md5(changed.prosrc) <> target.hash_after
      OR changed.proowner <> existing.proowner
      OR changed.proacl IS DISTINCT FROM existing.proacl
      OR changed.proconfig IS DISTINCT FROM existing.proconfig
      OR changed.prosecdef IS DISTINCT FROM existing.prosecdef THEN
      RAISE EXCEPTION 'Unexpected postcondition for %', target.signature;
    END IF;
  END LOOP;
END;
$migration$;
