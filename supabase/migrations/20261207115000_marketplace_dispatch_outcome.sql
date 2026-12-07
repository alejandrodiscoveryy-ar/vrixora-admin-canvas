-- Record observed outcomes alongside the radar trace, without changing dispatch decisions.
ALTER TABLE public.marketplace_job_radar_trace
  ADD COLUMN IF NOT EXISTS last_dispatch_outcome text,
  ADD COLUMN IF NOT EXISTS last_dispatch_outcome_at timestamptz,
  ADD COLUMN IF NOT EXISTS last_dispatch_outcome_publication_at timestamptz;

-- Patch only the instrumentation points. Stop on definition drift instead of
-- accidentally replacing newer dispatch logic.
DO $patch$
DECLARE
  v_def text := pg_get_functiondef('app_private.enqueue_marketplace_job_offer_wave(uuid)'::regprocedure);
  v_before text[] := ARRAY[
    $s$  enqueued_count integer := 0;$s$,
    $s$  loop
    insert into public.notification_outbox($s$,
    $s$    set total_offers_enqueued=total_offers_enqueued+enqueued_count
    where project_id=v_project_id and job_id=target_job_id;$s$
  ];
  v_after text[] := ARRAY[
    $s$  enqueued_count integer := 0;
  v_dispatch_eligible_count integer := 0;$s$,
    $s$  loop
    v_dispatch_eligible_count := v_dispatch_eligible_count + 1;
    insert into public.notification_outbox($s$,
    $s$    set total_offers_enqueued=total_offers_enqueued+enqueued_count,
        last_dispatch_outcome=case
          when enqueued_count>0 then 'enqueued'
          when v_dispatch_eligible_count>0 then 'already_enqueued'
          when jsonb_array_length(v_candidates)>0 then 'not_yet_eligible'
          else 'no_eligible_candidates'
        end,
        last_dispatch_outcome_at=clock_timestamp(),
        last_dispatch_outcome_publication_at=v_base_time
    where project_id=v_project_id and job_id=target_job_id;$s$
  ];
BEGIN
  FOR i IN 1..array_length(v_before,1) LOOP
    IF length(v_def) - length(replace(v_def,v_before[i],'')) <> length(v_before[i]) THEN
      RAISE EXCEPTION 'Unexpected dispatch function at instrumentation point %', i;
    END IF;
    v_def := replace(v_def,v_before[i],v_after[i]);
  END LOOP;
  EXECUTE v_def;
END;
$patch$;

CREATE FUNCTION public.admin_get_marketplace_dispatch_outcome(target_project_id uuid, target_job_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE result jsonb;
BEGIN
  PERFORM app_private.require_project_permission(target_project_id, 'marketplace.view');
  SELECT jsonb_build_object('outcome',t.last_dispatch_outcome,'evaluated_at',t.last_dispatch_outcome_at)
    INTO result
  FROM public.jobs j
  JOIN public.marketplace_job_radar_trace t
    ON t.project_id=j.project_id AND t.job_id=j.id
  WHERE j.project_id=target_project_id AND j.id=target_job_id
    AND j.test_deleted_at IS NULL
    AND t.last_dispatch_outcome_publication_at=coalesce(j.published_at,j.created_at);
  RETURN coalesce(result,'{}'::jsonb);
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_get_marketplace_dispatch_outcome(uuid,uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.admin_get_marketplace_dispatch_outcome(uuid,uuid) TO authenticated;
