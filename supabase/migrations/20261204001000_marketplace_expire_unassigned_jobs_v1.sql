-- Close only unassigned published jobs whose explicit expiry has elapsed.
-- Internal, invoker-rights function; scheduled by the privileged database role.
CREATE OR REPLACE FUNCTION app_private.expire_unassigned_marketplace_jobs_v1()
RETURNS integer
LANGUAGE sql
SECURITY INVOKER
SET search_path = pg_catalog
AS $$
  WITH candidates AS (
    SELECT j.id, j.project_id, r.customer_id
    FROM public.jobs j
    JOIN public.service_requests r
      ON r.id = j.service_request_id AND r.project_id = j.project_id
    WHERE j.status = 'published'
      AND j.expires_at <= now()
      AND j.assigned_driver_user_id IS NULL
      AND j.assigned_vehicle_id IS NULL
      AND j.test_deleted_at IS NULL
      AND NOT EXISTS (
        SELECT 1 FROM public.job_assignments a
        WHERE a.project_id = j.project_id AND a.job_id = j.id
      )
      AND NOT EXISTS (
        SELECT 1 FROM public.commission_reservations c
        WHERE c.project_id = j.project_id AND c.job_id = j.id
      )
    ORDER BY j.expires_at, j.id
    LIMIT 50
    FOR UPDATE OF j SKIP LOCKED
  ), changed AS (
    UPDATE public.jobs j
    SET status = 'expired', state_version = j.state_version + 1
    FROM candidates c
    WHERE j.id = c.id AND j.project_id = c.project_id
      AND j.status = 'published' AND j.expires_at <= now()
      AND j.assigned_driver_user_id IS NULL AND j.assigned_vehicle_id IS NULL
      AND j.test_deleted_at IS NULL
    RETURNING j.id, j.project_id, j.expires_at, c.customer_id
  ), logged AS (
    INSERT INTO public.job_events (
      project_id, job_id, from_status, to_status, action, actor_kind,
      customer_id, operation_idempotency_key, reason, metadata
    )
    SELECT project_id, id, 'published', 'expired', 'expire', 'system',
      customer_id, gen_random_uuid(), 'No se encontró conductor antes del vencimiento',
      jsonb_build_object('expires_at', expires_at, 'source', 'automatic_expiry_v1')
    FROM changed
    RETURNING job_id
  )
  SELECT count(*)::integer FROM logged;
$$;

REVOKE ALL ON FUNCTION app_private.expire_unassigned_marketplace_jobs_v1()
  FROM PUBLIC, anon, authenticated, service_role;

-- Independent, bounded sweep so failures cannot interrupt radar or reminders.
-- Named scheduling is idempotent for the same cron owner.
SELECT cron.schedule(
  'tuktuk-expire-unassigned-jobs-v1',
  '* * * * *',
  'select app_private.expire_unassigned_marketplace_jobs_v1();'
);
