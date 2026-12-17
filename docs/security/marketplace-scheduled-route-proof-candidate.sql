-- Candidate, NOT a migration. This adapter records geometry only; it never
-- quotes, assigns or publishes a job. The fixed fare stays on the reservation.
begin;
create table app_private.marketplace_scheduled_route_proofs (
  reservation_id uuid primary key,
  project_id uuid not null,
  id uuid not null unique default gen_random_uuid(),
  actor_user_id uuid not null,
  origin_lat numeric not null, origin_lng numeric not null,
  destination_lat numeric not null, destination_lng numeric not null,
  distance_m integer not null check (distance_m between 1 and 500000),
  duration_seconds integer not null check (duration_seconds between 1 and 86400),
  verified_at timestamptz not null default clock_timestamp(),
  foreign key (project_id, reservation_id)
    references app_private.marketplace_scheduled_assignments(project_id,id)
    on delete restrict
);
alter table app_private.marketplace_scheduled_route_proofs enable row level security;
revoke all on table app_private.marketplace_scheduled_route_proofs from public,anon,authenticated;

create function public.admin_marketplace_scheduled_route_points(
  p_project_id uuid, p_reservation_id uuid
) returns jsonb language plpgsql security definer set search_path='' as $fn$
declare
  actor uuid;
  a app_private.marketplace_scheduled_assignments%rowtype;
begin
  actor := app_private.marketplace_scheduled_admin_actor(p_project_id);
  if not app_private.marketplace_scheduled_assignments_enabled(p_project_id) then
    raise exception 'SCHEDULED_ASSIGNMENT_DISABLED' using errcode='42501';
  end if;
  select * into a from app_private.marketplace_scheduled_assignments
    where project_id=p_project_id and id=p_reservation_id;
  if not found or a.status<>'pending' or a.pickup_at<=clock_timestamp() then
    raise exception 'SCHEDULED_ROUTE_NOT_PENDING' using errcode='22023';
  end if;
  return jsonb_build_object('origin_lat', a.origin_lat, 'origin_lng', a.origin_lng,
    'destination_lat', a.destination_lat, 'destination_lng', a.destination_lng,
    'verified_route_id', (select p.id from app_private.marketplace_scheduled_route_proofs p
      where p.project_id=a.project_id and p.reservation_id=a.id));
end
$fn$;
revoke all on function public.admin_marketplace_scheduled_route_points(uuid,uuid) from public,anon,authenticated;
grant execute on function public.admin_marketplace_scheduled_route_points(uuid,uuid) to authenticated;

create function public.service_record_marketplace_scheduled_route(
  p_project_id uuid, p_reservation_id uuid, p_actor uuid,
  p_origin_lat numeric, p_origin_lng numeric, p_destination_lat numeric, p_destination_lng numeric,
  p_distance_m integer, p_duration_seconds integer
) returns uuid language plpgsql security definer set search_path='' as $fn$
declare
  a app_private.marketplace_scheduled_assignments%rowtype;
  proof_id uuid;
begin
  -- The gateway calls this only after operator authentication and the two
  -- project permissions in admin_marketplace_scheduled_route_points.
  if p_actor is null or not app_private.marketplace_scheduled_assignments_enabled(p_project_id) then
    raise exception 'SCHEDULED_ASSIGNMENT_DISABLED' using errcode='42501';
  end if;
  select * into a from app_private.marketplace_scheduled_assignments
    where project_id=p_project_id and id=p_reservation_id for update;
  if not found or a.status<>'pending' or a.pickup_at<=clock_timestamp() then
    raise exception 'SCHEDULED_ROUTE_NOT_PENDING' using errcode='22023';
  end if;
  if row(a.origin_lat,a.origin_lng,a.destination_lat,a.destination_lng)
     is distinct from row(p_origin_lat,p_origin_lng,p_destination_lat,p_destination_lng) then
    raise exception 'SCHEDULED_ROUTE_CHANGED' using errcode='22023';
  end if;
  if p_distance_m is null or p_distance_m not between 1 and 500000
     or p_duration_seconds is null or p_duration_seconds not between 1 and 86400 then
    raise exception 'SCHEDULED_ROUTE_PROVIDER_INVALID' using errcode='22023';
  end if;
  insert into app_private.marketplace_scheduled_route_proofs(
    reservation_id,project_id,actor_user_id,origin_lat,origin_lng,destination_lat,destination_lng,
    distance_m,duration_seconds
  ) values(
    a.id,a.project_id,p_actor,a.origin_lat,a.origin_lng,a.destination_lat,a.destination_lng,
    p_distance_m,p_duration_seconds
  ) on conflict (reservation_id) do nothing returning id into proof_id;
  if proof_id is null then
    select p.id into proof_id from app_private.marketplace_scheduled_route_proofs p
      where p.project_id=a.project_id and p.reservation_id=a.id;
  end if;
  return proof_id;
end
$fn$;
revoke all on function public.service_record_marketplace_scheduled_route(uuid,uuid,uuid,numeric,numeric,numeric,numeric,integer,integer) from public,anon,authenticated;
grant execute on function public.service_record_marketplace_scheduled_route(uuid,uuid,uuid,numeric,numeric,numeric,numeric,integer,integer) to service_role;
commit;
