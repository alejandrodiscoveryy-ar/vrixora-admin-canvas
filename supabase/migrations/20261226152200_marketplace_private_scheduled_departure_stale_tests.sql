begin;

-- Only replace the verified private-scheduled departure checks; never edit
-- existing jobs or flip any vehicle to available as a migration.
do $patch$
declare
  fn regprocedure := 'app_private.claim_scheduled_marketplace_vehicle_on_departure()'::regprocedure;
  original text;
  body text;
  availability_clause constant text := $old$  select d.is_active and d.is_available into has_vehicle
    from public.driver_vehicle_assignments d where d.project_id=old.project_id
      and d.driver_user_id=old.assigned_driver_user_id and d.vehicle_id=old.assigned_vehicle_id
      for update;$old$;
  assigned_vehicle_guard constant text := $new$  -- Resting turns off radar availability, but is not an active trip. Preserve
  -- is_available for drivers accepting general work; the real-job conflict
  -- guard below applies in both cases.
  select d.is_active and (d.is_available or d.accepting_jobs is false)
      and exists (
        select 1 from public.driver_profiles p
        where p.project_id=old.project_id and p.user_id=old.assigned_driver_user_id
          and p.status='active' and p.activated_at is not null and p.suspended_at is null
      )
      and exists (
        select 1 from public.vehicles v
        where v.project_id=old.project_id and v.id=old.assigned_vehicle_id
          and v.owner_user_id=old.assigned_driver_user_id
          and v.marketplace_status='active' and v.deleted_at is null
      )
      and app_private.marketplace_onboarding_requirements_complete(
        old.assigned_driver_user_id,old.assigned_vehicle_id
      )
    into has_vehicle
    from public.driver_vehicle_assignments d where d.project_id=old.project_id
      and d.driver_user_id=old.assigned_driver_user_id and d.vehicle_id=old.assigned_vehicle_id
      for update;$new$;
  occupied_clause constant text := $old$       and j.assigned_driver_user_id=old.assigned_driver_user_id
       and j.status in ('en_route','pickup','in_progress','completed','incident')$old$;
  occupied_real_guard constant text := $new$       and j.assigned_driver_user_id=old.assigned_driver_user_id
       and not (j.is_test is true and j.test_deleted_at is not null)
       and (
         j.status in ('en_route','pickup','in_progress','completed','incident')
         or (j.status='accepted' and not exists (
           select 1 from app_private.marketplace_scheduled_commercial_links pending_private
           where pending_private.project_id=j.project_id and pending_private.job_id=j.id
         ))
       )$new$;
begin
  original:=pg_get_functiondef(fn);
  if strpos(original,assigned_vehicle_guard)>0 and strpos(original,occupied_real_guard)>0 then return; end if;
  if length(original)-length(replace(original,availability_clause,''))<>length(availability_clause)
     or length(original)-length(replace(original,occupied_clause,''))<>length(occupied_clause) then
    raise exception 'SCHEDULED_DEPARTURE_GUARD_DRIFT';
  end if;
  body:=replace(replace(original,availability_clause,assigned_vehicle_guard),occupied_clause,occupied_real_guard);
  execute body;
end;
$patch$;
commit;
