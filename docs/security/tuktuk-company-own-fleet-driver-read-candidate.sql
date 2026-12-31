-- SOURCE-ONLY assigned-day read and private working itinerary, no activation.
begin;
-- Once any vehicle has begun the batch, do not supersede its shared immutable
-- revision. Unresolved orders need a later explicitly linked reprogram workflow.
create function app_private.tuktuk_own_fleet_freeze_started_batch_v1()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 perform 1 from app_private.tuktuk_logistics_orgs_v1 where id=new.org_id and project_id=new.project_id for update;
 if exists(select 1 from app_private.tuktuk_own_fleet_execution_days_v1 e where e.batch_id=new.batch_id and e.org_id=new.org_id and e.project_id=new.project_id) then raise exception 'OWN_FLEET_BATCH_EXECUTED_REPROGRAM_REQUIRED' using errcode='22023';end if;
 return new;
end $$;
create trigger own_fleet_freeze_started_batch before insert on app_private.tuktuk_own_fleet_draft_revisions_v1 for each row execute function app_private.tuktuk_own_fleet_freeze_started_batch_v1();
-- Defense if older revisions existed before candidate installation. Other vehicles
-- in the SAME revision are permitted; acquisition and insert roll back together.
create function app_private.tuktuk_own_fleet_execution_revision_guard_v1()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 perform 1 from app_private.tuktuk_logistics_orgs_v1 where id=new.org_id and project_id=new.project_id for update;
 if exists(select 1 from app_private.tuktuk_own_fleet_execution_days_v1 e where e.batch_id=new.batch_id and e.org_id=new.org_id and e.project_id=new.project_id and e.draft_id<>new.draft_id) then raise exception 'OWN_FLEET_BATCH_EXECUTED_REPROGRAM_REQUIRED' using errcode='22023';end if;
 return new;
end $$;
create trigger own_fleet_execution_revision_guard before insert on app_private.tuktuk_own_fleet_execution_days_v1 for each row execute function app_private.tuktuk_own_fleet_execution_revision_guard_v1();
create index own_fleet_execution_driver_date_v1 on app_private.tuktuk_own_fleet_execution_days_v1(driver_id,started_at desc);
create index own_fleet_execution_batch_v1 on app_private.tuktuk_own_fleet_execution_days_v1(batch_id,draft_id);
create index own_fleet_preselection_driver_json_v1 on app_private.tuktuk_own_fleet_preselections_v1 using gin(selection jsonb_path_ops);
create function app_private.tuktuk_own_fleet_driver_list_days_v1(p_limit integer default 20)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare a uuid:=app_private.tuktuk_company_actor();today date:=timezone('America/Havana',now())::date;out_list jsonb:='[]';q record;fresh jsonb;leg_list jsonb;blocks jsonb;pm integer;ps integer;
begin
 if a is null then raise exception 'OWN_FLEET_DAY_FORBIDDEN' using errcode='42501';end if;
 if p_limit is null or p_limit not between 1 and 20 then raise exception 'OWN_FLEET_LIMIT' using errcode='22023';end if;
 -- First surface unfinished work, including work from a previous local day.
 for q in
 select e.id,e.project_id,e.org_id,e.route_ordinal,e.preselection_id,e.started_at,e.stop_count,e.planned_distance_m,e.planned_duration_s,d.depart_local,v.vehicle_code,coalesce(c.name,o.own_name) org_name
 from app_private.tuktuk_own_fleet_execution_days_v1 e
 join public.projects p on p.id=e.project_id and p.slug='tuktuk-control'
 join app_private.tuktuk_logistics_orgs_v1 o on o.id=e.org_id and o.project_id=e.project_id
 left join public.tuktuk_company_accounts c on c.id=o.transport_company_id and c.project_id=o.project_id
 join app_private.tuktuk_own_fleet_vehicles_v1 v on v.id=e.vehicle_id and v.org_id=e.org_id and v.project_id=e.project_id
 join app_private.tuktuk_own_fleet_draft_revisions_v1 d on d.id=e.draft_id
 where e.driver_id=a and app_private.tuktuk_own_fleet_driver_day_allowed_v1(e.project_id,e.org_id,a)
 and not exists(select 1 from app_private.tuktuk_own_fleet_day_closures_v1 x where x.execution_id=e.id)
 order by e.started_at desc,e.id limit p_limit
 loop
 out_list:=out_list||jsonb_build_array(jsonb_build_object('execution_id',q.id,'state','started','org_name',q.org_name,'route_ordinal',q.route_ordinal,'preselection_id',q.preselection_id,'depart_local',q.depart_local,'started_at',q.started_at,'vehicle_code',q.vehicle_code,'stop_count',q.stop_count,'planned_distance_m',q.planned_distance_m,'planned_duration_s',q.planned_duration_s));
 end loop;
 -- Upcoming candidate assignments are bounded and contain no contact, address,
 -- GPS, roster, other drivers, other vehicles' itineraries or wallet details.
 for q in
 select s.id,s.project_id,s.org_id,s.draft_id,s.source_digest,s.selection,d.depart_local,(j.value->>'route_ordinal')::integer as ordinal,(j.value->>'vehicle_id')::uuid as vehicle_id,coalesce(c.name,o.own_name) org_name
 from app_private.tuktuk_own_fleet_preselections_v1 s
 join public.projects p on p.id=s.project_id and p.slug='tuktuk-control'
 join app_private.tuktuk_own_fleet_draft_revisions_v1 d on d.id=s.draft_id and d.org_id=s.org_id and d.project_id=s.project_id
 join app_private.tuktuk_logistics_orgs_v1 o on o.id=s.org_id and o.project_id=s.project_id
 join app_private.tuktuk_own_fleet_execution_policy_v1 ep on ep.project_id=s.project_id and ep.enabled
 left join public.tuktuk_company_accounts c on c.id=o.transport_company_id and c.project_id=o.project_id
 cross join lateral jsonb_array_elements(s.selection) j
 where s.selection@>jsonb_build_array(jsonb_build_object('driver_id',a)) and j.value->>'driver_id'=a::text
 and app_private.tuktuk_own_fleet_driver_day_allowed_v1(s.project_id,s.org_id,a)
 and d.depart_local::date between today and today+7
 and not exists(select 1 from app_private.tuktuk_own_fleet_preselections_v1 n where n.draft_id=s.draft_id and (n.created_at,n.id)>(s.created_at,s.id))
 and not exists(select 1 from app_private.tuktuk_own_fleet_draft_revisions_v1 n where n.batch_id=d.batch_id and n.revision>d.revision)
 and not exists(select 1 from app_private.tuktuk_own_fleet_execution_days_v1 e where (e.draft_id=s.draft_id and e.route_ordinal=(j.value->>'route_ordinal')::integer) or (e.batch_id=d.batch_id and e.draft_id<>d.id))
 order by d.depart_local,s.id limit 50
 loop
 exit when jsonb_array_length(out_list)>=p_limit;
 fresh:=app_private.tuktuk_own_fleet_preselection_input_core_v2(q.project_id,q.org_id,q.draft_id);
 if fresh->>'state' is distinct from 'preselected_only' or fresh->>'preselection_id' is distinct from q.id::text or fresh->>'source_digest' is distinct from encode(q.source_digest,'hex') or fresh->'selection' is distinct from q.selection then continue;end if;
 select p.routes->(q.ordinal-1)->'legs' into leg_list from app_private.tuktuk_own_fleet_network_proofs_v1 p where p.id=(fresh->>'proof_id')::uuid and p.draft_id=q.draft_id and p.project_id=q.project_id and p.org_id=q.org_id;
 select j.segments->(q.ordinal-1)->'segments' into blocks from app_private.tuktuk_own_fleet_journey_segments_v1 j where j.id=(fresh->>'journey_id')::uuid and j.draft_id=q.draft_id and j.project_id=q.project_id and j.org_id=q.org_id;
 if jsonb_typeof(leg_list) is distinct from 'array' or jsonb_array_length(leg_list) not between 1 and 50 or jsonb_typeof(blocks) is distinct from 'array' then continue;end if;
 select sum((value->>'distance_m')::integer),sum((value->>'duration_seconds')::integer) into pm,ps from jsonb_array_elements(leg_list);
 out_list:=out_list||jsonb_build_array(jsonb_build_object('execution_id',null,'state','assigned','org_name',q.org_name,'route_ordinal',q.ordinal,'preselection_id',q.id,'depart_local',q.depart_local,'vehicle_code',(select vehicle_code from app_private.tuktuk_own_fleet_vehicles_v1 where id=q.vehicle_id and org_id=q.org_id and project_id=q.project_id),'stop_count',jsonb_array_length(leg_list),'block_count',jsonb_array_length(blocks),'planned_distance_m',pm,'planned_duration_s',ps,'can_request_start',q.depart_local::date=today));
 end loop;
 -- Closed history is intentionally a summary; no historical contact addresses,
 -- phones or exact coordinates. Current proof read has separate authorization.
 for q in
 select e.id,e.route_ordinal,e.stop_count,e.planned_distance_m,e.planned_duration_s,e.started_at,x.closed_at,x.delivered,x.incidents,x.not_performed,coalesce(c.name,o.own_name) org_name
 from app_private.tuktuk_own_fleet_execution_days_v1 e
 join app_private.tuktuk_own_fleet_day_closures_v1 x on x.execution_id=e.id
 join app_private.tuktuk_logistics_orgs_v1 o on o.id=e.org_id and o.project_id=e.project_id
 join public.projects p on p.id=e.project_id and p.slug='tuktuk-control'
 left join public.tuktuk_company_accounts c on c.id=o.transport_company_id and c.project_id=o.project_id
 where e.driver_id=a and app_private.tuktuk_own_fleet_driver_day_allowed_v1(e.project_id,e.org_id,a) and timezone('America/Havana',x.closed_at)::date>=today-30
 order by x.closed_at desc,x.id limit p_limit
 loop
 exit when jsonb_array_length(out_list)>=p_limit;
 out_list:=out_list||jsonb_build_array(jsonb_build_object('execution_id',q.id,'state',case when q.delivered=q.stop_count then 'closed_complete' else 'closed_incomplete' end,'org_name',q.org_name,'route_ordinal',q.route_ordinal,'started_at',q.started_at,'closed_at',q.closed_at,'stop_count',q.stop_count,'delivered',q.delivered,'incidents',q.incidents,'not_performed',q.not_performed,'planned_distance_m',q.planned_distance_m,'planned_duration_s',q.planned_duration_s,'actual_distance_m',null,'actual_duration_s',null));
 end loop;
 return out_list;
end $$;
create function app_private.tuktuk_own_fleet_driver_open_day_v1(p_execution uuid)
returns app_private.tuktuk_own_fleet_execution_days_v1 language plpgsql stable security definer set search_path='' as $$
declare d app_private.tuktuk_own_fleet_execution_days_v1%rowtype;
begin
 select * into d from app_private.tuktuk_own_fleet_execution_days_v1 where id=p_execution and driver_id=app_private.tuktuk_company_actor();
 if not found or not app_private.tuktuk_own_fleet_driver_day_allowed_v1(d.project_id,d.org_id,d.driver_id) or exists(select 1 from app_private.tuktuk_own_fleet_day_closures_v1 where execution_id=d.id) or not exists(select 1 from app_private.tuktuk_own_fleet_active_occupancies_v1 where id=d.occupancy_id and driver_id=d.driver_id and released_at is null) then raise exception 'OWN_FLEET_DAY_FORBIDDEN' using errcode='42501';end if;
 return d;
end $$;
create function app_private.tuktuk_own_fleet_driver_itinerary_v1(p_execution uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare d app_private.tuktuk_own_fleet_execution_days_v1%rowtype;points jsonb;legs jsonb;pickup_text text;stops jsonb;blocks jsonb;
begin
 d:=app_private.tuktuk_own_fleet_driver_open_day_v1(p_execution);
 select r.points,p.routes->(d.route_ordinal-1)->'legs',x.pickup into points,legs,pickup_text
 from app_private.tuktuk_own_fleet_network_proofs_v1 p join app_private.tuktuk_own_fleet_location_reviews_v1 r on r.id=p.review_id and r.draft_id=p.draft_id and r.org_id=p.org_id and r.project_id=p.project_id
 join app_private.tuktuk_own_fleet_draft_revisions_v1 x on x.id=p.draft_id and x.batch_id=d.batch_id and x.org_id=d.org_id and x.project_id=d.project_id
 where p.id=d.proof_id and p.draft_id=d.draft_id and p.org_id=d.org_id and p.project_id=d.project_id;
 if not found or app_private.tuktuk_own_fleet_point_ok_v1(points->'pickup') is distinct from true or jsonb_array_length(legs) is distinct from d.stop_count then raise exception 'OWN_FLEET_DAY_STALE' using errcode='40001';end if;
 select j.segments->(d.route_ordinal-1)->'segments' into blocks from app_private.tuktuk_own_fleet_journey_segments_v1 j where j.id=d.journey_id and j.draft_id=d.draft_id and j.org_id=d.org_id and j.project_id=d.project_id;
 select jsonb_agg(jsonb_build_object('ordinal',x.stop_ordinal,'parcel_key',x.parcel_key,'point',points->'parcels'->x.parcel_key,'status',x.disposition,'distance_m',(legs->(x.stop_ordinal-1))->'distance_m','duration_seconds',(legs->(x.stop_ordinal-1))->'duration_seconds') order by x.stop_ordinal) into stops from app_private.tuktuk_own_fleet_day_outcomes_core_v1(d.id) x;
 if jsonb_array_length(stops) is distinct from d.stop_count or jsonb_typeof(blocks) is distinct from 'array' or exists(select 1 from jsonb_array_elements(stops) x where app_private.tuktuk_own_fleet_point_ok_v1(x->'point') is distinct from true) then raise exception 'OWN_FLEET_DAY_STALE' using errcode='40001';end if;
 return jsonb_build_object('execution_id',d.id,'pickup',jsonb_build_object('label',pickup_text,'point',points->'pickup'),'blocks',blocks,'stops',stops,'planned_distance_m',d.planned_distance_m,'planned_duration_s',d.planned_duration_s,'actual_distance_m',null,'actual_duration_s',null,'route_source','reviewed_road_estimate');
end $$;
create function app_private.tuktuk_own_fleet_driver_stop_card_v1(p_execution uuid,p_stop integer)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare d app_private.tuktuk_own_fleet_execution_days_v1%rowtype;result jsonb;
begin
 if p_stop is null or p_stop not between 1 and 50 then raise exception 'OWN_FLEET_DAY_FORBIDDEN' using errcode='42501';end if;
 d:=app_private.tuktuk_own_fleet_driver_open_day_v1(p_execution);
 select jsonb_build_object('execution_id',d.id,'ordinal',x.stop_ordinal,'parcel_key',x.parcel_key,'status',x.disposition,'recipient_name',p.recipient_name,'phone',p.phone,'alternate_phone',p.alternate_phone,'address',p.address,'reference',p.reference,'window_from',p.window_from,'window_until',p.window_until,'order_ref',c.order_ref,'package_count',c.package_count,'products',c.products,'contents_recorded',c.batch_id is not null)
 into result from app_private.tuktuk_own_fleet_day_outcomes_core_v1(d.id) x
 join app_private.tuktuk_own_fleet_parcels_v1 p on p.batch_id=d.batch_id and p.org_id=d.org_id and p.project_id=d.project_id and p.parcel_key=x.parcel_key
 left join app_private.tuktuk_own_fleet_order_contents_v2 c on c.batch_id=p.batch_id and c.org_id=p.org_id and c.project_id=p.project_id and c.parcel_key=p.parcel_key
 where x.stop_ordinal=p_stop;
 if result is null then raise exception 'OWN_FLEET_DAY_FORBIDDEN' using errcode='42501';end if;
 return result;
end $$;
create function app_private.tuktuk_own_fleet_driver_ready_v1()
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from app_private.tuktuk_own_fleet_staff_v1 s join public.projects p on p.id=s.project_id and p.slug='tuktuk-control'
 where s.user_id=app_private.tuktuk_company_actor() and app_private.tuktuk_own_fleet_driver_day_allowed_v1(s.project_id,s.org_id,s.user_id)
 and (exists(select 1 from app_private.tuktuk_own_fleet_execution_policy_v1 ep where ep.project_id=s.project_id and ep.enabled)
 or exists(select 1 from app_private.tuktuk_own_fleet_execution_days_v1 d where d.project_id=s.project_id and d.org_id=s.org_id and d.driver_id=s.user_id and not exists(select 1 from app_private.tuktuk_own_fleet_day_closures_v1 c where c.execution_id=d.id))))
$$;
create function public.tuktuk_fleet_driver_ready_v1() returns boolean language sql stable security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_driver_ready_v1()$$;
revoke all on function app_private.tuktuk_own_fleet_driver_ready_v1(),public.tuktuk_fleet_driver_ready_v1() from public,anon,authenticated,service_role;
create function public.tuktuk_fleet_driver_list_days_v1(p_limit integer default 20) returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_driver_list_days_v1(p_limit)$$;
create function public.tuktuk_fleet_driver_itinerary_v1(p_execution uuid) returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_driver_itinerary_v1(p_execution)$$;
create function public.tuktuk_fleet_driver_stop_card_v1(p_execution uuid,p_stop integer) returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_driver_stop_card_v1(p_execution,p_stop)$$;
revoke all on function app_private.tuktuk_own_fleet_freeze_started_batch_v1(),app_private.tuktuk_own_fleet_execution_revision_guard_v1(),app_private.tuktuk_own_fleet_driver_list_days_v1(integer),app_private.tuktuk_own_fleet_driver_open_day_v1(uuid),app_private.tuktuk_own_fleet_driver_itinerary_v1(uuid),app_private.tuktuk_own_fleet_driver_stop_card_v1(uuid,integer),public.tuktuk_fleet_driver_list_days_v1(integer),public.tuktuk_fleet_driver_itinerary_v1(uuid),public.tuktuk_fleet_driver_stop_card_v1(uuid,integer) from public,anon,authenticated,service_role;
commit;
