-- Review-only, apply after the scheduled availability candidate. Changes only
-- availability on linked pre-departure Admin cancellation, plus SQL aliases
-- needed by the existing customer RPC's RETURNS TABLE(job_id...) contract.
begin;
do $patch$
declare spec record; definition text; rewritten text;
begin
 for spec in select * from (values
 ('public.admin_cancel_assisted_marketplace_job(uuid,uuid,text,text,uuid)',
  'and vehicle_id=v_assignment.vehicle_id;',
  'and vehicle_id=v_assignment.vehicle_id and not app_private.marketplace_scheduled_before_departure(target_project_id,v_job.id,v_previous);'),
 ('public.cancel_marketplace_customer_job(uuid,text,uuid,text,uuid)',
  'from public.job_assignments where project_id=pid and job_id=j.id',
  'from public.job_assignments ja where ja.project_id=pid and ja.job_id=j.id'),
 ('public.cancel_marketplace_customer_job(uuid,text,uuid,text,uuid)',
  'from public.commission_reservations where project_id=pid and job_id=j.id',
  'from public.commission_reservations r0 where r0.project_id=pid and r0.job_id=j.id')
 ) as x(signature,old_clause,new_clause) loop
   select pg_get_functiondef(to_regprocedure(spec.signature)) into definition;
   if definition is null or length(definition)-length(replace(definition,spec.old_clause,''))<>length(spec.old_clause) then
     raise exception 'SCHEDULED_CANCELLATION_UNEXPECTED_BASELINE: %',spec.signature;
   end if;
   rewritten:=replace(definition,spec.old_clause,spec.new_clause);
   execute rewritten;
 end loop;
end
$patch$;
commit;
