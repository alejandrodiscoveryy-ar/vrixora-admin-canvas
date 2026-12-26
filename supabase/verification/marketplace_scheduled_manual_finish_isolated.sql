-- Invoked by the canonical disposable wallet fixture after the guarded migration.
do $test$
declare
 pid uuid:='10000000-0000-0000-0000-000000000001';
 drv uuid:=gen_random_uuid(); outsider uuid:=gen_random_uuid(); cid uuid:=gen_random_uuid();
 rid uuid; proof uuid; jid uuid; ordinary uuid; replay uuid; result jsonb;
 pickup timestamptz:=clock_timestamp()+interval '4 hours';
 past timestamptz; balance numeric; commission numeric; current_status text;
 denied boolean; recovery_reason text:='private_scheduled_driver_attested_completion';
begin
 perform pg_temp.check_true(
   not has_function_privilege('anon','public.driver_finish_private_scheduled_job_with_rating(uuid,smallint,text,uuid,boolean)','execute')
   and not has_function_privilege('authenticated','app_private.marketplace_private_scheduled_finish_at(uuid,uuid)','execute'),
   'only the authenticated wrappers expose recovery');
 perform pg_temp.add_driver(drv,'synthetic-private-finish');
 perform pg_temp.add_driver(outsider,'synthetic-private-outsider');
 update public.driver_vehicle_assignments set accepting_jobs=true where vehicle_id='synthetic-private-finish';
 perform pg_temp.confirm_topup(drv,3000);
 perform set_config('request.jwt.claim.sub',drv::text,true);
 for current_status in select unnest(array['accepted','en_route']) loop
   rid:=gen_random_uuid(); proof:=gen_random_uuid(); replay:=gen_random_uuid();
   insert into app_private.marketplace_scheduled_assignments(
     id,project_id,customer_id,driver_id,status,price_cup,pickup_at,origin_text,origin_lat,origin_lng,
     destination_text,destination_lat,destination_lng,vehicle_code,duration_minutes
   ) values(rid,pid,cid,drv,'pending',3500,pickup,'A',23.1,-82.3,'B',23.2,-82.4,'tricycle',30);
   insert into app_private.marketplace_scheduled_route_proofs values(proof,pid,rid,5800,1200,23.1,-82.3,23.2,-82.4);
   insert into app_private.marketplace_scheduled_customer_confirmations values(pid,rid,3500,pickup,'phone');
   result:=public.driver_confirm_marketplace_scheduled_commercial(rid,'synthetic-private-finish',gen_random_uuid());
   jid:=(result->>'job_id')::uuid;
   perform pg_temp.check_true(
     public.driver_marketplace_scheduled_manual_finish_policy(jid)->>'allowed'='false'
     and (public.driver_marketplace_scheduled_manual_finish_policy(jid)->>'eligible_at')::timestamptz=pickup+interval '30 minutes',
     'future pickup remains blocked until planned duration ends');

   denied:=false;
   begin perform public.driver_finish_private_scheduled_job_with_rating(jid,5::smallint,null,replay,true);
   exception when invalid_parameter_value then denied:=sqlerrm='SCHEDULED_MANUAL_FINISH_NOT_READY'; end;
   perform pg_temp.check_true(denied and not exists(select 1 from public.marketplace_driver_customer_ratings where job_id=jid),
     'no early close or rating');

   past:=clock_timestamp()-interval '2 hours';
   update app_private.marketplace_scheduled_assignments set pickup_at=past,responded_at=past-interval '1 hour' where id=rid;
   update app_private.marketplace_scheduled_commercial_links set created_at=past-interval '1 hour' where job_id=jid;
   update public.service_requests set scheduled_for=past where project_id=pid
     and id=(select service_request_id from public.jobs where id=jid);
   if current_status='en_route' then
     update public.jobs set status='en_route' where id=jid;
   end if;
   perform pg_temp.check_true(public.driver_marketplace_scheduled_manual_finish_policy(jid)->>'allowed'='true',
     'elapsed real linked reservation available to owner');
   update public.service_requests set details=jsonb_set(details,'{booking_channel}','"admin_customer_care_open_scheduled"'::jsonb)
     where project_id=pid and id=(select service_request_id from public.jobs where id=jid);
   perform pg_temp.check_true(public.driver_marketplace_scheduled_manual_finish_policy(jid)='{}'::jsonb,
     'claimed open offers cannot use this explicitly private recovery');
   denied:=false;
   begin perform public.driver_finish_private_scheduled_job_with_rating(jid,5::smallint,null,replay,true);
   exception when invalid_parameter_value then denied:=sqlerrm='SCHEDULED_MANUAL_FINISH_NOT_READY'; end;
   perform pg_temp.check_true(denied,'open booking cannot be closed by the private-specific RPC');
   update public.service_requests set details=jsonb_set(details,'{booking_channel}','"admin_customer_care_scheduled"'::jsonb)
     where project_id=pid and id=(select service_request_id from public.jobs where id=jid);

   denied:=false;
   begin perform public.driver_finish_private_scheduled_job_with_rating(jid,5::smallint,null,replay,false);
   exception when invalid_parameter_value then denied:=sqlerrm='SCHEDULED_MANUAL_FINISH_CONFIRMATION_REQUIRED'; end;
   perform pg_temp.check_true(denied,'explicit driver attestation required');

   perform set_config('request.jwt.claim.sub',outsider::text,true);
   perform pg_temp.check_true(public.driver_marketplace_scheduled_manual_finish_policy(jid)='{}'::jsonb,
     'not visible to another authenticated driver');
   denied:=false;
   begin perform public.driver_finish_private_scheduled_job_with_rating(jid,5::smallint,null,replay,true);
   exception when insufficient_privilege then denied:=sqlerrm='ACCESS_DENIED'; end;
   perform pg_temp.check_true(denied,'cannot settle another driver reservation');
   perform set_config('request.jwt.claim.sub',drv::text,true);

   select amount into strict commission from public.commission_reservations where job_id=jid and status='open';
   balance:=app_private.marketplace_wallet_total_balance(pid,drv);
   result:=public.driver_finish_private_scheduled_job_with_rating(jid,5::smallint,'Synthetic',replay,true);
   perform pg_temp.check_true(result->>'status'='settled' and (result->>'repeated')::boolean is false
     and (select count(*) from public.marketplace_driver_customer_ratings where job_id=jid and driver_user_id=drv and stars=5)=1
     and (select count(*) from public.job_events where job_id=jid and actor_kind='driver' and actor_user_id=drv
       and action='finish_service' and reason=recovery_reason and from_status=current_status)=1
     and not exists(select 1 from public.job_events where job_id=jid and action in ('mark_pickup','start_service','start_en_route'))
     and (select count(*) from public.commission_reservations where job_id=jid and status='consumed')=1
     and app_private.marketplace_wallet_total_balance(pid,drv)=balance-commission,
     'canonical single settlement, rating, commission and honest recovery event');

   result:=public.driver_finish_private_scheduled_job_with_rating(jid,5::smallint,'Synthetic',replay,true);
   perform pg_temp.check_true((result->>'repeated')::boolean and app_private.marketplace_wallet_total_balance(pid,drv)=balance-commission,
     'same request replays without additional debit');
   denied:=false;
   begin perform public.driver_finish_private_scheduled_job_with_rating(jid,4::smallint,'Changed',replay,true);
   exception when invalid_parameter_value then denied:=sqlerrm='SCHEDULED_MANUAL_FINISH_ALREADY_SETTLED'; end;
   perform pg_temp.check_true(denied,'an altered replay cannot revise the rating or close again');
 end loop;

 ordinary:=pg_temp.publish_real(1000,false);
 perform public.accept_job(ordinary,'synthetic-private-finish',gen_random_uuid());
 denied:=false;
 begin perform public.driver_finish_private_scheduled_job_with_rating(ordinary,5::smallint,null,gen_random_uuid(),true);
 exception when invalid_parameter_value then denied:=sqlerrm='SCHEDULED_MANUAL_FINISH_NOT_READY'; end;
 perform pg_temp.check_true(denied and (select status from public.jobs where id=ordinary)='accepted',
   'ordinary job cannot use recovery and remains assigned');
 update public.jobs set status='in_progress' where id=ordinary;
 perform pg_temp.finish_driver(ordinary,drv);
 perform pg_temp.check_true((select status from public.jobs where id=ordinary)='settled','normal settlement unchanged');
 raise notice 'private manual finish: accepted/en-route, time, attestations, privacy, exact wallet and replay verified';
end
$test$;
