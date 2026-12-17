-- Candidate only: apply in the disposable integration environment.
-- There is intentionally no requested -> published transition or radar call.
begin;
create function app_private.marketplace_scheduled_canonical_accept_v1(
  p_reservation_id uuid,p_vehicle_id text,p_proof_id uuid,p_key uuid
) returns uuid language plpgsql security definer set search_path='' as $fn$
declare
  actor uuid:=auth.uid();
  a app_private.marketplace_scheduled_assignments%rowtype;
  r app_private.marketplace_scheduled_route_proofs%rowtype;
  c app_private.marketplace_scheduled_customer_confirmations%rowtype;
  fee numeric; sr uuid; jid uuid; accepted public.jobs%rowtype;
begin
  select * into a from app_private.marketplace_scheduled_assignments
    where id=p_reservation_id and driver_id=actor for update;
  if actor is null or not found or a.status<>'pending' or a.pickup_at<=clock_timestamp()
     or p_key is null or not app_private.marketplace_scheduled_assignments_enabled(a.project_id)
     or not exists(select 1 from app_private.marketplace_scheduled_commercial_policy p
                    where p.project_id=a.project_id and p.enabled) then
    raise exception 'SCHEDULED_COMMERCIAL_DISABLED' using errcode='42501';
  end if;
  select * into r from app_private.marketplace_scheduled_route_proofs p
    where p.project_id=a.project_id and p.reservation_id=a.id and p.id=p_proof_id;
  if not found or row(r.origin_lat,r.origin_lng,r.destination_lat,r.destination_lng)
    is distinct from row(a.origin_lat,a.origin_lng,a.destination_lat,a.destination_lng) then
    raise exception 'SCHEDULED_ROUTE_PROOF_REQUIRED' using errcode='42501';
  end if;
  select * into c from app_private.marketplace_scheduled_customer_confirmations q
    where q.project_id=a.project_id and q.reservation_id=a.id
      and q.price_cup=a.price_cup and q.pickup_at=a.pickup_at;
  if not found then raise exception 'SCHEDULED_CUSTOMER_CONFIRMATION_REQUIRED' using errcode='42501'; end if;
  select f.commission_rate into fee from public.project_marketplace_financial_settings f
    where f.project_id=a.project_id for share;
  if fee is null or fee<=0 or fee>1 then
    raise exception 'SCHEDULED_WALLET_POLICY_CHANGED' using errcode='40001';
  end if;

  insert into public.service_requests(
    project_id,customer_id,service_code,origin_text,destination_text,scheduled_for,
    passenger_count,vehicle_category_code,notes,details
  ) values(
    a.project_id,a.customer_id,'passenger',a.origin_text,a.destination_text,a.pickup_at,
    1,a.vehicle_code,a.notes,jsonb_build_object(
      'estimated_distance_km',r.distance_m::numeric/1000,
      'distance_source','provider',
      'route_duration_seconds',r.duration_seconds,
      'route_origin',jsonb_build_object('lat',r.origin_lat,'lon',r.origin_lng),
      'route_destination',jsonb_build_object('lat',r.destination_lat,'lon',r.destination_lng),
      'booking_channel','admin_customer_care_scheduled',
      'contact_preference',c.channel
    )
  ) returning id into sr;
  insert into public.jobs(
    project_id,service_request_id,service_code,status,recommended_price,final_price,
    currency,pricing_version,commission_rate_snapshot,pricing_vehicle_category_code
  ) values(
    a.project_id,sr,'passenger','requested',a.price_cup,a.price_cup,
    'CUP','admin_agreed_scheduled_v1',fee,a.vehicle_code
  ) returning id into jid;

  insert into app_private.marketplace_scheduled_commercial_links(
    assignment_id,project_id,job_id,driver_id,vehicle_id,route_proof_id,idempotency_key
  ) values(a.id,a.project_id,jid,actor,p_vehicle_id,r.id,p_key);
  -- Keep the canonical Admin cancellation permission boundary. Provenance
  -- comes only from this locked operator-created reservation, never the driver.
  insert into public.marketplace_admin_care_jobs(
    project_id,customer_id,job_id,actor_user_id,idempotency_key,payload_hash
  ) values(
    a.project_id,a.customer_id,jid,a.actor_user_id,a.id,
    pg_catalog.encode(extensions.digest(pg_catalog.convert_to(
      pg_catalog.jsonb_build_object(
        'kind','private_scheduled_assignment_v1','assignment_id',a.id,
        'project_id',a.project_id,'customer_id',a.customer_id,
        'recorded_by',a.actor_user_id,'route_proof_id',r.id,
        'pickup_at',a.pickup_at,'price_cup',a.price_cup
      )::text,'UTF8'
    ),'sha256'),'hex')
  );
  perform app_private.capture_marketplace_scheduled_wallet_snapshot(jid);
  -- Real rate/credit/discount decisions still belong to the shared acceptance
  -- core. This administrative booking carries no invented partner attribution.
  accepted:=app_private.accept_marketplace_job_core_v_schedule(jid,p_vehicle_id,p_key,a.id);
  if accepted.id is distinct from jid or accepted.status is distinct from 'accepted' then
    raise exception 'SCHEDULED_COMMERCIAL_ADAPTER_POSTCONDITION';
  end if;
  return jid;
end
$fn$;
revoke all on function app_private.marketplace_scheduled_canonical_accept_v1(uuid,text,uuid,uuid)
  from public,anon,authenticated,service_role;
commit;
