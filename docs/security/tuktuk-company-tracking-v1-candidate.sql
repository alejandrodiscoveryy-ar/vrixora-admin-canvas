-- Tenant-authorized current-day read and scoped latest-position publisher; no dispatch activation.
-- Never infer tracking consent from the manual journal or a general "Trabajando" GPS.
begin;
create table app_private.tuktuk_company_tracking_consent_v1(
 execution_id uuid primary key references app_private.tuktuk_company_execution_links(id),
 driver_id uuid not null,
 shared_at timestamptz not null,
 revoked_at timestamptz check(revoked_at>=shared_at)
);
alter table app_private.tuktuk_company_tracking_consent_v1 enable row level security;
revoke all on app_private.tuktuk_company_tracking_consent_v1 from public,anon,authenticated,service_role;
create table app_private.tuktuk_company_tracking_latest_v1(
 execution_id uuid primary key references app_private.tuktuk_company_execution_links(id),
 driver_id uuid not null,latitude numeric not null check(latitude between 22.7 and 23.35),
 longitude numeric not null check(longitude between -82.75 and -81.95),
 accuracy_m numeric not null check(accuracy_m between 0 and 300),
 captured_at timestamptz not null,received_at timestamptz not null check(received_at>=captured_at)
);
alter table app_private.tuktuk_company_tracking_latest_v1 enable row level security;
revoke all on app_private.tuktuk_company_tracking_latest_v1 from public,anon,authenticated,service_role;

-- Exact execution, today, verified eligible driver and assigned vehicle, no public radar location.
create function app_private.tuktuk_company_tracking_active_scope_v1(p_execution uuid,p_actor uuid)
returns timestamptz language sql stable security definer set search_path='' as $$
 select greatest(s.happened_at,occ.acquired_at)
 from app_private.tuktuk_company_execution_links x
 join app_private.tuktuk_company_private_offers_v2 o on o.id=x.private_offer_id and o.driver_id=p_actor and o.project_id=x.project_id and o.company_id=x.company_id and o.route_id=x.route_id
 join app_private.tuktuk_company_direct_events_v3 s on s.execution_id=x.id and s.actor=p_actor and s.event='started'
 join app_private.tuktuk_company_route_occupancies_v3 occ on occ.offer_id=o.id and occ.project_id=x.project_id and occ.driver_id=p_actor and occ.vehicle_id=o.vehicle_id and occ.released_at is null
 join public.driver_profiles d on d.project_id=x.project_id and d.user_id=p_actor and d.status='active' and d.activated_at is not null and d.suspended_at is null
 join public.driver_vehicle_assignments va on va.project_id=x.project_id and va.driver_user_id=p_actor and va.vehicle_id=o.vehicle_id and va.is_active
 join public.vehicles v on v.id=o.vehicle_id and v.project_id=x.project_id and v.owner_user_id=p_actor and v.deleted_at is null and v.marketplace_status='active'
 join app_private.tuktuk_company_route_proofs f on f.id=x.proof_id and f.company_id=x.company_id and f.project_id=x.project_id and f.order_id=x.order_id
 join public.tuktuk_company_route_plans plan on plan.id=f.plan_id and plan.company_id=x.company_id and plan.project_id=x.project_id and plan.order_id=x.order_id
 where x.id=p_execution and x.native_job_id is null and x.native_assignment_id is null
 and (plan.depart_at at time zone 'America/Havana')::date=(now() at time zone 'America/Havana')::date
 and app_private.marketplace_driver_identity_verified_v1(x.project_id,p_actor)
 and exists(select 1 from app_private.tuktuk_company_direct_execution_policy_v3 p where p.project_id=x.project_id and p.enabled)
 and not exists(select 1 from app_private.tuktuk_company_direct_events_v3 e where e.execution_id=x.id and e.event='completed')
 and not exists(select 1 from app_private.tuktuk_company_order_cancellations_v7 z where z.order_id=x.order_id and z.project_id=x.project_id and z.company_id=x.company_id)
 limit 1;
$$;
revoke all on function app_private.tuktuk_company_tracking_active_scope_v1(uuid,uuid) from public,anon,authenticated,service_role;


create function app_private.tuktuk_company_tracking_share_v1(p_execution uuid,p_share boolean)
returns boolean language plpgsql security definer set search_path='' as $$
declare x app_private.tuktuk_company_execution_links%rowtype; a uuid:=app_private.tuktuk_company_actor();
begin
 if a is null or p_share is null then raise exception 'TRACKING_FORBIDDEN' using errcode='42501';end if;
 -- Revocation must work even if the driver is no longer eligible.
 if not p_share then
   update app_private.tuktuk_company_tracking_consent_v1 set revoked_at=clock_timestamp()
   where execution_id=p_execution and driver_id=a and revoked_at is null;
   delete from app_private.tuktuk_company_tracking_latest_v1 where execution_id=p_execution and driver_id=a;
   return false;
 end if;
 x:=app_private.tuktuk_company_require_execution(p_execution,a,true);
 if x.private_offer_id is null or app_private.tuktuk_company_tracking_active_scope_v1(x.id,a) is null or exists(select 1 from app_private.tuktuk_company_direct_events_v3 where execution_id=x.id and event='completed')
 or exists(select 1 from app_private.tuktuk_company_order_cancellations_v7 where order_id=x.order_id)
 then raise exception 'TRACKING_FORBIDDEN' using errcode='42501';end if;
 insert into app_private.tuktuk_company_tracking_consent_v1(execution_id,driver_id,shared_at) values(x.id,a,clock_timestamp())
 on conflict(execution_id) do update set shared_at=excluded.shared_at,revoked_at=null
 where tuktuk_company_tracking_consent_v1.driver_id=excluded.driver_id and tuktuk_company_tracking_consent_v1.revoked_at is not null;
 return true;
end $$;
create function public.tuktuk_company_tracking_share_v1(p_execution uuid,p_share boolean)
returns boolean language sql security invoker set search_path='' as $$select app_private.tuktuk_company_tracking_share_v1($1,$2)$$;
create function app_private.tuktuk_company_tracking_publish_v1(p_execution uuid,p_lat numeric,p_lon numeric,p_accuracy numeric,p_captured timestamptz)
returns boolean language plpgsql security definer set search_path='' as $$
declare a uuid:=app_private.tuktuk_company_actor(); x app_private.tuktuk_company_execution_links%rowtype;scope_start timestamptz; consent app_private.tuktuk_company_tracking_consent_v1%rowtype; prior app_private.tuktuk_company_tracking_latest_v1%rowtype; received timestamptz:=clock_timestamp();
begin
 if a is null or p_execution is null then raise exception 'TRACKING_FORBIDDEN' using errcode='42501';end if;
 x:=app_private.tuktuk_company_require_execution(p_execution,a,true);
 perform 1 from app_private.tuktuk_company_route_occupancies_v3 where offer_id=x.private_offer_id and driver_id=a and released_at is null for update;
 if not found then raise exception 'TRACKING_FORBIDDEN' using errcode='42501';end if;
 scope_start:=app_private.tuktuk_company_tracking_active_scope_v1(x.id,a);
 select * into consent from app_private.tuktuk_company_tracking_consent_v1 where execution_id=x.id and driver_id=a and revoked_at is null for update;
 if x.private_offer_id is null or scope_start is null or not found or consent.shared_at<scope_start then raise exception 'TRACKING_FORBIDDEN' using errcode='42501';end if;
 if p_lat is null or p_lat not between 22.7 and 23.35 or p_lon is null or p_lon not between -82.75 and -81.95 or p_accuracy is null or p_accuracy not between 0 and 300
 or p_captured is null or p_captured not between greatest(consent.shared_at,scope_start,received-interval '90 seconds') and received then raise exception 'TRACKING_INVALID_FIX' using errcode='22023';end if;
 select * into prior from app_private.tuktuk_company_tracking_latest_v1 where execution_id=x.id;
 if found then
   if prior.driver_id<>a then raise exception 'TRACKING_FORBIDDEN' using errcode='42501';end if;
   if prior.captured_at=p_captured and (prior.latitude,prior.longitude,prior.accuracy_m)=(p_lat,p_lon,p_accuracy) then return true;end if;
   if prior.captured_at>=p_captured or prior.received_at>received-interval '10 seconds' then return false;end if;
 end if;
 insert into app_private.tuktuk_company_tracking_latest_v1(execution_id,driver_id,latitude,longitude,accuracy_m,captured_at,received_at)
 values(x.id,a,p_lat,p_lon,p_accuracy,p_captured,received)
 on conflict(execution_id) do update set latitude=excluded.latitude,longitude=excluded.longitude,accuracy_m=excluded.accuracy_m,captured_at=excluded.captured_at,received_at=excluded.received_at;
 return true;
end $$;
create function public.tuktuk_company_tracking_publish_v1(p_execution uuid,p_lat numeric,p_lon numeric,p_accuracy numeric,p_captured timestamptz)
returns boolean language sql security invoker set search_path='' as $$select app_private.tuktuk_company_tracking_publish_v1($1,$2,$3,$4,$5)$$;

-- Latest point is removed at terminal completion or release, without a location history.
create function app_private.tuktuk_company_tracking_remove_completed_v1() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.event='completed' then delete from app_private.tuktuk_company_tracking_latest_v1 where execution_id=new.execution_id;end if;return new;
end $$;
create trigger company_tracking_remove_completed_v1 after insert on app_private.tuktuk_company_direct_events_v3 for each row execute function app_private.tuktuk_company_tracking_remove_completed_v1();
create function app_private.tuktuk_company_tracking_remove_released_v1() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.released_at is not null and old.released_at is null then
  delete from app_private.tuktuk_company_tracking_latest_v1 l using app_private.tuktuk_company_execution_links x where x.private_offer_id=new.offer_id and x.id=l.execution_id;
 end if;return new;
end $$;
create trigger company_tracking_remove_released_v1 after update of released_at on app_private.tuktuk_company_route_occupancies_v3 for each row execute function app_private.tuktuk_company_tracking_remove_released_v1();
revoke all on function app_private.tuktuk_company_tracking_remove_completed_v1(),app_private.tuktuk_company_tracking_remove_released_v1() from public,anon,authenticated,service_role;


-- Internal core is NOT callable by authenticated users. Both wrappers authorize first.
create function app_private.tuktuk_company_tracking_core_v1(p_project uuid,p_company uuid,p_day date)
returns jsonb language sql stable security definer set search_path='' as $$
with eligible as (
 select x.id,x.company_id,c.name company_name,x.route_id,r.ordinal,o.driver_id,o.vehicle_id,
   coalesce(nullif(btrim(dp.display_name),''),'Conductor') driver_name,
   f.batch_id,rr.geometry,rr.distance_m,rr.driving_seconds,s.happened_at started_at,
   e.happened_at completed_at,cancel.cancelled_at,occ.acquired_at,occ.released_at,
   x.proof_id,x.project_id,x.order_id
 from app_private.tuktuk_company_execution_links x
 join public.tuktuk_company_accounts c on c.id=x.company_id and c.project_id=x.project_id and c.active
 join app_private.tuktuk_company_private_offers_v2 o on o.id=x.private_offer_id and o.company_id=x.company_id and o.project_id=x.project_id and o.route_id=x.route_id
 join app_private.tuktuk_company_dispatch_selections_v2 ds on ds.revision_id=o.revision_id and ds.approval_id=o.approval_id and ds.route_id=o.route_id and ds.driver_id=o.driver_id and ds.vehicle_id=o.vehicle_id and ds.company_id=x.company_id and ds.project_id=x.project_id and ds.snapshot_digest=o.snapshot_digest and ds.net_cup_cents=x.private_net_cup_cents
 join app_private.tuktuk_company_quote_revisions_v2 q on q.id=ds.revision_id and q.order_id=x.order_id and q.proof_id=x.proof_id and q.v1_quote_id=x.quote_id and q.company_id=x.company_id and q.project_id=x.project_id
 join app_private.tuktuk_company_quote_revision_acceptances_v2 qa on qa.revision_id=q.id and qa.snapshot_digest=ds.snapshot_digest and qa.company_id=x.company_id
 join public.tuktuk_company_routes r on r.id=x.route_id and r.company_id=x.company_id and r.project_id=x.project_id and r.order_id=x.order_id
 join app_private.tuktuk_company_route_proofs f on f.id=x.proof_id and f.company_id=x.company_id and f.project_id=x.project_id and f.order_id=x.order_id
 join app_private.tuktuk_company_route_proof_routes rr on rr.proof_id=f.id and rr.route_id=x.route_id and rr.company_id=x.company_id and rr.project_id=x.project_id
 join public.tuktuk_company_route_plans plan on plan.id=f.plan_id and plan.company_id=x.company_id and plan.project_id=x.project_id and plan.order_id=x.order_id
 left join public.profiles dp on dp.id=o.driver_id
 left join app_private.tuktuk_company_direct_events_v3 s on s.execution_id=x.id and s.event='started' and s.actor=o.driver_id
 left join app_private.tuktuk_company_direct_events_v3 e on e.execution_id=x.id and e.event='completed' and e.actor=o.driver_id
 left join app_private.tuktuk_company_route_occupancies_v3 occ on occ.offer_id=o.id and occ.project_id=o.project_id and occ.driver_id=o.driver_id and occ.vehicle_id=o.vehicle_id
 left join app_private.tuktuk_company_order_cancellations_v7 cancel on cancel.order_id=x.order_id and cancel.project_id=x.project_id and cancel.company_id=x.company_id
 where x.project_id=p_project and (p_company is null or x.company_id=p_company)
 and x.private_offer_id is not null and x.native_job_id is null and x.native_assignment_id is null
 and (plan.depart_at at time zone 'America/Havana')::date=p_day
 order by x.company_id,r.ordinal,x.id limit 101
), summaries as (
 select a.*,case when cancelled_at is not null then 'cancelled' when completed_at is not null then 'completed'
   when started_at is not null and acquired_at is not null and released_at is null then 'in_service'
   when started_at is not null then 'interrupted' else 'assigned' end state,
   (select jsonb_agg(jsonb_build_object('ordinal',st.ordinal,'lat',g.lat,'lon',g.lon,
    'status',case when rc.id is not null then 'delivered' when a.cancelled_at is not null then 'cancelled' else 'pending' end) order by st.ordinal)
    from app_private.tuktuk_company_route_proof_stops st
    join app_private.tuktuk_company_geocode_parcels g on g.batch_id=st.batch_id and g.parcel_id=st.parcel_id and g.company_id=a.company_id and g.project_id=a.project_id and g.order_id=a.order_id
    left join app_private.tuktuk_company_delivery_receipts rc on rc.execution_id=a.id and rc.parcel_id=st.parcel_id
    where st.proof_id=a.proof_id and st.route_id=a.route_id and st.company_id=a.company_id and st.project_id=a.project_id) stops,
   (select jsonb_build_object('lat',g.pickup_lat,'lon',g.pickup_lon) from app_private.tuktuk_company_geocode_batches g where g.id=a.batch_id and g.company_id=a.company_id and g.project_id=a.project_id and g.order_id=a.order_id) pickup
 from eligible a
)
select jsonb_build_object('own_fleet_enabled',false,'truncated',(select count(*)>100 from eligible),'routes',coalesce((
 select jsonb_agg(jsonb_build_object('id',a.id,'company_id',a.company_id,'company_name',a.company_name,'mode','contracted',
 'route_ordinal',a.ordinal,'driver_name',a.driver_name,'state',a.state,'geometry',a.geometry,'stops',coalesce(a.stops,'[]'::jsonb),'pickup',a.pickup,
 'distance_m',a.distance_m,'duration_s',a.driving_seconds,'gps',gps.position) order by a.company_id,a.ordinal,a.id)
 from (select * from summaries order by company_id,ordinal,id limit 100)a
 left join lateral (
  select jsonb_build_object('lat',l.latitude,'lon',l.longitude,'accuracy_m',l.accuracy_m,'captured_at',l.captured_at) position
  from app_private.tuktuk_company_tracking_latest_v1 l
  join app_private.tuktuk_company_tracking_consent_v1 cs on cs.execution_id=a.id and cs.driver_id=a.driver_id and cs.revoked_at is null
  join public.driver_profiles d on d.project_id=a.project_id and d.user_id=a.driver_id and d.status='active' and d.activated_at is not null and d.suspended_at is null
  join public.driver_vehicle_assignments va on va.project_id=a.project_id and va.driver_user_id=a.driver_id and va.vehicle_id=a.vehicle_id and va.is_active
  join public.vehicles v on v.id=a.vehicle_id and v.project_id=a.project_id and v.owner_user_id=a.driver_id and v.deleted_at is null and v.marketplace_status='active'
  where l.execution_id=a.id and l.driver_id=a.driver_id
  and a.state='in_service' and p_day=(now() at time zone 'America/Havana')::date
  and cs.shared_at>=a.started_at and l.captured_at>=greatest(cs.shared_at,a.started_at,a.acquired_at)
  and l.captured_at between now()-interval '90 seconds' and now()
  and l.received_at between l.captured_at and now()
  and l.latitude between 22.7 and 23.35 and l.longitude between -82.75 and -81.95 and l.accuracy_m between 0 and 300
  and app_private.marketplace_driver_identity_verified_v1(a.project_id,a.driver_id)
  and exists(select 1 from app_private.tuktuk_company_direct_execution_policy_v3 p where p.project_id=a.project_id and p.enabled)
  order by l.captured_at desc limit 1
 ) gps on true
),'[]'::jsonb));
$$;

-- Focused transport projection: one execution lookup, no routes, stops, names
-- or geometry; safe for faster polling after a conscious selection.
create function app_private.tuktuk_company_tracking_position_core_v1(p_project uuid,p_company uuid,p_execution uuid,p_day date)
returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('execution_id',x.id,'company_id',x.company_id,'gps',
  jsonb_build_object('lat',l.latitude,'lon',l.longitude,'accuracy_m',l.accuracy_m,'captured_at',l.captured_at))
 from app_private.tuktuk_company_execution_links x
 join public.tuktuk_company_accounts c on c.id=x.company_id and c.project_id=x.project_id and c.active
 join app_private.tuktuk_company_private_offers_v2 o on o.id=x.private_offer_id and o.company_id=x.company_id and o.project_id=x.project_id and o.route_id=x.route_id
 join app_private.tuktuk_company_dispatch_selections_v2 ds on ds.revision_id=o.revision_id and ds.approval_id=o.approval_id and ds.route_id=o.route_id and ds.driver_id=o.driver_id and ds.vehicle_id=o.vehicle_id and ds.company_id=x.company_id and ds.project_id=x.project_id and ds.snapshot_digest=o.snapshot_digest and ds.net_cup_cents=x.private_net_cup_cents
 join app_private.tuktuk_company_quote_revisions_v2 q on q.id=ds.revision_id and q.order_id=x.order_id and q.proof_id=x.proof_id and q.v1_quote_id=x.quote_id and q.company_id=x.company_id and q.project_id=x.project_id
 join app_private.tuktuk_company_quote_revision_acceptances_v2 qa on qa.revision_id=q.id and qa.snapshot_digest=ds.snapshot_digest and qa.company_id=x.company_id
 join app_private.tuktuk_company_route_proofs f on f.id=x.proof_id and f.company_id=x.company_id and f.project_id=x.project_id and f.order_id=x.order_id
 join public.tuktuk_company_route_plans plan on plan.id=f.plan_id and plan.company_id=x.company_id and plan.project_id=x.project_id and plan.order_id=x.order_id
 join app_private.tuktuk_company_direct_events_v3 s on s.execution_id=x.id and s.event='started' and s.actor=o.driver_id
 join app_private.tuktuk_company_route_occupancies_v3 occ on occ.offer_id=o.id and occ.project_id=o.project_id and occ.driver_id=o.driver_id and occ.vehicle_id=o.vehicle_id and occ.released_at is null
 join app_private.tuktuk_company_tracking_consent_v1 cs on cs.execution_id=x.id and cs.driver_id=o.driver_id and cs.revoked_at is null
 join public.driver_profiles d on d.project_id=x.project_id and d.user_id=o.driver_id and d.status='active' and d.activated_at is not null and d.suspended_at is null
 join public.driver_vehicle_assignments va on va.project_id=x.project_id and va.driver_user_id=o.driver_id and va.vehicle_id=o.vehicle_id and va.is_active
 join public.vehicles v on v.id=o.vehicle_id and v.project_id=x.project_id and v.owner_user_id=o.driver_id and v.deleted_at is null and v.marketplace_status='active'
 join app_private.tuktuk_company_tracking_latest_v1 l on l.execution_id=x.id and l.driver_id=o.driver_id
 where x.id=p_execution and x.project_id=p_project and (p_company is null or x.company_id=p_company)
 and x.private_offer_id is not null and x.native_job_id is null and x.native_assignment_id is null
 and p_day=(now() at time zone 'America/Havana')::date and (plan.depart_at at time zone 'America/Havana')::date=p_day
 and not exists(select 1 from app_private.tuktuk_company_direct_events_v3 e where e.execution_id=x.id and e.event='completed')
 and not exists(select 1 from app_private.tuktuk_company_order_cancellations_v7 z where z.order_id=x.order_id and z.project_id=x.project_id and z.company_id=x.company_id)
 and cs.shared_at>=s.happened_at and l.captured_at>=greatest(cs.shared_at,s.happened_at,occ.acquired_at)
 and l.captured_at between now()-interval '90 seconds' and now() and l.received_at between l.captured_at and now()
 and l.latitude between 22.7 and 23.35 and l.longitude between -82.75 and -81.95 and l.accuracy_m between 0 and 300
 and app_private.marketplace_driver_identity_verified_v1(x.project_id,o.driver_id)
 and exists(select 1 from app_private.tuktuk_company_direct_execution_policy_v3 p where p.project_id=x.project_id and p.enabled)
 order by l.captured_at desc limit 1
$$;

-- Direct agency manual journals: no warehouse/manifests/executions invented.
create table app_private.tuktuk_company_manual_tracking_v1(
 journal_id uuid primary key references app_private.tuktuk_company_manual_journals_v1(id),
 driver_id uuid not null,vehicle_id text not null,shared_at timestamptz not null,
 revoked_at timestamptz check(revoked_at>=shared_at),
 latitude numeric check(latitude between 22.7 and 23.35),longitude numeric check(longitude between -82.75 and -81.95),
 accuracy_m numeric check(accuracy_m between 0 and 300),captured_at timestamptz,received_at timestamptz,
 check ((latitude is null and longitude is null and accuracy_m is null and captured_at is null and received_at is null)
 or (latitude is not null and longitude is not null and accuracy_m is not null and captured_at is not null and received_at>=captured_at))
);
alter table app_private.tuktuk_company_manual_tracking_v1 enable row level security;
revoke all on app_private.tuktuk_company_manual_tracking_v1 from public,anon,authenticated,service_role;
create unique index company_manual_tracking_driver_active_v1 on app_private.tuktuk_company_manual_tracking_v1(driver_id) where revoked_at is null;

create function app_private.tuktuk_company_manual_tracking_scope_v1(p_journal uuid,p_driver uuid,p_vehicle text)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(
  select 1 from app_private.tuktuk_company_manual_journals_v1 j
  join public.tuktuk_company_accounts c on c.id=j.company_id and c.project_id=j.project_id and c.active
  join public.driver_profiles d on d.project_id=j.project_id and d.user_id=j.driver_user_id and d.status='active' and d.activated_at is not null and d.suspended_at is null
  join public.driver_vehicle_assignments va on va.project_id=j.project_id and va.driver_user_id=j.driver_user_id and va.vehicle_id=p_vehicle and va.is_active
  join public.vehicles v on v.project_id=j.project_id and v.id=p_vehicle and v.owner_user_id=j.driver_user_id and v.marketplace_status='active' and v.deleted_at is null
  where j.id=p_journal and j.driver_user_id=p_driver and j.service_date=(now() at time zone 'America/Havana')::date
  and app_private.marketplace_driver_identity_verified_v1(j.project_id,p_driver)
  and not coalesce((select r.closed from app_private.tuktuk_company_manual_journal_revisions_v1 r where r.journal_id=j.id order by r.version desc limit 1),false)
  -- The driver chooses Descansando for public jobs; never change their shift here.
  and not exists(select 1 from public.driver_vehicle_assignments a where a.project_id=j.project_id and a.driver_user_id=p_driver and a.is_active and a.accepting_jobs)
  and not exists(select 1 from public.job_assignments a join public.jobs x on x.id=a.job_id and x.project_id=a.project_id where a.project_id=j.project_id and a.driver_user_id=p_driver and a.completed_at is null and x.status in ('accepted','en_route','pickup','in_progress','incident'))
  and not exists(select 1 from app_private.tuktuk_company_route_occupancies_v3 o where o.project_id=j.project_id and o.driver_id=p_driver and o.released_at is null)
 );
$$;

create function app_private.driver_tuktuk_company_manual_tracking_list_v1()
returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(jsonb_build_object('journal_id',j.id,'company_name',c.name,'service_date',j.service_date) order by j.created_at desc),'[]'::jsonb)
 from (select * from app_private.tuktuk_company_manual_journals_v1 j where j.driver_user_id=app_private.tuktuk_company_actor()
 and j.service_date=(now() at time zone 'America/Havana')::date
 and not coalesce((select r.closed from app_private.tuktuk_company_manual_journal_revisions_v1 r where r.journal_id=j.id order by r.version desc limit 1),false)
 order by j.created_at desc limit 20)j
 join public.tuktuk_company_accounts c on c.id=j.company_id and c.project_id=j.project_id and c.active
 join public.driver_profiles d on d.project_id=j.project_id and d.user_id=j.driver_user_id and d.status='active' and d.activated_at is not null and d.suspended_at is null
 where app_private.marketplace_driver_identity_verified_v1(j.project_id,j.driver_user_id);
$$;
create function public.driver_tuktuk_company_manual_tracking_list_v1() returns jsonb language sql stable security invoker set search_path='' as $$select app_private.driver_tuktuk_company_manual_tracking_list_v1()$$;

create function app_private.driver_tuktuk_company_manual_tracking_share_v1(p_journal uuid,p_vehicle text,p_share boolean)
returns boolean language plpgsql security definer set search_path='' as $$
declare a uuid:=app_private.tuktuk_company_actor();j app_private.tuktuk_company_manual_journals_v1%rowtype;
begin
 if a is null or p_share is null then raise exception 'TRACKING_FORBIDDEN' using errcode='42501';end if;
 if not p_share then
  update app_private.tuktuk_company_manual_tracking_v1 set revoked_at=clock_timestamp(),latitude=null,longitude=null,accuracy_m=null,captured_at=null,received_at=null where journal_id=p_journal and driver_id=a and revoked_at is null;
  return false;
 end if;
 select * into j from app_private.tuktuk_company_manual_journals_v1 where id=p_journal and driver_user_id=a for update;
 if not found or not app_private.tuktuk_company_manual_tracking_scope_v1(j.id,a,p_vehicle) then raise exception 'TRACKING_FORBIDDEN' using errcode='42501';end if;
 perform pg_advisory_xact_lock(hashtextextended('manual-tracking:'||a::text,0));
 if exists(select 1 from app_private.tuktuk_company_manual_tracking_v1 where driver_id=a and journal_id<>j.id and revoked_at is null and app_private.tuktuk_company_manual_tracking_scope_v1(journal_id,driver_id,vehicle_id)) then raise exception 'TRACKING_OTHER_SERVICE' using errcode='42501';end if;
 update app_private.tuktuk_company_manual_tracking_v1 set revoked_at=clock_timestamp(),latitude=null,longitude=null,accuracy_m=null,captured_at=null,received_at=null where driver_id=a and journal_id<>j.id and revoked_at is null;
 insert into app_private.tuktuk_company_manual_tracking_v1(journal_id,driver_id,vehicle_id,shared_at) values(j.id,a,p_vehicle,clock_timestamp())
 on conflict(journal_id) do update set vehicle_id=excluded.vehicle_id,shared_at=excluded.shared_at,revoked_at=null,latitude=null,longitude=null,accuracy_m=null,captured_at=null,received_at=null
 where tuktuk_company_manual_tracking_v1.driver_id=a and (tuktuk_company_manual_tracking_v1.revoked_at is not null or tuktuk_company_manual_tracking_v1.vehicle_id<>excluded.vehicle_id);
 return true;
end $$;
create function public.driver_tuktuk_company_manual_tracking_share_v1(p_journal uuid,p_vehicle text,p_share boolean)
returns boolean language sql security invoker set search_path='' as $$select app_private.driver_tuktuk_company_manual_tracking_share_v1($1,$2,$3)$$;

create function app_private.driver_tuktuk_company_manual_tracking_publish_v1(p_journal uuid,p_lat numeric,p_lon numeric,p_accuracy numeric,p_captured timestamptz)
returns boolean language plpgsql security definer set search_path='' as $$
declare a uuid:=app_private.tuktuk_company_actor();j app_private.tuktuk_company_manual_journals_v1%rowtype;t app_private.tuktuk_company_manual_tracking_v1%rowtype;received timestamptz:=clock_timestamp();
begin
 if a is null then raise exception 'TRACKING_FORBIDDEN' using errcode='42501';end if;
 select * into j from app_private.tuktuk_company_manual_journals_v1 where id=p_journal and driver_user_id=a for update;
 if not found then raise exception 'TRACKING_FORBIDDEN' using errcode='42501';end if;
 select * into t from app_private.tuktuk_company_manual_tracking_v1 where journal_id=j.id and driver_id=a and revoked_at is null for update;
 if not found or not app_private.tuktuk_company_manual_tracking_scope_v1(j.id,a,t.vehicle_id) then raise exception 'TRACKING_FORBIDDEN' using errcode='42501';end if;
 if p_lat is null or p_lat not between 22.7 and 23.35 or p_lon is null or p_lon not between -82.75 and -81.95 or p_accuracy is null or p_accuracy not between 0 and 300
 or p_captured is null or p_captured not between greatest(t.shared_at,received-interval '90 seconds') and received then raise exception 'TRACKING_INVALID_FIX' using errcode='22023';end if;
 if t.captured_at is not null then
  if t.captured_at=p_captured and (t.latitude,t.longitude,t.accuracy_m)=(p_lat,p_lon,p_accuracy) then return true;end if;
  if t.captured_at>=p_captured or t.received_at>received-interval '10 seconds' then return false;end if;
 end if;
 update app_private.tuktuk_company_manual_tracking_v1 set latitude=p_lat,longitude=p_lon,accuracy_m=p_accuracy,captured_at=p_captured,received_at=received where journal_id=j.id;
 return true;
end $$;
create function public.driver_tuktuk_company_manual_tracking_publish_v1(p_journal uuid,p_lat numeric,p_lon numeric,p_accuracy numeric,p_captured timestamptz)
returns boolean language sql security invoker set search_path='' as $$select app_private.driver_tuktuk_company_manual_tracking_publish_v1($1,$2,$3,$4,$5)$$;

create function app_private.tuktuk_company_manual_tracking_close_v1() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.closed then update app_private.tuktuk_company_manual_tracking_v1 set revoked_at=clock_timestamp(),latitude=null,longitude=null,accuracy_m=null,captured_at=null,received_at=null where journal_id=new.journal_id and revoked_at is null;end if;return new;
end $$;
create trigger company_manual_tracking_close_v1 after insert on app_private.tuktuk_company_manual_journal_revisions_v1 for each row execute function app_private.tuktuk_company_manual_tracking_close_v1();
create function app_private.tuktuk_company_manual_tracking_availability_v1() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.accepting_jobs then update app_private.tuktuk_company_manual_tracking_v1 set revoked_at=clock_timestamp(),latitude=null,longitude=null,accuracy_m=null,captured_at=null,received_at=null where driver_id=new.driver_user_id and revoked_at is null;end if;return new;
end $$;
create trigger company_manual_tracking_availability_v1 after update of accepting_jobs on public.driver_vehicle_assignments for each row execute function app_private.tuktuk_company_manual_tracking_availability_v1();

create function app_private.tuktuk_company_manual_tracking_projection_v1(p_project uuid,p_company uuid,p_day date)
returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(jsonb_build_object('id',j.id,'company_id',j.company_id,'company_name',c.name,'mode','contracted','manual',true,'service_date',j.service_date,
 'route_ordinal',1,'driver_name',coalesce(nullif(btrim(p.display_name),''),'Conductor'),'vehicle_name',case when t.revoked_at is null and v.id is not null then coalesce(nullif(btrim(v.name),''),nullif(btrim(concat_ws(' ',v.brand,v.model)),''),'Vehículo verificado') end,
 'state',case when r.closed then 'completed' when active.ok then 'in_service' else 'assigned' end,'geometry','[]'::jsonb,'stops','[]'::jsonb,'pickup',null,'distance_m',null,'duration_s',null,
 'gps',case when active.ok and t.captured_at between now()-interval '90 seconds' and now() and t.received_at between t.captured_at and now() then jsonb_build_object('lat',t.latitude,'lon',t.longitude,'accuracy_m',t.accuracy_m,'captured_at',t.captured_at) end) order by j.company_id,j.created_at desc),'[]'::jsonb)
 from (select * from app_private.tuktuk_company_manual_journals_v1 where project_id=p_project and (p_company is null or company_id=p_company) and service_date=p_day order by created_at desc limit 101) j
 join public.tuktuk_company_accounts c on c.id=j.company_id and c.project_id=j.project_id and c.active
 left join public.profiles p on p.id=j.driver_user_id
 left join lateral(select closed from app_private.tuktuk_company_manual_journal_revisions_v1 r where r.journal_id=j.id order by version desc limit 1)r on true
 left join app_private.tuktuk_company_manual_tracking_v1 t on t.journal_id=j.id and t.driver_id=j.driver_user_id
 left join public.vehicles v on v.project_id=j.project_id and v.id=t.vehicle_id and v.owner_user_id=j.driver_user_id and v.marketplace_status='active' and v.deleted_at is null
 left join lateral(select t.revoked_at is null and t.shared_at is not null and app_private.tuktuk_company_manual_tracking_scope_v1(j.id,j.driver_user_id,t.vehicle_id) ok)active on true
 where p_day=(now() at time zone 'America/Havana')::date and not coalesce(r.closed,false);
$$;
create function app_private.tuktuk_company_manual_tracking_position_v1(p_project uuid,p_company uuid,p_journal uuid,p_day date)
returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('execution_id',j.id,'company_id',j.company_id,'gps',jsonb_build_object('lat',t.latitude,'lon',t.longitude,'accuracy_m',t.accuracy_m,'captured_at',t.captured_at))
 from app_private.tuktuk_company_manual_journals_v1 j join app_private.tuktuk_company_manual_tracking_v1 t on t.journal_id=j.id and t.driver_id=j.driver_user_id and t.revoked_at is null
 where j.id=p_journal and j.project_id=p_project and (p_company is null or j.company_id=p_company) and j.service_date=p_day and p_day=(now() at time zone 'America/Havana')::date
 and app_private.tuktuk_company_manual_tracking_scope_v1(j.id,j.driver_user_id,t.vehicle_id)
 and t.captured_at between now()-interval '90 seconds' and now() and t.received_at between t.captured_at and now()
$$;
create function app_private.tuktuk_company_tracking_merge_manual_v1(p_project uuid,p_company uuid,p_day date)
returns jsonb language sql stable security definer set search_path='' as $$
 with d as(select app_private.tuktuk_company_tracking_core_v1(p_project,p_company,p_day) base),
 full_list as(select d.base,(d.base->'routes')||app_private.tuktuk_company_manual_tracking_projection_v1(p_project,p_company,p_day) routes from d)
 select jsonb_build_object('own_fleet_enabled',base->'own_fleet_enabled','truncated',(base->>'truncated')::boolean or jsonb_array_length(routes)>100,'routes',coalesce((select jsonb_agg(v order by n) from jsonb_array_elements(routes) with ordinality as x(v,n) where n<=100),'[]'::jsonb)) from full_list
$$;
revoke all on function app_private.tuktuk_company_manual_tracking_scope_v1(uuid,uuid,text),app_private.tuktuk_company_manual_tracking_projection_v1(uuid,uuid,date),app_private.tuktuk_company_manual_tracking_position_v1(uuid,uuid,uuid,date),app_private.tuktuk_company_tracking_merge_manual_v1(uuid,uuid,date),app_private.tuktuk_company_manual_tracking_close_v1(),app_private.tuktuk_company_manual_tracking_availability_v1(),app_private.driver_tuktuk_company_manual_tracking_list_v1(),public.driver_tuktuk_company_manual_tracking_list_v1(),app_private.driver_tuktuk_company_manual_tracking_share_v1(uuid,text,boolean),public.driver_tuktuk_company_manual_tracking_share_v1(uuid,text,boolean),app_private.driver_tuktuk_company_manual_tracking_publish_v1(uuid,numeric,numeric,numeric,timestamptz),public.driver_tuktuk_company_manual_tracking_publish_v1(uuid,numeric,numeric,numeric,timestamptz) from public,anon,authenticated,service_role;
grant execute on function app_private.driver_tuktuk_company_manual_tracking_list_v1(),public.driver_tuktuk_company_manual_tracking_list_v1(),app_private.driver_tuktuk_company_manual_tracking_share_v1(uuid,text,boolean),public.driver_tuktuk_company_manual_tracking_share_v1(uuid,text,boolean),app_private.driver_tuktuk_company_manual_tracking_publish_v1(uuid,numeric,numeric,numeric,timestamptz),public.driver_tuktuk_company_manual_tracking_publish_v1(uuid,numeric,numeric,numeric,timestamptz) to authenticated;

create function app_private.tuktuk_company_portal_tracking_position_v1(p_company uuid,p_execution uuid,p_day date)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare ctx jsonb;
begin
 ctx:=app_private.tuktuk_company_access_pilot_context(p_company);
 if ctx is null or p_execution is null or p_day is null or p_day<>(now() at time zone 'America/Havana')::date then raise exception 'TRACKING_FORBIDDEN' using errcode='42501';end if;
 if not exists(select 1 from app_private.tuktuk_company_intake_policy_v3 where company_id=p_company and enabled) then return app_private.tuktuk_company_manual_tracking_position_v1((ctx->>'project_id')::uuid,p_company,p_execution,p_day);end if;
 return coalesce(app_private.tuktuk_company_tracking_position_core_v1((ctx->>'project_id')::uuid,p_company,p_execution,p_day),app_private.tuktuk_company_manual_tracking_position_v1((ctx->>'project_id')::uuid,p_company,p_execution,p_day));
end $$;
create function public.tuktuk_company_portal_tracking_position_v1(p_company uuid,p_execution uuid,p_day date)
returns jsonb language sql security invoker set search_path='' as $$select app_private.tuktuk_company_portal_tracking_position_v1($1,$2,$3)$$;

create function app_private.admin_tuktuk_company_tracking_position_v1(p_project uuid,p_company uuid,p_execution uuid,p_day date)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not app_private.tuktuk_company_manager(p_project) or p_execution is null or p_day is null or p_day<>(now() at time zone 'America/Havana')::date
 or (p_company is not null and not exists(select 1 from public.tuktuk_company_accounts where id=p_company and project_id=p_project and active)) then raise exception 'TRACKING_FORBIDDEN' using errcode='42501';end if;
 return coalesce(app_private.tuktuk_company_tracking_position_core_v1(p_project,p_company,p_execution,p_day),app_private.tuktuk_company_manual_tracking_position_v1(p_project,p_company,p_execution,p_day));
end $$;
create function public.admin_tuktuk_company_tracking_position_v1(p_project uuid,p_company uuid,p_execution uuid,p_day date)
returns jsonb language sql security invoker set search_path='' as $$select app_private.admin_tuktuk_company_tracking_position_v1($1,$2,$3,$4)$$;
-- Tenant authorization via already verified pilot context. No caller-supplied project.
create function app_private.tuktuk_company_portal_tracking_v1(p_company uuid,p_day date)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare ctx jsonb;manual jsonb;
begin
 ctx:=app_private.tuktuk_company_access_pilot_context(p_company);
 if ctx is null or p_day is null or p_day<>(now() at time zone 'America/Havana')::date then
  raise exception 'TRACKING_FORBIDDEN' using errcode='42501';end if;
 if not exists(select 1 from app_private.tuktuk_company_intake_policy_v3 where company_id=p_company and enabled) then
  manual:=app_private.tuktuk_company_manual_tracking_projection_v1((ctx->>'project_id')::uuid,p_company,p_day);
  return jsonb_build_object('own_fleet_enabled',false,'truncated',jsonb_array_length(manual)>100,'routes',coalesce((select jsonb_agg(v order by n) from jsonb_array_elements(manual) with ordinality as x(v,n) where n<=100),'[]'::jsonb));end if;
 return app_private.tuktuk_company_tracking_merge_manual_v1((ctx->>'project_id')::uuid,p_company,p_day);
end $$;
create function public.tuktuk_company_portal_tracking_v1(p_company uuid,p_day date)
returns jsonb language sql security invoker set search_path='' as $$select app_private.tuktuk_company_portal_tracking_v1($1,$2)$$;

create function app_private.admin_tuktuk_company_tracking_v1(p_project uuid,p_company uuid,p_day date)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not app_private.tuktuk_company_manager(p_project) or p_day is null or p_day<>(now() at time zone 'America/Havana')::date
 or (p_company is not null and not exists(select 1 from public.tuktuk_company_accounts where id=p_company and project_id=p_project and active)) then
  raise exception 'TRACKING_FORBIDDEN' using errcode='42501';end if;
 return app_private.tuktuk_company_tracking_merge_manual_v1(p_project,p_company,p_day);
end $$;
create function public.admin_tuktuk_company_tracking_v1(p_project uuid,p_company uuid,p_day date)
returns jsonb language sql security invoker set search_path='' as $$select app_private.admin_tuktuk_company_tracking_v1($1,$2,$3)$$;
revoke all on function app_private.tuktuk_company_tracking_core_v1(uuid,uuid,date),
 app_private.tuktuk_company_tracking_share_v1(uuid,boolean),public.tuktuk_company_tracking_share_v1(uuid,boolean),
 app_private.tuktuk_company_tracking_publish_v1(uuid,numeric,numeric,numeric,timestamptz),public.tuktuk_company_tracking_publish_v1(uuid,numeric,numeric,numeric,timestamptz),
 app_private.tuktuk_company_portal_tracking_v1(uuid,date),public.tuktuk_company_portal_tracking_v1(uuid,date),
 app_private.admin_tuktuk_company_tracking_v1(uuid,uuid,date),public.admin_tuktuk_company_tracking_v1(uuid,uuid,date)
 ,app_private.tuktuk_company_tracking_position_core_v1(uuid,uuid,uuid,date),
 app_private.tuktuk_company_portal_tracking_position_v1(uuid,uuid,date),public.tuktuk_company_portal_tracking_position_v1(uuid,uuid,date),
 app_private.admin_tuktuk_company_tracking_position_v1(uuid,uuid,uuid,date),public.admin_tuktuk_company_tracking_position_v1(uuid,uuid,uuid,date)
 from public,anon,authenticated,service_role;
-- Authorized wrappers only; core and storage remain private. Policies stay unchanged.
grant execute on function app_private.admin_tuktuk_company_tracking_v1(uuid,uuid,date),public.admin_tuktuk_company_tracking_v1(uuid,uuid,date),
 app_private.admin_tuktuk_company_tracking_position_v1(uuid,uuid,uuid,date),public.admin_tuktuk_company_tracking_position_v1(uuid,uuid,uuid,date),
 app_private.tuktuk_company_portal_tracking_v1(uuid,date),public.tuktuk_company_portal_tracking_v1(uuid,date),
 app_private.tuktuk_company_portal_tracking_position_v1(uuid,uuid,date),public.tuktuk_company_portal_tracking_position_v1(uuid,uuid,date),
 app_private.tuktuk_company_tracking_share_v1(uuid,boolean),public.tuktuk_company_tracking_share_v1(uuid,boolean),
 app_private.tuktuk_company_tracking_publish_v1(uuid,numeric,numeric,numeric,timestamptz),public.tuktuk_company_tracking_publish_v1(uuid,numeric,numeric,numeric,timestamptz) to authenticated;
-- No grant to internal core, no change to public GPS, native jobs, payments, or operational policies.
commit;
