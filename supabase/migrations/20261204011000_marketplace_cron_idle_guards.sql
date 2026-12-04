-- Skip expensive marketplace routines when there is no eligible work.
-- Preserve the existing cron schedules, roles, and original functions.
-- Fail closed on unexpected configuration: do not overwrite intervening changes.
DO $migration$
DECLARE radar_id bigint; reminders_id bigint;
BEGIN
  SELECT jobid INTO STRICT radar_id FROM cron.job
    WHERE jobname='marketplace-dispatch-waves'
      AND active AND schedule='10 seconds' AND username=current_user
      AND btrim(command)='select app_private.dispatch_marketplace_offer_waves();';
  SELECT jobid INTO STRICT reminders_id FROM cron.job
    WHERE jobname='tuktuk-job-reminders-v1'
      AND active AND schedule='30 seconds' AND username=current_user
      AND btrim(command)='select app_private.enqueue_marketplace_job_reminders();';

  PERFORM cron.alter_job(radar_id, command := $radar$
    SELECT CASE WHEN EXISTS (
      SELECT 1 FROM public.jobs j
      JOIN public.project_marketplace_dispatch_settings s
        ON s.project_id=j.project_id AND s.enabled
      WHERE j.status='published' AND j.test_deleted_at IS NULL
        AND (j.expires_at IS NULL OR j.expires_at>now())
        AND (NOT j.is_test OR s.apply_to_test_jobs)
    ) OR EXISTS (
      -- The original dispatcher also releases preferential Impulsa offers.
      -- Preserve that path even if an offer is expired or a test is deleted.
      SELECT 1 FROM app_private.marketplace_driver_promo_attribution a
      JOIN public.jobs j ON j.id=a.job_id AND j.project_id=a.project_id
      WHERE a.phase='preferred' AND j.status='published'
    ) THEN app_private.dispatch_marketplace_offer_waves() ELSE 0 END;
  $radar$);

  PERFORM cron.alter_job(reminders_id, command := $reminders$
    SELECT CASE WHEN EXISTS (
      SELECT 1 FROM public.jobs j
      JOIN public.project_marketplace_job_reminder_settings cfg
        ON cfg.project_id=j.project_id AND cfg.enabled
      WHERE j.status='published' AND NOT j.is_test
        AND j.test_deleted_at IS NULL AND j.assigned_driver_user_id IS NULL
        AND (j.expires_at IS NULL OR j.expires_at>now())
    ) THEN app_private.enqueue_marketplace_job_reminders() ELSE 0 END;
  $reminders$);
END
$migration$;

-- Operational rollback (only after approval): cron.alter_job with the original
-- command shown in the preconditions above. Do not change either schedule.
