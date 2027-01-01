-- Historical company-scoped plans/outcomes only. No historical location retention.
begin;
create function app_private.tuktuk_own_fleet_history_projection_v1(p_project uuid,p_company uuid,p_day date)
returns jsonb language sql stable security definer set search_path='' as $$
with eligible as (
 select d.*,o.transport_company_id company_id,c.name company_name,pf.display_name driver_name,v.vehicle_code,
  r.points,cl.closed_at,cl.not_performed,cl.incidents,occ.released_at
 from app_private.tuktuk_own_fleet_execution_days_v1 d
 join app_private.tuktuk_logistics_orgs_v1 o on o.id=d.org_id and o.project_id=d.project_id
 join public.tuktuk_company_accounts c on c.id=o.transport_company_id and c.project_id=d.project_id
 join app_private.tuktuk_own_fleet_vehicles_v1 v on v.id=d.vehicle_id and v.org_id=d.org_id and v.project_id=d.project_id
 join app_private.tuktuk_own_fleet_active_occupancies_v1 occ on occ.id=d.occupancy_id and occ.project_id=d.project_id and occ.org_id=d.org_id and occ.draft_id=d.draft_id and occ.preselection_id=d.preselection_id and occ.route_ordinal=d.route_ordinal and occ.vehicle_id=d.vehicle_id and occ.driver_id=d.driver_id
 join app_private.tuktuk_own_fleet_network_proofs_v1 proof on proof.id=d.proof_id and proof.draft_id=d.draft_id and proof.batch_id=d.batch_id and proof.org_id=d.org_id and proof.project_id=d.project_id
 join app_private.tuktuk_own_fleet_location_reviews_v1 r on r.id=proof.review_id and r.draft_id=d.draft_id and r.batch_id=d.batch_id and r.org_id=d.org_id and r.project_id=d.project_id
 join app_private.tuktuk_own_fleet_draft_revisions_v1 dr on dr.id=d.draft_id and dr.batch_id=d.batch_id and dr.org_id=d.org_id and dr.project_id=d.project_id
 left join public.profiles pf on pf.id=d.driver_id
 left join app_private.tuktuk_own_fleet_day_closures_v1 cl on cl.execution_id=d.id
 where d.project_id=p_project and (p_company is null or o.transport_company_id=p_company)
 and dr.depart_local::date=p_day and (d.started_at at time zone 'America/Havana')::date=p_day
 and app_private.tuktuk_own_fleet_tracking_scope_read_v2(p_project,p_company,d.org_id,false)
 and app_private.tuktuk_own_fleet_point_ok_v1(r.points->'pickup')
 order by o.transport_company_id,d.started_at,d.id limit 101
), projected as (
 select d.*,st.stops,st.n,
  case when d.closed_at is not null then case when coalesce(d.not_performed,0)+coalesce(d.incidents,0)>0 then 'interrupted' else 'completed' end
  when p_day=(now() at time zone 'America/Havana')::date and app_private.tuktuk_own_fleet_tracking_active_v2(d.id,d.driver_id) then 'in_service' else 'interrupted' end state
 from eligible d
 cross join lateral (
  select count(*) n,jsonb_agg(jsonb_build_object('ordinal',x.stop_ordinal,'lat',(d.points->'parcels'->x.parcel_key)->'lat','lon',(d.points->'parcels'->x.parcel_key)->'lon','status',x.disposition) order by x.stop_ordinal) stops
  from app_private.tuktuk_own_fleet_day_outcomes_core_v1(d.id) x
  where app_private.tuktuk_own_fleet_point_ok_v1(d.points->'parcels'->x.parcel_key) and x.disposition in ('pending','delivered','incident','not_performed')
 )st
 where st.n=d.stop_count
)
select coalesce(jsonb_agg(jsonb_build_object('id',d.id,'company_id',d.company_id,'company_name',d.company_name,'mode','own','driver_name',coalesce(nullif(btrim(d.driver_name),''),'Conductor'), 'vehicle_name',d.vehicle_code,
 'route_ordinal',d.route_ordinal,'state',d.state,
 -- The own-fleet evidence records points/legs and metrics, not the road polyline. Never draw straight fake roads.
 'geometry','[]'::jsonb,'pickup',jsonb_build_object('lat',d.points->'pickup'->'lat','lon',d.points->'pickup'->'lon'),'stops',d.stops,
 'distance_m',d.planned_distance_m,'duration_s',d.planned_duration_s,
 'gps',null) order by d.company_id,d.started_at,d.id),'[]'::jsonb)
from projected d;
$$;

create function app_private.admin_tuktuk_company_tracking_history_v1(p_project uuid,p_company uuid,p_day date)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare base jsonb;manual jsonb;own jsonb;all_routes jsonb;owner_reference boolean;actor uuid:=app_private.tuktuk_company_actor();
begin
 if actor is null or not app_private.tuktuk_company_manager(p_project) or p_company is null or p_day is null or p_day>(now() at time zone 'America/Havana')::date
 or not exists(select 1 from public.tuktuk_company_accounts where id=p_company and project_id=p_project and active) then
  raise exception 'TRACKING_FORBIDDEN' using errcode='42501';end if;
 -- Existing immutable route proof geometry is planned, not GPS travelled.
 base:=app_private.tuktuk_company_tracking_core_v1(p_project,p_company,p_day);
 own:=app_private.tuktuk_own_fleet_history_projection_v1(p_project,p_company,p_day);
 select coalesce(jsonb_agg(jsonb_build_object('id',j.id,'company_id',j.company_id,'company_name',c.name,'mode','contracted','manual',true,'service_date',j.service_date,
 'route_ordinal',1,'driver_name',coalesce(nullif(btrim(p.display_name),''),'Conductor'),'vehicle_name',null,
 'state',case when cancel.journal_id is not null and correction.journal_id is null then 'cancelled' when r.closed then 'completed' else 'assigned' end,
 'geometry','[]'::jsonb,'stops','[]'::jsonb,'pickup',null,'distance_m',null,'duration_s',null,'gps',null,
 'assigned',coalesce(adj.assigned,j.assigned),'delivered',r.delivered,'not_performed',r.not_performed) order by j.created_at desc,j.id),'[]'::jsonb) into manual
 from (select * from app_private.tuktuk_company_manual_journals_v1 where project_id=p_project and company_id=p_company and service_date=p_day order by created_at desc,id limit 101) j
 join public.tuktuk_company_accounts c on c.id=j.company_id and c.project_id=j.project_id and c.active
 left join public.profiles p on p.id=j.driver_user_id
 left join lateral(select closed,delivered,not_performed from app_private.tuktuk_company_manual_journal_revisions_v1 r where r.journal_id=j.id order by version desc limit 1)r on true
 left join lateral(select assigned from app_private.tuktuk_company_manual_assignment_adjustments_v1 a where a.journal_id=j.id order by revision desc limit 1)adj on true
 left join app_private.tuktuk_company_manual_cancellations_v1 cancel on cancel.journal_id=j.id
 left join app_private.tuktuk_company_manual_cancellation_corrections_v1 correction on correction.journal_id=j.id;
 -- The separate private owner preview is not linked to the journal. Availability
 -- requires the same verified owner, original date and intact unexpired source.
 select p_day=date '2026-12-30' and public.driver_tuktuk_company_owner_preview_ready_v1()
 and exists(select 1 from app_private.tuktuk_company_manual_journals_v1 j join lateral(select delivered,not_performed,closed from app_private.tuktuk_company_manual_journal_revisions_v1 r where r.journal_id=j.id order by version desc limit 1)r on true where j.project_id=p_project and j.company_id=p_company and j.service_date=p_day and j.driver_user_id=actor and j.assigned=15 and r.closed and r.delivered=11 and r.not_performed=4)
 and (select count(*) from app_private.tuktuk_company_owner_preview_stops_v1 s where s.project_id=p_project and s.owner_user_id=actor and s.expires_at>now())=15 into owner_reference;
 all_routes:=coalesce(base->'routes','[]'::jsonb)||manual||own;
 -- Strip any live point from all history, even when selecting today's date.
 return jsonb_build_object('own_fleet_enabled',jsonb_array_length(own)>0,'truncated',coalesce((base->>'truncated')::boolean,false) or jsonb_array_length(all_routes)>100,
 'owner_reference_available',coalesce(owner_reference,false),
 'routes',coalesce((select jsonb_agg(value||jsonb_build_object('gps',null) order by n) from jsonb_array_elements(all_routes) with ordinality x(value,n) where n<=100),'[]'::jsonb));
end $$;
create function public.admin_tuktuk_company_tracking_history_v1(p_project uuid,p_company uuid,p_day date)
returns jsonb language sql stable security invoker set search_path='' as $$select app_private.admin_tuktuk_company_tracking_history_v1($1,$2,$3)$$;
revoke all on function app_private.tuktuk_own_fleet_history_projection_v1(uuid,uuid,date),app_private.admin_tuktuk_company_tracking_history_v1(uuid,uuid,date),public.admin_tuktuk_company_tracking_history_v1(uuid,uuid,date) from public,anon,authenticated,service_role;
grant execute on function app_private.admin_tuktuk_company_tracking_history_v1(uuid,uuid,date),public.admin_tuktuk_company_tracking_history_v1(uuid,uuid,date) to authenticated;
commit;
