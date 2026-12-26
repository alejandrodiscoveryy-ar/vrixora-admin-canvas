begin;

-- For a private, accepted reservation only. Use the authoritative reservation
-- and accepted link, never a local clock, guessed ETA, or simulated pickup.
create or replace function app_private.marketplace_private_scheduled_finish_at(
  target_job_id uuid, target_driver_id uuid
) returns timestamptz
language sql stable set search_path='' as $$
  select greatest(a.pickup_at,a.responded_at,l.created_at) + make_interval(mins=>a.duration_minutes)
  from public.jobs j
  join public.projects p on p.id=j.project_id and p.slug='tuktuk-control'
  join public.service_requests sr on sr.project_id=j.project_id and sr.id=j.service_request_id
  join app_private.marketplace_scheduled_commercial_links l
    on l.project_id=j.project_id and l.job_id=j.id
    and l.driver_id=j.assigned_driver_user_id and l.vehicle_id=j.assigned_vehicle_id
  join app_private.marketplace_scheduled_assignments a
    on a.project_id=l.project_id and a.id=l.assignment_id and a.driver_id=l.driver_id
    and a.customer_id=sr.customer_id and a.pickup_at=sr.scheduled_for
  where j.id=target_job_id and j.assigned_driver_user_id=target_driver_id
    and j.status in ('accepted','en_route') and j.published_at is null
    and j.test_deleted_at is null and a.status='accepted'
    and sr.details->>'booking_channel'='admin_customer_care_scheduled'
    and app_private.marketplace_scheduled_pilot_driver_live(j.project_id,target_driver_id)
$$;
revoke all on function app_private.marketplace_private_scheduled_finish_at(uuid,uuid)
  from public,anon,authenticated;

-- Amend only the existing status guard. Abort on source drift, and keep the
-- canonical actor authorization, job locking, dedupe, ledger and events intact.
do $migration$
declare
  fn regprocedure := 'app_private.finish_marketplace_job_core(uuid,text,uuid,uuid,text,uuid)'::regprocedure;
  original text;
  candidate text;
  guard constant text := $old$  elsif j.status not in ('en_route','pickup','in_progress') then
    -- A customer or driver cannot finish an accepted-but-not-started booking.
    raise exception 'INVALID_JOB_TRANSITION' using errcode='22023';
  end if;$old$;
  replacement constant text := $new$  elsif target_actor_kind='driver' and clean_reason='private_scheduled_driver_attested_completion' then
    if not coalesce(app_private.marketplace_private_scheduled_finish_at(j.id,target_actor_user_id)
        <= clock_timestamp(),false) then
      raise exception 'SCHEDULED_MANUAL_FINISH_NOT_READY' using errcode='22023';
    end if;
  elsif j.status not in ('en_route','pickup','in_progress') then
    -- A customer or driver cannot finish an accepted-but-not-started booking.
    raise exception 'INVALID_JOB_TRANSITION' using errcode='22023';
  end if;$new$;
begin
  original:=pg_get_functiondef(fn);
  if strpos(original,replacement)>0 then return; end if;
  if length(original)-length(replace(original,guard,''))<>length(guard) then
    raise exception 'SCHEDULED_MANUAL_FINISH_CORE_GUARD_DRIFT';
  end if;
  candidate:=replace(original,guard,replacement);
  execute candidate;
end;
$migration$;

create or replace function public.driver_marketplace_scheduled_manual_finish_policy(target_job_id uuid)
returns jsonb language sql stable security definer set search_path='' as $$
 select case when x.eligible_at is null then '{}'::jsonb else jsonb_build_object(
   'eligible_at',x.eligible_at,'server_now',statement_timestamp(),
   'allowed',x.eligible_at<=statement_timestamp()) end
 from (select app_private.marketplace_private_scheduled_finish_at(target_job_id,auth.uid()) eligible_at) x
$$;

create or replace function public.driver_finish_private_scheduled_job_with_rating(
  target_job_id uuid, target_stars smallint, target_internal_note text,
  target_idempotency_key uuid, target_confirmed_completed boolean
) returns jsonb language plpgsql security definer set search_path='' as $$
declare
 actor uuid:=auth.uid();
 j public.jobs%rowtype;
 existing public.marketplace_driver_customer_ratings%rowtype;
 linked_customer uuid;
 clean_note text:=nullif(btrim(target_internal_note),'');
 recovery_reason constant text:='private_scheduled_driver_attested_completion';
begin
 if actor is null then raise exception 'AUTHENTICATION_REQUIRED' using errcode='42501'; end if;
 if target_confirmed_completed is not true then
   raise exception 'SCHEDULED_MANUAL_FINISH_CONFIRMATION_REQUIRED' using errcode='22023';
 end if;
 if target_job_id is null or target_idempotency_key is null then
   raise exception 'SCHEDULED_MANUAL_FINISH_ID_REQUIRED' using errcode='22023';
 end if;
 if target_stars is null or target_stars not between 1 and 5 then
   raise exception 'RATING_STARS_INVALID' using errcode='22023';
 end if;
 if char_length(clean_note)>1000 then
   raise exception 'RATING_INTERNAL_NOTE_TOO_LONG' using errcode='22023';
 end if;

 -- Same lock as the canonical completion and existing rating RPC.
 select j0.* into j from public.jobs j0
 join public.projects p on p.id=j0.project_id and p.slug='tuktuk-control'
 where j0.id=target_job_id and j0.assigned_driver_user_id=actor
   and j0.test_deleted_at is null
 for update of j0;
 if not found then raise exception 'ACCESS_DENIED' using errcode='42501'; end if;

 if j.status='settled' then
   -- A network retry after the response is lost must never charge again.
   select r.* into existing
   from public.marketplace_driver_customer_ratings r
   join public.job_events e on e.project_id=r.project_id and e.job_id=r.job_id
      and e.operation_idempotency_key=r.idempotency_key
      and e.action='finish_service' and e.actor_kind='driver'
      and e.actor_user_id=r.driver_user_id and e.reason=recovery_reason
   where r.project_id=j.project_id and r.job_id=j.id and r.driver_user_id=actor
     and r.idempotency_key=target_idempotency_key;
   if found and existing.stars=target_stars and existing.internal_note is not distinct from clean_note then
     return jsonb_build_object('job_id',j.id,'status','settled','repeated',true);
   end if;
   raise exception 'SCHEDULED_MANUAL_FINISH_ALREADY_SETTLED' using errcode='22023';
 end if;

 if not coalesce(app_private.marketplace_private_scheduled_finish_at(j.id,actor)
        <= clock_timestamp(),false) then
   raise exception 'SCHEDULED_MANUAL_FINISH_NOT_READY' using errcode='22023';
 end if;
 select sr.customer_id into strict linked_customer from public.service_requests sr
  where sr.project_id=j.project_id and sr.id=j.service_request_id;
 -- Store rating and close in one transaction: either both commit or neither.
 insert into public.marketplace_driver_customer_ratings(
   project_id,job_id,customer_id,driver_user_id,stars,internal_note,idempotency_key
 ) values(j.project_id,j.id,linked_customer,actor,target_stars,clean_note,target_idempotency_key);
 j:=app_private.finish_marketplace_job_core(j.id,'driver',actor,null,recovery_reason,target_idempotency_key);
 if j.status<>'settled' then raise exception 'SCHEDULED_MANUAL_FINISH_NOT_SETTLED' using errcode='22023'; end if;
 return jsonb_build_object('job_id',j.id,'status',j.status,'repeated',false);
end
$$;

revoke all on function public.driver_marketplace_scheduled_manual_finish_policy(uuid)
  from public,anon,authenticated;
revoke all on function public.driver_finish_private_scheduled_job_with_rating(uuid,smallint,text,uuid,boolean)
  from public,anon,authenticated;
grant execute on function public.driver_marketplace_scheduled_manual_finish_policy(uuid) to authenticated;
grant execute on function public.driver_finish_private_scheduled_job_with_rating(uuid,smallint,text,uuid,boolean) to authenticated;

commit;
