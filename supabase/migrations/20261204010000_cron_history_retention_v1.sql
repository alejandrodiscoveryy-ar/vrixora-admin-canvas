-- Retention of operational pg_cron execution history only.
-- Never touches job definitions, auth, marketplace records or financial audit.
-- Retain successful executions for 7 days and failures for 30 days.
-- Bounded hourly batches keep write pressure low; no VACUUM FULL.
SELECT cron.schedule(
  'tuktuk-cron-history-retention-v1',
  '37 * * * *',
  $maintenance$
    WITH old_runs AS (
      SELECT runid
      FROM cron.job_run_details
      WHERE end_time IS NOT NULL
        AND ((status = 'succeeded' AND end_time < now() - interval '7 days')
          OR (status = 'failed' AND end_time < now() - interval '30 days'))
      ORDER BY runid
      LIMIT 5000
      FOR UPDATE SKIP LOCKED
    )
    DELETE FROM cron.job_run_details AS d
    USING old_runs AS o
    WHERE d.runid = o.runid
      AND d.end_time IS NOT NULL
      AND ((d.status = 'succeeded' AND d.end_time < now() - interval '7 days')
        OR (d.status = 'failed' AND d.end_time < now() - interval '30 days'));
  $maintenance$
);
