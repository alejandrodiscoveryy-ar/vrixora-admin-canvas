-- Draft: no cron, no backfill, no opt-in rows; the delivery worker must be updated first.
begin;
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
commit;
