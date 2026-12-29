-- Read-only aggregate for the explicitly started capacity probe. No operational data mutations.
begin;
create function app_private.tuktuk_capacity_preflight_v2(target_project_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $fn$
declare t timestamptz:=statement_timestamp(); private_block boolean; open_block boolean; cron_ok boolean;
begin
  if auth.uid() is null or target_project_id is distinct from 'dfb41cea-a812-46f2-b511-7a60bd3d78af'::uuid then
    raise exception 'CAPACITY_PREFLIGHT_NOT_AUTHORIZED' using errcode='42501';
  end if;
  perform app_private.require_project_permission(target_project_id,'settings.manage');
  perform app_private.require_project_permission(target_project_id,'marketplace.view');
  perform app_private.require_open_scheduled_admin_actor(target_project_id);
  -- Only a past accepted assignment with one matching, real terminal job is clear.
  -- Unknown/unlinked or conflicting accepted assignments remain blockers, even if old.
  select exists(select 1 from app_private.marketplace_scheduled_assignments a
    where a.project_id=target_project_id and (
      case
        when a.status in ('rejected','expired','cancelled') then false
        when a.status='pending' and a.pickup_at<=t then false -- canonical pending expiration
        when a.status='pending' then a.pickup_at<=t+interval '45 minutes'
        when a.status='accepted' then case
          when a.pickup_at>t+interval '45 minutes' then false
          when a.pickup_at>=t then true
          else not exists(select 1 from app_private.marketplace_scheduled_commercial_links l
            join public.jobs j on j.project_id=l.project_id and j.id=l.job_id
            where l.project_id=a.project_id and l.assignment_id=a.id
              and j.status in ('settled','cancelled') and not j.is_test and j.test_deleted_at is null
              and (select count(*) from app_private.marketplace_scheduled_commercial_links x where x.project_id=a.project_id and x.assignment_id=a.id)=1)
        end
        else true
      end is distinct from false
    )) into private_block;
  select exists(select 1 from app_private.marketplace_open_scheduled_offers o
    where o.project_id=target_project_id and (
      case
        when o.status in ('draft','cancelled','expired') then false
        when o.status='open' then case when o.claim_deadline<=t then false else o.pickup_at<=t+interval '45 minutes' end
        when o.status='claiming' then true
        when o.status='claimed' then case
          when o.pickup_at>t+interval '45 minutes' then false
          when o.pickup_at>=t then true
          else not exists(select 1 from app_private.marketplace_scheduled_commercial_links l
            join app_private.marketplace_scheduled_assignments a on a.project_id=l.project_id and a.id=l.assignment_id
            join public.jobs j on j.project_id=l.project_id and j.id=l.job_id
            where l.project_id=o.project_id and l.assignment_id=o.assignment_id and l.job_id=o.job_id
              and a.pickup_at=o.pickup_at and a.pickup_at<t and a.status in ('accepted','cancelled')
              and j.status in ('settled','cancelled') and not j.is_test and j.test_deleted_at is null
              and (select count(*) from app_private.marketplace_scheduled_commercial_links x where x.project_id=o.project_id and x.assignment_id=o.assignment_id)=1)
        end
        else true
      end is distinct from false
    )) into open_block;
  -- The health dashboard captures only a 5-minute snapshot; check live successes
  -- within the unchanged task-specific limits from the existing collector.
  with recent as materialized (select jobid,status,end_time from cron.job_run_details order by runid desc limit 300),
    expected(name,minutes) as (values ('marketplace-dispatch-waves',3),('tuktuk-job-reminders-v1',3),('marketplace-impulsa-reconcile-v1',5),('tuktuk-push-dispatch',15),('tuktuk-expire-inactive-shifts-v2',40)),
    checked as (select e.name,count(j.jobid)=1 and coalesce(bool_and(j.active),false) and exists(
      select 1 from recent r join cron.job k on k.jobid=r.jobid where k.jobname=e.name
        and r.status='succeeded' and r.end_time between t-make_interval(mins=>e.minutes) and t
    ) as good from expected e left join cron.job j on j.jobname=e.name group by e.name,e.minutes)
  select count(*)=5 and coalesce(bool_and(good),false) and not exists(
    select 1 from recent where status='failed' and end_time>=t-interval '15 minutes') into cron_ok from checked;
  return jsonb_build_object('checked_at',t,'private_clear',not private_block,'open_clear',not open_block,'cron_clear',cron_ok);
end $fn$;
revoke all on function app_private.tuktuk_capacity_preflight_v2(uuid) from public,anon,authenticated,service_role;
grant execute on function app_private.tuktuk_capacity_preflight_v2(uuid) to authenticated;
create function public.admin_get_tuktuk_capacity_preflight_v2(target_project_id uuid)
returns jsonb language sql stable security invoker set search_path='' as $fn$
 select app_private.tuktuk_capacity_preflight_v2(target_project_id)
$fn$;
revoke all on function public.admin_get_tuktuk_capacity_preflight_v2(uuid) from public,anon,authenticated,service_role;
grant execute on function public.admin_get_tuktuk_capacity_preflight_v2(uuid) to authenticated;
commit;
