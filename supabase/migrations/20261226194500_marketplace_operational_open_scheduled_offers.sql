-- Additive read-only operational map projection; existing admin and driver RPCs unchanged.
create function public.admin_list_marketplace_operational_open_scheduled_offers(p_project_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 perform app_private.require_open_scheduled_admin_actor(p_project_id);
 return coalesce((
  select jsonb_agg(jsonb_build_object(
   'id',o.id,
   'dispatch_reference',ref.reference,
   'pickup_at',o.pickup_at,
   'pickup_local',to_char(app_private.marketplace_havana_official_time(o.pickup_at,'America/Havana'),'YYYY-MM-DD HH24:MI'),
   'claim_deadline',o.claim_deadline,
   'deadline_local',to_char(app_private.marketplace_havana_official_time(o.claim_deadline,'America/Havana'),'YYYY-MM-DD HH24:MI'),
   'price_cup',o.price_cup,
   'passenger_count',o.passenger_count,
   'vehicle_code',o.vehicle_code,
   'origin_area',o.origin_area,
   'destination_area',o.destination_area,
   'origin',jsonb_build_object('lat',p.origin->'lat','lon',p.origin->'lon'),
   'destination',jsonb_build_object('lat',p.destination->'lat','lon',p.destination->'lon'),
   'waypoints',coalesce((select jsonb_agg(jsonb_build_object('lat',w.point->'lat','lon',w.point->'lon') order by w.ordinality)
    from jsonb_array_elements(p.waypoints) with ordinality w(point,ordinality)),'[]'::jsonb),
   'distance_km',round(p.distance_m::numeric/1000,2),
   'duration_minutes',o.duration_minutes
  ) order by o.pickup_at,o.id)
  from (
   select a.* from app_private.marketplace_open_scheduled_offers a
   where a.project_id=p_project_id and a.status='open' and a.confirmed_at is not null
    and a.pickup_at>statement_timestamp() and a.claim_deadline>statement_timestamp()
    and a.job_id is null and a.assignment_id is null
    and a.claimed_driver_id is null and a.claimed_vehicle_id is null
   order by a.pickup_at,a.id limit 100
  ) o
  join app_private.marketplace_open_scheduled_route_proofs p
   on p.project_id=o.project_id and p.id=o.route_proof_id
  left join app_private.marketplace_dispatch_references ref
   on ref.project_id=o.project_id and ref.entity_kind='open_offer' and ref.entity_id=o.id
    and app_private.dispatch_references_live(o.project_id)
 ),'[]'::jsonb);
end
$$;
revoke all on function public.admin_list_marketplace_operational_open_scheduled_offers(uuid) from public,anon,authenticated,service_role;
grant execute on function public.admin_list_marketplace_operational_open_scheduled_offers(uuid) to authenticated;
