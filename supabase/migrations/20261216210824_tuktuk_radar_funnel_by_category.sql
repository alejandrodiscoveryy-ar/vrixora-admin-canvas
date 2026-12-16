-- One on-demand aggregate for the 14-day funnel. No phone numbers,
-- driver or passenger identifiers, coordinates, or per-job rows leave SQL.
set local lock_timeout = '2s';
set local statement_timeout = '12s';

create function app_private.tuktuk_radar_funnel_v1(target_project_id uuid)
returns jsonb language plpgsql stable security definer set search_path = ''
as $body$
begin
  perform app_private.require_project_permission(target_project_id,'marketplace.view');
  if not exists (
    select 1 from public.projects p where p.id=target_project_id and p.slug='tuktuk-control'
  ) then
    raise exception 'RADAR_PROJECT_INVALID' using errcode='42501';
  end if;
  return (
  with recent as materialized (
    select j.id, j.status, coalesce(r.vehicle_category_code,j.pricing_vehicle_category_code,'other') as category,
      t.total_offers_enqueued, j.project_id
    from public.jobs j
    join public.service_requests r on r.project_id=j.project_id and r.id=j.service_request_id
    left join public.marketplace_job_radar_trace t on t.project_id=j.project_id and t.job_id=j.id
    where j.project_id=target_project_id and j.created_at>=now()-interval '14 days'
      and not j.is_test and j.test_deleted_at is null
      and not exists (select 1 from public.marketplace_admin_test_customers c
                      where c.project_id=j.project_id and c.customer_id=r.customer_id)
      and not exists (select 1 from public.marketplace_admin_care_jobs c
                      where c.project_id=j.project_id and c.job_id=j.id)
      and not exists (select 1 from public.marketplace_admin_whatsapp_quotes w
                      where w.project_id=j.project_id and w.job_id=j.id)
  ), accepted as materialized (
    select j.id, j.category, a.driver_user_id
    from recent j join public.job_assignments a on a.project_id=j.project_id and a.job_id=j.id
    where a.accepted_at is not null
  ), outcomes as (
    select j.*, exists(select 1 from accepted a where a.id=j.id) as assigned
    from recent j
  ), gps as (
    select v.category_code as category, count(distinct a.driver_user_id) as working,
      count(distinct a.driver_user_id) filter (where l.captured_at between now()-interval '5 minutes' and now()+interval '30 seconds'
        and l.received_at >= now()-interval '5 minutes') as fresh
    from public.driver_vehicle_assignments a
    join public.vehicles v on v.project_id=a.project_id and v.id=a.vehicle_id
    left join public.marketplace_driver_locations l on l.project_id=a.project_id
      and l.driver_user_id=a.driver_user_id and l.vehicle_id=a.vehicle_id
    where a.project_id=target_project_id and a.is_active and a.accepting_jobs and a.is_available
      and v.deleted_at is null
    group by 1
  ), alerts as (
    select j.category, count(distinct o.user_id) filter (where o.delivery_status='sent') as sent,
      count(distinct o.user_id) filter (where o.read_at is not null) as opened
    from public.notification_outbox o join recent j on j.project_id=o.project_id and o.data->>'job_id'=j.id::text
    where o.project_id=target_project_id and o.kind='marketplace_job_available'
      and o.created_at>=now()-interval '14 days'
    group by 1
  ), categories as (
    select category from gps union select category from recent
  ), entries as (
    select c.category,coalesce(g.working,0) as working,coalesce(g.fresh,0) as fresh,
      coalesce(s.sent,0) as sent,coalesce(s.opened,0) as opened,
      (select count(distinct a.driver_user_id) from accepted a where a.category=c.category) as accepted,
      (select count(*) from recent j where j.category=c.category) as requests
    from categories c left join gps g using(category) left join alerts s using(category)
  )
  select jsonb_build_object(
    'checkedAt',now(), 'requests',count(*),
    'settled',count(*) filter (where status='settled'),
    'cancelled',count(*) filter (where status='cancelled_by_customer'),
    'noOffers',count(*) filter (where status='cancelled_by_customer' and not assigned and total_offers_enqueued=0),
    'offersWithoutAssignment',count(*) filter (where status='cancelled_by_customer' and not assigned and total_offers_enqueued>0),
    'unrecorded',count(*) filter (where status='cancelled_by_customer' and not assigned and total_offers_enqueued is null),
    'categories',coalesce((select jsonb_agg(to_jsonb(e) order by e.requests desc,e.category) from entries e),'[]'::jsonb)
  ) from outcomes
  );
end;
$body$;
revoke all on function app_private.tuktuk_radar_funnel_v1(uuid) from public, anon, authenticated;
grant execute on function app_private.tuktuk_radar_funnel_v1(uuid) to authenticated;

create function public.admin_get_marketplace_radar_funnel_v1(target_project_id uuid)
returns jsonb language sql stable security invoker set search_path = ''
as $body$
  select app_private.tuktuk_radar_funnel_v1(target_project_id);
$body$;
revoke all on function public.admin_get_marketplace_radar_funnel_v1(uuid) from public, anon, authenticated;
grant execute on function public.admin_get_marketplace_radar_funnel_v1(uuid) to authenticated;

-- Fail closed if grants drift or the authenticated role cannot invoke the function.
do $checks$
begin
  if has_function_privilege('anon','public.admin_get_marketplace_radar_funnel_v1(uuid)','EXECUTE')
    or has_function_privilege('anon','app_private.tuktuk_radar_funnel_v1(uuid)','EXECUTE')
    or not has_function_privilege('authenticated','public.admin_get_marketplace_radar_funnel_v1(uuid)','EXECUTE')
    or not has_schema_privilege('authenticated','app_private','USAGE') then
      raise exception 'RADAR_FUNNEL_GRANTS_INVALID';
  end if;
end;
$checks$;
notify pgrst, 'reload schema';
