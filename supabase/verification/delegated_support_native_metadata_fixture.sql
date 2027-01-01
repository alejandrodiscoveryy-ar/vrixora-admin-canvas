-- Metadata-only exact native function definitions, captured 2027-01-01. No data.
CREATE OR REPLACE FUNCTION app_private.finish_marketplace_job_core(target_job_id uuid, target_actor_kind text, target_actor_user_id uuid, target_customer_id uuid, target_reason text, target_idempotency_key uuid)
 RETURNS jobs
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  pid uuid;
  j public.jobs%rowtype;
  a public.job_assignments%rowtype;
  w public.wallets%rowtype;
  r public.commission_reservations%rowtype;
  prior_event public.job_events%rowtype;
  original_status text;
  prior_balance numeric;
  ledger_id uuid;
  clean_reason text := nullif(btrim(target_reason), '');
begin
  if target_job_id is null then
    raise exception 'JOB_ID_REQUIRED' using errcode='22023';
  end if;
  if target_idempotency_key is null then
    raise exception 'IDEMPOTENCY_KEY_REQUIRED' using errcode='22023';
  end if;
  if target_actor_kind is null or target_actor_kind not in ('driver','customer','admin') then
    raise exception 'INVALID_FINISH_ACTOR' using errcode='42501';
  end if;
  if target_actor_kind='admin' and clean_reason is null then
    raise exception 'ADMIN_FINISH_REASON_REQUIRED' using errcode='22023';
  end if;
  if clean_reason is not null and char_length(clean_reason)>1000 then
    raise exception 'FINISH_REASON_TOO_LONG' using errcode='22023';
  end if;
  if (target_actor_kind='customer') <> (target_customer_id is not null) then
    raise exception 'INVALID_CUSTOMER_FINISH_IDENTITY' using errcode='42501';
  end if;
  if (target_actor_kind='customer') = (target_actor_user_id is not null) then
    raise exception 'INVALID_FINISH_IDENTITY' using errcode='42501';
  end if;

  select id into pid from public.projects where slug='tuktuk-control';
  if pid is null then
    raise exception 'TUKTUK_PROJECT_NOT_FOUND' using errcode='P0002';
  end if;

  -- Lock the job first: driver/customer/admin attempts serialize here.
  select * into j from public.jobs
   where project_id=pid and id=target_job_id for update;
  if not found then raise exception 'JOB_NOT_FOUND' using errcode='P0002'; end if;
  if j.test_deleted_at is not null then
    raise exception 'JOB_NOT_AVAILABLE' using errcode='22023';
  end if;

  if target_actor_kind='driver' then
    if j.assigned_driver_user_id is distinct from target_actor_user_id then
      raise exception 'JOB_NOT_ASSIGNED_TO_ACTOR' using errcode='42501';
    end if;
  elsif target_actor_kind='customer' then
    if not exists (
      select 1 from public.service_requests sr
       where sr.project_id=j.project_id
         and sr.id=j.service_request_id
         and sr.customer_id=target_customer_id
    ) then
      raise exception 'ACCESS_DENIED' using errcode='42501';
    end if;
  end if;

  -- Same key and same request is a safe replay. A different request is not.
  select * into prior_event from public.job_events
   where project_id=pid and operation_idempotency_key=target_idempotency_key;
  if found then
    if prior_event.job_id=j.id
      and prior_event.action='finish_service'
      and prior_event.actor_kind=target_actor_kind
      and prior_event.actor_user_id is not distinct from target_actor_user_id
      and prior_event.customer_id is not distinct from target_customer_id
      and prior_event.reason is not distinct from clean_reason
    then
      return j;
    end if;
    raise exception 'IDEMPOTENCY_KEY_REUSED_WITH_DIFFERENT_OPERATION'
      using errcode='22023';
  end if;

  -- A second authorized party can observe a completed job without recharging.
  if j.status='settled' then return j; end if;

  -- Only a persisted, validated rating can authorize a participant close.
  -- The rating RPC inserts it under this same job lock and transaction.
  if target_actor_kind='driver' and not exists (
    select 1 from public.marketplace_driver_customer_ratings rating
    where rating.project_id=pid and rating.job_id=j.id
      and rating.driver_user_id=target_actor_user_id
  ) then raise exception 'RATING_REQUIRED' using errcode='22023'; end if;
  if target_actor_kind='customer' and not exists (
    select 1 from public.marketplace_customer_ratings rating
    where rating.project_id=pid and rating.job_id=j.id
      and rating.customer_id=target_customer_id
      and rating.driver_user_id=j.assigned_driver_user_id
  ) then raise exception 'RATING_REQUIRED' using errcode='22023'; end if;
  if target_actor_kind='admin' then
    if j.status not in ('accepted','en_route','pickup','in_progress') then
      raise exception 'INVALID_JOB_TRANSITION' using errcode='22023';
    end if;
  elsif target_actor_kind='driver' and clean_reason='private_scheduled_driver_attested_completion' then
    if not coalesce(app_private.marketplace_private_scheduled_finish_at(j.id,target_actor_user_id)
        <= clock_timestamp(),false) then
      raise exception 'SCHEDULED_MANUAL_FINISH_NOT_READY' using errcode='22023';
    end if;
  elsif j.status not in ('en_route','pickup','in_progress') then
    -- A customer or driver cannot finish an accepted-but-not-started booking.
    raise exception 'INVALID_JOB_TRANSITION' using errcode='22023';
  end if;

  select * into a from public.job_assignments
   where project_id=pid and job_id=j.id for update;
  if not found then raise exception 'JOB_ASSIGNMENT_NOT_FOUND' using errcode='P0002'; end if;
  if a.driver_user_id is distinct from j.assigned_driver_user_id
    or a.vehicle_id is distinct from j.assigned_vehicle_id
    or a.completed_at is not null
    or a.cancelled_at is not null
  then
    raise exception 'FINISH_ASSIGNMENT_PRECONDITION_FAILED' using errcode='22023';
  end if;

  if a.billing_mode in ('trial_free','platform_free') then
    if a.commission_amount_snapshot<>0
      or exists(select 1 from public.commission_reservations cr
        where cr.project_id=pid and cr.job_id=j.id)
    then
      raise exception 'TRIAL_SETTLEMENT_PRECONDITION_FAILED' using errcode='22023';
    end if;
  elsif a.billing_mode='wallet_commission' then
    select * into w from public.wallets
      where project_id=pid and user_id=a.driver_user_id for update;
    if not found then raise exception 'MARKETPLACE_WALLET_NOT_FOUND' using errcode='P0002'; end if;

    select * into r from public.commission_reservations
      where project_id=pid and job_id=j.id for update;
    if not found then raise exception 'COMMISSION_RESERVATION_NOT_FOUND' using errcode='P0002'; end if;
    if r.status<>'open'
      or r.user_id is distinct from a.driver_user_id
      or r.amount<>a.commission_amount_snapshot
      or r.final_price_snapshot<>j.final_price
      or r.commission_rate_snapshot<>app_private.impulsa_effective_rate(j.project_id,j.id,a.driver_user_id,j.commission_rate_snapshot)
      or r.currency<>j.currency
      or r.currency<>w.currency
    then
      raise exception 'SETTLEMENT_PRECONDITION_FAILED' using errcode='22023';
    end if;

    prior_balance:=app_private.marketplace_wallet_total_balance(pid,a.driver_user_id);
    if prior_balance<r.amount-r.credit_reserved_amount then
      raise exception 'INSUFFICIENT_MARKETPLACE_WALLET_BALANCE' using errcode='22023';
    end if;
    -- The existing wallet trigger allocates the debit across real/promotional
    -- sources and validates the previously reserved split.
    insert into public.wallet_transactions(
      project_id,user_id,currency,transaction_type,amount_delta,
      balance_after,source_type,source_id,idempotency_key,actor_id,metadata
    ) values (
      pid,a.driver_user_id,w.currency,'commission',-r.amount,
      prior_balance-r.amount,'job_commission',j.id::text,
      gen_random_uuid(),target_actor_user_id,
      jsonb_build_object('close_idempotency_key',target_idempotency_key,
                         'closed_by',target_actor_kind)
    ) returning id into ledger_id;

    update public.commission_reservations
       set status='consumed',ledger_transaction_id=ledger_id,consumed_at=now()
     where project_id=pid and id=r.id;
  else
    raise exception 'INVALID_BILLING_MODE' using errcode='22023';
  end if;

  original_status:=j.status;
  update public.jobs set status='completed',state_version=state_version+1
   where project_id=pid and id=j.id;
  insert into public.job_events(
    project_id,job_id,from_status,to_status,action,actor_kind,
    actor_user_id,customer_id,operation_idempotency_key,reason,metadata
  ) values (
    pid,j.id,original_status,'completed','finish_service',target_actor_kind,
    target_actor_user_id,target_customer_id,target_idempotency_key,clean_reason,
    jsonb_build_object('billing_mode',a.billing_mode,'ledger_transaction_id',ledger_id)
  );
  update public.job_assignments set completed_at=now()
   where project_id=pid and id=a.id;
  update public.jobs set status='settled',state_version=state_version+1
   where project_id=pid and id=j.id returning * into j;
  insert into public.job_events(
    project_id,job_id,from_status,to_status,action,actor_kind,
    operation_idempotency_key,metadata
  ) values (
    pid,j.id,'completed','settled','settle','system',gen_random_uuid(),
    jsonb_build_object('finish_idempotency_key',target_idempotency_key)
  );
  -- Restore availability only for eligible drivers and vehicles.
  -- Other unresolved jobs must continue blocking availability.
  update public.driver_vehicle_assignments dva
     set is_available=true
   where dva.project_id=pid
     and dva.driver_user_id=a.driver_user_id
     and dva.vehicle_id=a.vehicle_id
     and dva.is_active
     and exists (
       select 1 from public.driver_profiles dp
        where dp.project_id=dva.project_id
          and dp.user_id=dva.driver_user_id
          and dp.status='active'
          and dp.activated_at is not null
          and dp.suspended_at is null
     )
     and exists (
       select 1 from public.vehicles v
        where v.project_id=dva.project_id
          and v.id=dva.vehicle_id
          and v.marketplace_status='active'
          and v.deleted_at is null
     )
     and not exists (
       select 1
         from public.jobs other
         left join public.marketplace_incident_resolutions ir
           on ir.project_id=other.project_id
          and ir.job_id=other.id
        where other.project_id=pid
          and other.id<>j.id
          and other.test_deleted_at is null
          and other.assigned_driver_user_id=a.driver_user_id
          and other.assigned_vehicle_id=a.vehicle_id and not app_private.marketplace_scheduled_before_departure(pid,other.id,other.status)
          and (
            other.status in (
              'accepted','en_route','pickup',
              'in_progress','completed'
            )
            or (other.status='incident' and ir.id is null)
          )
     );
  return j;
end;
$function$
;

CREATE OR REPLACE FUNCTION app_private.marketplace_scheduled_before_departure(p_project uuid, p_job uuid, p_state text)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select p_state='accepted' and exists(
   select 1 from app_private.marketplace_scheduled_commercial_links
   where project_id=p_project and job_id=p_job
 )
$function$
;

CREATE OR REPLACE FUNCTION public.admin_cancel_assisted_marketplace_job(target_project_id uuid, target_job_id uuid, target_expected_status text, target_reason text, target_idempotency_key uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_actor uuid;
  v_job public.jobs%rowtype;
  v_care public.marketplace_admin_care_jobs%rowtype;
  v_event public.job_events%rowtype;
  v_assignment public.job_assignments%rowtype;
  v_wallet public.wallets%rowtype;
  v_reservation public.commission_reservations%rowtype;
  v_reason text:=nullif(btrim(target_reason),'');
  v_previous text;
begin
  v_actor:=app_private.require_project_permission(target_project_id,'marketplace.manage');
  perform app_private.require_project_permission(target_project_id,'customers.view');
  if not exists(select 1 from public.projects p where p.id=target_project_id and p.slug='tuktuk-control') then
    raise exception 'CARE_PROJECT_INVALID' using errcode='42501';
  end if;
  if target_job_id is null or target_idempotency_key is null then
    raise exception 'CARE_CANCEL_IDS_REQUIRED' using errcode='22023';
  end if;
  if v_reason is null or char_length(v_reason)<8 or char_length(v_reason)>500 then
    raise exception 'CARE_CANCEL_REASON_REQUIRED' using errcode='22023';
  end if;

  select * into v_job from public.jobs j
  where j.project_id=target_project_id and j.id=target_job_id for update;
  if not found or v_job.is_test then
    raise exception 'CARE_JOB_NOT_FOUND' using errcode='P0002';
  end if;
  select * into v_care from public.marketplace_admin_care_jobs c
  where c.project_id=target_project_id and c.job_id=v_job.id;
  if not found then
    raise exception 'CARE_ONLY_ASSISTED_JOBS' using errcode='42501';
  end if;

  select * into v_event from public.job_events e
  where e.project_id=target_project_id and e.operation_idempotency_key=target_idempotency_key;
  if found then
    if v_event.job_id=v_job.id and v_event.actor_kind='admin'
      and v_event.actor_user_id=v_actor and v_event.customer_id=v_care.customer_id
      and v_event.action='cancel_by_customer'
      and v_event.reason is not distinct from v_reason then
      return jsonb_build_object('job_id',v_job.id,'status',v_job.status,'repeated',true);
    end if;
    raise exception 'CARE_CANCEL_IDEMPOTENCY_CONFLICT' using errcode='22023';
  end if;

  if target_expected_status is distinct from v_job.status then
    raise exception 'CARE_CANCEL_STATUS_CHANGED' using errcode='22023';
  end if;
  if v_job.status not in ('published','accepted','en_route','pickup') then
    raise exception 'CARE_CANCEL_REQUIRES_SUPPORT' using errcode='22023';
  end if;
  if not app_private.marketplace_job_transition_allowed(v_job.status,'cancelled_by_customer','admin') then
    raise exception 'CARE_CANCEL_TRANSITION_DENIED' using errcode='22023';
  end if;
  v_previous:=v_job.status;

  if v_job.status in ('accepted','en_route','pickup') then
    select * into v_assignment from public.job_assignments a
    where a.project_id=target_project_id and a.job_id=v_job.id for update;
    if not found or v_assignment.cancelled_at is not null or v_assignment.completed_at is not null
      or v_job.assigned_driver_user_id is distinct from v_assignment.driver_user_id then
      raise exception 'CARE_CANCEL_ASSIGNMENT_INVALID' using errcode='22023';
    end if;

    if v_assignment.billing_mode='wallet_commission' then
      select * into v_wallet from public.wallets w
      where w.project_id=target_project_id and w.user_id=v_assignment.driver_user_id for update;
      if not found then
        raise exception 'CARE_CANCEL_WALLET_NOT_FOUND' using errcode='P0002';
      end if;
      select * into v_reservation from public.commission_reservations r
      where r.project_id=target_project_id and r.job_id=v_job.id for update;
      if not found or v_reservation.status<>'open'
        or v_reservation.user_id<>v_assignment.driver_user_id
        or v_reservation.amount<>v_assignment.commission_amount_snapshot then
        raise exception 'CARE_CANCEL_RESERVATION_INVALID' using errcode='22023';
      end if;
      update public.commission_reservations
      set status='released',released_at=now(),release_reason=v_reason
      where project_id=target_project_id and id=v_reservation.id;
    elsif v_assignment.billing_mode not in ('trial_free','platform_free')
      or v_assignment.commission_amount_snapshot<>0
      or exists (select 1 from public.commission_reservations r
                 where r.project_id=target_project_id and r.job_id=v_job.id) then
      raise exception 'CARE_CANCEL_FREE_BILLING_INVALID' using errcode='22023';
    end if;

    update public.job_assignments set cancelled_at=now()
    where project_id=target_project_id and id=v_assignment.id;
    update public.driver_vehicle_assignments set is_available=is_active
    where project_id=target_project_id and driver_user_id=v_assignment.driver_user_id
      and vehicle_id=v_assignment.vehicle_id and not app_private.marketplace_scheduled_before_departure(target_project_id,v_job.id,v_previous);
  end if;

  update public.jobs set status='cancelled_by_customer',state_version=state_version+1
  where project_id=target_project_id and id=v_job.id;

  insert into public.job_events(
    project_id,job_id,from_status,to_status,action,actor_kind,actor_user_id,
    customer_id,operation_idempotency_key,reason,metadata
  ) values(
    target_project_id,v_job.id,v_previous,'cancelled_by_customer',
    'cancel_by_customer','admin',v_actor,v_care.customer_id,
    target_idempotency_key,v_reason,
    jsonb_build_object('channel','admin_customer_care','requested_by_customer',true,
      'assistance_booking_actor_id',v_care.actor_user_id)
  );

  return jsonb_build_object('job_id',v_job.id,'status','cancelled_by_customer','repeated',false);
end;
$function$
;

CREATE OR REPLACE FUNCTION public.admin_cancel_marketplace_scheduled_assignment(p_project_id uuid, p_assignment_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_actor uuid;
  v_row app_private.marketplace_scheduled_assignments%rowtype;
begin
  v_actor:=app_private.marketplace_scheduled_admin_actor(p_project_id);
  select * into v_row from app_private.marketplace_scheduled_assignments
    where id=p_assignment_id and project_id=p_project_id for update;
  if not found then raise exception 'SCHEDULED_ASSIGNMENT_NOT_FOUND' using errcode='P0002'; end if;
  if v_row.status='cancelled' then return jsonb_build_object('id',v_row.id,'status','cancelled'); end if;
  if v_row.status not in ('pending','accepted') or v_row.pickup_at<=clock_timestamp() then
    raise exception 'SCHEDULED_ASSIGNMENT_NOT_CANCELLABLE' using errcode='22023';
  end if;
  update app_private.marketplace_scheduled_assignments
    set status='cancelled',cancelled_at=clock_timestamp(),cancelled_by_user_id=v_actor where id=v_row.id;
  return jsonb_build_object('id',v_row.id,'status','cancelled');
end
$function$
;

CREATE OR REPLACE FUNCTION public.admin_finish_marketplace_job(target_job_id uuid, target_reason text, target_idempotency_key uuid)
 RETURNS jobs
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  pid uuid;
  actor uuid;
begin
  select id into pid from public.projects where slug='tuktuk-control';
  if pid is null then raise exception 'TUKTUK_PROJECT_NOT_FOUND' using errcode='P0002'; end if;
  actor:=app_private.require_project_permission(pid,'marketplace.manage');
  perform app_private.require_project_permission(pid,'payments.manage');
  return app_private.finish_marketplace_job_core(
    target_job_id,'admin',actor,null,target_reason,target_idempotency_key
  );
end;
$function$
;

CREATE OR REPLACE FUNCTION public.admin_republish_marketplace_job(target_project_id uuid, target_job_id uuid, target_idempotency_key uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  actor uuid;
  j public.jobs%rowtype;
  previous_event public.job_events%rowtype;
  ttl integer;
  new_expiry timestamptz;
  start_time timestamptz;
  dispatched integer;
begin
  if auth.uid() is null then raise exception 'AUTHENTICATION_REQUIRED' using errcode='42501'; end if;
  actor:=app_private.require_project_permission(target_project_id,'marketplace.manage');
  if target_idempotency_key is null then raise exception 'IDEMPOTENCY_REQUIRED' using errcode='22023'; end if;
  perform pg_advisory_xact_lock(hashtextextended(target_project_id::text||':'||target_idempotency_key::text,0));
  select * into j from public.jobs where project_id=target_project_id and id=target_job_id for update;
  if not found then raise exception 'JOB_NOT_FOUND' using errcode='P0002'; end if;
  select * into previous_event from public.job_events where project_id=target_project_id and operation_idempotency_key=target_idempotency_key;
  if found then
    if previous_event.job_id<>target_job_id or previous_event.action<>'admin_republish' then raise exception 'IDEMPOTENCY_MISMATCH' using errcode='22023'; end if;
    return jsonb_build_object('job_id',j.id,'expires_at',previous_event.metadata->'new_expires_at','replayed',true);
  end if;
  if j.is_test or j.test_deleted_at is not null or j.status not in ('published','expired')
     or j.assigned_driver_user_id is not null or j.assigned_vehicle_id is not null
     or exists(select 1 from public.job_assignments a where a.project_id=j.project_id and a.job_id=j.id)
  then raise exception 'JOB_NOT_REPUBLISHABLE' using errcode='22023'; end if;
  if exists(select 1 from public.service_requests r where r.project_id=j.project_id and r.id=j.service_request_id and r.scheduled_for < now()-interval '5 minutes')
  then raise exception 'JOB_SCHEDULE_PAST' using errcode='22023'; end if;
  if j.published_at > now()-interval '60 seconds' then raise exception 'JOB_REPUBLISH_COOLDOWN' using errcode='22023'; end if;
  select publication_ttl_minutes into ttl from public.marketplace_pricing_rules where project_id=j.project_id and service_code=j.service_code and active;
  if ttl is null then raise exception 'JOB_TTL_NOT_CONFIGURED' using errcode='22023'; end if;
  start_time:=clock_timestamp();
  new_expiry:=start_time+make_interval(mins=>ttl);
  insert into public.job_events(project_id,job_id,from_status,to_status,action,actor_kind,actor_user_id,operation_idempotency_key,reason,metadata)
  values(j.project_id,j.id,j.status,'published','admin_republish','admin',actor,target_idempotency_key,'Republicación administrativa con confirmación del cliente',
    jsonb_build_object('previous_published_at',j.published_at,'previous_expires_at',j.expires_at,'new_expires_at',new_expiry));
  update public.notification_outbox set delivery_status='skipped'
    where project_id=j.project_id and kind='marketplace_job_available' and data->>'job_id'=j.id::text and delivery_status='pending';
  update public.jobs set status='published',published_at=start_time,expires_at=new_expiry,state_version=state_version+1
    where project_id=j.project_id and id=j.id;
  dispatched:=app_private.enqueue_marketplace_job_offer_wave(j.id);
  return jsonb_build_object('job_id',j.id,'expires_at',new_expiry,'enqueued',dispatched,'replayed',false);
end
$function$
;

CREATE OR REPLACE FUNCTION app_private.marketplace_scheduled_admin_actor(p_project_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare v_actor uuid;
begin
 if app_private.vrixora_delegated_operator_scope_matches_v1(p_project_id,array['reservation-ready','reservation-drivers','reservation-list','reservation-create','reservation-proof-points','reservation-confirm']) then v_actor:=auth.uid(); else v_actor:=app_private.marketplace_scheduled_unscoped_admin_actor(p_project_id); end if;
 if not app_private.marketplace_scheduled_pilot_member(p_project_id,v_actor,'admin') then
   raise exception 'SCHEDULED_PILOT_NOT_AUTHORIZED' using errcode='42501';
 end if;
 return v_actor;
end
$function$
;

CREATE OR REPLACE FUNCTION app_private.marketplace_scheduled_pilot_member(p_project uuid, p_actor uuid, p_role text)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select exists(select 1 from app_private.marketplace_scheduled_pilot_accounts x
 join public.projects p on p.id=x.project_id and p.slug='tuktuk-control'
 where x.project_id=p_project and x.user_id=p_actor and x.access_role=p_role and x.enabled)
$function$
;

CREATE OR REPLACE FUNCTION app_private.marketplace_scheduled_unscoped_admin_actor(p_project_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare v_actor uuid;
begin
  if auth.uid() is null then
    raise exception 'AUTH_REQUIRED' using errcode='42501';
  end if;
  v_actor:=app_private.require_project_permission(p_project_id,'marketplace.manage');
  perform app_private.require_project_permission(p_project_id,'customers.view');
  if not exists (select 1 from public.projects where id=p_project_id and slug='tuktuk-control') then
    raise exception 'SCHEDULED_ASSIGNMENT_PROJECT_INVALID' using errcode='22023';
  end if;
  return v_actor;
end
$function$
;
