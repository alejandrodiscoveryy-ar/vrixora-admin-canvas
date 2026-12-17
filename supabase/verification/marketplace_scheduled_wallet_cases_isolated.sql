do $$
declare pid uuid:='10000000-0000-0000-0000-000000000001';
  d uuid:='20000000-0000-0000-0000-000000000019';
  sr uuid:=gen_random_uuid(); rid uuid:=gen_random_uuid(); c uuid:=gen_random_uuid();
  j uuid:=gen_random_uuid(); proof uuid:=gen_random_uuid(); k uuid:=gen_random_uuid();
  pickup timestamptz:=clock_timestamp()+interval '1 hour';
  happened boolean; paid numeric; result public.jobs%rowtype; expected numeric;
begin
  insert into app_private.marketplace_scheduled_commercial_policy values(pid,true);
  insert into public.driver_profiles(project_id,user_id,status,activated_at) values(pid,d,'active',now());
  insert into public.vehicles(project_id,id,marketplace_status,category_code,passenger_capacity)
    values(pid,'synthetic-scheduled','active','tricycle',4);
  insert into public.driver_vehicle_assignments(project_id,driver_user_id,vehicle_id,is_active,is_available,accepting_jobs)
    values(pid,d,'synthetic-scheduled',true,true,true);
  insert into public.vehicle_services values(pid,'synthetic-scheduled','passenger',true);
  insert into public.wallets(project_id,user_id,currency) values(pid,d,'CUP');
  perform pg_temp.confirm_topup(d,1000);
  perform set_config('request.jwt.claim.sub',d::text,true);
  select commission_rate*3500 into expected from public.project_marketplace_financial_settings
    where project_id=pid and commission_enabled;
  perform pg_temp.check_true(expected>0,'positive finance configuration');
  insert into public.service_requests(project_id,id,customer_id,origin_text,destination_text,scheduled_for,passenger_count,vehicle_category_code)
    values(pid,sr,c,'Synthetic start','Synthetic finish',pickup,1,'tricycle');
  insert into public.jobs(id,project_id,service_request_id,status,final_price,recommended_price,commission_rate_snapshot)
    values(j,pid,sr,'requested',3500,3500,expected/3500);
  insert into app_private.marketplace_scheduled_assignments(id,project_id,customer_id,driver_id,status,price_cup,pickup_at) values(rid,pid,c,d,'pending',3500,pickup);
  insert into app_private.marketplace_scheduled_route_proofs(id,project_id,reservation_id) values(proof,pid,rid);
  insert into app_private.marketplace_scheduled_commercial_links(assignment_id,project_id,job_id,driver_id,vehicle_id,idempotency_key,route_proof_id) values(rid,pid,j,d,'synthetic-scheduled',k,proof);

  happened:=false;
  begin
    perform app_private.capture_marketplace_scheduled_wallet_snapshot(j);
  exception when insufficient_privilege then happened:=true; end;
  perform pg_temp.check_true(happened,'no wallet snapshot before client confirms the exact price and time');

  happened:=false;
  begin
    perform app_private.accept_marketplace_job_core_v_schedule(j,'synthetic-scheduled',k,rid);
  exception when insufficient_privilege then happened:=true; end;
  perform pg_temp.check_true(happened,'commercial acceptance fails closed without frozen wallet policy');
  perform pg_temp.check_true((select status from public.jobs where id=j)='requested','no ghost job after failure');

  insert into app_private.marketplace_scheduled_customer_confirmations(project_id,reservation_id,price_cup,pickup_at) values(pid,rid,3500,pickup);
  perform pg_temp.check_true(app_private.capture_marketplace_scheduled_wallet_snapshot(j),'configured commission decision is frozen privately');
  result:=app_private.accept_marketplace_job_core_v_schedule(j,'synthetic-scheduled',k,rid);
  perform pg_temp.check_true(result.status='accepted','commercial reservation accepted');
  select amount into paid from public.commission_reservations where project_id=pid and job_id=j;
  perform pg_temp.check_true(paid=expected,'canonical motor reserved the commission on the agreed fare');
  perform pg_temp.check_true((select is_available from public.driver_vehicle_assignments where vehicle_id='synthetic-scheduled'),
    'future acceptance does not make driver busy');
  result:=app_private.accept_marketplace_job_core_v_schedule(j,'synthetic-scheduled',k,rid);
  perform pg_temp.check_true(result.status='accepted' and (select count(*) from public.commission_reservations where job_id=j)=1,
    'repeated acceptance reserves once');
  happened:=false;
  begin
    update public.jobs set status='en_route' where id=j;
  exception when SQLSTATE '22023' then happened:=true; end;
  perform pg_temp.check_true(happened,'no departure before scheduled time');
  update public.service_requests set scheduled_for=clock_timestamp()-interval '1 min' where id=sr;
  update public.jobs set status='en_route' where id=j;
  perform pg_temp.check_true(not (select is_available from public.driver_vehicle_assignments where vehicle_id='synthetic-scheduled'),
    'the same vehicle becomes busy at actual departure');
  raise notice '10 checks with the canonical synthetic wallet fixture passed';
end
$$;
