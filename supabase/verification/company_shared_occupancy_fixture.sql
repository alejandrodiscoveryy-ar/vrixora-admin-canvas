\set ON_ERROR_STOP on
\ir ../../docs/security/tuktuk-company-shared-occupancy-candidate.sql
begin;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000801',true);
do $$begin
 if has_function_privilege('authenticated','app_private.tuktuk_company_acquire_active_occupancy_v3(uuid)','execute') then raise exception 'premature grant';end if;
 insert into public.job_assignments(id,project_id,job_id,driver_user_id,vehicle_id,accepted_at,billing_mode,commission_amount_snapshot) values('00000000-0000-0000-0000-000000000771','00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000781','00000000-0000-0000-0000-000000000801','fixture-other-vehicle',now(),'wallet_commission',100);
 begin perform app_private.tuktuk_company_acquire_active_occupancy_v3(current_setting('offer.v2.two')::uuid);raise exception 'ordinary active assignment failed to block company';exception when insufficient_privilege then null;end;
 update public.job_assignments set completed_at=now() where id='00000000-0000-0000-0000-000000000771';
 if app_private.tuktuk_company_acquire_active_occupancy_v3(current_setting('offer.v2.two')::uuid)<>current_setting('offer.v2.two')::uuid then raise exception 'occupancy missing';end if;
 if app_private.tuktuk_company_acquire_active_occupancy_v3(current_setting('offer.v2.two')::uuid)<>current_setting('offer.v2.two')::uuid then raise exception 'occupancy retry';end if;
 begin insert into public.job_assignments(id,project_id,job_id,driver_user_id,vehicle_id,accepted_at,billing_mode,commission_amount_snapshot) values('00000000-0000-0000-0000-000000000772','00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000782','00000000-0000-0000-0000-000000000801','fixture-other-vehicle',now(),'wallet_commission',100);raise exception 'ordinary same driver allowed';exception when insufficient_privilege then null;end;
 begin insert into public.job_assignments(id,project_id,job_id,driver_user_id,vehicle_id,accepted_at,billing_mode,commission_amount_snapshot) select '00000000-0000-0000-0000-000000000773','00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000783','00000000-0000-0000-0000-000000000802',vehicle_id,now(),'wallet_commission',100 from app_private.tuktuk_company_route_occupancies_v3 where offer_id=current_setting('offer.v2.two')::uuid;raise exception 'ordinary same vehicle allowed';exception when insufficient_privilege then null;end;
 update app_private.tuktuk_company_private_dispatch_policy_v2 set enabled=false;
 begin insert into public.job_assignments(id,project_id,job_id,driver_user_id,vehicle_id,accepted_at,billing_mode,commission_amount_snapshot) values('00000000-0000-0000-0000-000000000774','00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000784','00000000-0000-0000-0000-000000000801','fixture-other-vehicle',now(),'wallet_commission',100);raise exception 'disable released custody unexpectedly';exception when insufficient_privilege then null;end;
 -- Only fixture operator simulates approved release; no production release RPC.
 update app_private.tuktuk_company_route_occupancies_v3 set released_at=clock_timestamp() where offer_id=current_setting('offer.v2.two')::uuid;
 insert into public.job_assignments(id,project_id,job_id,driver_user_id,vehicle_id,accepted_at,billing_mode,commission_amount_snapshot) values('00000000-0000-0000-0000-000000000774','00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000784','00000000-0000-0000-0000-000000000801','fixture-other-vehicle',now(),'wallet_commission',100);
 if exists(select 1 from public.jobs) or exists(select 1 from public.commission_reservations) or (select sum(real_delta) from public.wallet_transactions)<>2000 then raise exception 'financial effects';end if;
end $$;
rollback;
\echo PASS: candidate shared vehicle/driver occupancy mutually excludes ordinary assignment, including after new offers disabled; ordinary finish and release modeled without wallet mutations.
