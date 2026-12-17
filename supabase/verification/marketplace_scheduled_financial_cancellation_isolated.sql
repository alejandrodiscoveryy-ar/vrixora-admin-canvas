do $$
declare pid uuid:='10000000-0000-0000-0000-000000000001';
  driver uuid:=gen_random_uuid(); cid uuid:=gen_random_uuid(); fake_sess uuid:=gen_random_uuid();
  k uuid; rid uuid; proof uuid; target uuid; ordinary uuid; out jsonb;
  pickup timestamptz:=now()+interval '4 hours'; total_held numeric; available numeric;
  fee numeric; rejected boolean; mode text; cancellation_time timestamptz; state text; care public.marketplace_admin_care_jobs%rowtype;
begin
 perform pg_temp.add_driver(driver,'synthetic-cancel');
 update public.driver_vehicle_assignments set accepting_jobs=true where vehicle_id='synthetic-cancel';
 perform pg_temp.confirm_topup(driver,2000);
 perform set_config('request.jwt.claim.sub',driver::text,true);
 perform set_config('test.customer_id',cid::text,true);
 ordinary:=pg_temp.publish_real(1000,false);
 perform public.accept_job(ordinary,'synthetic-cancel',gen_random_uuid());
 update public.jobs set status='in_progress' where id=ordinary;
 perform pg_temp.check_true(not (select is_available from public.driver_vehicle_assignments where vehicle_id='synthetic-cancel'),'ordinary job already owns vehicle');
 for mode in select unnest(array['driver','customer','admin']) loop
   rid:=gen_random_uuid(); proof:=gen_random_uuid(); k:=gen_random_uuid();
   insert into app_private.marketplace_scheduled_assignments(
    id,project_id,customer_id,driver_id,status,price_cup,pickup_at,origin_text,origin_lat,origin_lng,
    destination_text,destination_lat,destination_lng,vehicle_code
   ) values(rid,pid,cid,driver,'pending',3500,pickup,'A',23.1,-82.3,'B',23.2,-82.4,'tricycle');
   insert into app_private.marketplace_scheduled_route_proofs values(proof,pid,rid,5800,1200,23.1,-82.3,23.2,-82.4);
   insert into app_private.marketplace_scheduled_customer_confirmations values(pid,rid,3500,pickup,'phone');
   out:=public.driver_confirm_marketplace_scheduled_commercial(rid,'synthetic-cancel',gen_random_uuid());
   target:=(out->>'job_id')::uuid;
   perform pg_temp.check_true((select count(*)=1 from public.marketplace_admin_care_jobs
     where project_id=pid and job_id=target and customer_id=cid and actor_user_id='90000000-0000-0000-0000-000000000001'
       and idempotency_key=rid and payload_hash ~ '^[0-9a-f]{64}$'),'real adapter records exact trusted Care provenance');
   perform pg_temp.check_true((select published_at is null from public.jobs where id=target),'not published to fleet');
   select amount into strict fee from public.commission_reservations where job_id=target and status='open';
   total_held:=app_private.marketplace_wallet_reserved_balance(pid,driver);
   available:=app_private.marketplace_wallet_total_balance(pid,driver);
   if mode='admin' then
     perform set_config('request.jwt.claim.sub','90000000-0000-0000-0000-000000000001',true);
     delete from public.marketplace_admin_care_jobs where project_id=pid and job_id=target returning * into strict care;
     rejected:=false;
     begin perform public.admin_cancel_assisted_marketplace_job(pid,target,'accepted','synthetic cancellation',k);
       exception when insufficient_privilege then rejected:=sqlerrm='CARE_ONLY_ASSISTED_JOBS'; end;
     perform pg_temp.check_true(rejected and app_private.marketplace_wallet_reserved_balance(pid,driver)=total_held,'unbridged Admin stays blocked, original hold safe');
     insert into public.marketplace_admin_care_jobs select (care).*;
   end if;
   if mode='driver' then
     perform public.cancel_my_marketplace_job(target,'synthetic cancellation',k);
   elsif mode='customer' then
     perform public.cancel_marketplace_customer_job(fake_sess,'synthetic-session',target,'synthetic cancellation',k);
   else
     perform set_config('request.jwt.claim.sub','90000000-0000-0000-0000-000000000001',true);
     perform public.admin_cancel_assisted_marketplace_job(pid,target,'accepted','synthetic cancellation',k);
   end if;
   state:=case when mode='driver' then 'cancelled_by_driver' else 'cancelled_by_customer' end;
   select released_at into strict cancellation_time from public.commission_reservations where job_id=target and status='released';
   perform pg_temp.check_true((select status from public.jobs where id=target)=state,'canonical cancels');
   perform pg_temp.check_true((select status from app_private.marketplace_scheduled_assignments where id=rid)='cancelled','sync cancels linked private row');
   perform pg_temp.check_true(cancellation_time is not null and app_private.marketplace_wallet_reserved_balance(pid,driver)=total_held-fee,'exact hold released');
   perform pg_temp.check_true(app_private.marketplace_wallet_total_balance(pid,driver)=available,'cancel creates no wallet debit or credit');
   perform pg_temp.check_true(not (select is_available from public.driver_vehicle_assignments where vehicle_id='synthetic-cancel'),'ordinary active vehicle remains unavailable');
   perform pg_temp.check_true((select status from public.jobs where id=ordinary)='in_progress','ordinary trip unchanged');
   if mode='driver' then
     perform public.cancel_my_marketplace_job(target,'synthetic cancellation',k);
   elsif mode='customer' then
     perform public.cancel_marketplace_customer_job(fake_sess,'synthetic-session',target,'synthetic cancellation',k);
   else
     perform set_config('request.jwt.claim.sub','90000000-0000-0000-0000-000000000001',true);
     perform public.admin_cancel_assisted_marketplace_job(pid,target,'accepted','synthetic cancellation',k);
   end if;
   perform pg_temp.check_true((select released_at from public.commission_reservations where job_id=target)=cancellation_time
     and app_private.marketplace_wallet_reserved_balance(pid,driver)=total_held-fee
     and (select count(*) from public.job_events where job_id=target and operation_idempotency_key=k)=1,'replay releases once');
 end loop;
 perform set_config('request.jwt.claim.sub',driver::text,true);
 perform pg_temp.finish_driver(ordinary,driver);
 perform pg_temp.check_true((select status from public.jobs where id=ordinary)='settled' and
  (select is_available from public.driver_vehicle_assignments where vehicle_id='synthetic-cancel'),'ordinary job finishes normally');
 raise notice 'driver/customer/Admin exact canonical cancellation and ordinary availability cases passed';
end
$$;
do $$
declare p uuid:='10000000-0000-0000-0000-000000000001'; driver uuid:=gen_random_uuid(); cid uuid:=gen_random_uuid();
 r uuid; proof uuid; j uuid; k uuid; scheduled_at timestamptz:=now()+interval '2 hours';
 i integer;
begin
 perform pg_temp.add_driver(driver,'synthetic-credit-cancel');
 perform set_config('request.jwt.claim.sub',driver::text,true);
 for i in 1..2 loop
   r:=gen_random_uuid(); proof:=gen_random_uuid(); k:=gen_random_uuid();
   insert into app_private.marketplace_scheduled_assignments(
    id,project_id,customer_id,driver_id,status,price_cup,pickup_at,origin_text,origin_lat,origin_lng,
    destination_text,destination_lat,destination_lng,vehicle_code
   ) values(r,p,cid,driver,'pending',2000,scheduled_at,'A',23.1,-82.3,'B',23.2,-82.4,'tricycle');
   insert into app_private.marketplace_scheduled_route_proofs values(proof,p,r,5800,1200,23.1,-82.3,23.2,-82.4);
   insert into app_private.marketplace_scheduled_customer_confirmations values(p,r,2000,scheduled_at,'phone');
   j:= (public.driver_confirm_marketplace_scheduled_commercial(r,'synthetic-credit-cancel',gen_random_uuid())->>'job_id')::uuid;
   perform pg_temp.check_true(exists(select 1 from public.commission_reservations where job_id=j and status='open'
      and credit_reserved_amount=300 and real_reserved_amount=0 and promotional_reserved_amount=0),'actual first-trip credit held and remains reusable after cancellation');
   perform public.cancel_my_marketplace_job(j,'synthetic credit cancellation',k);
   perform public.cancel_my_marketplace_job(j,'synthetic credit cancellation',k);
   perform pg_temp.check_true(app_private.wallet_debt(p,driver)=0 and app_private.marketplace_wallet_reserved_balance(p,driver)=0
     and exists(select 1 from public.commission_reservations where job_id=j and status='released')
     and (select count(*) from public.job_events where job_id=j and operation_idempotency_key=k)=1,
     'actual initial credit release and replay do not create debt');
 end loop;
 raise notice 'canonical private scheduled credit release and reuse passed';
end $$;