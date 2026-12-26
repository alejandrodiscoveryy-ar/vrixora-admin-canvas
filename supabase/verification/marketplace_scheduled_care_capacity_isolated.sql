-- Canonical acceptance/payment fixture, not the immediate-care pricing mock.
begin;
do $test$
declare pid uuid:='10000000-0000-0000-0000-000000000001';
 drv uuid:=gen_random_uuid(); jid uuid; denied boolean:=false; wallet_before numeric;
begin
 perform pg_temp.add_driver(drv,'synthetic-care-capacity');
 update public.driver_vehicle_assignments set accepting_jobs=true where project_id=pid and driver_user_id=drv;
 perform pg_temp.confirm_topup(drv,3000);
 perform set_config('request.jwt.claim.sub',drv::text,true);
 jid:=pg_temp.publish_real(1975,false);
 update public.service_requests set passenger_count=4 where project_id=pid and id=(select service_request_id from public.jobs where id=jid);
 update public.vehicles set passenger_capacity=3 where project_id=pid and id='synthetic-care-capacity';
 wallet_before:=app_private.marketplace_wallet_total_balance(pid,drv);
 begin
  perform public.accept_job(jid,'synthetic-care-capacity',gen_random_uuid());
 exception when others then denied:=sqlerrm='VEHICLE_INCOMPATIBLE_WITH_SERVICE_REQUEST';
  if not denied then raise;end if;
 end;
 if not denied or (select status from public.jobs where id=jid)<>'published'
  or exists(select 1 from public.commission_reservations where job_id=jid)
  or app_private.marketplace_wallet_total_balance(pid,drv)<>wallet_before
 then raise exception 'canonical insufficient passenger capacity was not safely denied';end if;
 update public.vehicles set passenger_capacity=4 where project_id=pid and id='synthetic-care-capacity';
 perform public.accept_job(jid,'synthetic-care-capacity',gen_random_uuid());
 if (select status from public.jobs where id=jid)<>'accepted'
  or (select count(*) from public.commission_reservations where job_id=jid and status='open')<>1
  or app_private.marketplace_wallet_total_balance(pid,drv)<>wallet_before
 then raise exception 'canonical adequate capacity or reserve-only behavior changed';end if;
 raise notice 'canonical accept_job: 3 seats denied for 4 passengers; 4 seats accepts, reserve only';
end $test$;
rollback;
