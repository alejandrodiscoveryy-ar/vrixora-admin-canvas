-- Phase B: shared functions and disabled private feature. MANUAL REVIEW ARTIFACT: not a Supabase migration.
-- Frozen from c7c5ccff90e091dc07f2d00223385516c05a8b32; no opt-in, dispatch, job creation or wallet action.
begin;
set local lock_timeout = '3s';
set local statement_timeout = '60s';
do $guard$
begin
 if to_regclass('app_private.marketplace_scheduled_assignments') is null or
    to_regclass('app_private.marketplace_scheduled_assignment_policy') is null then
   raise exception 'RELEASE_RUN_TRACKED_BASE_MIGRATION_FIRST';
 end if;
 if exists(select 1 from app_private.marketplace_scheduled_assignment_policy where enabled) then
   raise exception 'RELEASE_REQUIRES_DISABLED_BASE_GATE';
 end if;
end
$guard$;
do $guard$
declare fn record;
begin
 if to_regclass('app_private.marketplace_scheduled_commercial_links') is null or
    to_regclass('app_private.marketplace_scheduled_commercial_policy') is null then
   raise exception 'RELEASE_REQUIRES_PHASE_A';
 end if;
 if exists(select 1 from app_private.marketplace_scheduled_commercial_policy where enabled) then
   raise exception 'RELEASE_REQUIRES_DISABLED_COMMERCIAL_GATE';
 end if;
 for fn in select * from (values
  ('public.admin_cancel_assisted_marketplace_job(uuid,uuid,text,text,uuid)','64f5e487341a696f782f2fd6bae2ba7a'),
  ('public.cancel_marketplace_customer_job(uuid,text,uuid,text,uuid)','f1b73ec11fd0598f89f6673fdadb91aa'),
  ('app_private.marketplace_recover_cancelled_job(uuid,uuid,uuid,text,uuid)','e94d922352d33562510f56572a6129ab'),
  ('app_private.finish_marketplace_job_core(uuid,text,uuid,uuid,text,uuid)','f44bd5e8fe42a03c1a1fda9085f2fc66'),
  ('public.admin_resolve_marketplace_incident(uuid,uuid,text,text,uuid)','435c269a247c5451a9033fe5b095a7bb'),
  ('public.cancel_my_marketplace_job(uuid,text,uuid)','fa8701dbe0768f7e919af4cae7e7d499'),
  ('public.accept_job(uuid,text,uuid)','7073012ef947182179cea75842e28a48')
 ) f(signature, fp) loop
   if md5(pg_get_functiondef(to_regprocedure(fn.signature))) is distinct from fn.fp then
     raise exception 'RELEASE_SHARED_BASELINE_DRIFT: %', fn.signature;
   end if;
 end loop;
end
$guard$;

-- BEGIN SOURCE: docs/security/marketplace-scheduled-finance-core-candidate.sql
CREATE OR REPLACE FUNCTION app_private.accept_marketplace_job_core_v_schedule(target_job_id uuid, target_vehicle_id text, target_idempotency_key uuid, target_schedule_id uuid)
 RETURNS jobs
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  actor uuid:=auth.uid();
  pid uuid;
  j public.jobs%rowtype;
  e public.job_events%rowtype;
  a public.driver_vehicle_assignments%rowtype;
  t public.marketplace_work_trials%rowtype;
  trial_active boolean;
  force_test_commission boolean;
  commission_charge_enabled boolean;
  amount numeric(14,2);
  effective_rate numeric;
  reservation_id uuid;
  total numeric;
  reserved numeric;
  wallet_currency text;
  is_private_scheduled boolean:=false;
begin
  if actor is null then raise exception 'AUTHENTICATION_REQUIRED' using errcode='42501'; end if;
  if target_idempotency_key is null then raise exception 'IDEMPOTENCY_KEY_REQUIRED' using errcode='22023'; end if;

  select id into pid from public.projects where slug='tuktuk-control';
  select s.commission_enabled into commission_charge_enabled
    from public.project_marketplace_financial_settings s
    where s.project_id=pid for share;
  if commission_charge_enabled is null then raise exception 'MARKETPLACE_FINANCIAL_SETTINGS_NOT_FOUND'; end if;
  select * into j from public.jobs where project_id=pid and id=target_job_id for update;
  if not found then raise exception 'JOB_NOT_FOUND'; end if;
  if j.test_deleted_at is not null then raise exception 'JOB_NOT_AVAILABLE'; end if;
  if j.is_test and not app_private.marketplace_test_job_targets_driver(pid,j.id,actor) then raise exception 'JOB_NOT_AVAILABLE'; end if;
  if target_schedule_id is not null then
    select exists(
      select 1 from app_private.marketplace_scheduled_commercial_links l
      join app_private.marketplace_scheduled_assignments reservation on reservation.id=l.assignment_id
      join app_private.marketplace_scheduled_commercial_policy p on p.project_id=l.project_id and p.enabled
      join public.service_requests r on r.project_id=j.project_id and r.id=j.service_request_id
      where l.assignment_id=target_schedule_id and l.project_id=pid and l.job_id=j.id
        and reservation.project_id=pid and reservation.driver_id=actor and l.driver_id=actor and l.vehicle_id=target_vehicle_id
        and l.idempotency_key=target_idempotency_key
        and r.customer_id=reservation.customer_id and r.scheduled_for=reservation.pickup_at and reservation.status in ('pending','accepted')
        and j.final_price=reservation.price_cup and j.service_code='passenger' and not j.is_test
    ) into is_private_scheduled;
    if not is_private_scheduled then raise exception 'SCHEDULED_CANONICAL_LINK_REQUIRED' using errcode='42501'; end if;
  elsif exists(select 1 from app_private.marketplace_scheduled_commercial_links l
    where l.project_id=pid and l.job_id=j.id) then
    raise exception 'SCHEDULED_CANONICAL_LINK_REQUIRED' using errcode='42501';
  end if;

  select * into e
  from public.job_events
  where project_id=pid and operation_idempotency_key=target_idempotency_key;

  if found then
    if e.job_id=j.id and e.actor_user_id=actor and e.action='accept'
       and (
         (e.metadata->>'billing_mode'='trial_free'
          and exists(
            select 1 from public.job_assignments x
            where x.project_id=pid and x.job_id=j.id
              and x.driver_user_id=actor and x.vehicle_id=target_vehicle_id
              and x.acceptance_idempotency_key=target_idempotency_key
              and x.billing_mode='trial_free' and x.commission_amount_snapshot=0
          )
          and not exists(select 1 from public.commission_reservations r where r.project_id=pid and r.job_id=j.id))
         or
         (e.metadata->>'billing_mode'='platform_free'
          and exists(select 1 from public.job_assignments x
            where x.project_id=pid and x.job_id=j.id and x.driver_user_id=actor
              and x.vehicle_id=target_vehicle_id
              and x.acceptance_idempotency_key=target_idempotency_key
              and x.billing_mode='platform_free' and x.commission_amount_snapshot=0)
          and not exists(select 1 from public.commission_reservations r
            where r.project_id=pid and r.job_id=j.id))
         or
         (e.metadata->>'billing_mode'='wallet_commission'
          and exists(
            select 1
            from public.job_assignments x
            join public.commission_reservations r
              on r.project_id=x.project_id and r.job_id=x.job_id
             and r.user_id=actor and r.amount=x.commission_amount_snapshot
            where x.project_id=pid and x.job_id=j.id
              and x.driver_user_id=actor and x.vehicle_id=target_vehicle_id
              and x.acceptance_idempotency_key=target_idempotency_key
              and x.billing_mode='wallet_commission'
          ))
       )
    then return j; end if;
    raise exception 'IDEMPOTENCY_KEY_REUSED_WITH_DIFFERENT_OPERATION';
  end if;

  if (is_private_scheduled and (j.status<>'requested' or not exists(
       select 1 from public.service_requests r where r.project_id=pid and r.id=j.service_request_id
         and r.scheduled_for>clock_timestamp()
     ))) or (not is_private_scheduled and (j.status<>'published'
     or not app_private.marketplace_job_transition_allowed('published','accepted','driver')))
     or (j.expires_at is not null and j.expires_at<=now())
     or j.assigned_driver_user_id is not null
     or j.assigned_vehicle_id is not null
  then
    raise exception 'JOB_NOT_AVAILABLE';
  end if;

  IF NOT j.is_test AND app_private.wallet_debt(pid,actor)>0 THEN RAISE EXCEPTION 'MARKETPLACE_DEBT_PENDING' USING ERRCODE='22023'; END IF;
  if is_private_scheduled then
    commission_charge_enabled:=app_private.marketplace_scheduled_job_charge_enabled(
      pid,j.id,commission_charge_enabled
    );
  else
    commission_charge_enabled:=app_private.wallet_job_charge_enabled(pid,j.id,commission_charge_enabled);
  end if;
  force_test_commission:=j.is_test and j.test_force_wallet_commission and app_private.marketplace_test_job_targets_driver(pid,j.id,actor);
  trial_active:=app_private.has_active_marketplace_work_trial(actor) and not force_test_commission and not (j.is_test and not j.test_force_wallet_commission);

  if not exists(
    select 1 from public.driver_profiles d
    where d.project_id=pid and d.user_id=actor
      and d.status='active' and d.activated_at is not null and d.suspended_at is null
  ) then raise exception 'DRIVER_NOT_ACTIVE'; end if;

  if not app_private.marketplace_onboarding_requirements_complete(actor,target_vehicle_id) then
    raise exception 'MARKETPLACE_ONBOARDING_INCOMPLETE' using errcode='22023';
  end if;

  select * into a
  from public.driver_vehicle_assignments
  where project_id=pid and driver_user_id=actor and vehicle_id=target_vehicle_id
  for update;

  if not found or not a.is_active or (not is_private_scheduled and not a.is_available) then
    raise exception 'VEHICLE_ASSIGNMENT_NOT_AVAILABLE';
  end if;

  if not exists(
    select 1
    from public.vehicles v
    join public.service_requests r
      on r.project_id=j.project_id and r.id=j.service_request_id
    where v.project_id=pid and v.id=target_vehicle_id
      and v.deleted_at is null and v.marketplace_status='active'
      and (
        coalesce(r.vehicle_category_code,j.pricing_vehicle_category_code) is null
        or v.category_code=coalesce(r.vehicle_category_code,j.pricing_vehicle_category_code)
      )
      and (r.passenger_count is null or v.passenger_capacity>=r.passenger_count)
      and (r.cargo_weight_kg is null or v.cargo_capacity_kg>=r.cargo_weight_kg)
      and (r.cargo_volume_m3 is null or v.cargo_volume_m3>=r.cargo_volume_m3)
      and (r.cargo_length_cm is null or v.cargo_length_cm>=r.cargo_length_cm)
      and (r.cargo_width_cm is null or v.cargo_width_cm>=r.cargo_width_cm)
      and (r.cargo_height_cm is null or v.cargo_height_cm>=r.cargo_height_cm)
      and (r.required_body_type is null or lower(btrim(v.body_type))=lower(btrim(r.required_body_type)))
  ) then raise exception 'VEHICLE_INCOMPATIBLE_WITH_SERVICE_REQUEST'; end if;

  if not exists(
    select 1 from public.vehicle_services s
    where s.project_id=pid and s.vehicle_id=target_vehicle_id
      and s.service_code=j.service_code and s.enabled
  ) then raise exception 'VEHICLE_SERVICE_NOT_ENABLED'; end if;

  if j.is_test and not j.test_force_wallet_commission then
    insert into public.job_assignments(
      project_id,job_id,driver_user_id,vehicle_id,acceptance_idempotency_key,
      billing_mode,commission_amount_snapshot
    ) values(pid,j.id,actor,target_vehicle_id,target_idempotency_key,'platform_free',0);
  elsif trial_active then
    select * into t from public.marketplace_work_trials where project_id=pid and user_id=actor;
    insert into public.job_assignments(
      project_id,job_id,driver_user_id,vehicle_id,acceptance_idempotency_key,
      billing_mode,commission_amount_snapshot,trial_started_at_snapshot,trial_ends_at_snapshot
    )
    values(
      pid,j.id,actor,target_vehicle_id,target_idempotency_key,
      'trial_free',0,t.started_at,t.ends_at
    );
  elsif commission_charge_enabled is false then
    insert into public.job_assignments(
      project_id,job_id,driver_user_id,vehicle_id,acceptance_idempotency_key,
      billing_mode,commission_amount_snapshot
    ) values(pid,j.id,actor,target_vehicle_id,target_idempotency_key,'platform_free',0);
  else
    select f.wallet_currency into wallet_currency
    from public.project_marketplace_financial_settings f
    where f.project_id=pid;

    insert into public.wallets(project_id,user_id,currency)
    values(pid,actor,wallet_currency)
    on conflict (project_id,user_id) do nothing;

    perform 1 from public.wallets where project_id=pid and user_id=actor for update;

    effective_rate:=app_private.impulsa_effective_rate(pid,j.id,actor,j.commission_rate_snapshot);
    amount:=round(j.final_price*effective_rate,2);
    if amount<=0 then raise exception 'INVALID_COMMISSION_AMOUNT'; end if;

    total:=app_private.marketplace_wallet_total_balance(pid,actor);
    reserved:=app_private.marketplace_wallet_reserved_balance(pid,actor);

    if not app_private.wallet_can_finance(pid,actor,j.id,amount) then
      raise exception 'INSUFFICIENT_MARKETPLACE_WALLET_BALANCE' using errcode='22023';
    end if;

    insert into public.job_assignments(
      project_id,job_id,driver_user_id,vehicle_id,acceptance_idempotency_key,
      billing_mode,commission_amount_snapshot
    )
    values(
      pid,j.id,actor,target_vehicle_id,target_idempotency_key,
      'wallet_commission',amount
    );

    insert into public.commission_reservations(
      project_id,job_id,user_id,final_price_snapshot,commission_rate_snapshot,amount
    )
    values(pid,j.id,actor,j.final_price,effective_rate,amount)
    returning id into reservation_id;
  end if;

  update public.jobs
  set status='accepted',
      assigned_driver_user_id=actor,
      assigned_vehicle_id=target_vehicle_id,
      state_version=state_version+1
  where project_id=pid and id=j.id
  returning * into j;

  if not is_private_scheduled then
    update public.driver_vehicle_assignments
    set is_available=false
    where project_id=pid and driver_user_id=actor and vehicle_id=target_vehicle_id;
  end if;

  insert into public.job_events(
    project_id,job_id,from_status,to_status,action,actor_kind,actor_user_id,
    operation_idempotency_key,metadata
  )
  values(
    pid,j.id,case when is_private_scheduled then 'requested' else 'published' end,'accepted','accept','driver',actor,target_idempotency_key,
    jsonb_build_object(
      'vehicle_id',target_vehicle_id,
      'billing_mode',case when trial_active then 'trial_free'
                          when j.is_test and not j.test_force_wallet_commission then 'platform_free'
                          when not commission_charge_enabled then 'platform_free'
                          else 'wallet_commission' end,
      'commission_amount',coalesce(amount,0),
      'trial_ends_at',case when trial_active then t.ends_at else null end,
      'reservation_id',reservation_id,
      'test_mode',j.is_test
    )
  );

  return j;
end;
$function$;
revoke all on function app_private.accept_marketplace_job_core_v_schedule(uuid,text,uuid,uuid) from public,anon,authenticated;
-- Ordinary public.accept_job remains byte-for-byte unchanged. The canonical
-- scheduled adapter calls the private core above, not the public RPC.

-- Covers each actual accepted -> en_route writer, not merely one UI RPC.
create function app_private.claim_scheduled_marketplace_vehicle_on_departure()
returns trigger language plpgsql security definer set search_path='' as $$
declare has_vehicle boolean; due timestamptz;
begin
  if old.status<>'accepted' or new.status<>'en_route' then return new; end if;
  select r.scheduled_for into due from app_private.marketplace_scheduled_commercial_links l
  join public.service_requests r on r.project_id=old.project_id and r.id=old.service_request_id
  where l.project_id=old.project_id and l.job_id=old.id and l.driver_id=old.assigned_driver_user_id
    and l.vehicle_id=old.assigned_vehicle_id;
  if not found then return new; end if;
  if due is null or due>clock_timestamp() then
    raise exception 'SCHEDULED_DEPARTURE_NOT_DUE' using errcode='22023';
  end if;
  select d.is_active and d.is_available into has_vehicle
    from public.driver_vehicle_assignments d where d.project_id=old.project_id
      and d.driver_user_id=old.assigned_driver_user_id and d.vehicle_id=old.assigned_vehicle_id
      for update;
  if not coalesce(has_vehicle,false) or exists(
     select 1 from public.jobs j where j.project_id=old.project_id and j.id<>old.id
       and j.assigned_driver_user_id=old.assigned_driver_user_id
       and j.status in ('en_route','pickup','in_progress','completed','incident')
  ) then raise exception 'SCHEDULED_DEPARTURE_DRIVER_OCCUPIED' using errcode='22023'; end if;
  update public.driver_vehicle_assignments set is_available=false where project_id=old.project_id
    and driver_user_id=old.assigned_driver_user_id and vehicle_id=old.assigned_vehicle_id;
  return new;
end;
$$;
revoke all on function app_private.claim_scheduled_marketplace_vehicle_on_departure() from public,anon,authenticated;
create trigger marketplace_claim_scheduled_vehicle_on_departure
before update of status on public.jobs for each row
execute function app_private.claim_scheduled_marketplace_vehicle_on_departure();
-- END SOURCE: docs/security/marketplace-scheduled-finance-core-candidate.sql

-- BEGIN SOURCE: docs/security/marketplace-scheduled-real-job-adapter-candidate.sql
-- Candidate only: apply in the disposable integration environment.
-- There is intentionally no requested -> published transition or radar call.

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
-- END SOURCE: docs/security/marketplace-scheduled-real-job-adapter-candidate.sql

-- BEGIN SOURCE: docs/security/marketplace-scheduled-real-job-views-candidate.sql
-- Candidate only: extend existing private read contracts without widening
-- visibility or treating a reservation-only acceptance as a marketed ride.

alter function public.admin_list_marketplace_scheduled_assignments(uuid)
  set schema app_private;
revoke all on function app_private.admin_list_marketplace_scheduled_assignments(uuid)
  from public,anon,authenticated,service_role;

create function public.admin_list_marketplace_scheduled_assignments(p_project_id uuid)
returns jsonb language sql stable security definer set search_path='' as $fn$
  select coalesce(jsonb_agg(x.item || jsonb_build_object(
      'market_job_id',l.job_id,
      'commercial_mode',coalesce(p.enabled,false),
      'route_verified',r.id is not null,
      'customer_confirmed',c.reservation_id is not null)
      order by x.seq),'[]'::jsonb)
  from jsonb_array_elements(app_private.admin_list_marketplace_scheduled_assignments(p_project_id))
    with ordinality x(item,seq)
  left join app_private.marketplace_scheduled_commercial_links l
    on l.project_id=p_project_id and l.assignment_id=(x.item->>'id')::uuid
    and x.item->>'status'='accepted'
  left join app_private.marketplace_scheduled_commercial_policy p on p.project_id=p_project_id
  left join app_private.marketplace_scheduled_route_proofs r
    on r.project_id=p_project_id and r.reservation_id=(x.item->>'id')::uuid
  left join app_private.marketplace_scheduled_customer_confirmations c
    on c.project_id=p_project_id and c.reservation_id=(x.item->>'id')::uuid
    and c.price_cup=(x.item->>'price_cup')::integer and c.pickup_at=(x.item->>'pickup_at')::timestamptz
$fn$;
revoke all on function public.admin_list_marketplace_scheduled_assignments(uuid) from public,anon,authenticated;
grant execute on function public.admin_list_marketplace_scheduled_assignments(uuid) to authenticated;

alter function public.driver_list_marketplace_scheduled_assignments()
  set schema app_private;
revoke all on function app_private.driver_list_marketplace_scheduled_assignments()
  from public,anon,authenticated,service_role;

create function public.driver_list_marketplace_scheduled_assignments()
returns jsonb language sql stable security definer set search_path='' as $fn$
  select coalesce(jsonb_agg(x.item || jsonb_build_object(
    'market_job_id',l.job_id,
    'commercial_mode',coalesce(p.enabled,false),
    'commercial_ready',coalesce(p.enabled,false)
      and x.item->>'status'='pending'
      and r.id is not null and c.reservation_id is not null
      and to_regprocedure('app_private.marketplace_scheduled_canonical_accept_v1(uuid,text,uuid,uuid)') is not null)
    order by x.seq),'[]'::jsonb)
  from jsonb_array_elements(app_private.driver_list_marketplace_scheduled_assignments())
    with ordinality x(item,seq)
  join app_private.marketplace_scheduled_assignments a
    on a.id=(x.item->>'id')::uuid and a.driver_id=auth.uid()
  left join app_private.marketplace_scheduled_commercial_policy p on p.project_id=a.project_id
  left join app_private.marketplace_scheduled_commercial_links l
    on l.project_id=a.project_id and l.assignment_id=a.id and l.driver_id=auth.uid()
    and x.item->>'status'='accepted'
  left join app_private.marketplace_scheduled_route_proofs r
    on r.project_id=a.project_id and r.reservation_id=a.id
  left join app_private.marketplace_scheduled_customer_confirmations c
    on c.project_id=a.project_id and c.reservation_id=a.id
    and c.price_cup=a.price_cup and c.pickup_at=a.pickup_at
$fn$;
revoke all on function public.driver_list_marketplace_scheduled_assignments() from public,anon,authenticated;
grant execute on function public.driver_list_marketplace_scheduled_assignments() to authenticated;

alter function public.driver_respond_marketplace_scheduled_assignment(uuid,boolean)
  set schema app_private;
revoke all on function app_private.driver_respond_marketplace_scheduled_assignment(uuid,boolean)
  from public,anon,authenticated,service_role;

create function public.driver_respond_marketplace_scheduled_assignment(p_assignment_id uuid,p_accept boolean)
returns jsonb language plpgsql security definer set search_path='' as $fn$
begin
  if p_accept is true and exists(select 1 from app_private.marketplace_scheduled_assignments a
     join app_private.marketplace_scheduled_commercial_policy p on p.project_id=a.project_id and p.enabled
     where a.id=p_assignment_id and a.driver_id=auth.uid()) then
    raise exception 'SCHEDULED_USE_COMMERCIAL_ACCEPTANCE' using errcode='42501';
  end if;
  return app_private.driver_respond_marketplace_scheduled_assignment(p_assignment_id,p_accept);
end
$fn$;
revoke all on function public.driver_respond_marketplace_scheduled_assignment(uuid,boolean) from public,anon,authenticated;
grant execute on function public.driver_respond_marketplace_scheduled_assignment(uuid,boolean) to authenticated;
-- Do not silently cancel the preview row while a canonical job and its
-- wallet reservation are still active. A real job uses ordinary cancellation.
create function app_private.marketplace_guard_scheduled_linked_cancellation()
returns trigger language plpgsql security definer set search_path='' as $fn$
begin
  if old.status='accepted' and new.status='cancelled' and exists(
    select 1 from app_private.marketplace_scheduled_commercial_links l
    join public.jobs j on j.project_id=l.project_id and j.id=l.job_id
    where l.project_id=old.project_id and l.assignment_id=old.id
      and j.status not in ('cancelled_by_driver','cancelled_by_customer','expired')
  ) then
    raise exception 'SCHEDULED_USE_LINKED_JOB_CANCELLATION' using errcode='42501';
  end if;
  return new;
end
$fn$;
revoke all on function app_private.marketplace_guard_scheduled_linked_cancellation() from public,anon,authenticated,service_role;
create trigger marketplace_guard_scheduled_linked_cancellation before update of status
  on app_private.marketplace_scheduled_assignments for each row
  execute function app_private.marketplace_guard_scheduled_linked_cancellation();

create function app_private.marketplace_sync_scheduled_job_cancellation()
returns trigger language plpgsql security definer set search_path='' as $fn$
begin
  if new.status is distinct from old.status and new.status in
     ('cancelled_by_driver','cancelled_by_customer','expired') then
    update app_private.marketplace_scheduled_assignments a
      set status='cancelled',cancelled_at=clock_timestamp()
      from app_private.marketplace_scheduled_commercial_links l
      where l.job_id=new.id and l.project_id=new.project_id
        and a.project_id=l.project_id and a.id=l.assignment_id and a.status='accepted';
  end if;
  return new;
end
$fn$;
revoke all on function app_private.marketplace_sync_scheduled_job_cancellation() from public,anon,authenticated,service_role;
create trigger marketplace_sync_scheduled_job_cancellation after update of status
  on public.jobs for each row execute function app_private.marketplace_sync_scheduled_job_cancellation();
-- END SOURCE: docs/security/marketplace-scheduled-real-job-views-candidate.sql

-- BEGIN SOURCE: docs/security/marketplace-scheduled-availability-candidate.sql
-- Review-only: modify only the availability clause of four canonical functions.
-- Apply after the scheduled bridge; abort atomically on any unrecognized body.

create function app_private.marketplace_scheduled_before_departure(
 p_project uuid,p_job uuid,p_state text
) returns boolean language sql stable security invoker set search_path='' as $fn$
 select p_state='accepted' and exists(
   select 1 from app_private.marketplace_scheduled_commercial_links
   where project_id=p_project and job_id=p_job
 )
$fn$;
revoke all on function app_private.marketplace_scheduled_before_departure(uuid,uuid,text)
 from public,anon,authenticated,service_role;

do $patch$
declare spec record; definition text; rewritten text;
begin
 for spec in select * from (values
 ('app_private.finish_marketplace_job_core(uuid,text,uuid,uuid,text,uuid)', 
  'and other.assigned_vehicle_id=a.vehicle_id',
  'and other.assigned_vehicle_id=a.vehicle_id and not app_private.marketplace_scheduled_before_departure(pid,other.id,other.status)'),
 ('public.admin_resolve_marketplace_incident(uuid,uuid,text,text,uuid)', 
  'and x.assigned_vehicle_id=dva.vehicle_id and (x.status',
  'and x.assigned_vehicle_id=dva.vehicle_id and not app_private.marketplace_scheduled_before_departure(target_project_id,x.id,x.status) and (x.status'),
 ('public.cancel_my_marketplace_job(uuid,text,uuid)',
  'set is_available=is_active where project_id=pid and driver_user_id=actor and vehicle_id=x.vehicle_id;',
  'set is_available=is_active where project_id=pid and driver_user_id=actor and vehicle_id=x.vehicle_id and not app_private.marketplace_scheduled_before_departure(pid,j.id,previous);'),
 ('public.cancel_marketplace_customer_job(uuid,text,uuid,text,uuid)',
  'set is_available=is_active where project_id=pid and driver_user_id=a.driver_user_id and vehicle_id=a.vehicle_id;',
  'set is_available=is_active where project_id=pid and driver_user_id=a.driver_user_id and vehicle_id=a.vehicle_id and not app_private.marketplace_scheduled_before_departure(pid,j.id,previous_status);')
 ) as x(signature,old_clause,new_clause) loop
   select pg_get_functiondef(to_regprocedure(spec.signature)) into definition;
   if definition is null or
      length(definition)-length(replace(definition,spec.old_clause,'')) <> length(spec.old_clause) then
     raise exception 'SCHEDULED_AVAILABILITY_UNEXPECTED_BASELINE: %',spec.signature;
   end if;
   rewritten:=replace(definition,spec.old_clause,spec.new_clause);
   execute rewritten;
 end loop;
end
$patch$;
-- END SOURCE: docs/security/marketplace-scheduled-availability-candidate.sql

-- BEGIN SOURCE: docs/security/marketplace-scheduled-cancellation-safety-candidate.sql
-- Review-only, apply after the scheduled availability candidate. Changes only
-- availability on linked pre-departure Admin cancellation, plus SQL aliases
-- needed by the existing customer RPC's RETURNS TABLE(job_id...) contract.

do $patch$
declare spec record; definition text; rewritten text;
begin
 for spec in select * from (values
 ('public.admin_cancel_assisted_marketplace_job(uuid,uuid,text,text,uuid)',
  'and vehicle_id=v_assignment.vehicle_id;',
  'and vehicle_id=v_assignment.vehicle_id and not app_private.marketplace_scheduled_before_departure(target_project_id,v_job.id,v_previous);'),
 ('public.cancel_marketplace_customer_job(uuid,text,uuid,text,uuid)',
  'from public.job_assignments where project_id=pid and job_id=j.id',
  'from public.job_assignments ja where ja.project_id=pid and ja.job_id=j.id'),
 ('public.cancel_marketplace_customer_job(uuid,text,uuid,text,uuid)',
  'from public.commission_reservations where project_id=pid and job_id=j.id',
  'from public.commission_reservations r0 where r0.project_id=pid and r0.job_id=j.id')
 ) as x(signature,old_clause,new_clause) loop
   select pg_get_functiondef(to_regprocedure(spec.signature)) into definition;
   if definition is null or length(definition)-length(replace(definition,spec.old_clause,''))<>length(spec.old_clause) then
     raise exception 'SCHEDULED_CANCELLATION_UNEXPECTED_BASELINE: %',spec.signature;
   end if;
   rewritten:=replace(definition,spec.old_clause,spec.new_clause);
   execute rewritten;
 end loop;
end
$patch$;
-- END SOURCE: docs/security/marketplace-scheduled-cancellation-safety-candidate.sql

-- BEGIN SOURCE: docs/security/marketplace-scheduled-recovery-guard-candidate.sql
-- Keep private scheduled rides out of the ordinary fleet recovery path.

do $guard$
declare
  v_def text;
  v_anchor constant text := ' select replacement_job_id into existing from app_private.marketplace_cancellation_retries';
  v_guard constant text := $body$
 -- Scheduled retries must be explicit, private operations, not live fleet publication.
 if exists(select 1 from app_private.marketplace_scheduled_commercial_links l
           where l.project_id=j.project_id and l.job_id=j.id) then
   raise exception 'MARKETPLACE_RECOVERY_NOT_AVAILABLE' using errcode='22023';
 end if;
$body$;
begin
  -- Deploy after the scheduled-to-canonical link migration; abort rather than open recovery unguarded.
  if to_regclass('app_private.marketplace_scheduled_commercial_links') is null then
    raise exception 'SCHEDULED_RECOVERY_GUARD_MISSING_LINK_TABLE';
  end if;
  select pg_get_functiondef('app_private.marketplace_recover_cancelled_job(uuid,uuid,uuid,text,uuid)'::regprocedure)
    into strict v_def;
  if strpos(v_def, v_guard) > 0 then
    return;
  end if;
  if (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 then
    raise exception 'SCHEDULED_RECOVERY_GUARD_UNRECOGNIZED_FUNCTION';
  end if;
  execute replace(v_def, v_anchor, v_guard || v_anchor);
end
$guard$;
-- END SOURCE: docs/security/marketplace-scheduled-recovery-guard-candidate.sql

-- BEGIN SOURCE: docs/security/marketplace-scheduled-push-candidate.sql
-- Draft: no cron, no backfill, no opt-in rows; the delivery worker must be updated first.

create table app_private.marketplace_scheduled_push_policy (
 project_id uuid primary key references public.projects(id), enabled boolean not null default false
);
alter table app_private.marketplace_scheduled_push_policy enable row level security;
revoke all on app_private.marketplace_scheduled_push_policy from public,anon,authenticated;

create function app_private.marketplace_scheduled_push_enabled(p_project uuid)
returns boolean language sql stable security invoker set search_path='' as $$
 select app_private.marketplace_scheduled_assignments_enabled(p_project) and exists(
   select 1 from app_private.marketplace_scheduled_push_policy where project_id=p_project and enabled
 )
$$;
revoke all on function app_private.marketplace_scheduled_push_enabled(uuid) from public,anon,authenticated;

create function app_private.marketplace_scheduled_push_outbox()
returns trigger language plpgsql security definer set search_path='' as $$
declare k text; due timestamptz; ts timestamptz:=clock_timestamp();
begin
 if tg_op='UPDATE' and old.status is not distinct from new.status then return new; end if;
 if tg_op='UPDATE' then
   -- Rejection/acceptance/cancellation invalidate previously queued offers;
   -- cancellation invalidates any undelivered reminder, including claimed rows.
   update public.notification_outbox n set delivery_status='skipped',last_error='Scheduled reservation status changed',
      claim_id=null,claimed_at=null,next_attempt_at=null
    where n.project_id=new.project_id and n.user_id=new.driver_id
      and n.kind in ('marketplace_scheduled_assignment_offer','marketplace_scheduled_assignment_reminder')
      and n.dedupe_key=n.kind||':'||new.id::text and n.delivery_status in ('pending','processing');
 end if;
 if not app_private.marketplace_scheduled_push_enabled(new.project_id) or new.pickup_at<=ts then return new; end if;
 if tg_op='INSERT' and new.status='pending' then
   k:='marketplace_scheduled_assignment_offer'; due:=ts;
 elsif tg_op='UPDATE' and new.status='accepted' then
   k:='marketplace_scheduled_assignment_reminder'; due:=greatest(ts,new.pickup_at-interval '30 minutes');
 else return new; end if;
 insert into public.notification_outbox(project_id,user_id,kind,notification_date,dedupe_key,title,body,data,next_attempt_at)
 values(new.project_id,new.driver_id,k,current_date,k||':'||new.id::text,
   case when k='marketplace_scheduled_assignment_offer' then 'Nueva reserva privada' else 'Próxima recogida' end,
   case when k='marketplace_scheduled_assignment_offer' then 'Revisa la reserva en Trabajos.'
        else 'Revisa la hora y el punto de recogida en Trabajos.' end,
   jsonb_build_object('event_type',k,'scheduled_assignment_id',new.id,'target_audience','client'),due)
 on conflict(project_id,user_id,kind,dedupe_key) do nothing;
 return new;
end
$$;
revoke all on function app_private.marketplace_scheduled_push_outbox() from public,anon,authenticated;
create trigger marketplace_scheduled_push_outbox
after insert or update of status on app_private.marketplace_scheduled_assignments
for each row execute function app_private.marketplace_scheduled_push_outbox();

-- Called by the service worker again before consulting device tokens. Reads by
-- dedupe key do not parse or trust a caller-provided reservation or recipient.
create function public.marketplace_scheduled_push_current(p_project_id uuid,p_notification_id bigint,p_claim_id uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select app_private.marketplace_scheduled_push_enabled(p_project_id) and exists(
  select 1 from public.notification_outbox n
  join app_private.marketplace_scheduled_assignments a
   on a.project_id=n.project_id and a.driver_id=n.user_id
   and a.id::text=n.data->>'scheduled_assignment_id'
  join public.driver_profiles d on d.project_id=a.project_id and d.user_id=a.driver_id
  where n.project_id=p_project_id and n.id=p_notification_id
    and p_claim_id is not null and n.claim_id=p_claim_id and n.delivery_status='processing'
    and n.dedupe_key=n.kind||':'||a.id::text and a.pickup_at>statement_timestamp()
    and d.status='active' and d.activated_at is not null and d.suspended_at is null
    and ((n.kind='marketplace_scheduled_assignment_offer' and a.status='pending')
      or (n.kind='marketplace_scheduled_assignment_reminder' and a.status='accepted'
          and a.pickup_at<=statement_timestamp()+interval '30 minutes'))
 )
$$;
revoke all on function public.marketplace_scheduled_push_current(uuid,bigint,uuid) from public,anon,authenticated;
grant execute on function public.marketplace_scheduled_push_current(uuid,bigint,uuid) to service_role;
-- END SOURCE: docs/security/marketplace-scheduled-push-candidate.sql

-- BEGIN SOURCE: docs/security/marketplace-scheduled-pilot-candidate.sql
-- Reviewable scheduled private production-pilot candidate; no seeded access.

create table app_private.marketplace_scheduled_pilot_accounts (
  project_id uuid not null references public.projects(id) on delete restrict,
  user_id uuid not null references public.profiles(id) on delete restrict,
  access_role text not null check(access_role in ('admin','driver')),
  enabled boolean not null default false,
  primary key(project_id,user_id,access_role)
);
alter table app_private.marketplace_scheduled_pilot_accounts enable row level security;
revoke all on app_private.marketplace_scheduled_pilot_accounts from public,anon,authenticated;

create function app_private.marketplace_scheduled_pilot_member(p_project uuid,p_actor uuid,p_role text)
returns boolean language sql stable security invoker set search_path='' as $fn$
 select exists(select 1 from app_private.marketplace_scheduled_pilot_accounts x
 join public.projects p on p.id=x.project_id and p.slug='tuktuk-control'
 where x.project_id=p_project and x.user_id=p_actor and x.access_role=p_role and x.enabled)
$fn$;
create function app_private.marketplace_scheduled_pilot_live(p_project uuid)
returns boolean language sql stable security invoker set search_path='' as $fn$
 select app_private.marketplace_scheduled_assignments_enabled(p_project)
 and exists(select 1 from app_private.marketplace_scheduled_commercial_policy c
      where c.project_id=p_project and c.enabled)
 and to_regprocedure('app_private.marketplace_scheduled_canonical_accept_v1(uuid,text,uuid,uuid)') is not null
$fn$;
create function app_private.marketplace_scheduled_pilot_driver_live(p_project uuid,p_actor uuid)
returns boolean language sql stable security invoker set search_path='' as $fn$
 select app_private.marketplace_scheduled_pilot_live(p_project)
 and app_private.marketplace_scheduled_pilot_member(p_project,p_actor,'driver')
 and exists(select 1 from public.driver_profiles a where a.project_id=p_project and a.user_id=p_actor
    and a.status='active' and a.activated_at is not null and a.suspended_at is null)
$fn$;

alter function app_private.marketplace_scheduled_admin_actor(uuid)
  rename to marketplace_scheduled_unscoped_admin_actor;
create function app_private.marketplace_scheduled_admin_actor(p_project_id uuid)
returns uuid language plpgsql stable security invoker set search_path='' as $fn$
declare v_actor uuid;
begin
 v_actor:=app_private.marketplace_scheduled_unscoped_admin_actor(p_project_id);
 if not app_private.marketplace_scheduled_pilot_member(p_project_id,v_actor,'admin') then
   raise exception 'SCHEDULED_PILOT_NOT_AUTHORIZED' using errcode='42501';
 end if;
 return v_actor;
end
$fn$;
create or replace function public.admin_marketplace_scheduled_assignments_ready(p_project_id uuid)
returns boolean language plpgsql stable security definer set search_path='' as $fn$
begin
 perform app_private.marketplace_scheduled_admin_actor(p_project_id);
 return app_private.marketplace_scheduled_pilot_live(p_project_id);
exception when insufficient_privilege then return false;
end
$fn$;
create function public.driver_marketplace_scheduled_assignments_ready()
returns boolean language sql stable security definer set search_path='' as $fn$
 select exists(select 1 from app_private.marketplace_scheduled_pilot_accounts a
 where a.user_id=auth.uid() and a.access_role='driver'
 and app_private.marketplace_scheduled_pilot_driver_live(a.project_id,a.user_id))
$fn$;
revoke all on function public.driver_marketplace_scheduled_assignments_ready() from public,anon,authenticated;
grant execute on function public.driver_marketplace_scheduled_assignments_ready() to authenticated;

-- Enforce scope on DB writes, not only in clients, and preserve cancellations after stop.
create function app_private.marketplace_scheduled_pilot_write()
returns trigger language plpgsql security definer set search_path='' as $fn$
begin
 if tg_op='INSERT' then
   if not app_private.marketplace_scheduled_pilot_driver_live(new.project_id,new.driver_id)
      or not app_private.marketplace_scheduled_pilot_member(new.project_id,new.actor_user_id,'admin')
   then raise exception 'SCHEDULED_PILOT_NOT_AUTHORIZED' using errcode='42501'; end if;
 elsif old.status is distinct from new.status and new.status in ('accepted','rejected') then
   if not app_private.marketplace_scheduled_pilot_driver_live(new.project_id,new.driver_id)
     then raise exception 'SCHEDULED_PILOT_NOT_AUTHORIZED' using errcode='42501'; end if;
   if new.status='accepted' and not exists(
     select 1 from app_private.marketplace_scheduled_commercial_links x
     where x.project_id=new.project_id and x.assignment_id=new.id and x.driver_id=new.driver_id
   ) then raise exception 'SCHEDULED_USE_COMMERCIAL_ACCEPTANCE' using errcode='42501'; end if;
 end if;
 return new;
end
$fn$;
create trigger marketplace_scheduled_pilot_write
 before insert or update of status on app_private.marketplace_scheduled_assignments
 for each row execute function app_private.marketplace_scheduled_pilot_write();

-- Filter picker as well; DB INSERT trigger remains the enforcement point.
alter function public.admin_list_marketplace_scheduled_drivers(uuid,text) set schema app_private;
revoke all on function app_private.admin_list_marketplace_scheduled_drivers(uuid,text) from public,anon,authenticated,service_role;
create function public.admin_list_marketplace_scheduled_drivers(p_project_id uuid,p_vehicle_code text)
returns jsonb language sql stable security definer set search_path='' as $fn$
 select case when public.admin_marketplace_scheduled_assignments_ready(p_project_id) then coalesce(
   (select jsonb_agg(j.item order by j.seq)
    from jsonb_array_elements(app_private.admin_list_marketplace_scheduled_drivers(p_project_id,p_vehicle_code))
      with ordinality j(item,seq)
    where app_private.marketplace_scheduled_pilot_driver_live(p_project_id,(j.item->>'id')::uuid)),'[]'::jsonb)
 else '[]'::jsonb end
$fn$;
revoke all on function public.admin_list_marketplace_scheduled_drivers(uuid,text) from public,anon,authenticated;
grant execute on function public.admin_list_marketplace_scheduled_drivers(uuid,text) to authenticated;

alter function public.driver_list_marketplace_scheduled_assignments() rename to marketplace_scheduled_driver_list_unscoped;
alter function public.marketplace_scheduled_driver_list_unscoped() set schema app_private;
revoke all on function app_private.marketplace_scheduled_driver_list_unscoped() from public,anon,authenticated,service_role;
create function public.driver_list_marketplace_scheduled_assignments()
returns jsonb language sql stable security definer set search_path='' as $fn$
 select coalesce(jsonb_agg(x.item order by x.seq),'[]'::jsonb)
 from jsonb_array_elements(app_private.marketplace_scheduled_driver_list_unscoped()) with ordinality x(item,seq)
 join app_private.marketplace_scheduled_assignments a on a.id=(x.item->>'id')::uuid and a.driver_id=auth.uid()
 where app_private.marketplace_scheduled_pilot_driver_live(a.project_id,a.driver_id)
$fn$;
revoke all on function public.driver_list_marketplace_scheduled_assignments() from public,anon,authenticated;
grant execute on function public.driver_list_marketplace_scheduled_assignments() to authenticated;

alter function public.marketplace_scheduled_push_current(uuid,bigint,uuid) set schema app_private;
revoke all on function app_private.marketplace_scheduled_push_current(uuid,bigint,uuid) from public,anon,authenticated,service_role;
create function public.marketplace_scheduled_push_current(p_project_id uuid,p_notification_id bigint,p_claim_id uuid)
returns boolean language sql stable security definer set search_path='' as $fn$
 select coalesce(
   (select app_private.marketplace_scheduled_pilot_driver_live(o.project_id,o.user_id)
        and app_private.marketplace_scheduled_push_current(p_project_id,p_notification_id,p_claim_id)
    from public.notification_outbox o where o.project_id=p_project_id and o.id=p_notification_id), false)
$fn$;
revoke all on function public.marketplace_scheduled_push_current(uuid,bigint,uuid) from public,anon,authenticated;
grant execute on function public.marketplace_scheduled_push_current(uuid,bigint,uuid) to service_role;

revoke all on function app_private.marketplace_scheduled_pilot_member(uuid,uuid,text),
 app_private.marketplace_scheduled_pilot_live(uuid),
 app_private.marketplace_scheduled_pilot_driver_live(uuid,uuid),
 app_private.marketplace_scheduled_admin_actor(uuid),
 app_private.marketplace_scheduled_pilot_write() from public,anon,authenticated,service_role;
-- END SOURCE: docs/security/marketplace-scheduled-pilot-candidate.sql
do $guard$
begin
 if md5(pg_get_functiondef('public.accept_job(uuid,text,uuid)'::regprocedure)) is distinct from '7073012ef947182179cea75842e28a48' then
   raise exception 'RELEASE_ORDINARY_ACCEPT_CHANGED';
 end if;
 if exists(select 1 from app_private.marketplace_scheduled_assignment_policy where enabled)
 or exists(select 1 from app_private.marketplace_scheduled_commercial_policy where enabled)
 or exists(select 1 from app_private.marketplace_scheduled_push_policy where enabled)
 or exists(select 1 from app_private.marketplace_scheduled_pilot_accounts where enabled) then
   raise exception 'RELEASE_GATE_MUST_STAY_OFF';
 end if;
end
$guard$;

commit;
