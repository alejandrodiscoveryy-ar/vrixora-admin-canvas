-- Phase A: dormant additive schema and private APIs. MANUAL REVIEW ARTIFACT: not a Supabase migration.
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

-- BEGIN SOURCE: docs/security/marketplace-scheduled-route-proof-candidate.sql
-- Candidate, NOT a migration. This adapter records geometry only; it never
-- quotes, assigns or publishes a job. The fixed fare stays on the reservation.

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
-- END SOURCE: docs/security/marketplace-scheduled-route-proof-candidate.sql

-- BEGIN SOURCE: docs/security/marketplace-scheduled-customer-confirmation-candidate.sql
-- Candidate only. Records an operator's verification that the client agreed
-- to this exact scheduled price and time. It does NOT send any message.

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
-- END SOURCE: docs/security/marketplace-scheduled-customer-confirmation-candidate.sql

-- BEGIN SOURCE: docs/security/marketplace-scheduled-commercial-bridge-candidate.sql
-- Draft only. No live changes. A separately reviewed canonical adapter is mandatory.

create table app_private.marketplace_scheduled_commercial_policy (
 project_id uuid primary key references public.projects(id), enabled boolean not null default false
);
alter table app_private.marketplace_scheduled_commercial_policy enable row level security;
revoke all on app_private.marketplace_scheduled_commercial_policy from public,anon,authenticated;

create table app_private.marketplace_scheduled_commercial_links (
 assignment_id uuid primary key references app_private.marketplace_scheduled_assignments(id),
 project_id uuid not null, job_id uuid not null, driver_id uuid not null, vehicle_id text not null,
 route_proof_id uuid not null unique, idempotency_key uuid not null, created_at timestamptz not null default now(),
 unique (project_id,job_id), unique(project_id,idempotency_key),
 foreign key (project_id,job_id) references public.jobs(project_id,id)
);
alter table app_private.marketplace_scheduled_commercial_links enable row level security;
revoke all on app_private.marketplace_scheduled_commercial_links from public,anon,authenticated;

create function public.driver_confirm_marketplace_scheduled_commercial(
 p_assignment_id uuid, p_vehicle_id text, p_idempotency_key uuid
) returns jsonb language plpgsql security definer set search_path='' as $fn$
declare
 actor uuid:=auth.uid(); a app_private.marketplace_scheduled_assignments%rowtype;
 link app_private.marketplace_scheduled_commercial_links%rowtype; output_job uuid; proof_id uuid;
begin
 if actor is null then raise exception 'AUTH_REQUIRED' using errcode='42501'; end if;
 if p_vehicle_id is null or btrim(p_vehicle_id)='' or p_idempotency_key is null then
   raise exception 'SCHEDULED_COMMERCIAL_INPUT_REQUIRED' using errcode='22023';
 end if;
 select * into a from app_private.marketplace_scheduled_assignments
 where id=p_assignment_id and driver_id=actor;
 if not found then raise exception 'SCHEDULED_ASSIGNMENT_NOT_FOUND' using errcode='P0002'; end if;
 if not app_private.marketplace_scheduled_assignments_enabled(a.project_id)
    or not exists(select 1 from app_private.marketplace_scheduled_commercial_policy
                    where project_id=a.project_id and enabled)
    or to_regprocedure('app_private.marketplace_scheduled_canonical_accept_v1(uuid,text,uuid,uuid)') is null then
   raise exception 'SCHEDULED_COMMERCIAL_DISABLED' using errcode='42501';
 end if;
 perform pg_advisory_xact_lock(hashtextextended('scheduled-assignment:driver:'||actor::text,0));
 perform pg_advisory_xact_lock(hashtextextended('scheduled-assignment:customer:'||a.customer_id::text,0));
 perform pg_advisory_xact_lock(hashtextextended('scheduled-commercial:key:'||a.project_id::text||':'||p_idempotency_key::text,0));
 select * into a from app_private.marketplace_scheduled_assignments
 where id=p_assignment_id and driver_id=actor for update;
 select * into link from app_private.marketplace_scheduled_commercial_links where assignment_id=a.id;
 if found then
  if row(link.idempotency_key,link.vehicle_id) is distinct from
     row(p_idempotency_key,p_vehicle_id) then
   raise exception 'SCHEDULED_COMMERCIAL_REPLAY_MISMATCH' using errcode='22023';
  end if;
  return jsonb_build_object('job_id',link.job_id,'status','accepted','repeated',true);
 end if;
 if a.status<>'pending' or a.pickup_at<=clock_timestamp() then
  raise exception 'SCHEDULED_COMMERCIAL_NOT_PENDING' using errcode='22023';
 end if;
 select p.id into proof_id from app_private.marketplace_scheduled_route_proofs p
 where p.project_id=a.project_id and p.reservation_id=a.id
   and row(p.origin_lat,p.origin_lng,p.destination_lat,p.destination_lng)
       is not distinct from row(a.origin_lat,a.origin_lng,a.destination_lat,a.destination_lng);
 if proof_id is null then raise exception 'SCHEDULED_ROUTE_PROOF_REQUIRED' using errcode='42501'; end if;
 if not exists(select 1 from app_private.marketplace_scheduled_customer_confirmations c
    where c.project_id=a.project_id and c.reservation_id=a.id
      and c.price_cup=a.price_cup and c.pickup_at=a.pickup_at) then
   raise exception 'SCHEDULED_CUSTOMER_CONFIRMATION_REQUIRED' using errcode='42501';
 end if;
 if exists(select 1 from app_private.marketplace_scheduled_commercial_links
    where (project_id=a.project_id and idempotency_key=p_idempotency_key) or route_proof_id=proof_id) then
  raise exception 'SCHEDULED_COMMERCIAL_REPLAY_MISMATCH' using errcode='22023';
 end if;
 if not app_private.marketplace_scheduled_driver_eligible(a.project_id,actor,a.vehicle_code)
   or not exists(select 1 from public.driver_vehicle_assignments x
     join public.vehicles v on v.project_id=x.project_id and v.id=x.vehicle_id
     join public.vehicle_services s on s.project_id=v.project_id and s.vehicle_id=v.id
     where x.project_id=a.project_id and x.driver_user_id=actor and x.vehicle_id=p_vehicle_id
       and x.is_active and v.marketplace_status='active' and v.deleted_at is null and v.category_code=a.vehicle_code
       and s.service_code='passenger' and s.enabled)
 then raise exception 'SCHEDULED_ASSIGNMENT_DRIVER_INELIGIBLE' using errcode='22023'; end if;
 -- Adapter MUST consume customer-confirmed fixed fare/route proof bound to a.id;
 -- reserve commission via canonical code; never publish, enqueue, or seize availability.
 execute 'select app_private.marketplace_scheduled_canonical_accept_v1($1,$2,$3,$4)'
   into output_job using a.id,p_vehicle_id,proof_id,p_idempotency_key;
 if output_job is null or not exists (
   select 1 from public.jobs j
   join public.service_requests q on q.project_id=j.project_id and q.id=j.service_request_id
   join public.job_assignments ja on ja.project_id=j.project_id and ja.job_id=j.id
   where j.project_id=a.project_id and j.id=output_job and j.status='accepted' and not j.is_test
     and j.assigned_driver_user_id=actor and j.assigned_vehicle_id=p_vehicle_id
     and j.final_price=a.price_cup and j.currency='CUP'
     and q.customer_id=a.customer_id and q.scheduled_for=a.pickup_at
     and ja.driver_user_id=actor and ja.vehicle_id=p_vehicle_id
     and ja.acceptance_idempotency_key=p_idempotency_key
 ) then raise exception 'SCHEDULED_COMMERCIAL_ADAPTER_POSTCONDITION'; end if;
 -- The canonical core requires the adapter to prebind this relationship
 -- in the same transaction. Fail closed if an adapter returns a bare job.
 if not exists(select 1 from app_private.marketplace_scheduled_commercial_links l
     where l.assignment_id=a.id and l.project_id=a.project_id and l.job_id=output_job
       and l.driver_id=actor and l.vehicle_id=p_vehicle_id and l.route_proof_id=proof_id
       and l.idempotency_key=p_idempotency_key) then
   raise exception 'SCHEDULED_COMMERCIAL_LINK_POSTCONDITION';
 end if;
 update app_private.marketplace_scheduled_assignments
   set status='accepted',responded_at=clock_timestamp() where id=a.id;
 return jsonb_build_object('job_id',output_job,'status','accepted','repeated',false);
end
$fn$;
revoke all on function public.driver_confirm_marketplace_scheduled_commercial(uuid,text,uuid) from public,anon,authenticated;
grant execute on function public.driver_confirm_marketplace_scheduled_commercial(uuid,text,uuid) to authenticated;
-- END SOURCE: docs/security/marketplace-scheduled-commercial-bridge-candidate.sql

-- BEGIN SOURCE: docs/security/marketplace-scheduled-wallet-snapshot-candidate.sql
-- Candidate only. Freeze the canonical wallet transition decision for a
-- verified private job that never goes through public fleet publication.

alter table app_private.marketplace_scheduled_commercial_links
  add column wallet_charge_snapshot boolean;

create function app_private.capture_marketplace_scheduled_wallet_snapshot(p_job_id uuid)
returns boolean language plpgsql security definer set search_path='' as $fn$
declare link app_private.marketplace_scheduled_commercial_links%rowtype;
  j public.jobs%rowtype;
  v_enabled boolean;
  v_rate numeric;
begin
  select * into link from app_private.marketplace_scheduled_commercial_links l
    where l.job_id=p_job_id and l.driver_id=auth.uid() for update;
  if not found then raise exception 'SCHEDULED_CANONICAL_LINK_REQUIRED' using errcode='42501'; end if;
  select * into j from public.jobs where project_id=link.project_id and id=link.job_id for update;
  if not found or j.is_test or j.status<>'requested' then
    raise exception 'SCHEDULED_COMMERCIAL_NOT_PENDING' using errcode='22023';
  end if;
  if not exists (select 1 from app_private.marketplace_scheduled_commercial_policy p
     where p.project_id=link.project_id and p.enabled) or not exists (
    select 1 from app_private.marketplace_scheduled_assignments a
    join app_private.marketplace_scheduled_route_proofs r
      on r.project_id=a.project_id and r.reservation_id=a.id and r.id=link.route_proof_id
    join app_private.marketplace_scheduled_customer_confirmations c
      on c.project_id=a.project_id and c.reservation_id=a.id and c.price_cup=a.price_cup
      and c.pickup_at=a.pickup_at
    join public.service_requests q
      on q.project_id=a.project_id and q.id=j.service_request_id
    where a.project_id=link.project_id and a.id=link.assignment_id and a.driver_id=link.driver_id
      and a.status='pending' and a.pickup_at>clock_timestamp()
      and a.price_cup=j.final_price and q.customer_id=a.customer_id and q.scheduled_for=a.pickup_at
  ) then raise exception 'SCHEDULED_COMMERCIAL_EVIDENCE_REQUIRED' using errcode='42501'; end if;
  select f.commission_enabled, f.commission_rate into v_enabled,v_rate
    from public.project_marketplace_financial_settings f
    where f.project_id=j.project_id for share;
  if not found or v_enabled is null or v_rate is null
     or (v_enabled and j.commission_rate_snapshot is distinct from v_rate) then
    raise exception 'SCHEDULED_WALLET_POLICY_CHANGED' using errcode='40001';
  end if;
  update app_private.marketplace_scheduled_commercial_links l
    set wallet_charge_snapshot=v_enabled
    where l.assignment_id=link.assignment_id and l.wallet_charge_snapshot is null;
  return coalesce(link.wallet_charge_snapshot,v_enabled);
end
$fn$;

create function app_private.marketplace_scheduled_job_charge_enabled(
  p_project_id uuid,p_job_id uuid,p_global_enabled boolean
) returns boolean language plpgsql stable security definer set search_path='' as $fn$
declare captured boolean;
begin
  select l.wallet_charge_snapshot into captured
    from app_private.marketplace_scheduled_commercial_links l
    where l.project_id=p_project_id and l.job_id=p_job_id;
  if not found or captured is null then
    raise exception 'SCHEDULED_WALLET_SNAPSHOT_MISSING' using errcode='42501';
  end if;
  -- Same collection decision as wallet_job_charge_enabled for real jobs,
  -- with the immutable private snapshot instead of a public publish trigger.
  return coalesce(p_global_enabled,false)
    and (not app_private.wallet_transition_active(p_project_id) or captured);
end
$fn$;
revoke all on function app_private.capture_marketplace_scheduled_wallet_snapshot(uuid),
app_private.marketplace_scheduled_job_charge_enabled(uuid,uuid,boolean)
  from public,anon,authenticated,service_role;
-- END SOURCE: docs/security/marketplace-scheduled-wallet-snapshot-candidate.sql

commit;
