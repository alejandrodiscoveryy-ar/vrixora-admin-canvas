-- Allow two minutes of sampling/scheduler jitter for the five-minute Impulsa reconciliation job.
-- Only the health threshold changes; actual cron schedules, failed/disabled alerts and permissions are unchanged.
CREATE OR REPLACE FUNCTION app_private.collect_system_health_v2()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  t timestamptz:=clock_timestamp();
  bucket timestamptz:=date_bin('5 minutes',t,'2000-01-01 00:00:00+00'::timestamptz);
  d jsonb; prev jsonb; prev_t timestamptz; growth numeric;
  alerts jsonb:='[]'::jsonb; item jsonb;
  missing_count integer; overdue_count integer;
  retention_id bigint; retention_active boolean; retention_command text;
  retention_days integer; retention_last_success timestamptz;
  retention_latest_id bigint; retention_latest_status text;
  retention_previous jsonb; retention_checked_at timestamptz; retention_expired integer;
  retention_level text; retention_detail text;
begin
  if not pg_try_advisory_xact_lock(764193201) then return; end if;
  if exists(select 1 from app_private.system_health_samples_v2 where sampled_at=bucket) then return; end if;
  with connections as (
    select count(*) filter(where backend_type='client backend') clients,
      count(*) filter(where backend_type='client backend' and state='active' and pid<>pg_backend_pid()) active,
      count(*) filter(where backend_type='client backend' and cardinality(pg_blocking_pids(pid))>0) blocked
    from pg_catalog.pg_stat_activity
  ), recent as materialized (
    select jobid,status,end_time from cron.job_run_details order by runid desc limit 300
  ), sample as (
    select count(*) filter(where end_time>=t-interval '15 minutes' and status in ('succeeded','failed')) completed,
      count(*) filter(where end_time>=t-interval '15 minutes' and status='failed') failed
    from recent
  ), essential(name, allowed_minutes) as (
    values ('marketplace-dispatch-waves',3),('tuktuk-job-reminders-v1',3),
      ('marketplace-impulsa-reconcile-v1',7),('tuktuk-push-dispatch',15),
      ('tuktuk-expire-inactive-shifts-v2',40)
  ), checks as (
    select e.name, j.jobid, coalesce(j.active,false) enabled,
      (select max(r.end_time) from recent r where r.jobid=j.jobid and r.status='succeeded') last_success,
      e.allowed_minutes
    from essential e left join cron.job j on j.jobname=e.name
  )
  select jsonb_build_object('sampled_at',t,'database_bytes',pg_database_size(current_database()),
    'cron_history_bytes',pg_total_relation_size('cron.job_run_details'::regclass),
    'client_connections',connections.clients,'max_connections',current_setting('max_connections')::int,
    'active_queries',connections.active,'blocked_queries',connections.blocked,
    'active_cron',(select count(*) from cron.job where active),
    'cron_completed_sample',sample.completed,'cron_failed_sample',sample.failed,
    'essential_cron',(select jsonb_agg(to_jsonb(c) order by c.name) from checks c))
  into d from connections cross join sample;
  select count(*) filter(where not (x->>'enabled')::boolean),
    count(*) filter(where (x->>'enabled')::boolean and
      ((x->>'last_success') is null or (x->>'last_success')::timestamptz<t-make_interval(mins=>(x->>'allowed_minutes')::int)))
    into missing_count,overdue_count from jsonb_array_elements(d->'essential_cron') x;
  select snapshot,sampled_at into prev,prev_t from app_private.system_health_samples_v2
    where sampled_at<=bucket-interval '24 hours' order by sampled_at desc limit 1;
  if prev is not null and prev_t>=bucket-interval '25 hours' then
    growth:=(d->>'database_bytes')::numeric-(prev->>'database_bytes')::numeric;
    d:=d||jsonb_build_object('growth_24h_bytes',growth,
      'days_to_90_percent',case when growth>0 then greatest(0,round((450000000-(d->>'database_bytes')::numeric)/growth,1)) else null end);
  end if;
  if (d->>'database_bytes')::numeric>=375000000 then
    alerts:=alerts||jsonb_build_array(jsonb_build_object('code','database','severity',case when (d->>'database_bytes')::numeric>=450000000 then 'critical' else 'warning' end,'detail','Base de datos cerca del límite de referencia de 500 MB.'));
  end if;
  if (d->>'days_to_90_percent')::numeric<=3 and (d->>'database_bytes')::numeric<450000000 then
    alerts:=alerts||jsonb_build_array(jsonb_build_object('code','growth','severity','warning','detail','Al ritmo neto de las últimas 24 h, podría alcanzarse el 90% en tres días o menos. Estimación, no garantía.'));
  end if;
  if (d->>'client_connections')::numeric>=0.7*(d->>'max_connections')::numeric then
    alerts:=alerts||jsonb_build_array(jsonb_build_object('code','connections','severity',case when (d->>'client_connections')::numeric>=0.85*(d->>'max_connections')::numeric then 'critical' else 'warning' end,'detail','Conexiones PostgreSQL elevadas.'));
  end if;
  if (d->>'blocked_queries')::int>0 then
    alerts:=alerts||jsonb_build_array(jsonb_build_object('code','blocks','severity',case when exists(select 1 from app_private.system_health_incidents_v2 where code='blocks' and resolved_at is null and opened_at<=t-interval '5 minutes') then 'critical' else 'warning' end,'detail','Hay consultas bloqueadas. Revisar transacciones; no cancelar sesiones automáticamente.'));
  end if;

  -- Physical allocation alone does not establish a retention failure.
  -- Recognize current and legacy policies without changing the schedule.
  select jobid,active,command into retention_id,retention_active,retention_command
    from cron.job where jobname='tuktuk-cron-history-retention-v1';
  retention_days:=case
    when strpos(retention_command,'interval ''30 days''')>0 and strpos(retention_command,'interval ''3 days''')>0 and strpos(retention_command,'interval ''7 days''')=0 then 3
    when strpos(retention_command,'interval ''30 days''')>0 and strpos(retention_command,'interval ''7 days''')>0 and strpos(retention_command,'interval ''3 days''')=0 then 7
    else null end;
  if retention_id is not null then
    with recent_retention as materialized (
      select runid,jobid,status,end_time from cron.job_run_details order by runid desc limit 5000
    )
    select max(end_time) filter(where status='succeeded'),
      (array_agg(runid order by runid desc))[1], (array_agg(status order by runid desc))[1]
      into retention_last_success,retention_latest_id,retention_latest_status
      from recent_retention where jobid=retention_id and status in ('succeeded','failed') and end_time is not null;
  end if;
  if retention_days is not null and coalesce(retention_active,false) then
    select snapshot into retention_previous from app_private.system_health_samples_v2 order by sampled_at desc limit 1;
    -- Reuse the count until a new cleanup completes or one hour elapses.
    if retention_previous->>'cron_retention_last_run_id' is not distinct from retention_latest_id::text
      and retention_previous->>'cron_retention_days'=retention_days::text
      and (retention_previous->>'cron_retention_checked_at')::timestamptz>t-interval '1 hour'
      and retention_previous->>'cron_retention_expired_capped' is not null then
      retention_checked_at:=(retention_previous->>'cron_retention_checked_at')::timestamptz;
      retention_expired:=(retention_previous->>'cron_retention_expired_capped')::integer;
    else
      select count(*)::integer into retention_expired from (
        select 1 from cron.job_run_details where end_time is not null and
          ((status='succeeded' and end_time<t-make_interval(days=>retention_days))
            or (status='failed' and end_time<t-interval '30 days'))
        limit 5000
      ) expired_rows;
      retention_checked_at:=t;
    end if;
  end if;
  select case when history_bytes>=125000000 or not coalesce(active,false) or last_success is null or last_success<measured_at-interval '3 hours' then 'critical'
    when latest_status is distinct from 'succeeded' or last_success<measured_at-interval '90 minutes' or expired is null or expired>=5000 then 'warning'
    else 'ok' end into retention_level from (
    select (d->>'cron_history_bytes')::numeric as history_bytes, retention_active as active,
      retention_last_success as last_success, t as measured_at, retention_latest_status as latest_status,
      retention_expired as expired
  ) retention_evidence;
  retention_detail:=case
    when (d->>'cron_history_bytes')::numeric>=125000000 then 'Historial técnico alcanza 125 MB. Revisar almacenamiento y retención.'
    when not coalesce(retention_active,false) then 'Limpieza automática del historial ausente o desactivada.'
    when retention_last_success is null or retention_last_success<t-interval '3 hours' then 'No hay limpieza exitosa confirmada en las últimas tres horas.'
    when retention_latest_status is distinct from 'succeeded' or retention_last_success<t-interval '90 minutes' then 'Limpieza del historial fallida o atrasada. Revisar Cron.'
    when retention_expired is null then 'Política de retención no confirmada. Revisar configuración.'
    when retention_expired>=5000 then 'Hay al menos 5000 registros técnicos vencidos pendientes de limpieza.'
    else 'Retención controlada; espacio reservado reutilizable.' end;
  d:=d||jsonb_build_object('cron_retention_status',retention_level,'cron_retention_detail',retention_detail,
    'cron_retention_days',retention_days,'cron_retention_last_success',retention_last_success,
    'cron_retention_last_run_id',retention_latest_id,'cron_retention_checked_at',retention_checked_at,
    'cron_retention_expired_capped',retention_expired);
  if retention_level<>'ok' then
    alerts:=alerts||jsonb_build_array(jsonb_build_object('code','cron_storage','severity',retention_level,'detail',retention_detail));
  end if;
  if missing_count>0 then
    alerts:=alerts||jsonb_build_array(jsonb_build_object('code','cron_disabled','severity','critical','detail',missing_count||' procesos esenciales desactivados o ausentes.'));
  end if;
  if overdue_count>0 then
    alerts:=alerts||jsonb_build_array(jsonb_build_object('code','cron_overdue','severity','warning','detail',overdue_count||' procesos esenciales sin éxito reciente confirmado en la muestra acotada. Verificar en Cron.'));
  end if;
  if (d->>'cron_failed_sample')::int>0 then
    alerts:=alerts||jsonb_build_array(jsonb_build_object('code','cron_failed','severity',case when (d->>'cron_failed_sample')::int>=2 then 'critical' else 'warning' end,'detail','Se detectaron ejecuciones fallidas en los últimos 15 minutos (máximo 300).'));
  end if;
  for item in select value from jsonb_array_elements(alerts) loop
    insert into app_private.system_health_incidents_v2 as i(code,severity,opened_at,last_seen_at,detail)
      values(item->>'code',item->>'severity',t,t,item->>'detail')
      on conflict(code) where resolved_at is null do update set
      severity=excluded.severity,last_seen_at=excluded.last_seen_at,detail=excluded.detail,
      acknowledged_at=case when i.severity='warning' and excluded.severity='critical' then null else i.acknowledged_at end,
      acknowledged_by=case when i.severity='warning' and excluded.severity='critical' then null else i.acknowledged_by end;
  end loop;
  -- Resolve only after two consecutive healthy samples; unknown coverage is not a healthy result.
  update app_private.system_health_incidents_v2 i set resolved_at=t
    where i.resolved_at is null and i.code not like 'provider_%' and i.last_seen_at<=t-interval '9 minutes'
      and not exists(select 1 from jsonb_array_elements(alerts) a where a->>'code'=i.code)
      and not (i.code='growth' and not (d ? 'growth_24h_bytes'))
      and not (i.code='cron_failed' and (d->>'cron_completed_sample')::int=0);
  insert into app_private.system_health_samples_v2 values(bucket,d);
  delete from app_private.system_health_samples_v2 where sampled_at<bucket-interval '7 days';
  delete from app_private.system_health_incidents_v2 where resolved_at<t-interval '30 days';
end $function$;
