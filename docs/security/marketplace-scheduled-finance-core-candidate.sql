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
create or replace function public.accept_job(target_job_id uuid,target_vehicle_id text,target_idempotency_key uuid)
returns public.jobs language sql security definer set search_path='' as $$
  select app_private.accept_marketplace_job_core_v_schedule(target_job_id,target_vehicle_id,target_idempotency_key,null)
$$;
revoke all on function public.accept_job(uuid,text,uuid) from public,anon;
grant execute on function public.accept_job(uuid,text,uuid) to authenticated;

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
