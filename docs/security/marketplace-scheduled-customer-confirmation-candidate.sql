-- Candidate only. Records an operator's verification that the client agreed
-- to this exact scheduled price and time. It does NOT send any message.
begin;
create table app_private.marketplace_scheduled_customer_confirmations (
  project_id uuid not null,
  reservation_id uuid primary key,
  price_cup integer not null check (price_cup between 1 and 100000),
  pickup_at timestamptz not null,
  channel text not null check (channel in ('phone','whatsapp','sms','in_person')),
  recorded_by uuid not null references public.profiles(id),
  recorded_at timestamptz not null default clock_timestamp(),
  foreign key (project_id,reservation_id)
    references app_private.marketplace_scheduled_assignments(project_id,id)
    on delete restrict
);
alter table app_private.marketplace_scheduled_customer_confirmations enable row level security;
revoke all on app_private.marketplace_scheduled_customer_confirmations from public,anon,authenticated;

create function public.admin_record_marketplace_scheduled_customer_confirmation(
  p_project_id uuid,p_reservation_id uuid,p_price_cup integer,p_pickup_at timestamptz,p_channel text
) returns jsonb language plpgsql security definer set search_path='' as $fn$
declare
  actor uuid;
  a app_private.marketplace_scheduled_assignments%rowtype;
  receipt app_private.marketplace_scheduled_customer_confirmations%rowtype;
begin
  actor := app_private.marketplace_scheduled_admin_actor(p_project_id);
  if not app_private.marketplace_scheduled_assignments_enabled(p_project_id) then
    raise exception 'SCHEDULED_ASSIGNMENT_DISABLED' using errcode='42501';
  end if;
  select * into a from app_private.marketplace_scheduled_assignments
    where project_id=p_project_id and id=p_reservation_id for update;
  if not found or a.status<>'pending' or a.pickup_at<=clock_timestamp() then
    raise exception 'SCHEDULED_CONSENT_NOT_PENDING' using errcode='22023';
  end if;
  if row(a.price_cup,a.pickup_at) is distinct from row(p_price_cup,p_pickup_at)
     or p_channel is null or p_channel not in ('phone','whatsapp','sms','in_person') then
    raise exception 'SCHEDULED_CONSENT_MISMATCH' using errcode='22023';
  end if;
  insert into app_private.marketplace_scheduled_customer_confirmations(
    project_id,reservation_id,price_cup,pickup_at,channel,recorded_by
  ) values(a.project_id,a.id,a.price_cup,a.pickup_at,p_channel,actor)
  on conflict (reservation_id) do nothing;
  select * into receipt from app_private.marketplace_scheduled_customer_confirmations
    where project_id=a.project_id and reservation_id=a.id;
  return jsonb_build_object('reservation_id',receipt.reservation_id,
    'recorded_at',receipt.recorded_at,'channel',receipt.channel);
end
$fn$;
revoke all on function public.admin_record_marketplace_scheduled_customer_confirmation(uuid,uuid,integer,timestamptz,text) from public,anon,authenticated;
grant execute on function public.admin_record_marketplace_scheduled_customer_confirmation(uuid,uuid,integer,timestamptz,text) to authenticated;
commit;
