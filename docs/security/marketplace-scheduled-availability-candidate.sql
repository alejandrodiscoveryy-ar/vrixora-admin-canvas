-- Review-only: modify only the availability clause of four canonical functions.
-- Apply after the scheduled bridge; abort atomically on any unrecognized body.
begin;

create function app_private.marketplace_scheduled_before_departure(
 p_project uuid,p_job uuid,p_state text
) returns boolean language sql stable security invoker set search_path='' as $fn$
 select p_state='accepted' and exists(
   select 1 from app_private.marketplace_scheduled_commercial_links
   where project_id=p_project and job_id=p_job
 )
$fn$;
revoke all on function app_private.marketplace_scheduled_before_departure(uuid,uuid,text)
 from public,anon,authenticated,service_role;

do $patch$
declare spec record; definition text; rewritten text;
begin
 for spec in select * from (values
 ('app_private.finish_marketplace_job_core(uuid,text,uuid,uuid,text,uuid)', 
  'and other.assigned_vehicle_id=a.vehicle_id',
  'and other.assigned_vehicle_id=a.vehicle_id and not app_private.marketplace_scheduled_before_departure(pid,other.id,other.status)'),
 ('public.admin_resolve_marketplace_incident(uuid,uuid,text,text,uuid)', 
  'and x.assigned_vehicle_id=dva.vehicle_id and (x.status',
  'and x.assigned_vehicle_id=dva.vehicle_id and not app_private.marketplace_scheduled_before_departure(target_project_id,x.id,x.status) and (x.status'),
 ('public.cancel_my_marketplace_job(uuid,text,uuid)',
  'set is_available=is_active where project_id=pid and driver_user_id=actor and vehicle_id=x.vehicle_id;',
  'set is_available=is_active where project_id=pid and driver_user_id=actor and vehicle_id=x.vehicle_id and not app_private.marketplace_scheduled_before_departure(pid,j.id,previous);'),
 ('public.cancel_marketplace_customer_job(uuid,text,uuid,text,uuid)',
  'set is_available=is_active where project_id=pid and driver_user_id=a.driver_user_id and vehicle_id=a.vehicle_id;',
  'set is_available=is_active where project_id=pid and driver_user_id=a.driver_user_id and vehicle_id=a.vehicle_id and not app_private.marketplace_scheduled_before_departure(pid,j.id,previous_status);')
 ) as x(signature,old_clause,new_clause) loop
   select pg_get_functiondef(to_regprocedure(spec.signature)) into definition;
   if definition is null or
      length(definition)-length(replace(definition,spec.old_clause,'')) <> length(spec.old_clause) then
     raise exception 'SCHEDULED_AVAILABILITY_UNEXPECTED_BASELINE: %',spec.signature;
   end if;
   rewritten:=replace(definition,spec.old_clause,spec.new_clause);
   execute rewritten;
 end loop;
end
$patch$;

commit;
