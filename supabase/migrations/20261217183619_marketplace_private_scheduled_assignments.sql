-- Private passenger reservations are deliberately isolated from service_requests,
-- jobs, radar, automated notification fan-out, driver presence, billing and commissions.
-- Acceptance is a reservation confirmation, not acceptance/start of a live marketplace job.
begin;

-- Fail closed: never seed an enabled row in this draft. An independently
-- reviewed commercial/job/customer bridge is required before opt-in.
create table app_private.marketplace_scheduled_assignment_policy (
  project_id uuid primary key references public.projects(id) on delete restrict,
  enabled boolean not null default false
);
alter table app_private.marketplace_scheduled_assignment_policy enable row level security;
revoke all on app_private.marketplace_scheduled_assignment_policy from public,anon,authenticated;

create function app_private.marketplace_scheduled_assignments_enabled(p_project_id uuid)
returns boolean language sql stable security invoker set search_path='' as $fn$
  select exists (select 1 from app_private.marketplace_scheduled_assignment_policy
    where project_id=p_project_id and enabled)
$fn$;
revoke all on function app_private.marketplace_scheduled_assignments_enabled(uuid) from public,anon,authenticated;

create table app_private.marketplace_scheduled_assignments (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.projects(id) on delete restrict,
  customer_id uuid not null,
  driver_id uuid not null,
  vehicle_code text not null,
  actor_user_id uuid not null references public.profiles(id) on delete restrict,
  idempotency_key uuid not null,
  reassigned_from_id uuid unique,
  origin_text text not null,
  origin_lat numeric not null check (origin_lat between 18 and 24.5),
  origin_lng numeric not null check (origin_lng between -85.5 and -73),
  destination_text text not null,
  destination_lat numeric not null check (destination_lat between 18 and 24.5),
  destination_lng numeric not null check (destination_lng between -85.5 and -73),
  pickup_at timestamptz not null,
  duration_minutes integer not null check (duration_minutes between 5 and 720),
  price_cup integer not null check (price_cup between 1 and 100000),
  notes text check (char_length(notes) <= 500),
  status text not null default 'pending'
    check (status in ('pending','accepted','rejected','expired','cancelled')),
  created_at timestamptz not null default clock_timestamp(),
  responded_at timestamptz,
  cancelled_at timestamptz,
  cancelled_by_user_id uuid references public.profiles(id) on delete restrict,
  unique (project_id, idempotency_key),
  unique (project_id, id),
  foreign key (project_id, reassigned_from_id) references app_private.marketplace_scheduled_assignments(project_id,id) on delete restrict,
  foreign key (project_id, customer_id) references public.customers(project_id, id) on delete restrict,
  foreign key (project_id, driver_id) references public.driver_profiles(project_id, user_id) on delete restrict,
  foreign key (project_id, vehicle_code) references public.vehicle_categories(project_id, code) on delete restrict,
  check (char_length(btrim(origin_text)) between 1 and 240),
  check (char_length(btrim(destination_text)) between 1 and 240),
  check (row(origin_lat,origin_lng) is distinct from row(destination_lat,destination_lng))
);
alter table app_private.marketplace_scheduled_assignments enable row level security;
revoke all on app_private.marketplace_scheduled_assignments from public, anon, authenticated;
create index marketplace_scheduled_assignments_project_pickup_idx
  on app_private.marketplace_scheduled_assignments(project_id,pickup_at desc);
create index marketplace_scheduled_assignments_driver_pickup_idx
  on app_private.marketplace_scheduled_assignments(driver_id,pickup_at desc);
create index marketplace_scheduled_assignments_open_customer_idx
  on app_private.marketplace_scheduled_assignments(project_id,customer_id,pickup_at)
  where status in ('pending','accepted');

create function app_private.marketplace_scheduled_admin_actor(p_project_id uuid)
returns uuid language plpgsql stable security invoker set search_path='' as $fn$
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
$fn$;

create function app_private.marketplace_scheduled_driver_eligible(
  p_project_id uuid, p_driver_id uuid, p_vehicle_code text
) returns boolean language sql stable security invoker set search_path='' as $fn$
  select exists (
    select 1 from public.driver_profiles d
    join public.driver_vehicle_assignments a on a.project_id=d.project_id and a.driver_user_id=d.user_id
    join public.vehicles v on v.project_id=a.project_id and v.id=a.vehicle_id
    join public.vehicle_categories vc on vc.project_id=v.project_id and vc.code=v.category_code
    join public.vehicle_services vs on vs.project_id=v.project_id and vs.vehicle_id=v.id
    where d.project_id=p_project_id and d.user_id=p_driver_id
      and d.status='active' and d.activated_at is not null and d.suspended_at is null
      and a.is_active and v.category_code=p_vehicle_code and vc.active
      and v.marketplace_status='active' and v.deleted_at is null
      and vs.service_code='passenger' and vs.enabled
  )
$fn$;

create function app_private.marketplace_scheduled_assignment_status(p_status text,p_pickup_at timestamptz)
returns text language sql stable security invoker set search_path='' as $fn$
  select case when p_status='pending' and p_pickup_at<=statement_timestamp()
    then 'expired' else p_status end
$fn$;

create function app_private.marketplace_scheduled_assignment_view(
  p_row app_private.marketplace_scheduled_assignments,
  p_driver_name text, p_customer_name text, p_admin boolean
) returns jsonb language sql stable security invoker set search_path='' as $fn$
  select jsonb_build_object(
    'id',p_row.id,
    'status',app_private.marketplace_scheduled_assignment_status(p_row.status,p_row.pickup_at),
    'project_id',p_row.project_id,'driver_id',p_row.driver_id,'driver_display_name',p_driver_name,
    'customer_display_name',p_customer_name,
    'origin_text',p_row.origin_text,'origin_lat',p_row.origin_lat,'origin_lng',p_row.origin_lng,
    'destination_text',p_row.destination_text,'destination_lat',p_row.destination_lat,'destination_lng',p_row.destination_lng,
    'vehicle_code',p_row.vehicle_code,'pickup_at',p_row.pickup_at,
    -- Cuba skipped the November 2026 fall-back (IANA 2026f). Honor that
    -- interval even on installations with an older packaged timezone table.
    'pickup_local',to_char(case when p_row.pickup_at>='2026-11-01T05:00:00Z'::timestamptz
      and p_row.pickup_at<'2027-11-07T05:00:00Z'::timestamptz
      then p_row.pickup_at at time zone interval '-04:00'
      else p_row.pickup_at at time zone 'America/Havana' end,'YYYY-MM-DD HH24:MI'),
    'duration_minutes',p_row.duration_minutes,'price_cup',p_row.price_cup,
    'notes',p_row.notes,'created_at',p_row.created_at,'responded_at',p_row.responded_at
  ) || case when p_admin then jsonb_build_object(
    'customer_id',p_row.customer_id,'cancelled_at',p_row.cancelled_at,
    'reassigned_from_id',p_row.reassigned_from_id,
    'reassigned_to_id',(select r.id from app_private.marketplace_scheduled_assignments r
      where r.reassigned_from_id=p_row.id)) else '{}'::jsonb end
$fn$;

revoke all on function app_private.marketplace_scheduled_admin_actor(uuid) from public,anon,authenticated;
revoke all on function app_private.marketplace_scheduled_driver_eligible(uuid,uuid,text) from public,anon,authenticated;
revoke all on function app_private.marketplace_scheduled_assignment_status(text,timestamptz) from public,anon,authenticated;
revoke all on function app_private.marketplace_scheduled_assignment_view(app_private.marketplace_scheduled_assignments,text,text,boolean) from public,anon,authenticated;

create function public.admin_marketplace_scheduled_assignments_ready(p_project_id uuid)
returns boolean language plpgsql stable security definer set search_path='' as $fn$
begin
  perform app_private.marketplace_scheduled_admin_actor(p_project_id);
  return app_private.marketplace_scheduled_assignments_enabled(p_project_id);
end
$fn$;
revoke all on function public.admin_marketplace_scheduled_assignments_ready(uuid) from public,anon,authenticated;
grant execute on function public.admin_marketplace_scheduled_assignments_ready(uuid) to authenticated;

create function public.admin_list_marketplace_scheduled_drivers(p_project_id uuid,p_vehicle_code text)
returns jsonb language plpgsql stable security definer set search_path='' as $fn$
begin
  perform app_private.marketplace_scheduled_admin_actor(p_project_id);
  if not app_private.marketplace_scheduled_assignments_enabled(p_project_id) then return '[]'::jsonb; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('id',d.user_id,'display_name',p.display_name)
      order by p.display_name,d.user_id)
    from public.driver_profiles d
    join public.profiles p on p.id=d.user_id
    where d.project_id=p_project_id and d.status='active'
      and app_private.marketplace_scheduled_driver_eligible(d.project_id,d.user_id,p_vehicle_code)
  ),'[]'::jsonb);
end
$fn$;

create function public.admin_create_marketplace_scheduled_assignment(
  p_project_id uuid, p_customer_id uuid, p_driver_id uuid,
  p_origin_text text, p_origin_lat numeric, p_origin_lng numeric,
  p_destination_text text, p_destination_lat numeric, p_destination_lng numeric,
  p_vehicle_code text, p_pickup_at timestamptz, p_duration_minutes integer,
  p_price_cup integer, p_notes text, p_idempotency_key uuid
) returns jsonb language plpgsql security definer set search_path='' as $fn$
declare
  v_actor uuid;
  v_previous app_private.marketplace_scheduled_assignments%rowtype;
  v_id uuid;
  v_origin text:=nullif(btrim(p_origin_text),'');
  v_destination text:=nullif(btrim(p_destination_text),'');
  v_vehicle text:=nullif(btrim(p_vehicle_code),'');
  v_notes text:=nullif(btrim(p_notes),'');
  v_duration integer:=coalesce(p_duration_minutes,30);
  v_end timestamptz;
begin
  v_actor:=app_private.marketplace_scheduled_admin_actor(p_project_id);
  if not app_private.marketplace_scheduled_assignments_enabled(p_project_id) then
    raise exception 'SCHEDULED_ASSIGNMENT_DISABLED' using errcode='42501';
  end if;
  if p_idempotency_key is null then
    raise exception 'SCHEDULED_ASSIGNMENT_IDEMPOTENCY_REQUIRED' using errcode='22023';
  end if;
  -- Serialize replays first. The actor and normalized business parameters must match.
  perform pg_advisory_xact_lock(hashtextextended(
    'scheduled-assignment:key:'||p_project_id::text||':'||p_idempotency_key::text,0));
  select * into v_previous from app_private.marketplace_scheduled_assignments
  where project_id=p_project_id and idempotency_key=p_idempotency_key;
  if found then
    if row(v_previous.actor_user_id,v_previous.customer_id,v_previous.driver_id,v_previous.vehicle_code,
           v_previous.origin_text,v_previous.origin_lat,v_previous.origin_lng,
           v_previous.destination_text,v_previous.destination_lat,v_previous.destination_lng,
           v_previous.pickup_at,v_previous.duration_minutes,v_previous.price_cup,v_previous.notes)
       is distinct from row(v_actor,p_customer_id,p_driver_id,v_vehicle,v_origin,p_origin_lat,p_origin_lng,
           v_destination,p_destination_lat,p_destination_lng,p_pickup_at,v_duration,p_price_cup,v_notes) then
      raise exception 'SCHEDULED_ASSIGNMENT_IDEMPOTENCY_CONFLICT' using errcode='22023';
    end if;
    return jsonb_build_object('id',v_previous.id,
      'status',app_private.marketplace_scheduled_assignment_status(v_previous.status,v_previous.pickup_at),'repeated',true);
  end if;
  if p_price_cup is null or p_price_cup not between 1 and 100000 then
    raise exception 'SCHEDULED_ASSIGNMENT_INVALID_PRICE' using errcode='22023';
  end if;
  if v_duration not between 5 and 720 then
    raise exception 'SCHEDULED_ASSIGNMENT_INVALID_DURATION' using errcode='22023';
  end if;
  if p_pickup_at is null or not isfinite(p_pickup_at) or p_pickup_at<=clock_timestamp()
     or p_pickup_at>clock_timestamp()+interval '180 days' then
    raise exception 'SCHEDULED_ASSIGNMENT_INVALID_PICKUP' using errcode='22023';
  end if;
  if v_origin is null or v_destination is null or char_length(v_origin)>240 or char_length(v_destination)>240
     or p_origin_lat is null or p_origin_lng is null or p_destination_lat is null or p_destination_lng is null
     or p_origin_lat not between 18 and 24.5 or p_destination_lat not between 18 and 24.5
     or p_origin_lng not between -85.5 and -73 or p_destination_lng not between -85.5 and -73
     or row(p_origin_lat,p_origin_lng) is not distinct from row(p_destination_lat,p_destination_lng)
     or char_length(v_notes)>500 then
    raise exception 'SCHEDULED_ASSIGNMENT_INVALID_ROUTE' using errcode='22023';
  end if;
  if p_customer_id is null or not exists (
    select 1 from public.customers where project_id=p_project_id and id=p_customer_id
  ) or exists (
    select 1 from public.marketplace_admin_test_customers where project_id=p_project_id and customer_id=p_customer_id
  ) then
    raise exception 'SCHEDULED_ASSIGNMENT_CUSTOMER_NOT_FOUND' using errcode='P0002';
  end if;
  if p_driver_id is null or not app_private.marketplace_scheduled_driver_eligible(p_project_id,p_driver_id,v_vehicle) then
    raise exception 'SCHEDULED_ASSIGNMENT_DRIVER_INELIGIBLE' using errcode='22023';
  end if;

  -- Every create takes the two overlap locks in the same order, independent of
  -- project visibility. Pending reservations cease blocking at their pickup time.
  perform pg_advisory_xact_lock(hashtextextended('scheduled-assignment:driver:'||p_driver_id::text,0));
  perform pg_advisory_xact_lock(hashtextextended('scheduled-assignment:customer:'||p_customer_id::text,0));
  if p_pickup_at<=clock_timestamp() then
    raise exception 'SCHEDULED_ASSIGNMENT_INVALID_PICKUP' using errcode='22023';
  end if;
  v_end:=p_pickup_at+make_interval(mins=>v_duration);
  if exists (
    select 1 from app_private.marketplace_scheduled_assignments a
    where a.driver_id=p_driver_id and a.pickup_at<v_end
      and a.pickup_at>p_pickup_at-interval '720 minutes'
      and a.pickup_at+make_interval(mins=>a.duration_minutes)>p_pickup_at
      and (a.status='accepted' or (a.status='pending' and a.pickup_at>clock_timestamp()))
  ) then
    raise exception 'SCHEDULED_ASSIGNMENT_DRIVER_OVERLAP' using errcode='23P01';
  end if;
  if exists (
    select 1 from app_private.marketplace_scheduled_assignments a
    where a.project_id=p_project_id and a.customer_id=p_customer_id and a.pickup_at<v_end
      and a.pickup_at>p_pickup_at-interval '720 minutes'
      and a.pickup_at+make_interval(mins=>a.duration_minutes)>p_pickup_at
      and (a.status='accepted' or (a.status='pending' and a.pickup_at>clock_timestamp()))
  ) then
    raise exception 'SCHEDULED_ASSIGNMENT_CUSTOMER_OVERLAP' using errcode='23P01';
  end if;

  insert into app_private.marketplace_scheduled_assignments(
    project_id,customer_id,driver_id,vehicle_code,actor_user_id,idempotency_key,
    origin_text,origin_lat,origin_lng,destination_text,destination_lat,destination_lng,
    pickup_at,duration_minutes,price_cup,notes
  ) values (
    p_project_id,p_customer_id,p_driver_id,v_vehicle,v_actor,p_idempotency_key,
    v_origin,p_origin_lat,p_origin_lng,v_destination,p_destination_lat,p_destination_lng,
    p_pickup_at,v_duration,p_price_cup,v_notes
  ) returning id into v_id;
  return jsonb_build_object('id',v_id,'status','pending','repeated',false);
end
$fn$;

create function public.admin_list_marketplace_scheduled_assignments(p_project_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $fn$
begin
  perform app_private.marketplace_scheduled_admin_actor(p_project_id);
  if not app_private.marketplace_scheduled_assignments_enabled(p_project_id) then return '[]'::jsonb; end if;
  return coalesce((
    select jsonb_agg(app_private.marketplace_scheduled_assignment_view(r.a,r.driver_name,r.customer_name,true)
      order by r.upcoming desc,r.upcoming_sort,r.past_sort desc,r.id)
    from (
      select a, a.id, d.display_name as driver_name, c.display_name as customer_name,
        a.pickup_at >= statement_timestamp() as upcoming,
        case when a.pickup_at>=statement_timestamp() then a.pickup_at end as upcoming_sort,
        case when a.pickup_at<statement_timestamp() then a.pickup_at end as past_sort
      from app_private.marketplace_scheduled_assignments a
      join public.profiles d on d.id=a.driver_id
      join public.customers c on c.project_id=a.project_id and c.id=a.customer_id
      where a.project_id=p_project_id
      order by upcoming desc,upcoming_sort,past_sort desc,a.id
      limit 200
    ) r
  ),'[]'::jsonb);
end
$fn$;

create function public.driver_list_marketplace_scheduled_assignments()
returns jsonb language plpgsql stable security definer set search_path='' as $fn$
declare v_actor uuid:=auth.uid();
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED' using errcode='42501'; end if;
  return coalesce((
    select jsonb_agg(app_private.marketplace_scheduled_assignment_view(r.a,r.driver_name,r.customer_name,false)
      order by r.upcoming desc,r.upcoming_sort,r.past_sort desc,r.id)
    from (
      select a, a.id, d.display_name as driver_name, c.display_name as customer_name,
        a.pickup_at>=statement_timestamp() as upcoming,
        case when a.pickup_at>=statement_timestamp() then a.pickup_at end as upcoming_sort,
        case when a.pickup_at<statement_timestamp() then a.pickup_at end as past_sort
      from app_private.marketplace_scheduled_assignments a
      join public.profiles d on d.id=a.driver_id
      join public.customers c on c.project_id=a.project_id and c.id=a.customer_id
      where a.driver_id=v_actor and a.pickup_at>=statement_timestamp()-interval '30 days'
        and app_private.marketplace_scheduled_assignments_enabled(a.project_id)
        and exists (select 1 from public.driver_profiles dp
          where dp.project_id=a.project_id and dp.user_id=v_actor and dp.status='active'
            and dp.activated_at is not null and dp.suspended_at is null)
      order by upcoming desc,upcoming_sort,past_sort desc,a.id
      limit 100
    ) r
  ),'[]'::jsonb);
end
$fn$;

create function public.driver_respond_marketplace_scheduled_assignment(p_assignment_id uuid,p_accept boolean)
returns jsonb language plpgsql security definer set search_path='' as $fn$
declare
  v_actor uuid:=auth.uid();
  v_row app_private.marketplace_scheduled_assignments%rowtype;
  v_next text;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED' using errcode='42501'; end if;
  if p_accept is null then raise exception 'SCHEDULED_ASSIGNMENT_RESPONSE_REQUIRED' using errcode='22023'; end if;
  select * into v_row from app_private.marketplace_scheduled_assignments
  where id=p_assignment_id and driver_id=v_actor;
  if not found then raise exception 'SCHEDULED_ASSIGNMENT_NOT_FOUND' using errcode='P0002'; end if;
  -- Share creation's lock order: acceptance just before expiry must not
  -- race a new overlapping reservation that observes an older pending row.
  perform pg_advisory_xact_lock(hashtextextended('scheduled-assignment:driver:'||v_actor::text,0));
  perform pg_advisory_xact_lock(hashtextextended('scheduled-assignment:customer:'||v_row.customer_id::text,0));
  select * into v_row from app_private.marketplace_scheduled_assignments
  where id=p_assignment_id and driver_id=v_actor for update;
  if not found then raise exception 'SCHEDULED_ASSIGNMENT_NOT_FOUND' using errcode='P0002'; end if;
  if not app_private.marketplace_scheduled_assignments_enabled(v_row.project_id) then
    raise exception 'SCHEDULED_ASSIGNMENT_DISABLED' using errcode='42501';
  end if;
  v_next:=case when p_accept then 'accepted' else 'rejected' end;
  if v_row.status=v_next or v_row.status='expired' then
    return jsonb_build_object('id',v_row.id,'status',v_row.status);
  end if;
  if v_row.status<>'pending' then
    raise exception 'SCHEDULED_ASSIGNMENT_NOT_PENDING' using errcode='22023';
  end if;
  if v_row.pickup_at<=clock_timestamp() then
    update app_private.marketplace_scheduled_assignments set status='expired' where id=v_row.id;
    return jsonb_build_object('id',v_row.id,'status','expired');
  end if;
  if p_accept and not app_private.marketplace_scheduled_driver_eligible(v_row.project_id,v_actor,v_row.vehicle_code) then
    raise exception 'SCHEDULED_ASSIGNMENT_DRIVER_INELIGIBLE' using errcode='22023';
  end if;
  update app_private.marketplace_scheduled_assignments
    set status=v_next,responded_at=clock_timestamp() where id=v_row.id;
  return jsonb_build_object('id',v_row.id,'status',v_next);
end
$fn$;

create function public.admin_cancel_marketplace_scheduled_assignment(p_project_id uuid,p_assignment_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $fn$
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
$fn$;

create function public.admin_reassign_marketplace_scheduled_assignment(
  p_project_id uuid,p_assignment_id uuid,p_new_driver_id uuid,p_pickup_at timestamptz,p_idempotency_key uuid
) returns jsonb language plpgsql security definer set search_path='' as $fn$
declare
  v_actor uuid;
  v_original app_private.marketplace_scheduled_assignments%rowtype;
  v_replacement app_private.marketplace_scheduled_assignments%rowtype;
  v_result jsonb;
begin
  v_actor:=app_private.marketplace_scheduled_admin_actor(p_project_id);
  if not app_private.marketplace_scheduled_assignments_enabled(p_project_id) then
    raise exception 'SCHEDULED_ASSIGNMENT_DISABLED' using errcode='42501';
  end if;
  if p_assignment_id is null then
    raise exception 'SCHEDULED_ASSIGNMENT_NOT_FOUND' using errcode='P0002';
  end if;
  if p_idempotency_key is null then
    raise exception 'SCHEDULED_ASSIGNMENT_IDEMPOTENCY_REQUIRED' using errcode='22023';
  end if;
  -- Serialize replacement without locking its parent row while the create
  -- routine acquires the driver/customer locks shared with driver responses.
  perform pg_advisory_xact_lock(hashtextextended('scheduled-assignment:replacement:'||p_assignment_id::text,0));
  select * into v_original from app_private.marketplace_scheduled_assignments
  where id=p_assignment_id and project_id=p_project_id;
  if not found then raise exception 'SCHEDULED_ASSIGNMENT_NOT_FOUND' using errcode='P0002'; end if;
  select * into v_replacement from app_private.marketplace_scheduled_assignments
  where reassigned_from_id=v_original.id;
  if found then
    if v_replacement.idempotency_key=p_idempotency_key and v_replacement.actor_user_id=v_actor
       and v_replacement.driver_id is not distinct from p_new_driver_id
       and v_replacement.pickup_at is not distinct from p_pickup_at then
      return jsonb_build_object('id',v_replacement.id,
        'status',app_private.marketplace_scheduled_assignment_status(v_replacement.status,v_replacement.pickup_at),
        'repeated',true);
    end if;
    raise exception 'SCHEDULED_ASSIGNMENT_ALREADY_REASSIGNED' using errcode='22023';
  end if;
  if v_original.status not in ('rejected','expired')
     and (v_original.status<>'pending' or v_original.pickup_at>clock_timestamp()) then
    raise exception 'SCHEDULED_ASSIGNMENT_NOT_REASSIGNABLE' using errcode='22023';
  end if;
  if p_new_driver_id is null or p_new_driver_id=v_original.driver_id then
    raise exception 'SCHEDULED_ASSIGNMENT_REASSIGN_DIFFERENT_DRIVER' using errcode='22023';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(
    'scheduled-assignment:key:'||p_project_id::text||':'||p_idempotency_key::text,0));
  if exists (select 1 from app_private.marketplace_scheduled_assignments
      where project_id=p_project_id and idempotency_key=p_idempotency_key) then
    raise exception 'SCHEDULED_ASSIGNMENT_IDEMPOTENCY_CONFLICT' using errcode='22023';
  end if;
  v_result:=public.admin_create_marketplace_scheduled_assignment(
    p_project_id,v_original.customer_id,p_new_driver_id,
    v_original.origin_text,v_original.origin_lat,v_original.origin_lng,
    v_original.destination_text,v_original.destination_lat,v_original.destination_lng,
    v_original.vehicle_code,p_pickup_at,v_original.duration_minutes,v_original.price_cup,
    v_original.notes,p_idempotency_key);
  -- Creation now holds the customer lock shared by driver responses. Recheck
  -- the original before linking in case an acceptance committed while waiting.
  select * into v_original from app_private.marketplace_scheduled_assignments
    where id=p_assignment_id and project_id=p_project_id for update;
  if v_original.status not in ('rejected','expired')
     and (v_original.status<>'pending' or v_original.pickup_at>clock_timestamp()) then
    raise exception 'SCHEDULED_ASSIGNMENT_NOT_REASSIGNABLE' using errcode='22023';
  end if;
  update app_private.marketplace_scheduled_assignments set reassigned_from_id=v_original.id
    where id=(v_result->>'id')::uuid;
  -- Record a past pending status without changing a prior response.
  update app_private.marketplace_scheduled_assignments set status='expired'
    where id=v_original.id and status='pending' and pickup_at<=clock_timestamp();
  return v_result;
end
$fn$;

revoke all on function public.admin_list_marketplace_scheduled_drivers(uuid,text) from public,anon,authenticated;
revoke all on function public.admin_create_marketplace_scheduled_assignment(uuid,uuid,uuid,text,numeric,numeric,text,numeric,numeric,text,timestamptz,integer,integer,text,uuid) from public,anon,authenticated;
revoke all on function public.admin_list_marketplace_scheduled_assignments(uuid) from public,anon,authenticated;
revoke all on function public.driver_list_marketplace_scheduled_assignments() from public,anon,authenticated;
revoke all on function public.driver_respond_marketplace_scheduled_assignment(uuid,boolean) from public,anon,authenticated;
revoke all on function public.admin_cancel_marketplace_scheduled_assignment(uuid,uuid) from public,anon,authenticated;
grant execute on function public.admin_list_marketplace_scheduled_drivers(uuid,text) to authenticated;
grant execute on function public.admin_create_marketplace_scheduled_assignment(uuid,uuid,uuid,text,numeric,numeric,text,numeric,numeric,text,timestamptz,integer,integer,text,uuid) to authenticated;
grant execute on function public.admin_list_marketplace_scheduled_assignments(uuid) to authenticated;
grant execute on function public.driver_list_marketplace_scheduled_assignments() to authenticated;
grant execute on function public.driver_respond_marketplace_scheduled_assignment(uuid,boolean) to authenticated;
grant execute on function public.admin_cancel_marketplace_scheduled_assignment(uuid,uuid) to authenticated;
revoke all on function public.admin_reassign_marketplace_scheduled_assignment(uuid,uuid,uuid,timestamptz,uuid) from public,anon,authenticated;
grant execute on function public.admin_reassign_marketplace_scheduled_assignment(uuid,uuid,uuid,timestamptz,uuid) to authenticated;
commit;
