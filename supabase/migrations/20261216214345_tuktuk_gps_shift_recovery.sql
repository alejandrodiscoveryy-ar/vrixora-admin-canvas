-- TukTuk only. Enable after the compatible push dispatcher has been deployed.
-- The existing 12 h shift limit and its emergency switch remain independent.
create table app_private.tuktuk_gps_watch_config_v1 (
  singleton boolean primary key default true check (singleton),
  enabled boolean not null default false,
  activated_at timestamptz,
  check (not enabled or activated_at is not null)
);
insert into app_private.tuktuk_gps_watch_config_v1 default values;
create table app_private.tuktuk_gps_rests_v1 (
  project_id uuid not null, local_day date not null, rests integer not null check (rests>0),
  primary key (project_id,local_day)
);
revoke all on app_private.tuktuk_gps_watch_config_v1,app_private.tuktuk_gps_rests_v1
  from public,anon,authenticated;

-- Separate the clock of an accepted fix from the clock of any app contact.
-- A new shift always starts with its own grace period, even without a first fix.
create view app_private.tuktuk_gps_shift_state_v1 with (security_invoker=true) as
select a.project_id, a.driver_user_id, a.vehicle_id, a.working_since,
  greatest(a.working_since,
    least(l.captured_at,l.received_at),
    least(h.captured_at,h.received_at)) as gps_since,
  greatest(a.working_since,s.last_contact_at,l.received_at,h.received_at) as contact_since,
  a.updated_at as assignment_updated_at,
  'gps-recovery:v1:' || md5(a.driver_user_id::text || ':' || a.vehicle_id || ':' ||
    extract(epoch from a.working_since)::text) as notice_key,
  (exists (
    select 1 from public.jobs j
    left join public.marketplace_incident_resolutions r
      on r.project_id=j.project_id and r.job_id=j.id
    where j.project_id=a.project_id and j.assigned_driver_user_id=a.driver_user_id
      and j.test_deleted_at is null and (
        j.status in ('accepted','en_route','pickup','in_progress','completed')
        or (j.status='incident' and r.id is null))
  ) or exists (
    select 1 from public.job_assignments x
    join public.jobs j on j.project_id=x.project_id and j.id=x.job_id
    where x.project_id=a.project_id and x.driver_user_id=a.driver_user_id
      and x.completed_at is null and x.cancelled_at is null
      and j.test_deleted_at is null and j.status in ('published','accepted','en_route','pickup','in_progress')
  )) as protected
from public.driver_vehicle_assignments a
join public.projects p on p.id=a.project_id and p.slug='tuktuk-control'
left join app_private.marketplace_driver_presence_v2 s
  on s.project_id=a.project_id and s.driver_user_id=a.driver_user_id and s.vehicle_id=a.vehicle_id
left join public.marketplace_driver_locations l
  on l.project_id=a.project_id and l.driver_user_id=a.driver_user_id and l.vehicle_id=a.vehicle_id
left join app_private.marketplace_driver_last_confirmed_gps_v1 h
  on h.project_id=a.project_id and h.driver_user_id=a.driver_user_id and h.vehicle_id=a.vehicle_id
where a.is_active and a.accepting_jobs and a.is_available and a.working_since is not null;
revoke all on app_private.tuktuk_gps_shift_state_v1 from public,anon,authenticated;

-- Never backdate the rollout. Recent edits also defer a rest, but never count as GPS.
create view app_private.tuktuk_gps_shift_actions_v1 with (security_invoker=true) as
select s.*,
  greatest(s.gps_since,s.contact_since,s.assignment_updated_at,c.activated_at)
    <= now()-interval '30 minutes' as rest_due
from app_private.tuktuk_gps_shift_state_v1 s
join app_private.tuktuk_gps_watch_config_v1 c on c.singleton and c.enabled
join app_private.marketplace_presence_policy_v2 p on p.singleton and p.auto_expire_enabled
where not s.protected
  and greatest(s.gps_since,c.activated_at) <= now()-interval '10 minutes';
revoke all on app_private.tuktuk_gps_shift_actions_v1 from public,anon,authenticated;

create function app_private.tuktuk_gps_shift_watch_v1()
returns integer language plpgsql security definer set search_path=''
as $watch$
declare
  candidate record;
  current_shift record;
  closed integer := 0;
begin
  if not exists(select 1 from app_private.tuktuk_gps_watch_config_v1 where enabled) then
    return 0;
  end if;
  -- Same row lock used by presence, GPS writes and changes of shift.
  for candidate in
    select a.project_id,a.driver_user_id,a.vehicle_id,a.working_since
    from public.driver_vehicle_assignments a
    join app_private.tuktuk_gps_shift_actions_v1 s
      using (project_id,driver_user_id,vehicle_id,working_since)
    where s.rest_due or (
      not exists (
        select 1 from public.notification_outbox o
        where o.project_id=s.project_id and o.user_id=s.driver_user_id
          and o.kind='marketplace_gps_recovery' and o.dedupe_key=s.notice_key
      ) and exists (
        select 1 from public.push_device_tokens t
        where t.project_id=s.project_id and t.user_id=s.driver_user_id and t.enabled
          and t.app_scope='client' and t.platform in ('android','web')
      )
    )
    for update of a skip locked
  loop
    -- A signal may have arrived or a job may have started before the lock.
    select * into current_shift from app_private.tuktuk_gps_shift_actions_v1 s
      where s.project_id=candidate.project_id and s.driver_user_id=candidate.driver_user_id
        and s.vehicle_id=candidate.vehicle_id and s.working_since=candidate.working_since;
    if not found then continue; end if;
    if current_shift.rest_due then
      update public.driver_vehicle_assignments a
         set accepting_jobs=false,is_available=false,updated_at=now()
       where a.project_id=candidate.project_id and a.driver_user_id=candidate.driver_user_id
         and a.vehicle_id=candidate.vehicle_id and a.working_since=candidate.working_since
         and a.is_active and a.accepting_jobs and a.is_available;
      if found then
        closed := closed + 1;
        -- Count events only. No new log of people, positions or tokens.
        insert into app_private.tuktuk_gps_rests_v1 as d(project_id,local_day,rests)
          values (candidate.project_id,(now() at time zone 'America/Havana')::date,1)
          on conflict (project_id,local_day) do update set rests=d.rests+1;
      end if;
    else
      insert into public.notification_outbox
        (project_id,user_id,kind,notification_date,dedupe_key,title,body,data)
      values (candidate.project_id,candidate.driver_user_id,'marketplace_gps_recovery',
        (now() at time zone 'America/Havana')::date,current_shift.notice_key,
        'TukTuk · Revisa tu ubicación',
        'Si sigues trabajando, abre TukTuk y revisa el GPS. Tras 30 minutos sin GPS ni conexión pasarás a Descansando.',
        jsonb_build_object('event_type','marketplace_gps_recovery','target_audience','client'))
      on conflict (project_id,user_id,kind,dedupe_key) do nothing;
    end if;
  end loop;
  return closed;
end;
$watch$;
revoke all on function app_private.tuktuk_gps_shift_watch_v1() from public,anon,authenticated;

-- The privileged dispatcher checks *again* after claiming the row, before delivery.
create function public.tuktuk_gps_reminder_current_v1(target_project_id uuid,target_notification_id bigint)
returns boolean language sql stable security definer set search_path=''
as $current$
  select exists (
    select 1 from public.notification_outbox o
    join app_private.tuktuk_gps_shift_actions_v1 s
      on s.project_id=o.project_id and s.driver_user_id=o.user_id and s.notice_key=o.dedupe_key
    where o.id=target_notification_id and o.project_id=target_project_id
      and o.kind='marketplace_gps_recovery' and o.delivery_status='processing'
      and o.created_at>now()-interval '10 minutes' and not s.rest_due
  );
$current$;
revoke all on function public.tuktuk_gps_reminder_current_v1(uuid,bigint) from public,anon,authenticated;
grant execute on function public.tuktuk_gps_reminder_current_v1(uuid,bigint) to service_role;

-- Preserve the existing authorization, commercial metrics and GPS cutoff verbatim.
CREATE OR REPLACE FUNCTION public.admin_get_marketplace_radar_readiness(target_project_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_result jsonb;
begin
  perform app_private.require_project_permission(target_project_id,'marketplace.view');
  if not exists(select 1 from public.projects p where p.id=target_project_id and p.slug='tuktuk-control') then
    raise exception 'RADAR_PROJECT_INVALID' using errcode='42501';
  end if;
  with work as materialized (
    select a.project_id,a.driver_user_id,a.vehicle_id,
      exists (
        select 1 from public.driver_profiles d
          join public.vehicles v on v.project_id=d.project_id and v.id=a.vehicle_id
        where d.project_id=a.project_id and d.user_id=a.driver_user_id
          and d.status='active' and d.activated_at is not null and d.suspended_at is null
          and v.marketplace_status='active' and v.deleted_at is null
      ) as profile_active,
      app_private.marketplace_onboarding_requirements_complete(a.driver_user_id,a.vehicle_id)
        as onboarding_complete,
      ((app_private.has_active_marketplace_work_trial(a.driver_user_id)
        or app_private.has_confirmed_marketplace_initial_deposit(a.driver_user_id) OR app_private.wallet_transition_active(a.project_id)) AND app_private.wallet_debt(a.project_id,a.driver_user_id)=0)
        as legacy_commercial_access,
      exists (
        select 1 from public.marketplace_driver_locations l
        where l.project_id=a.project_id and l.driver_user_id=a.driver_user_id
          and l.vehicle_id=a.vehicle_id
          and l.captured_at between now()-interval '5 minutes' and now()+interval '30 seconds'
          and l.received_at>=now()-interval '5 minutes'
      ) as gps_recent,
      exists (
        select 1 from public.push_device_tokens t
        where t.project_id=a.project_id and t.user_id=a.driver_user_id
          and t.app_scope='client' and t.enabled and t.platform='android'
      ) as android_push,
      exists (
        select 1 from public.push_device_tokens t
        where t.project_id=a.project_id and t.user_id=a.driver_user_id
          and t.app_scope='client' and t.enabled and t.platform='android'
          and t.job_alert_channel_version=2
      ) as channel_v2
    from public.driver_vehicle_assignments a
    where a.project_id=target_project_id
      and a.is_active and a.accepting_jobs and a.is_available
  )
  select jsonb_build_object(
      'checked_at',now(),
      'gps_ttl_seconds',300,
      'working',count(distinct driver_user_id),
      'gps_recent',count(distinct driver_user_id) filter(where gps_recent),
      'gps_missing',count(distinct driver_user_id) filter(where not gps_recent),
      'profile_ready',count(distinct driver_user_id) filter(where onboarding_complete and profile_active),
      'profile_blocked',count(distinct driver_user_id) filter(where not onboarding_complete or not profile_active),
      'commercially_ready',count(distinct driver_user_id) filter(where onboarding_complete and legacy_commercial_access and profile_active),
      'commercially_blocked',count(distinct driver_user_id) filter(where not onboarding_complete or not legacy_commercial_access or not profile_active),
      'radar_reachable',count(distinct driver_user_id) filter(where onboarding_complete and profile_active and gps_recent),
      'android_push_enabled',count(distinct driver_user_id) filter(where android_push),
      'android_channel_v2',count(distinct driver_user_id) filter(where channel_v2)
  ) into v_result from work;

  return coalesce(v_result,'{}'::jsonb) || (
    select jsonb_build_object(
      'gps_unconfirmed',count(*) filter(where last_fix <= now()-interval '15 minutes'),
      'gps_no_contact',count(*) filter(where last_fix <= now()-interval '15 minutes'
        and last_seen <= now()-interval '15 minutes'),
      'gps_rests_today',coalesce((select d.rests from app_private.tuktuk_gps_rests_v1 d
        where d.project_id=target_project_id and d.local_day=(now() at time zone 'America/Havana')::date),0),
      'gps_watch_active',exists(select 1 from app_private.tuktuk_gps_watch_config_v1 c
        join app_private.marketplace_presence_policy_v2 p on p.singleton and p.auto_expire_enabled
        where c.singleton and c.enabled)
    ) from (
      select driver_user_id,max(gps_since) last_fix,max(contact_since) last_seen
      from app_private.tuktuk_gps_shift_state_v1 where project_id=target_project_id group by driver_user_id
    ) drivers
  );
end;
$function$;

select cron.schedule('tuktuk-gps-shift-watch-v1','* * * * *',
  'select app_private.tuktuk_gps_shift_watch_v1();');
