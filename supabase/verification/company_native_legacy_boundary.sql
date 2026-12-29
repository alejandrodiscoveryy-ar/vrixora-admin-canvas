\set ON_ERROR_STOP on
-- Same disposable connection AFTER wallet_credit_engine_fixture.sql.
-- The five specific wallet-adapter RPC definitions are byte-compared to the main
-- 20261114215438 migration by companion inventory script. Other helpers remain fixture stubs.
-- Synthetic only; never execute on Supabase. No actual payout or native activation.
do $$
declare
 pid uuid:='10000000-0000-0000-0000-000000000001';
 admin uuid:='90000000-0000-0000-0000-000000000001';
 driver uuid:='20000000-0000-0000-0000-000000000099';
 j uuid; before_balance numeric; prior_count integer;
begin
 perform pg_temp.add_driver(driver,'v-company-boundary-fixture');
 perform pg_temp.confirm_topup(driver,1000);
 before_balance:=app_private.marketplace_wallet_total_balance(pid,driver);
 select count(*) into prior_count from public.jobs;
 -- Negative demonstration: no native origin discriminator yet. If a B2B net-priced
 -- job were passed into ordinary acceptance, the old mode would collect a second fee.
 -- Deliberately roll the synthetic transaction back. This is a readiness blocker,
 -- not expected functioning for company mode.
 begin
   perform set_config('request.jwt.claim.sub',driver::text,true);
   j:=pg_temp.publish_real(1000,false);
   perform public.accept_job(j,'v-company-boundary-fixture',gen_random_uuid());
   if not exists(select 1 from public.job_assignments where job_id=j and billing_mode='wallet_commission' and commission_amount_snapshot=150)
     or not exists(select 1 from public.commission_reservations where job_id=j and amount=150 and status='open')
     then raise exception 'Native ordinary mode drift: review activation boundary';end if;
   raise exception 'rollback expected synthetic second-charge exposure' using errcode='P0002';
 exception when no_data_found then
   if sqlerrm<>'rollback expected synthetic second-charge exposure' then raise;end if;
 end;
 if (select count(*) from public.jobs)<>prior_count or app_private.marketplace_wallet_total_balance(pid,driver)<>before_balance then raise exception 'synthetic transaction not rolled back';end if;
 -- Second negative demonstration: fixture can represent proposed mode even though
 -- actual native job assignment constraints do not yet allow it. Both legacy
 -- finish and incident bodies explicitly reject it; no ratings/fee/payable side effects.
 begin
   j:=pg_temp.publish_real(1000,false);
   update public.jobs set status='in_progress',assigned_driver_user_id=driver,assigned_vehicle_id='v-company-boundary-fixture' where id=j;
   insert into public.job_assignments(project_id,job_id,driver_user_id,vehicle_id,billing_mode,commission_amount_snapshot,acceptance_idempotency_key)
   values(pid,j,driver,'v-company-boundary-fixture','company_net_paid',0,gen_random_uuid());
   insert into public.marketplace_driver_customer_ratings values(pid,j,driver);
   perform set_config('request.jwt.claim.sub',driver::text,true);
   begin
     perform app_private.finish_marketplace_job_core(j,'driver',driver,null,null,gen_random_uuid());
     raise exception 'legacy finish accepted company mode';
   exception when invalid_parameter_value then if sqlerrm<>'INVALID_BILLING_MODE' then raise;end if;end;
   if (select status from public.jobs where id=j)<>'in_progress'
      or exists(select 1 from public.commission_reservations where job_id=j)
      or exists(select 1 from public.wallet_transactions where source_id=j::text)
      then raise exception 'legacy finish mutated denied company mode';end if;
   update public.jobs set status='incident' where id=j;
   perform set_config('request.jwt.claim.sub',admin::text,true);
   begin
     perform public.admin_resolve_marketplace_incident(pid,j,'completed','Fixture no real incident',gen_random_uuid());
     raise exception 'legacy incident accepted company mode';
   exception when invalid_parameter_value then if sqlerrm<>'INVALID_BILLING_MODE' then raise;end if;end;
   if (select status from public.jobs where id=j)<>'incident' or exists(select 1 from public.marketplace_incident_resolutions where job_id=j)
      or exists(select 1 from public.wallet_transactions where source_id=j::text)
      then raise exception 'legacy incident mutated denied company mode';end if;
   raise exception 'rollback synthetic unsupported mode' using errcode='P0002';
 exception when no_data_found then if sqlerrm<>'rollback synthetic unsupported mode' then raise;end if;end;
 if (select count(*) from public.jobs)<>prior_count or app_private.marketplace_wallet_total_balance(pid,driver)<>before_balance then raise exception 'unsupported synthetic job not rolled back';end if;
 raise notice 'PASS: exact historical native wallet/finish/incident bodies show company_net_paid safely requires explicit new routing; ordinary acceptance would reserve again. No fixture job or new debit persisted.';
end $$;
