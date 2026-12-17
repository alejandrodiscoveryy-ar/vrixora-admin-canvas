do $$
declare pid uuid:='10000000-0000-0000-0000-000000000001';
  d uuid:='20000000-0000-0000-0000-000000000020';
  other_driver uuid:='20000000-0000-0000-0000-000000000019';
  rid uuid:=gen_random_uuid(); c uuid:=gen_random_uuid(); proof uuid:=gen_random_uuid(); k uuid:=gen_random_uuid();
  pickup timestamptz:=clock_timestamp()+interval '3 hours';
  jid uuid; outcome jsonb; rejected boolean; listed integer; fee numeric;
begin
  insert into public.driver_profiles(project_id,user_id,status,activated_at) values(pid,d,'active',now());
  insert into public.vehicles(project_id,id,marketplace_status,category_code,passenger_capacity)
    values(pid,'synthetic-full-bridge','active','tricycle',4);
  insert into public.driver_vehicle_assignments(project_id,driver_user_id,vehicle_id,is_active,is_available,accepting_jobs)
    values(pid,d,'synthetic-full-bridge',true,true,true);
  insert into public.vehicle_services values(pid,'synthetic-full-bridge','passenger',true);
  insert into public.wallets(project_id,user_id,currency) values(pid,d,'CUP');
  perform pg_temp.confirm_topup(d,1000);
  insert into app_private.marketplace_scheduled_assignments(
    id,project_id,customer_id,driver_id,status,price_cup,pickup_at,origin_text,origin_lat,origin_lng,
    destination_text,destination_lat,destination_lng,vehicle_code
  ) values(rid,pid,c,d,'pending',3500,pickup,'A',23.1,-82.3,'B',23.2,-82.4,'tricycle');
  select count(*)::int into listed from public.jobs where project_id=pid;
  perform set_config('request.jwt.claim.sub',other_driver::text,true);
  rejected:=false;
  begin perform public.driver_confirm_marketplace_scheduled_commercial(rid,'synthetic-full-bridge',k);
    exception when no_data_found then rejected:=true; end;
  perform pg_temp.check_true(rejected,'another driver cannot confirm');
  perform set_config('request.jwt.claim.sub',d::text,true);
  rejected:=false;
  begin perform public.driver_confirm_marketplace_scheduled_commercial(rid,'synthetic-full-bridge',k);
    exception when insufficient_privilege then rejected:=true; end;
  perform pg_temp.check_true(rejected,'without route proof it cannot create a real job');
  insert into app_private.marketplace_scheduled_route_proofs values(proof,pid,rid,5800,1200,23.1,-82.3,23.2,-82.4);
  rejected:=false;
  begin perform public.driver_confirm_marketplace_scheduled_commercial(rid,'synthetic-full-bridge',k);
    exception when insufficient_privilege then rejected:=true; end;
  perform pg_temp.check_true(rejected and (select count(*) from public.jobs where project_id=pid)=listed,
    'without the client agreement the transaction creates nothing');
  insert into app_private.marketplace_scheduled_customer_confirmations values(pid,rid,3500,pickup,'whatsapp');
  outcome:=public.driver_confirm_marketplace_scheduled_commercial(rid,'synthetic-full-bridge',k);
  jid:=(outcome->>'job_id')::uuid;
  perform pg_temp.check_true(outcome->>'status'='accepted' and jid is not null,'confirmation returns the real job');
  perform pg_temp.check_true((select count(*) from public.jobs where project_id=pid)=listed+1,'exactly one canonical job created');
  perform pg_temp.check_true(exists(select 1 from public.jobs j join public.service_requests s on j.service_request_id=s.id
    where j.id=jid and j.status='accepted' and j.final_price=3500 and j.published_at is null
      and j.assigned_driver_user_id=d and s.customer_id=c and s.scheduled_for=pickup),'correct customer, fare and time, no publication');
  select commission_rate*3500 into fee from public.project_marketplace_financial_settings where project_id=pid;
  perform pg_temp.check_true(exists(select 1 from public.commission_reservations where job_id=jid and amount=fee),
    'real wallet commission reservation matches the agreed fare');
  outcome:=public.driver_confirm_marketplace_scheduled_commercial(rid,'synthetic-full-bridge',k);
  perform pg_temp.check_true((outcome->>'repeated')::boolean and (outcome->>'job_id')::uuid=jid
    and (select count(*) from public.commission_reservations where job_id=jid)=1,'no duplicate trip or charge');
  perform pg_temp.check_true((select is_available from public.driver_vehicle_assignments where vehicle_id='synthetic-full-bridge'),
    'driver stays available ahead of the trip');
  perform pg_temp.check_true((select count(*)=1 from public.marketplace_admin_care_jobs x
    where x.project_id=pid and x.job_id=jid and x.customer_id=c and x.idempotency_key=rid
      and x.actor_user_id='90000000-0000-0000-0000-000000000001'::uuid
      and x.payload_hash ~ '^[0-9a-f]{64}$'),'trusted Care provenance is atomic and unique after acceptance replay');
  raise notice '9 private real-job integration scenarios passed with canonical wallet';
end
$$;
