-- Candidate cross-lane occupancy interlock, never applied to production.
-- Does not create ordinary jobs, change wallet balances or use radar.
-- Feature must stay disabled until exact native staging regression and company
-- execution/receipt completion are implemented; no callable grants.
begin;
create table app_private.tuktuk_company_route_occupancies_v3(
 offer_id uuid primary key references app_private.tuktuk_company_private_offers_v2(id),
 project_id uuid not null,driver_id uuid not null,vehicle_id text not null,
 acquired_at timestamptz not null default clock_timestamp(),released_at timestamptz,
 check(released_at is null or released_at>=acquired_at)
);
create unique index tuktuk_company_active_driver_v3 on app_private.tuktuk_company_route_occupancies_v3(project_id,driver_id) where released_at is null;
create unique index tuktuk_company_active_vehicle_v3 on app_private.tuktuk_company_route_occupancies_v3(project_id,vehicle_id) where released_at is null;
alter table app_private.tuktuk_company_route_occupancies_v3 enable row level security;
revoke all on app_private.tuktuk_company_route_occupancies_v3 from public,anon,authenticated,service_role;
-- Same advisory keys and lock order for both native and company acceptance.
create function app_private.tuktuk_company_lock_shared_occupancy_v3(p_project uuid,p_driver uuid,p_vehicle text)
returns void language plpgsql security definer set search_path='' as $$
begin
 if p_project is null or p_driver is null or p_vehicle is null or length(p_vehicle)=0 then raise exception 'COMPANY_OCCUPANCY_INVALID' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended('tuktuk-company-active-driver:'||p_project::text||':'||p_driver::text,0));
 perform pg_advisory_xact_lock(hashtextextended('tuktuk-company-active-vehicle:'||p_project::text||':'||p_vehicle,0));
end $$;
create function app_private.tuktuk_company_native_active_assignment_interlock_v3()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 -- Ordinary finishing/cancellation is untouched. Existing/in-flight B2B custody
 -- remains protected when new offer policy is disabled; onboarding may not bypass it.
 if new.completed_at is not null or new.cancelled_at is not null then return new;end if;
 if not exists(select 1 from app_private.tuktuk_company_private_dispatch_policy_v2 where project_id=new.project_id and enabled)
 and not exists(select 1 from app_private.tuktuk_company_route_occupancies_v3 where project_id=new.project_id and released_at is null) then return new;end if;
 perform app_private.tuktuk_company_lock_shared_occupancy_v3(new.project_id,new.driver_user_id,new.vehicle_id);
 if exists(select 1 from app_private.tuktuk_company_route_occupancies_v3 o where o.project_id=new.project_id and o.released_at is null and (o.driver_id=new.driver_user_id or o.vehicle_id=new.vehicle_id)) then raise exception 'COMPANY_DRIVER_OR_VEHICLE_IN_SERVICE' using errcode='42501';end if;
 return new;
end $$;
create trigger company_native_active_assignment_interlock_v3 before insert or update of project_id,driver_user_id,vehicle_id,completed_at,cancelled_at on public.job_assignments for each row execute function app_private.tuktuk_company_native_active_assignment_interlock_v3();
create function app_private.tuktuk_company_acquire_active_occupancy_v3(p_offer uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare o app_private.tuktuk_company_private_offers_v2%rowtype;old app_private.tuktuk_company_route_occupancies_v3%rowtype;v_actor uuid:=app_private.tuktuk_company_actor();ctx jsonb;
begin
 if v_actor is null or not app_private.tuktuk_company_private_dispatch_ready_v2() then raise exception 'COMPANY_OCCUPANCY_FORBIDDEN' using errcode='42501';end if;
 select * into o from app_private.tuktuk_company_private_offers_v2 where id=p_offer and driver_id=v_actor;
 if not found or not exists(select 1 from app_private.tuktuk_company_private_offer_events_v2 e where e.offer_id=o.id and e.actor=v_actor and e.event='accepted_pending_native') then raise exception 'COMPANY_OCCUPANCY_FORBIDDEN' using errcode='42501';end if;
 -- First existing company/native schedule and physical vehicle locks; then
 -- the common driver/vehicle advisory locks, matching native insert order.
 ctx:=app_private.tuktuk_company_offer_context_v2(o.project_id,o.approval_id);
 perform app_private.tuktuk_company_lock_shared_occupancy_v3(o.project_id,o.driver_id,o.vehicle_id);
 select * into old from app_private.tuktuk_company_route_occupancies_v3 where offer_id=o.id;
 if found then
  if old.released_at is not null then raise exception 'COMPANY_OCCUPANCY_TERMINAL' using errcode='22023';end if;return o.id;
 end if;
 if exists(select 1 from public.job_assignments x where x.project_id=o.project_id and x.completed_at is null and x.cancelled_at is null and (x.driver_user_id=o.driver_id or x.vehicle_id=o.vehicle_id))
 or exists(select 1 from app_private.tuktuk_company_route_occupancies_v3 x where x.project_id=o.project_id and x.released_at is null and (x.driver_id=o.driver_id or x.vehicle_id=o.vehicle_id))
 then raise exception 'COMPANY_DRIVER_OR_VEHICLE_IN_SERVICE' using errcode='42501';end if;
 insert into app_private.tuktuk_company_route_occupancies_v3(offer_id,project_id,driver_id,vehicle_id) values(o.id,o.project_id,o.driver_id,o.vehicle_id);
 return o.id;
end $$;
revoke all on function app_private.tuktuk_company_lock_shared_occupancy_v3(uuid,uuid,text),app_private.tuktuk_company_native_active_assignment_interlock_v3(),app_private.tuktuk_company_acquire_active_occupancy_v3(uuid) from public,anon,authenticated,service_role;
commit;
