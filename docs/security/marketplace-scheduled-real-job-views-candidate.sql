-- Candidate only: extend existing private read contracts without widening
-- visibility or treating a reservation-only acceptance as a marketed ride.
begin;
alter function public.admin_list_marketplace_scheduled_assignments(uuid)
  set schema app_private;
revoke all on function app_private.admin_list_marketplace_scheduled_assignments(uuid)
  from public,anon,authenticated,service_role;

create function public.admin_list_marketplace_scheduled_assignments(p_project_id uuid)
returns jsonb language sql stable security definer set search_path='' as $fn$
  select coalesce(jsonb_agg(x.item || jsonb_build_object(
      'market_job_id',l.job_id,
      'commercial_mode',coalesce(p.enabled,false),
      'route_verified',r.id is not null,
      'customer_confirmed',c.reservation_id is not null)
      order by x.seq),'[]'::jsonb)
  from jsonb_array_elements(app_private.admin_list_marketplace_scheduled_assignments(p_project_id))
    with ordinality x(item,seq)
  left join app_private.marketplace_scheduled_commercial_links l
    on l.project_id=p_project_id and l.assignment_id=(x.item->>'id')::uuid
    and x.item->>'status'='accepted'
  left join app_private.marketplace_scheduled_commercial_policy p on p.project_id=p_project_id
  left join app_private.marketplace_scheduled_route_proofs r
    on r.project_id=p_project_id and r.reservation_id=(x.item->>'id')::uuid
  left join app_private.marketplace_scheduled_customer_confirmations c
    on c.project_id=p_project_id and c.reservation_id=(x.item->>'id')::uuid
    and c.price_cup=(x.item->>'price_cup')::integer and c.pickup_at=(x.item->>'pickup_at')::timestamptz
$fn$;
revoke all on function public.admin_list_marketplace_scheduled_assignments(uuid) from public,anon,authenticated;
grant execute on function public.admin_list_marketplace_scheduled_assignments(uuid) to authenticated;

alter function public.driver_list_marketplace_scheduled_assignments()
  set schema app_private;
revoke all on function app_private.driver_list_marketplace_scheduled_assignments()
  from public,anon,authenticated,service_role;

create function public.driver_list_marketplace_scheduled_assignments()
returns jsonb language sql stable security definer set search_path='' as $fn$
  select coalesce(jsonb_agg(x.item || jsonb_build_object(
    'market_job_id',l.job_id,
    'commercial_mode',coalesce(p.enabled,false),
    'commercial_ready',coalesce(p.enabled,false)
      and x.item->>'status'='pending'
      and r.id is not null and c.reservation_id is not null
      and to_regprocedure('app_private.marketplace_scheduled_canonical_accept_v1(uuid,text,uuid,uuid)') is not null)
    order by x.seq),'[]'::jsonb)
  from jsonb_array_elements(app_private.driver_list_marketplace_scheduled_assignments())
    with ordinality x(item,seq)
  join app_private.marketplace_scheduled_assignments a
    on a.id=(x.item->>'id')::uuid and a.driver_id=auth.uid()
  left join app_private.marketplace_scheduled_commercial_policy p on p.project_id=a.project_id
  left join app_private.marketplace_scheduled_commercial_links l
    on l.project_id=a.project_id and l.assignment_id=a.id and l.driver_id=auth.uid()
    and x.item->>'status'='accepted'
  left join app_private.marketplace_scheduled_route_proofs r
    on r.project_id=a.project_id and r.reservation_id=a.id
  left join app_private.marketplace_scheduled_customer_confirmations c
    on c.project_id=a.project_id and c.reservation_id=a.id
    and c.price_cup=a.price_cup and c.pickup_at=a.pickup_at
$fn$;
revoke all on function public.driver_list_marketplace_scheduled_assignments() from public,anon,authenticated;
grant execute on function public.driver_list_marketplace_scheduled_assignments() to authenticated;

alter function public.driver_respond_marketplace_scheduled_assignment(uuid,boolean)
  set schema app_private;
revoke all on function app_private.driver_respond_marketplace_scheduled_assignment(uuid,boolean)
  from public,anon,authenticated,service_role;

create function public.driver_respond_marketplace_scheduled_assignment(p_assignment_id uuid,p_accept boolean)
returns jsonb language plpgsql security definer set search_path='' as $fn$
begin
  if p_accept is true and exists(select 1 from app_private.marketplace_scheduled_assignments a
     join app_private.marketplace_scheduled_commercial_policy p on p.project_id=a.project_id and p.enabled
     where a.id=p_assignment_id and a.driver_id=auth.uid()) then
    raise exception 'SCHEDULED_USE_COMMERCIAL_ACCEPTANCE' using errcode='42501';
  end if;
  return app_private.driver_respond_marketplace_scheduled_assignment(p_assignment_id,p_accept);
end
$fn$;
revoke all on function public.driver_respond_marketplace_scheduled_assignment(uuid,boolean) from public,anon,authenticated;
grant execute on function public.driver_respond_marketplace_scheduled_assignment(uuid,boolean) to authenticated;
commit;
