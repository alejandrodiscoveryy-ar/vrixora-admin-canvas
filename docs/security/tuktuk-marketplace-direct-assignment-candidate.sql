-- CANDIDATE ONLY. No migration is applied by this PR.
-- Existing job/price/route/reference and canonical wallet transaction.
-- Requires isolated fixture and explicit production migration approval.
begin;
set local lock_timeout='3s';
set local statement_timeout='60s';
do $guard$
begin
 if (select md5(prosrc) from pg_proc where oid='app_private.accept_job_comfort_core(uuid,text,uuid,boolean)'::regprocedure)
    is distinct from '4006aa58a3717465d0f897a29271abbb' then
  raise exception 'DIRECT_ASSIGNMENT_ACCEPTANCE_SOURCE_DRIFT';
 end if;
end $guard$;

CREATE FUNCTION app_private.accept_job_with_attested_actor_v1(
 target_job_id uuid, target_vehicle_id text, target_idempotency_key uuid,
 target_comfort_capable boolean, target_driver_user_id uuid,
 target_admin_project_id uuid, target_expected_price numeric,
 target_confirmation_channel text, target_confirmation_evidence text,
 target_driver_confirmed boolean)
 RETURNS jobs
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  operator_id uuid:=auth.uid();
  actor uuid:=target_driver_user_id;
  direct_assignment boolean:=target_admin_project_id is not null;
  event_action text:=case when target_admin_project_id is null then 'accept' else 'admin_assign_attested' end;
  evidence text:=nullif(btrim(target_confirmation_evidence),'');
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
begin
  if operator_id is null or actor is null then raise exception 'AUTHENTICATION_REQUIRED' using errcode='42501'; end if;
  if direct_assignment then
    perform app_private.require_project_permission(target_admin_project_id,'marketplace.manage');
    if target_driver_confirmed is distinct from true
       or target_confirmation_channel is null or target_confirmation_channel not in ('phone','whatsapp','in_person')
       or evidence is null or char_length(evidence) not between 12 and 240
       or target_expected_price is null or target_expected_price<=0
    then raise exception 'DIRECT_ASSIGNMENT_DRIVER_CONFIRMATION_REQUIRED' using errcode='22023'; end if;
  elsif actor is distinct from operator_id then
    raise exception 'AUTHENTICATION_REQUIRED' using errcode='42501';
  end if;
  if target_idempotency_key is null then raise exception 'IDEMPOTENCY_KEY_REQUIRED' using errcode='22023'; end if;

  select id into pid from public.projects where slug='tuktuk-control';
  if direct_assignment and pid is distinct from target_admin_project_id then
    raise exception 'DIRECT_ASSIGNMENT_PROJECT_MISMATCH' using errcode='42501';
  end if;
  select s.commission_enabled into commission_charge_enabled
    from public.project_marketplace_financial_settings s
    where s.project_id=pid for share;
  if commission_charge_enabled is null then raise exception 'MARKETPLACE_FINANCIAL_SETTINGS_NOT_FOUND'; end if;
  select * into j from public.jobs where project_id=pid and id=target_job_id for update;
  if not found then raise exception 'JOB_NOT_FOUND'; end if;
  if j.test_deleted_at is not null then raise exception 'JOB_NOT_AVAILABLE'; end if;
  if j.is_test and not app_private.marketplace_test_job_targets_driver(pid,j.id,actor) then raise exception 'JOB_NOT_AVAILABLE'; end if;

  select * into e
  from public.job_events
  where project_id=pid and operation_idempotency_key=target_idempotency_key;

  if found then
    if e.job_id=j.id and e.actor_user_id=operator_id and e.action=event_action
       and (not direct_assignment or (
          e.actor_kind='admin'
          and e.metadata->>'driver_user_id'=actor::text
          and e.metadata->>'confirmation_channel'=target_confirmation_channel
          and e.reason=evidence
          and (e.metadata->>'expected_price')::numeric=target_expected_price
       ))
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

  -- Admin attestation is an explicit operation, never a synthetic driver session.
  -- It cannot move an already assigned job, alter a future reservation, or
  -- assign a test or Comfort job (requires independent version certification).
  if direct_assignment then
    if j.is_test or j.service_code is distinct from 'passenger'
       or j.final_price is distinct from target_expected_price
       or not exists(select 1 from public.service_requests r
          where r.project_id=pid and r.id=j.service_request_id and r.scheduled_for is null)
       or app_private.marketplace_comfort_job_is_comfort(pid,j.id)
    then raise exception 'DIRECT_ASSIGNMENT_JOB_NOT_ELIGIBLE' using errcode='22023'; end if;
  end if;

  IF app_private.marketplace_comfort_job_is_comfort(pid,j.id) THEN
    IF NOT target_comfort_capable THEN RAISE EXCEPTION 'COMFORT_CLIENT_VERSION_REQUIRED' USING ERRCODE='22023'; END IF;
    IF NOT app_private.marketplace_comfort_job_eligible(pid,actor,target_vehicle_id,j.id) THEN
      RAISE EXCEPTION 'COMFORT_VEHICLE_NOT_APPROVED' USING ERRCODE='22023'; END IF;
  END IF;

  if j.status<>'published'
     or not app_private.marketplace_job_transition_allowed('published','accepted','driver')
     or (j.expires_at is not null and j.expires_at<=now())
     or j.assigned_driver_user_id is not null
     or j.assigned_vehicle_id is not null
  then
    raise exception 'JOB_NOT_AVAILABLE';
  end if;

  IF NOT j.is_test AND app_private.wallet_debt(pid,actor)>0 THEN RAISE EXCEPTION 'MARKETPLACE_DEBT_PENDING' USING ERRCODE='22023'; END IF;
  commission_charge_enabled:=app_private.wallet_job_charge_enabled(pid,j.id,commission_charge_enabled);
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

  if not found or not a.is_active or not a.is_available or (direct_assignment and not a.accepting_jobs) then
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
        or (v.category_code=coalesce(r.vehicle_category_code,j.pricing_vehicle_category_code) AND coalesce(r.vehicle_category_code,j.pricing_vehicle_category_code) IS DISTINCT FROM 'comfort')
        or (target_comfort_capable AND coalesce(r.vehicle_category_code,j.pricing_vehicle_category_code)='comfort' AND app_private.marketplace_comfort_job_eligible(pid,actor,v.id,j.id))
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

  if direct_assignment and not app_private.marketplace_driver_can_receive_job(pid,actor,target_vehicle_id,j.id) then
    raise exception 'DIRECT_ASSIGNMENT_DRIVER_NOT_ELIGIBLE' using errcode='22023';
  end if;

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

  update public.driver_vehicle_assignments
  set is_available=false
  where project_id=pid and driver_user_id=actor and vehicle_id=target_vehicle_id;

  insert into public.job_events(
    project_id,job_id,from_status,to_status,action,actor_kind,actor_user_id,
    operation_idempotency_key,reason,metadata
  )
  values(
    pid,j.id,'published','accepted',event_action,
    case when direct_assignment then 'admin' else 'driver' end,
    operator_id,target_idempotency_key,case when direct_assignment then evidence else null end,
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
    ) || case when direct_assignment then jsonb_build_object(
      'driver_user_id',actor,'confirmation_channel',target_confirmation_channel,
      'expected_price',target_expected_price,'driver_confirmation_attested',true
    ) else '{}'::jsonb end
  );

  return j;
end;
$function$
;

-- Legacy and V2 driver acceptance remain the same public contracts.
CREATE OR REPLACE FUNCTION app_private.accept_job_comfort_core(
 target_job_id uuid,target_vehicle_id text,target_idempotency_key uuid,target_comfort_capable boolean)
 RETURNS public.jobs LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $fn$
 BEGIN
   return app_private.accept_job_with_attested_actor_v1(target_job_id,target_vehicle_id,target_idempotency_key,
     target_comfort_capable,auth.uid(),null,null,null,null,false);
 END;
 $fn$;
 revoke all on function app_private.accept_job_with_attested_actor_v1(uuid,text,uuid,boolean,uuid,uuid,numeric,text,text,boolean)
 from public,anon,authenticated,service_role;
 revoke all on function app_private.accept_job_comfort_core(uuid,text,uuid,boolean)
 from public,anon,authenticated,service_role;

 CREATE FUNCTION public.admin_marketplace_direct_assignment_ready_v1(target_project_id uuid)
 RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $fn$
 BEGIN
   perform app_private.require_project_permission(target_project_id,'marketplace.manage');
   return exists(select 1 from public.projects p where p.id=target_project_id and p.slug='tuktuk-control');
 END;
 $fn$;

 CREATE FUNCTION public.admin_list_marketplace_direct_assignment_drivers_v1(target_project_id uuid,target_job_id uuid)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $fn$
 BEGIN
   if not public.admin_marketplace_direct_assignment_ready_v1(target_project_id) then
     raise exception 'DIRECT_ASSIGNMENT_PROJECT_MISMATCH' using errcode='42501'; end if;
   if not exists(select 1 from public.jobs j join public.service_requests r
     on r.project_id=j.project_id and r.id=j.service_request_id
     where j.project_id=target_project_id and j.id=target_job_id and j.status='published'
       and not j.is_test and j.test_deleted_at is null and j.service_code='passenger'
       and j.assigned_driver_user_id is null and j.assigned_vehicle_id is null
       and (j.expires_at is null or j.expires_at>now()) and r.scheduled_for is null
       and not app_private.marketplace_comfort_job_is_comfort(j.project_id,j.id))
   then raise exception 'DIRECT_ASSIGNMENT_JOB_NOT_ELIGIBLE' using errcode='22023'; end if;
   return coalesce((
     select jsonb_agg(jsonb_build_object('driver_id',a.driver_user_id,'vehicle_id',a.vehicle_id,
       'display_name',p.display_name,'vehicle_label',concat_ws(' ',v.brand,v.model))
       order by p.display_name,a.driver_user_id,a.vehicle_id)
     from public.driver_vehicle_assignments a
     join public.profiles p on p.id=a.driver_user_id
     join public.vehicles v on v.project_id=a.project_id and v.id=a.vehicle_id
     where a.project_id=target_project_id
       and a.is_active and a.is_available and a.accepting_jobs
       and app_private.marketplace_driver_can_receive_job(a.project_id,a.driver_user_id,a.vehicle_id,target_job_id)
   ),'[]'::jsonb);
 END;
 $fn$;

 CREATE FUNCTION public.admin_assign_marketplace_job_attested_v1(
   target_project_id uuid,target_job_id uuid,target_driver_user_id uuid,target_vehicle_id text,
   target_expected_price numeric,target_confirmation_channel text,target_confirmation_evidence text,
   target_driver_confirmed boolean,target_idempotency_key uuid)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $fn$
 DECLARE j public.jobs%rowtype;
 BEGIN
   if not public.admin_marketplace_direct_assignment_ready_v1(target_project_id) then
     raise exception 'DIRECT_ASSIGNMENT_PROJECT_MISMATCH' using errcode='42501'; end if;
   -- The same lock, assignment, billing and immutable job event as driver
   -- acceptance. The server never changes JWT claims or calls a driver RPC.
   j:=app_private.accept_job_with_attested_actor_v1(target_job_id,target_vehicle_id,target_idempotency_key,
      false,target_driver_user_id,target_project_id,target_expected_price,
      target_confirmation_channel,target_confirmation_evidence,target_driver_confirmed);

   -- A replay after the trip finished must not create another alert.
   if j.status='accepted' and j.assigned_driver_user_id=target_driver_user_id then
     update public.notification_outbox o set delivery_status='skipped',
       last_error='Marketplace job assigned directly',next_attempt_at=null
       where o.project_id=j.project_id and o.kind='marketplace_job_available'
         and o.data->>'job_id'=j.id::text and o.delivery_status='pending';
     insert into public.notification_outbox(project_id,user_id,kind,notification_date,dedupe_key,title,body,data)
       values(j.project_id,target_driver_user_id,'marketplace_job_direct_assigned',current_date,
         'direct-assignment:'||j.id::text,'Servicio asignado',
         'Abre Trabajos para coordinar la recogida del servicio que confirmaste.',
         jsonb_build_object('event_type','marketplace_job_direct_assigned','job_id',j.id::text))
       on conflict(project_id,user_id,kind,dedupe_key) do nothing;
   end if;
   return jsonb_build_object('job_id',j.id,'status',j.status,
     'driver_user_id',j.assigned_driver_user_id,'vehicle_id',j.assigned_vehicle_id,
     'final_price',j.final_price);
 END;
 $fn$;

 -- A radar/reminder wave that was already evaluating before the direct
 -- assignment may still try to enqueue. Serialize those inserts with job
 -- acceptance and suppress them only for attested direct assignments.
 CREATE FUNCTION app_private.guard_marketplace_direct_assignment_notice_v1()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $fn$
 DECLARE target_id uuid;
 BEGIN
   if new.kind <> 'marketplace_job_available' or new.data->>'job_id' is null
       or new.data->>'job_id' !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
   then return new; end if;
   target_id:=(new.data->>'job_id')::uuid;
   perform 1 from public.jobs j where j.project_id=new.project_id and j.id=target_id and not j.is_test for share;
   if found and exists(select 1 from public.job_events e
     where e.project_id=new.project_id and e.job_id=target_id and e.action='admin_assign_attested')
   then return null; end if;
   return new;
 END;
 $fn$;
 revoke all on function app_private.guard_marketplace_direct_assignment_notice_v1() from public,anon,authenticated,service_role;
 create trigger guard_direct_assignment_notice_v1
 before insert on public.notification_outbox
 for each row when (new.kind='marketplace_job_available')
 execute function app_private.guard_marketplace_direct_assignment_notice_v1();

 revoke all on function public.admin_marketplace_direct_assignment_ready_v1(uuid),
 public.admin_list_marketplace_direct_assignment_drivers_v1(uuid,uuid),
 public.admin_assign_marketplace_job_attested_v1(uuid,uuid,uuid,text,numeric,text,text,boolean,uuid)
 from public,anon,authenticated,service_role;
 grant execute on function public.admin_marketplace_direct_assignment_ready_v1(uuid),
 public.admin_list_marketplace_direct_assignment_drivers_v1(uuid,uuid),
 public.admin_assign_marketplace_job_attested_v1(uuid,uuid,uuid,text,numeric,text,text,boolean,uuid)
 to authenticated;
 commit;
