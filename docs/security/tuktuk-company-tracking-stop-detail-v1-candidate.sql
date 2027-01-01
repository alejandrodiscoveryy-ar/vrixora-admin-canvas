-- Candidate: exact single-stop private detail for the authenticated company Admin map.
-- No location retention, writes, bulk contacts or access for a company portal.
begin;
create function app_private.admin_tuktuk_company_tracking_stop_detail_v1(p_project uuid,p_company uuid,p_execution uuid,p_ordinal integer,p_day date)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare result jsonb;matches bigint;
begin
 if app_private.tuktuk_company_actor() is null or p_project is null or p_company is null or p_execution is null or p_day is null or p_ordinal is null or p_ordinal<1 or p_ordinal>500
 or p_day>(now() at time zone 'America/Havana')::date
 or not app_private.tuktuk_company_manager(p_project)
 -- The actual manager helper also recognizes delegated non-PII operator scopes.
 -- Require the same real project permission as the Admin map UI itself.
 or not coalesce(app_private.has_project_permission(p_project,'members.manage'),false)
 or not exists(select 1 from public.tuktuk_company_accounts c where c.id=p_company and c.project_id=p_project and c.active)
 then raise exception 'TRACKING_FORBIDDEN' using errcode='42501';end if;
 -- Same exact approved execution/proof/quote chain as the map, restricted
 -- to the one requested execution and stop. Never consult driver GPS.
 with contracted as (
 select par.recipient_name,par.address,par.phone,
   case when rc.id is not null then 'delivered' when cancel.cancelled_at is not null then 'cancelled' else 'pending' end status
 from app_private.tuktuk_company_execution_links x
 join app_private.tuktuk_company_private_offers_v2 o on o.id=x.private_offer_id and o.company_id=x.company_id and o.project_id=x.project_id and o.route_id=x.route_id
 join app_private.tuktuk_company_dispatch_selections_v2 ds on ds.revision_id=o.revision_id and ds.approval_id=o.approval_id and ds.route_id=o.route_id and ds.driver_id=o.driver_id and ds.vehicle_id=o.vehicle_id and ds.company_id=x.company_id and ds.project_id=x.project_id and ds.snapshot_digest=o.snapshot_digest and ds.net_cup_cents=x.private_net_cup_cents
 join app_private.tuktuk_company_quote_revisions_v2 q on q.id=ds.revision_id and q.order_id=x.order_id and q.proof_id=x.proof_id and q.v1_quote_id=x.quote_id and q.company_id=x.company_id and q.project_id=x.project_id
 join app_private.tuktuk_company_quote_revision_acceptances_v2 qa on qa.revision_id=q.id and qa.snapshot_digest=ds.snapshot_digest and qa.company_id=x.company_id
 join public.tuktuk_company_routes r on r.id=x.route_id and r.company_id=x.company_id and r.project_id=x.project_id and r.order_id=x.order_id
 join app_private.tuktuk_company_route_proofs f on f.id=x.proof_id and f.company_id=x.company_id and f.project_id=x.project_id and f.order_id=x.order_id
 join app_private.tuktuk_company_route_proof_routes rr on rr.proof_id=f.id and rr.route_id=x.route_id and rr.company_id=x.company_id and rr.project_id=x.project_id
 join public.tuktuk_company_route_plans plan on plan.id=f.plan_id and plan.company_id=x.company_id and plan.project_id=x.project_id and plan.order_id=x.order_id and rr.order_id=x.order_id and rr.plan_id=plan.id and rr.batch_id=f.batch_id
 join app_private.tuktuk_company_geocode_batches pickup on pickup.id=f.batch_id and pickup.company_id=x.company_id and pickup.project_id=x.project_id and pickup.order_id=x.order_id and pickup.plan_id=plan.id
 join app_private.tuktuk_company_route_proof_stops st on st.proof_id=f.id and st.route_id=x.route_id and st.company_id=x.company_id and st.project_id=x.project_id and st.order_id=x.order_id and st.plan_id=plan.id and st.batch_id=f.batch_id and st.ordinal=p_ordinal
 join app_private.tuktuk_company_geocode_parcels g on g.batch_id=st.batch_id and g.parcel_id=st.parcel_id and g.company_id=x.company_id and g.project_id=x.project_id and g.order_id=x.order_id and g.plan_id=plan.id
 join public.tuktuk_company_parcels par on par.id=st.parcel_id and par.order_id=x.order_id and par.company_id=x.company_id and par.project_id=x.project_id
 left join app_private.tuktuk_company_delivery_receipts rc on rc.execution_id=x.id and rc.parcel_id=st.parcel_id
 left join app_private.tuktuk_company_order_cancellations_v7 cancel on cancel.order_id=x.order_id and cancel.project_id=x.project_id and cancel.company_id=x.company_id
 where x.id=p_execution and x.project_id=p_project and x.company_id=p_company
 and x.private_offer_id is not null and x.native_job_id is null and x.native_assignment_id is null
 and (plan.depart_at at time zone 'America/Havana')::date=p_day
 and g.lat between 22.7 and 23.35 and g.lon between -82.75 and -81.95
 and pickup.pickup_lat between 22.7 and 23.35 and pickup.pickup_lon between -82.75 and -81.95
 and case when jsonb_typeof(rr.geometry)='array' then jsonb_array_length(rr.geometry) between 2 and 26000 else false end
 ), own as (
 select par.recipient_name,par.address,par.phone,z.disposition status
 from app_private.tuktuk_own_fleet_execution_days_v1 d
 join app_private.tuktuk_logistics_orgs_v1 o on o.id=d.org_id and o.project_id=d.project_id and o.transport_company_id=p_company
 join public.tuktuk_company_accounts c on c.id=o.transport_company_id and c.project_id=d.project_id
 join app_private.tuktuk_own_fleet_vehicles_v1 v on v.id=d.vehicle_id and v.org_id=d.org_id and v.project_id=d.project_id
 join app_private.tuktuk_own_fleet_active_occupancies_v1 occ on occ.id=d.occupancy_id and occ.project_id=d.project_id and occ.org_id=d.org_id and occ.draft_id=d.draft_id and occ.preselection_id=d.preselection_id and occ.route_ordinal=d.route_ordinal and occ.vehicle_id=d.vehicle_id and occ.driver_id=d.driver_id
 join app_private.tuktuk_own_fleet_network_proofs_v1 proof on proof.id=d.proof_id and proof.draft_id=d.draft_id and proof.batch_id=d.batch_id and proof.org_id=d.org_id and proof.project_id=d.project_id
 join app_private.tuktuk_own_fleet_location_reviews_v1 review on review.id=proof.review_id and review.draft_id=d.draft_id and review.batch_id=d.batch_id and review.org_id=d.org_id and review.project_id=d.project_id
 join app_private.tuktuk_own_fleet_draft_revisions_v1 dr on dr.id=d.draft_id and dr.batch_id=d.batch_id and dr.org_id=d.org_id and dr.project_id=d.project_id
 join lateral app_private.tuktuk_own_fleet_day_outcomes_core_v1(d.id) z on z.stop_ordinal=p_ordinal
 join app_private.tuktuk_own_fleet_parcels_v1 par on par.batch_id=d.batch_id and par.org_id=d.org_id and par.project_id=d.project_id and par.parcel_key=z.parcel_key
 where d.id=p_execution and d.project_id=p_project
 and dr.depart_local::date=p_day and (d.started_at at time zone 'America/Havana')::date=p_day
 and app_private.tuktuk_own_fleet_tracking_scope_read_v2(p_project,p_company,d.org_id,false)
 and app_private.tuktuk_own_fleet_point_ok_v1(review.points->'pickup')
 and app_private.tuktuk_own_fleet_point_ok_v1(review.points->'parcels'->z.parcel_key)
 and z.disposition in ('pending','delivered','incident','not_performed')
 and d.stop_count=(select count(*) from app_private.tuktuk_own_fleet_day_outcomes_core_v1(d.id) y where app_private.tuktuk_own_fleet_point_ok_v1(review.points->'parcels'->y.parcel_key) and y.disposition in ('pending','delivered','incident','not_performed'))
 ), combined as (select * from contracted union all select * from own)
 select count(*),(jsonb_agg(jsonb_build_object('company_id',p_company,'execution_id',p_execution,'ordinal',p_ordinal,'recipient',recipient_name,'address',address,'phone',phone,'status',status)))->0 into matches,result from combined;
 -- Fail closed for absent, ambiguous or cross-source matches.
 if matches<>1 then return null;end if;
 return result;
end $$;
create function public.admin_tuktuk_company_tracking_stop_detail_v1(p_project uuid,p_company uuid,p_execution uuid,p_ordinal integer,p_day date)
returns jsonb language sql stable security invoker set search_path='' as $$select app_private.admin_tuktuk_company_tracking_stop_detail_v1($1,$2,$3,$4,$5)$$;
revoke all on function app_private.admin_tuktuk_company_tracking_stop_detail_v1(uuid,uuid,uuid,integer,date),public.admin_tuktuk_company_tracking_stop_detail_v1(uuid,uuid,uuid,integer,date) from public,anon,authenticated,service_role;
grant execute on function app_private.admin_tuktuk_company_tracking_stop_detail_v1(uuid,uuid,uuid,integer,date),public.admin_tuktuk_company_tracking_stop_detail_v1(uuid,uuid,uuid,integer,date) to authenticated;
commit;
