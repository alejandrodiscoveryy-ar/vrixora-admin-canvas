-- Skip empty radar phases using a shared persisted eligibility clock.
ALTER TABLE public.marketplace_job_radar_trace
  ADD COLUMN IF NOT EXISTS acceleration_seconds integer NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS acceleration_published_at timestamptz,
  ADD COLUMN IF NOT EXISTS acceleration_settings_updated_at timestamptz;
CREATE OR REPLACE FUNCTION app_private.marketplace_dispatch_candidate_state(target_project_id uuid, target_driver_user_id uuid, target_vehicle_id text, target_job_id uuid)
 RETURNS TABLE(policy_enabled boolean, allowed boolean, distance_km numeric, radius_stage integer, radius_limit_km numeric, rating_average numeric, rating_count bigint, rating_preferred boolean, eligible_from timestamp with time zone, rating_score numeric, tie_breaker text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT b.policy_enabled,
    CASE WHEN app_private.marketplace_retry_excludes_driver(target_project_id,target_job_id,target_driver_user_id) THEN false WHEN EXISTS (
      SELECT 1 FROM app_private.marketplace_driver_promo_attribution a
      JOIN app_private.marketplace_driver_promo_settings s ON s.project_id=a.project_id
        AND s.profiles_enabled AND s.priority_enabled
      WHERE a.project_id=target_project_id AND a.job_id=target_job_id
        AND a.phase='preferred' AND a.priority_until>now()
    ) THEN EXISTS (
      SELECT 1 FROM app_private.marketplace_driver_promo_attribution a
      WHERE a.project_id=target_project_id AND a.job_id=target_job_id
        AND a.driver_user_id=target_driver_user_id AND a.phase='preferred'
        AND a.priority_until>now()
        AND app_private.marketplace_promo_preferred_eligible(a.job_id,a.driver_user_id,a.source_code)
    ) ELSE b.allowed OR (b.policy_enabled AND b.eligible_from IS NOT NULL AND b.eligible_from <= now() + make_interval(secs => coalesce(t.acceleration_seconds,0))) END,
    b.distance_km,b.radius_stage,b.radius_limit_km,b.rating_average,b.rating_count,b.rating_preferred,case when b.policy_enabled and b.eligible_from is not null then greatest(coalesce(j.published_at,j.created_at),b.eligible_from - make_interval(secs => coalesce(t.acceleration_seconds,0))) else b.eligible_from end,b.rating_score,b.tie_breaker
  FROM app_private.marketplace_promo_base_candidate_state(target_project_id,target_driver_user_id,target_vehicle_id,target_job_id) b
  LEFT JOIN public.jobs j ON j.project_id=target_project_id AND j.id=target_job_id
  LEFT JOIN public.project_marketplace_dispatch_settings cfg ON cfg.project_id=j.project_id
  LEFT JOIN public.marketplace_job_radar_trace t ON t.project_id=j.project_id AND t.job_id=j.id
    AND t.acceleration_published_at=coalesce(j.published_at,j.created_at)
    AND t.acceleration_settings_updated_at=cfg.updated_at
$function$;
CREATE OR REPLACE FUNCTION app_private.enqueue_marketplace_job_offer_wave(target_job_id uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_project_id uuid;
  v_base_time timestamptz;
  v_settings_updated_at timestamptz;
  v_candidates jsonb := '[]'::jsonb;
  v_promo_active boolean;
  v_offset integer := 0;
  v_skip integer := 0;
  v_interval integer;
  v_radius_count integer;
  v_elapsed integer;
  v_current_stage integer;
  v_next_stage integer;
  candidate record;
  inserted_rows integer;
  enqueued_count integer := 0;
  v_radar_used boolean := false;
  v_radar_snapshot jsonb := '{}'::jsonb;
begin
  select j.project_id, coalesce(j.published_at,j.created_at)
    into v_project_id,v_base_time
  from public.jobs j
  where j.id = target_job_id
    and j.status = 'published'
    and j.test_deleted_at is null
    and (j.expires_at is null or j.expires_at > now());

  if not found then
    return 0;
  end if;
  begin
    select coalesce(cfg.enabled,false) and coalesce(cfg.radius_search_enabled,false)
      and (not j.is_test or coalesce(cfg.apply_to_test_jobs,false)),
      jsonb_build_object(
        'r1',case when cfg.radius_1_enabled then cfg.radius_1_km end,
        'r2',case when cfg.radius_2_enabled then cfg.radius_2_km end,
        'r3',case when cfg.radius_3_enabled then cfg.radius_3_km end,
        'expansion_seconds',cfg.expansion_seconds,
        'expansion_enabled',cfg.expansion_enabled,
        'outside_radius_allowed',cfg.allow_outside_max_radius
      ), cfg.updated_at into v_radar_used,v_radar_snapshot,v_settings_updated_at
    from public.jobs j
    left join public.project_marketplace_dispatch_settings cfg
       on cfg.project_id=j.project_id
    where j.project_id=v_project_id and j.id=target_job_id;
    v_radar_used:=coalesce(v_radar_used,false);
    v_radar_snapshot:=coalesce(v_radar_snapshot,'{}'::jsonb);
    insert into public.marketplace_job_radar_trace(
      project_id,job_id,first_evaluation_at,last_evaluation_at,
      evaluation_count,radar_used,first_radar_at,radar_settings
    ) values(
      v_project_id,target_job_id,clock_timestamp(),clock_timestamp(),
      1,v_radar_used,case when v_radar_used then clock_timestamp() end,v_radar_snapshot
    ) on conflict(project_id,job_id) do update set
      last_evaluation_at=excluded.last_evaluation_at,
      evaluation_count=public.marketplace_job_radar_trace.evaluation_count+1,
      radar_used=public.marketplace_job_radar_trace.radar_used or excluded.radar_used,
      first_radar_at=coalesce(public.marketplace_job_radar_trace.first_radar_at,excluded.first_radar_at),
      radar_settings=case
        when public.marketplace_job_radar_trace.first_radar_at is null
          and excluded.radar_used then excluded.radar_settings
        else public.marketplace_job_radar_trace.radar_settings end;
  exception when others then
    raise warning 'MARKETPLACE_RADAR_TRACE_SKIPPED: %',sqlstate;
  end;

  -- Evaluate candidates once, then reuse the snapshot for enqueue.
  select exists (
    select 1 from app_private.marketplace_driver_promo_attribution a
    join app_private.marketplace_driver_promo_settings s on s.project_id=a.project_id
      and s.profiles_enabled and s.priority_enabled
    where a.project_id=v_project_id and a.job_id=target_job_id
      and a.phase='preferred' and a.priority_until>now()
  ) into v_promo_active;
  with eligible_assignments as materialized (
    select a.driver_user_id,a.vehicle_id
    from public.driver_vehicle_assignments a
    where a.project_id=v_project_id
      and a.is_active and a.is_available and a.accepting_jobs
      and app_private.marketplace_driver_can_view_job(v_project_id,a.driver_user_id,a.vehicle_id,target_job_id)
      and not app_private.marketplace_retry_excludes_driver(v_project_id,target_job_id,a.driver_user_id)
  )
  select coalesce(jsonb_agg(to_jsonb(c)), '[]'::jsonb) into v_candidates
  from (
    select a.driver_user_id,s.allowed,s.distance_km,s.radius_stage,s.radius_limit_km,
      s.rating_score,s.tie_breaker,s.eligible_from
    from eligible_assignments a
    cross join lateral app_private.marketplace_dispatch_candidate_state(
      v_project_id,a.driver_user_id,a.vehicle_id,target_job_id
    ) s
    where s.allowed or s.eligible_from is not null
  ) c;

  if v_radar_used and not v_promo_active
     and coalesce((v_radar_snapshot->>'expansion_enabled')::boolean,false) then
    v_interval := (v_radar_snapshot->>'expansion_seconds')::integer;
    v_radius_count := (case when v_radar_snapshot->>'r1' is not null then 1 else 0 end)
      + (case when v_radar_snapshot->>'r2' is not null then 1 else 0 end)
      + (case when v_radar_snapshot->>'r3' is not null then 1 else 0 end);
    select case when t.acceleration_published_at=v_base_time and t.acceleration_settings_updated_at=v_settings_updated_at then t.acceleration_seconds else 0 end
      into v_offset from public.marketplace_job_radar_trace t
      where t.project_id=v_project_id and t.job_id=target_job_id for update;
    if found and v_interval>0 and v_radius_count>0 then
      v_elapsed := greatest(0,floor(extract(epoch from now()-v_base_time))::integer);
      v_current_stage := 1+(v_elapsed+v_offset)/v_interval;
      -- Preserve an occupied phase and earlier pending rating windows.
      if v_current_stage<=v_radius_count and not exists (
        select 1 from jsonb_to_recordset(v_candidates)
          as c(radius_stage integer, eligible_from timestamptz)
        where c.eligible_from is not null and (
          c.radius_stage=v_current_stage or
          (c.radius_stage<v_current_stage and c.eligible_from >= v_base_time + make_interval(secs => (v_current_stage-1)*v_interval-v_offset))
        )
      ) then
        select min(c.radius_stage) into v_next_stage
        from jsonb_to_recordset(v_candidates) as c(radius_stage integer,eligible_from timestamptz)
        where c.eligible_from is not null and c.radius_stage>v_current_stage;
        if v_next_stage is not null then
          v_skip := greatest(0,(v_next_stage-1)*v_interval-v_elapsed-v_offset);
          if v_skip>0 then
            update public.marketplace_job_radar_trace
              set acceleration_seconds=v_offset+v_skip,acceleration_published_at=v_base_time,
                  acceleration_settings_updated_at=v_settings_updated_at
              where project_id=v_project_id and job_id=target_job_id;
          end if;
        end if;
      end if;
    end if;
  end if;

  for candidate in
    with candidate_rows as (
      select c.driver_user_id,c.distance_km,c.radius_stage,c.radius_limit_km,c.rating_score,c.tie_breaker
      from jsonb_to_recordset(v_candidates) as c(
        driver_user_id uuid, allowed boolean, distance_km numeric, radius_stage integer,
        radius_limit_km numeric, rating_score numeric, tie_breaker text, eligible_from timestamptz
      )
      where c.allowed or (v_skip>0 and not v_promo_active
        and c.eligible_from<=now()+make_interval(secs=>v_skip))
    ),
    candidates as (
      select
        c.driver_user_id,
        min(c.distance_km) as distance_km,
        (array_agg(c.radius_stage order by c.distance_km nulls last))[1] as radius_stage,
        (array_agg(c.radius_limit_km order by c.distance_km nulls last))[1] as radius_limit_km,
        max(c.rating_score) as rating_score,
        max(c.tie_breaker) as tie_breaker
      from candidate_rows c
      group by c.driver_user_id
    )
    select c.*
    from candidates c
    order by
      case
        when c.tie_breaker = 'rating_then_distance'
          then c.rating_score
      end desc nulls last,
      case
        when c.tie_breaker = 'rating_then_distance'
          then c.distance_km
      end asc nulls last,
      case
        when c.tie_breaker = 'distance_then_rating'
          then c.distance_km
      end asc nulls last,
      case
        when c.tie_breaker = 'distance_then_rating'
          then c.rating_score
      end desc nulls last,
      c.driver_user_id
  loop
    insert into public.notification_outbox(
      project_id,
      user_id,
      kind,
      notification_date,
      dedupe_key,
      title,
      body,
      data
    )
    values(
      v_project_id,
      candidate.driver_user_id,
      'marketplace_job_available',
      current_date,
      app_private.marketplace_job_offer_key(v_project_id,target_job_id),
      'Nueva solicitud disponible',
      'Abre Trabajos para ver una solicitud disponible.',
      jsonb_build_object(
        'event_type',
        'marketplace_job_available',
        'job_id',
        target_job_id,
        'radar_stage',candidate.radius_stage,
        'radar_radius_km',candidate.radius_limit_km,
        'radar_distance_km_at_selection',candidate.distance_km
      )
    )
    on conflict (project_id, user_id, kind, dedupe_key)
    do nothing;

    get diagnostics inserted_rows = row_count;
    enqueued_count := enqueued_count + inserted_rows;
  end loop;

  begin
    update public.marketplace_job_radar_trace
    set total_offers_enqueued=total_offers_enqueued+enqueued_count
    where project_id=v_project_id and job_id=target_job_id;
  exception when others then
    raise warning 'MARKETPLACE_RADAR_COUNT_SKIPPED: %',sqlstate;
  end;

  if enqueued_count > 0 then
    begin
      perform net.http_post(
        url :=
          'https://vvxvnywzgtqhlaqpxyqh.supabase.co/functions/v1/send-push-notifications',
        headers := jsonb_build_object(
          'Content-Type',
          'application/json',
          'x-tuktuk-dispatch-secret',
          (
            select decrypted_secret
            from vault.decrypted_secrets
            where name = 'tuktuk_push_dispatch_secret'
            limit 1
          )
        ),
        body := jsonb_build_object(
          'limit',
          100,
          'max_batches',
          10,
          'concurrency',
          8,
          'time_budget_ms',
          45000
        ),
        timeout_milliseconds := 5000
      );
    exception
      when others then
        null;
    end;
  end if;

  return enqueued_count;
end;
$function$;
