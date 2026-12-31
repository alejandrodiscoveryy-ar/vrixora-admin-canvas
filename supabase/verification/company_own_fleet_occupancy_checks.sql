\set ON_ERROR_STOP on
-- Synthetic table shapes: production catalog verified exact project/driver/vehicle,
-- terminal timestamps, native registration/owner revision. No production data.
create table public.job_assignments(id uuid primary key default gen_random_uuid(),project_id uuid not null,driver_user_id uuid not null,vehicle_id text not null,completed_at timestamptz,cancelled_at timestamptz);
create table app_private.tuktuk_company_private_dispatch_policy_v2(project_id uuid primary key,enabled boolean not null default false);
create table app_private.tuktuk_company_route_occupancies_v3(offer_id uuid primary key default gen_random_uuid(),project_id uuid not null,driver_id uuid not null,vehicle_id text not null,acquired_at timestamptz not null default clock_timestamp(),released_at timestamptz);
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
revoke all on function app_private.tuktuk_company_lock_shared_occupancy_v3(uuid,uuid,text),app_private.tuktuk_company_native_active_assignment_interlock_v3() from public,anon,authenticated,service_role;
insert into public.vehicles(project_id,id,owner_user_id,registration) values(current_setting('fixture.p')::uuid,'native-other','00000000-0000-0000-0000-000000000205','Z99999');
\ir ../../docs/security/tuktuk-company-own-fleet-shared-occupancy-candidate.sql
do $$declare f record;r text;begin
 for f in select c.oid,c.relrowsecurity,c.relname from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='app_private' and c.relname in ('tuktuk_own_fleet_active_occupancies_v1','tuktuk_own_fleet_execution_policy_v1') loop
 if not f.relrowsecurity then raise exception 'RLS missing';end if;
 foreach r in array array['anon','authenticated','service_role'] loop if has_table_privilege(r,f.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE') then raise exception 'direct grant';end if;end loop;
 end loop;
 for f in select p.oid from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='app_private' and p.proname in ('tuktuk_own_fleet_acquire_occupancy_v1','tuktuk_own_fleet_evidence_status_core_v2','tuktuk_own_fleet_load_input_core_v2','tuktuk_own_fleet_preselection_input_core_v2','tuktuk_own_fleet_cross_lane_guard_v1','tuktuk_own_fleet_native_identity_guard_v1','tuktuk_own_fleet_lock_registration_v1') loop
 foreach r in array array['anon','authenticated','service_role'] loop if has_function_privilege(r,f.oid,'EXECUTE') then raise exception 'premature function grant';end if;end loop;
 end loop;
end $$;
-- Only this disposable fixture can invoke the internal start function.
grant execute on function app_private.tuktuk_own_fleet_acquire_occupancy_v1(uuid,integer,uuid,boolean) to authenticated;
select set_config('fixture.preselection',(select id::text from app_private.tuktuk_own_fleet_preselections_v1 where draft_id=current_setting('fixture.day2')::uuid),false);
begin;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000204',true);
set local role authenticated;
do $$begin
 begin perform app_private.tuktuk_own_fleet_acquire_occupancy_v1(current_setting('fixture.preselection')::uuid,1,gen_random_uuid(),true);raise exception 'disabled acquisition';exception when insufficient_privilege then null;end;
 begin perform app_private.tuktuk_own_fleet_preselection_input_core_v2(current_setting('fixture.p')::uuid,current_setting('fixture.a')::uuid,current_setting('fixture.day2')::uuid);raise exception 'driver internal roster access';exception when insufficient_privilege then null;end;
end $$;
reset role;
-- Baseline remains free when disabled. Existing native active custody is then
-- rechecked when the candidate is enabled.
insert into public.job_assignments(project_id,driver_user_id,vehicle_id) values(current_setting('fixture.p')::uuid,'00000000-0000-0000-0000-000000000205','native-A1');
insert into app_private.tuktuk_own_fleet_execution_policy_v1(project_id,enabled) values(current_setting('fixture.p')::uuid,true);
set local role authenticated;
do $$begin
 begin perform app_private.tuktuk_own_fleet_acquire_occupancy_v1(current_setting('fixture.preselection')::uuid,1,gen_random_uuid(),true);raise exception 'native vehicle already occupied';exception when insufficient_privilege then null;end;
 begin perform app_private.tuktuk_own_fleet_acquire_occupancy_v1(current_setting('fixture.preselection')::uuid,2,gen_random_uuid(),true);raise exception 'wrong selected driver';exception when insufficient_privilege then null;end;
end $$;
reset role;
update public.job_assignments set cancelled_at=now() where vehicle_id='native-A1';
insert into app_private.tuktuk_company_route_occupancies_v3(project_id,driver_id,vehicle_id) values(current_setting('fixture.p')::uuid,'00000000-0000-0000-0000-000000000204','native-other');
set local role authenticated;
do $$begin
 begin perform app_private.tuktuk_own_fleet_acquire_occupancy_v1(current_setting('fixture.preselection')::uuid,1,gen_random_uuid(),true);raise exception 'commercial driver already occupied';exception when insufficient_privilege then null;end;
end $$;
reset role;
update app_private.tuktuk_company_route_occupancies_v3 set released_at=now();
select set_config('fixture.occupancy_native_revision',(select updated_at::text from public.vehicles where id='native-A1'),true);
update public.vehicles set registration='P12346',updated_at=clock_timestamp() where id='native-A1';
set local role authenticated;
do $$begin
 begin perform app_private.tuktuk_own_fleet_acquire_occupancy_v1(current_setting('fixture.preselection')::uuid,1,gen_random_uuid(),true);raise exception 'stale native identity acquired';exception when serialization_failure then null;end;
end $$;
reset role;
update public.vehicles set registration='P-12345',updated_at=current_setting('fixture.occupancy_native_revision')::timestamptz where id='native-A1';
insert into public.project_members values(current_setting('fixture.p')::uuid,'00000000-0000-0000-0000-000000000206','admin');
set local role authenticated;
do $$begin
 begin perform app_private.tuktuk_own_fleet_acquire_occupancy_v1(current_setting('fixture.preselection')::uuid,1,gen_random_uuid(),true);raise exception 'stale chosen roster acquired';exception when serialization_failure then null;end;
end $$;
reset role;
delete from public.project_members where user_id='00000000-0000-0000-0000-000000000206';
set local role authenticated;
do $$declare k uuid:=gen_random_uuid();v uuid;begin
 v:=app_private.tuktuk_own_fleet_acquire_occupancy_v1(current_setting('fixture.preselection')::uuid,1,k,true);
 if app_private.tuktuk_own_fleet_acquire_occupancy_v1(current_setting('fixture.preselection')::uuid,1,k,true)<>v then raise exception 'idempotency';end if;
 begin perform app_private.tuktuk_own_fleet_acquire_occupancy_v1(current_setting('fixture.preselection')::uuid,1,gen_random_uuid(),true);raise exception 'second start key';exception when invalid_parameter_value then null;end;
end $$;
reset role;
-- Exact native vehicle, same driver, and a second native alias for its plate
-- must all be denied; unrelated native work and native finish remain possible.
do $$declare p uuid:=current_setting('fixture.p')::uuid;begin
 begin insert into public.job_assignments(project_id,driver_user_id,vehicle_id) values(p,'00000000-0000-0000-0000-000000000205','native-A1');raise exception 'native vehicle conflict';exception when insufficient_privilege then null;end;
 begin insert into public.job_assignments(project_id,driver_user_id,vehicle_id) values(p,'00000000-0000-0000-0000-000000000204','native-other');raise exception 'native driver conflict';exception when insufficient_privilege then null;end;
 begin insert into app_private.tuktuk_company_route_occupancies_v3(project_id,driver_id,vehicle_id) values(p,'00000000-0000-0000-0000-000000000205','native-A1');raise exception 'commercial vehicle conflict';exception when insufficient_privilege then null;end;
 begin insert into public.vehicles(project_id,id,owner_user_id,registration) values(p,'native-alias','00000000-0000-0000-0000-000000000205','p 12345');raise exception 'native alias during own custody';exception when insufficient_privilege then null;end;
 begin update public.vehicles set registration='P12346' where id='native-A1';raise exception 'registration change during own custody';exception when insufficient_privilege then null;end;
 begin delete from public.vehicles where id='native-A1';raise exception 'native deletion during own custody';exception when insufficient_privilege then null;end;
 insert into public.job_assignments(project_id,driver_user_id,vehicle_id) values(p,'00000000-0000-0000-0000-000000000205','native-other');
 update public.job_assignments set completed_at=clock_timestamp() where vehicle_id='native-other';
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000206',true);
set local role authenticated;
select app_private.tuktuk_own_fleet_acquire_occupancy_v1(current_setting('fixture.preselection')::uuid,2,gen_random_uuid(),true);
reset role;
do $$declare p uuid:=current_setting('fixture.p')::uuid;begin
 if (select count(*) from app_private.tuktuk_own_fleet_active_occupancies_v1 where released_at is null)<>2 then raise exception 'two own vehicles not independent';end if;
 if not exists(select 1 from app_private.tuktuk_own_fleet_active_occupancies_v1 where registration_key='C67890' and native_vehicle_id is null) then raise exception 'independent identity guessed';end if;
 begin insert into public.vehicles(project_id,id,owner_user_id,registration) values(p,'native-new','00000000-0000-0000-0000-000000000205','C67890');raise exception 'new native alias while own vehicle occupied';exception when insufficient_privilege then null;end;
 update app_private.tuktuk_own_fleet_execution_policy_v1 set enabled=false where project_id=p;
 begin insert into public.job_assignments(project_id,driver_user_id,vehicle_id) values(p,'00000000-0000-0000-0000-000000000206','native-other');raise exception 'disable skipped active custody';exception when insufficient_privilege then null;end;
 begin delete from app_private.tuktuk_own_fleet_active_occupancies_v1;raise exception 'deleted custody';exception when object_not_in_prerequisite_state then null;end;
 -- Fixture-only release; no release RPC is provided in the candidate.
 update app_private.tuktuk_own_fleet_active_occupancies_v1 set released_at=clock_timestamp();
 insert into public.job_assignments(project_id,driver_user_id,vehicle_id) values(p,'00000000-0000-0000-0000-000000000205','native-A1');
 if exists(select 1 from public.tuktuk_company_memberships) or exists(select 1 from app_private.tuktuk_company_intakes_v3) then raise exception 'no dispatch expected';end if;
end $$;
rollback;
-- The following record exists in the disposable database for the two-session
-- race check; this is not an activation migration and is never deployed.
insert into app_private.tuktuk_own_fleet_execution_policy_v1(project_id,enabled) values(current_setting('fixture.p')::uuid,true);
\echo PASS own fleet occupancy: explicit assigned driver, native/commercial and registration conflicts, disabled/active guard, no release grant.
