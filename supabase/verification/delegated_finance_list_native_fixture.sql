-- Metadata-only exact list function, no records.
CREATE OR REPLACE FUNCTION public.admin_list_marketplace_topups(target_project_id uuid, target_status text DEFAULT NULL::text, target_limit integer DEFAULT 100, target_before_requested_at timestamp with time zone DEFAULT NULL::timestamp with time zone, target_before_topup_id uuid DEFAULT NULL::uuid)
 RETURNS TABLE(topup_id uuid, user_id uuid, driver_display_name text, driver_phone text, amount numeric, currency text, status text, method text, reference text, notes text, was_initial_candidate boolean, initial_minimum_snapshot numeric, requested_at timestamp with time zone, confirmed_at timestamp with time zone, confirmed_by uuid, rejected_at timestamp with time zone, rejection_reason text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin perform app_private.require_project_permission(target_project_id,'marketplace.view'); perform app_private.require_project_permission(target_project_id,'payments.view'); if (target_before_requested_at is null)<>(target_before_topup_id is null) then raise exception 'INVALID_PAGINATION_CURSOR' using errcode='22023'; end if;
return query select t.id,t.user_id,p.display_name,p.phone,t.amount,t.currency,t.status,t.method,coalesce(
    (select v.payment_reference from app_private.marketplace_topup_received_references v
     where v.project_id=t.project_id and v.topup_id=t.id),t.reference
  ),t.notes,t.was_initial_candidate,t.initial_minimum_snapshot,t.requested_at,t.confirmed_at,t.confirmed_by,t.rejected_at,t.rejection_reason from public.topups t join public.profiles p on p.id=t.user_id where t.project_id=target_project_id and (target_status is null or t.status=target_status) and (target_before_requested_at is null or (t.requested_at,t.id)<(target_before_requested_at,target_before_topup_id)) order by t.requested_at desc,t.id desc limit least(greatest(coalesce(target_limit,100),1),200); end;
$function$
;
