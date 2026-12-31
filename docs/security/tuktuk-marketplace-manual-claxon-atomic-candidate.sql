-- SOURCE ONLY. No production application, grant change, or data migration.
-- Exact currently installed advance RPC; only explicit driver mark_pickup
-- is combined with service start. Existing GPS arrival trigger and legacy
-- start_en_route, start_service, complete_service, wallet/rating stay unchanged.
begin;
create or replace function public.advance_my_marketplace_job(
  target_job_id uuid,target_action text,target_idempotency_key uuid
) returns public.jobs language plpgsql security definer set search_path='' as $function$
declare
  actor uuid:=auth.uid(); pid uuid; j public.jobs%rowtype;
  e public.job_events%rowtype; expected text; next_status text;
  route_key uuid; service_key uuid; has_manual_arrival boolean:=false;
begin
  if actor is null then raise exception 'AUTHENTICATION_REQUIRED' using errcode='42501'; end if;
  if target_idempotency_key is null then raise exception 'IDEMPOTENCY_KEY_REQUIRED' using errcode='22023'; end if;
  if target_action is null or target_action not in ('start_en_route','mark_pickup','start_service','complete_service') then
    raise exception 'INVALID_JOB_ACTION' using errcode='22023';
  end if;
  select id into pid from public.projects where slug='tuktuk-control';
  select * into j from public.jobs where project_id=pid and id=target_job_id for update;
  if not found then raise exception 'JOB_NOT_FOUND' using errcode='P0002'; end if;
  if j.assigned_driver_user_id is distinct from actor then
    raise exception 'JOB_NOT_ASSIGNED_TO_ACTOR' using errcode='42501';
  end if;
  if j.test_deleted_at is not null then raise exception 'JOB_NOT_AVAILABLE' using errcode='22023'; end if;
  -- This path now requires the actor's rating; old APKs cannot bypass it.
  if target_action='complete_service' then
    -- APK legacy: asks for service completion before displaying its rating sheet.
    -- This is a non-mutating preflight, not a financial or status completion.
    -- Only the subsequent saved rating can settle and charge the job.
    if j.status='in_progress' then
      if exists (
        select 1 from public.job_events as preflight_event
        where preflight_event.project_id=pid and preflight_event.operation_idempotency_key=target_idempotency_key
      ) then
        raise exception 'IDEMPOTENCY_KEY_REUSED_WITH_DIFFERENT_OPERATION'
          using errcode='22023';
      end if;
      return j;
    end if;
    return app_private.finish_marketplace_job_core(
      target_job_id,'driver',actor,null,null,target_idempotency_key
    );
  end if;
  -- The manual claxon is one explicit confirmation. GPS uses a separate
  -- trigger which still performs only en_route -> pickup; it cannot enter this branch.
  if target_action='mark_pickup' then
    -- Preserve the historical supplied key on mark_pickup itself when it occurs.
    -- When GPS or an earlier legacy action already announced arrival, use that
    -- key on the single start_service event, tagged to distinguish it from the
    -- legacy start_service RPC's own idempotency domain.
    select * into e from public.job_events where project_id=pid and operation_idempotency_key=target_idempotency_key;
    if found then
      if e.job_id is distinct from j.id or e.actor_user_id is distinct from actor or e.actor_kind<>'driver' then
        raise exception 'IDEMPOTENCY_KEY_REUSED_WITH_DIFFERENT_OPERATION' using errcode='22023';
      end if;
      if e.action='mark_pickup' and e.from_status='en_route' and e.to_status='pickup' then
        has_manual_arrival:=true;
        -- Existing successful replay, including legacy historical completion.
        if j.status<>'pickup' then
          if j.status in ('accepted','en_route') then raise exception 'INVALID_JOB_TRANSITION' using errcode='22023';end if;
          return j;
        end if;
      elsif e.action='start_service' and e.from_status='pickup' and e.to_status='in_progress'
        and e.metadata->>'manual_claxon_confirmation'='true'
        and e.metadata->>'manual_claxon_key'=target_idempotency_key::text then
        if j.status in ('accepted','en_route','pickup') then raise exception 'INVALID_JOB_TRANSITION' using errcode='22023';end if;
        return j;
      else
        raise exception 'IDEMPOTENCY_KEY_REUSED_WITH_DIFFERENT_OPERATION' using errcode='22023';
      end if;
    end if;
    -- Active exact assignment, not merely a claimed job ID. Respect job-first
    -- locking like the existing finish/cancel paths; all writes remain atomic.
    perform 1 from public.job_assignments a
      where a.project_id=pid and a.job_id=j.id and a.driver_user_id=actor
        and a.vehicle_id=j.assigned_vehicle_id and a.completed_at is null and a.cancelled_at is null for share;
    if not found then raise exception 'JOB_NOT_ASSIGNED_TO_ACTOR' using errcode='42501';end if;
    if j.status='in_progress' then return j;end if;
    if j.status not in ('accepted','en_route','pickup') then raise exception 'INVALID_JOB_TRANSITION' using errcode='22023';end if;
    route_key:=md5('marketplace:manual-claxon:v1:'||target_idempotency_key::text||':start_en_route')::uuid;
    service_key:=md5('marketplace:manual-claxon:v1:'||target_idempotency_key::text||':start_service')::uuid;
    if route_key=target_idempotency_key or service_key=target_idempotency_key or service_key=route_key then
      raise exception 'IDEMPOTENCY_KEY_REUSED_WITH_DIFFERENT_OPERATION' using errcode='22023';
    end if;
    if j.status='accepted' then
      if exists(select 1 from public.service_requests r where r.project_id=pid and r.id=j.service_request_id and r.scheduled_for>clock_timestamp()) then
        raise exception 'SCHEDULED_DEPARTURE_NOT_DUE' using errcode='22023';
      end if;
      -- Reuse the established transition, including scheduled vehicle guard.
      j:=public.advance_my_marketplace_job(j.id,'start_en_route',route_key);
      if j.status<>'en_route' then raise exception 'INVALID_JOB_TRANSITION' using errcode='22023';end if;
    end if;
    if j.status='en_route' then
      if not app_private.marketplace_job_transition_allowed('en_route','pickup','driver') then raise exception 'INVALID_JOB_TRANSITION' using errcode='22023';end if;
      update public.jobs set status='pickup',state_version=state_version+1
        where project_id=pid and id=j.id returning * into j;
      insert into public.job_events(project_id,job_id,from_status,to_status,action,actor_kind,actor_user_id,operation_idempotency_key)
        values(pid,j.id,'en_route','pickup','mark_pickup','driver',actor,target_idempotency_key);
      has_manual_arrival:=true;
    end if;
    if j.status<>'pickup' or not app_private.marketplace_job_transition_allowed('pickup','in_progress','driver') then
      raise exception 'INVALID_JOB_TRANSITION' using errcode='22023';
    end if;
    -- If arrival already existed, no second pickup transition, event or alert.
    -- A pre-migration manual retry may have the supplied key on the old
    -- arrival event; use the same derived start key as a new atomic click.
    if not has_manual_arrival then service_key:=target_idempotency_key;end if;
    if exists(select 1 from public.job_events where project_id=pid and operation_idempotency_key=service_key) then
      raise exception 'IDEMPOTENCY_KEY_REUSED_WITH_DIFFERENT_OPERATION' using errcode='22023';
    end if;
    update public.jobs set status='in_progress',state_version=state_version+1
      where project_id=pid and id=j.id returning * into j;
    insert into public.job_events(project_id,job_id,from_status,to_status,action,actor_kind,actor_user_id,operation_idempotency_key,metadata)
      values(pid,j.id,'pickup','in_progress','start_service','driver',actor,service_key,
        jsonb_build_object('manual_claxon_confirmation',true,'manual_claxon_key',target_idempotency_key::text));
    return j;
  end if;
  select * into e from public.job_events where project_id=pid and operation_idempotency_key=target_idempotency_key;
  if found then
    if e.job_id=j.id and e.actor_user_id=actor and e.action=target_action then return j; end if;
    raise exception 'IDEMPOTENCY_KEY_REUSED_WITH_DIFFERENT_OPERATION' using errcode='22023';
  end if;
  if target_action='start_en_route' then expected:='accepted'; next_status:='en_route';
  elsif target_action='mark_pickup' then expected:='en_route'; next_status:='pickup';
  else expected:='pickup'; next_status:='in_progress'; end if;
  if j.status<>expected or not app_private.marketplace_job_transition_allowed(expected,next_status,'driver') then
    raise exception 'INVALID_JOB_TRANSITION' using errcode='22023';
  end if;
  update public.jobs set status=next_status,state_version=state_version+1
    where project_id=pid and id=j.id returning * into j;
  insert into public.job_events(project_id,job_id,from_status,to_status,action,actor_kind,actor_user_id,operation_idempotency_key)
    values(pid,j.id,expected,next_status,target_action,'driver',actor,target_idempotency_key);
  return j;
end;
$function$;
commit;
