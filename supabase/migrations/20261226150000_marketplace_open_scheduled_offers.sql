-- Fase nueva: ofertas abiertas de pasajeros programadas. Dormante (sin filas de política).
-- No aplica cambios a las funciones de Cliente, accept_job, tarifas ni reservas privadas.
begin;
set local lock_timeout='5s';
set local statement_timeout='60s';

create table app_private.marketplace_open_scheduled_policy(
 project_id uuid primary key references public.projects(id),
 enabled boolean not null default false,
 push_web_enabled boolean not null default false,
 check(not push_web_enabled or enabled)
);
create table app_private.marketplace_open_scheduled_route_proofs(
 id uuid primary key default gen_random_uuid(),
 project_id uuid not null references public.projects(id),
 actor_user_id uuid not null,
 pickup_at timestamptz not null,
 vehicle_code text not null,
 passenger_count integer not null check(passenger_count between 1 and 8),
 origin jsonb not null,
 destination jsonb not null,
 waypoints jsonb not null,
 distance_m integer not null check(distance_m between 1 and 500000),
 duration_seconds integer not null check(duration_seconds between 1 and 86400),
 official_quote jsonb not null,
 official_price integer not null check(official_price between 1 and 100000),
 created_at timestamptz not null default now(),
 expires_at timestamptz not null default now()+interval '10 minutes',
 consumed_at timestamptz,
 unique(project_id,id)
);
create table app_private.marketplace_open_scheduled_offers(
 id uuid primary key default gen_random_uuid(),
 project_id uuid not null references public.projects(id),
 customer_id uuid not null,
 actor_user_id uuid not null,
 request_key uuid not null,
 payload_hash text not null,
 route_proof_id uuid not null unique,
 pickup_at timestamptz not null,
 claim_deadline timestamptz not null,
 duration_minutes integer not null check(duration_minutes between 5 and 720),
 vehicle_code text not null,
 passenger_count integer not null check(passenger_count between 1 and 8),
 origin_area text not null,
 destination_area text not null,
 notes text,
 price_mode text not null check(price_mode in ('platform','manual')),
 official_price integer not null check(official_price between 1 and 100000),
 price_cup integer not null check(price_cup between 1 and 100000),
 manual_reason text,
 status text not null default 'draft' check(status in ('draft','open','claiming','claimed','cancelled')),
 created_at timestamptz not null default now(),
 quote_expires_at timestamptz not null,
 confirmed_at timestamptz,
 confirmed_by uuid,
 confirmation_channel text check(confirmation_channel in ('phone','whatsapp','sms','in_person')),
 acceptance_excerpt text,
 opened_at timestamptz,
 cancelled_at timestamptz,
 cancelled_by uuid,
 claimed_at timestamptz,
 claimed_driver_id uuid,
 claimed_vehicle_id text,
 claim_key uuid,
 assignment_id uuid unique,
 job_id uuid unique,
 unique(project_id,request_key),
 unique(project_id,claim_key),
 foreign key(project_id,route_proof_id) references app_private.marketplace_open_scheduled_route_proofs(project_id,id),
 foreign key(project_id,customer_id) references public.customers(project_id,id),
 foreign key(project_id,assignment_id) references app_private.marketplace_scheduled_assignments(project_id,id),
 foreign key(project_id,job_id) references public.jobs(project_id,id),
 check(claim_deadline<pickup_at),
 check(quote_expires_at<=claim_deadline),
 check((price_mode='platform' and price_cup=official_price and manual_reason is null)
    or (price_mode='manual' and manual_reason is not null and char_length(btrim(manual_reason)) between 3 and 240)),
 check(status not in ('open','claiming','claimed') or
    (confirmed_at is not null and confirmed_by is not null and confirmation_channel is not null
      and acceptance_excerpt is not null and opened_at is not null)),
 check(status<>'claimed' or (claimed_at is not null and claimed_driver_id is not null and claimed_vehicle_id is not null
     and claim_key is not null and assignment_id is not null and job_id is not null))
);
create index marketplace_open_scheduled_live_idx on app_private.marketplace_open_scheduled_offers(project_id,vehicle_code,claim_deadline,pickup_at)
 where status='open';
create index marketplace_open_scheduled_customer_idx on app_private.marketplace_open_scheduled_offers(project_id,customer_id,pickup_at)
 where status='open';
create index marketplace_open_scheduled_admin_list_idx on app_private.marketplace_open_scheduled_offers(project_id,pickup_at,id);
create index marketplace_open_scheduled_own_claims_idx on app_private.marketplace_open_scheduled_offers(claimed_driver_id,pickup_at,job_id)
 where status='claimed';
alter table app_private.marketplace_open_scheduled_policy enable row level security;
alter table app_private.marketplace_open_scheduled_route_proofs enable row level security;
alter table app_private.marketplace_open_scheduled_offers enable row level security;
revoke all on app_private.marketplace_open_scheduled_policy,app_private.marketplace_open_scheduled_route_proofs,
 app_private.marketplace_open_scheduled_offers from public,anon,authenticated;

create function app_private.open_scheduled_live(p_project uuid) returns boolean
language sql stable set search_path='' as $$
 select app_private.marketplace_scheduled_pilot_live(p_project)
  and exists(select 1 from app_private.marketplace_open_scheduled_policy p where p.project_id=p_project and p.enabled)
$$;
create function app_private.require_open_scheduled_admin_actor(p_project uuid) returns uuid
language plpgsql stable set search_path='' as $$
declare actor uuid;
begin
 actor:=app_private.require_marketplace_care_manual_admin(p_project);
 perform app_private.marketplace_scheduled_admin_actor(p_project);
 return actor;
end$$;
create function app_private.require_open_scheduled_admin(p_project uuid) returns uuid
language plpgsql stable set search_path='' as $$
declare actor uuid;
begin
 actor:=app_private.require_open_scheduled_admin_actor(p_project);
 if not app_private.open_scheduled_live(p_project) then
  raise exception 'OPEN_SCHEDULED_DISABLED' using errcode='42501';
 end if;
 return actor;
end$$;
create function app_private.open_scheduled_actor_eligible(p_project uuid,p_actor uuid,p_category text,p_passengers integer,p_vehicle text default null)
returns boolean language sql stable set search_path='' as $$
 select app_private.marketplace_scheduled_pilot_driver_live(p_project,p_actor)
  and app_private.marketplace_scheduled_driver_eligible(p_project,p_actor,p_category)
  and exists(select 1 from public.driver_vehicle_assignments a
    join public.vehicles v on v.project_id=a.project_id and v.id=a.vehicle_id
    join public.vehicle_services s on s.project_id=v.project_id and s.vehicle_id=v.id
    where a.project_id=p_project and a.driver_user_id=p_actor and a.is_active
      and (p_vehicle is null or a.vehicle_id=p_vehicle) and v.category_code=p_category
      and v.marketplace_status='active' and v.deleted_at is null
      and v.passenger_capacity>=p_passengers and s.service_code='passenger' and s.enabled
      and app_private.marketplace_onboarding_requirements_complete(p_actor,a.vehicle_id))
$$;
create function app_private.open_scheduled_valid_point(p jsonb) returns boolean
language sql immutable set search_path='' as $$
 select case when jsonb_typeof(p)='object' and jsonb_typeof(p->'lat')='number'
  and jsonb_typeof(p->'lon')='number' and jsonb_typeof(p->'label')='string'
  then (p->>'lat')::numeric between 18 and 24.5 and (p->>'lon')::numeric between -85.5 and -73
    and char_length(btrim(p->>'label')) between 1 and 240
  else false end
$$;
create function app_private.open_scheduled_valid_area(p text) returns boolean
language sql immutable set search_path='' as $$
 select coalesce(p in ('La Habana Vieja','Centro Habana','Plaza de la Revolución','Cerro','Diez de Octubre',
  'Boyeros','Arroyo Naranjo','La Lisa','Playa','Marianao','Regla','Guanabacoa','San Miguel del Padrón',
  'Cotorro','Habana del Este'),false)
$$;
create function app_private.open_scheduled_route_details(p_origin jsonb,p_destination jsonb,p_waypoints jsonb,p_distance_m integer,p_duration_seconds integer)
returns jsonb language sql immutable set search_path='' as $$
 select jsonb_build_object('estimated_distance_km',p_distance_m::numeric/1000,'distance_source','provider',
  'route_duration_seconds',p_duration_seconds,'stop_count',jsonb_array_length(p_waypoints),
  'route_origin',jsonb_build_object('lat',p_origin->'lat','lon',p_origin->'lon'),
  'route_destination',jsonb_build_object('lat',p_destination->'lat','lon',p_destination->'lon'),
  'route_waypoints',p_waypoints)
$$;
create function public.admin_marketplace_open_scheduled_ready(p_project_id uuid) returns boolean
language plpgsql stable security definer set search_path='' as $$
begin
 perform app_private.require_open_scheduled_admin(p_project_id);return true;
exception when insufficient_privilege then return false;
end$$;
-- Solo el Edge autenticado verifica geometría y aporta métricas del proveedor;
-- el servidor vuelve a calcular el precio oficial para fecha, pasajeros y paradas.
create function public.service_record_marketplace_open_scheduled_route(
 p_project_id uuid,p_actor uuid,p_pickup_at timestamptz,p_vehicle_code text,p_passenger_count integer,
 p_origin jsonb,p_destination jsonb,p_waypoints jsonb,p_distance_m integer,p_duration_seconds integer
) returns jsonb language plpgsql security definer set search_path='' as $$
declare q jsonb; r app_private.marketplace_open_scheduled_route_proofs%rowtype; price numeric; pt jsonb; last_pt jsonb;
begin
 if not app_private.open_scheduled_live(p_project_id) or p_actor is null
  or not app_private.marketplace_scheduled_pilot_member(p_project_id,p_actor,'admin')
  or not exists(select 1 from public.project_members m where m.project_id=p_project_id and m.user_id=p_actor
    and m.role in ('owner','admin')
    and exists(select 1 from public.project_role_permissions rp where rp.role_code=m.role and rp.permission_code='marketplace.manage')
    and exists(select 1 from public.project_role_permissions rp where rp.role_code=m.role and rp.permission_code='customers.view'))
 then raise exception 'OPEN_SCHEDULED_DISABLED' using errcode='42501'; end if;
 if p_pickup_at is null or not isfinite(p_pickup_at) or p_pickup_at<=clock_timestamp()+interval '2 minutes'
  or p_pickup_at>clock_timestamp()+interval '180 days'
  or p_vehicle_code is null or p_vehicle_code not in ('motorcycle','bicitaxi','tricycle','light_car')
  or p_passenger_count is null or p_passenger_count not between 1 and 8
  or p_distance_m is null or p_distance_m not between 1 and 500000
  or p_duration_seconds is null or p_duration_seconds not between 1 and 86400
  or not coalesce(app_private.open_scheduled_valid_point(p_origin),false)
  or not coalesce(app_private.open_scheduled_valid_point(p_destination),false)
  or p_waypoints is null or jsonb_typeof(p_waypoints)<>'array'
 then raise exception 'OPEN_SCHEDULED_ROUTE_INVALID' using errcode='22023'; end if;
 if jsonb_array_length(p_waypoints)>20 or row(p_origin->'lat',p_origin->'lon')=row(p_destination->'lat',p_destination->'lon') then
   raise exception 'OPEN_SCHEDULED_ROUTE_INVALID' using errcode='22023'; end if;
 last_pt:=p_origin;
 for pt in select value from jsonb_array_elements(p_waypoints) loop
  if not coalesce(app_private.open_scheduled_valid_point(pt),false)
    or row(last_pt->'lat',last_pt->'lon')=row(pt->'lat',pt->'lon') then
   raise exception 'OPEN_SCHEDULED_ROUTE_INVALID' using errcode='22023'; end if;
  last_pt:=pt;
 end loop;
 if row(last_pt->'lat',last_pt->'lon')=row(p_destination->'lat',p_destination->'lon') then
  raise exception 'OPEN_SCHEDULED_ROUTE_INVALID' using errcode='22023'; end if;
 q:=app_private.calculate_marketplace_customer_quote_smart_v1(p_project_id,'passenger',p_vehicle_code,p_passenger_count,p_pickup_at,
   app_private.open_scheduled_route_details(p_origin,p_destination,p_waypoints,p_distance_m,p_duration_seconds));
 price:=(q->>'recommended_price')::numeric;
 if q->>'currency' is distinct from 'CUP' or price is null or price not between 1 and 100000 or price<>trunc(price)
  or nullif(q->>'pricing_version','') is null or jsonb_typeof(q->'pricing_breakdown') is distinct from 'object'
  then raise exception 'OPEN_SCHEDULED_OFFICIAL_PRICE_INVALID' using errcode='22023'; end if;
 insert into app_private.marketplace_open_scheduled_route_proofs(project_id,actor_user_id,pickup_at,vehicle_code,passenger_count,
   origin,destination,waypoints,distance_m,duration_seconds,official_quote,official_price)
 values(p_project_id,p_actor,p_pickup_at,p_vehicle_code,p_passenger_count,p_origin,p_destination,p_waypoints,
   p_distance_m,p_duration_seconds,q,price::integer) returning * into r;
 return jsonb_build_object('route_proof_id',r.id,'official_price',r.official_price,'distance_km',r.distance_m::numeric/1000,
   'duration_seconds',r.duration_seconds,'expires_at',r.expires_at);
end$$;

create function app_private.open_scheduled_offer_admin_json(o app_private.marketplace_open_scheduled_offers)
returns jsonb language sql stable set search_path='' as $$
 select to_jsonb(o)||jsonb_build_object('status',case when o.status='claimed' and a.status='cancelled' then 'cancelled'
  when o.status='open' and o.claim_deadline<=statement_timestamp() then 'expired'
  when o.status='draft' and o.quote_expires_at<=statement_timestamp() then 'expired' else o.status end,
  'customer_name',c.display_name,'origin_text',p.origin->>'label','destination_text',p.destination->>'label',
  'waypoints',p.waypoints,'distance_km',p.distance_m::numeric/1000,'route_duration_seconds',p.duration_seconds,
  'pickup_local',to_char(app_private.marketplace_havana_official_time(o.pickup_at,'America/Havana'),'YYYY-MM-DD HH24:MI'),
  'deadline_local',to_char(app_private.marketplace_havana_official_time(o.claim_deadline,'America/Havana'),'YYYY-MM-DD HH24:MI'))
 from app_private.marketplace_open_scheduled_route_proofs p
 join public.customers c on c.project_id=o.project_id and c.id=o.customer_id
 left join app_private.marketplace_scheduled_assignments a on a.project_id=o.project_id and a.id=o.assignment_id
 where p.project_id=o.project_id and p.id=o.route_proof_id
$$;
create function public.admin_prepare_marketplace_open_scheduled_offer(
 p_project_id uuid,p_customer_id uuid,p_request_key uuid,p_route_proof_id uuid,
 p_origin_area text,p_destination_area text,p_duration_minutes integer,p_claim_deadline timestamptz,
 p_price_mode text,p_expected_official_price integer,p_manual_price integer,p_manual_reason text,p_notes text
) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid; proof app_private.marketplace_open_scheduled_route_proofs%rowtype;
 o app_private.marketplace_open_scheduled_offers%rowtype; amount integer;
 reason text:=nullif(btrim(p_manual_reason),''); notes_value text:=nullif(btrim(p_notes),''); digest_value text;
begin
 actor:=app_private.require_open_scheduled_admin(p_project_id);
 if p_customer_id is null or p_request_key is null or p_route_proof_id is null
  or p_expected_official_price is null or p_price_mode is null or p_price_mode not in ('platform','manual')
  or p_duration_minutes is null or p_duration_minutes not between 5 and 720
  or p_claim_deadline is null or not isfinite(p_claim_deadline)
  or not app_private.open_scheduled_valid_area(p_origin_area) or not app_private.open_scheduled_valid_area(p_destination_area)
  or char_length(coalesce(notes_value,''))>500
 then raise exception 'OPEN_SCHEDULED_FIELDS_INVALID' using errcode='22023'; end if;
 if p_price_mode='manual' and (p_manual_price is null or p_manual_price not between 1 and 100000
  or reason is null or char_length(reason) not between 3 and 240)
 then raise exception 'OPEN_SCHEDULED_MANUAL_PRICE_INVALID' using errcode='22023'; end if;
 if p_price_mode='platform' and (p_manual_price is not null or reason is not null)
 then raise exception 'OPEN_SCHEDULED_PRICE_MODE_INVALID' using errcode='22023'; end if;
 if not exists(select 1 from public.customers c where c.project_id=p_project_id and c.id=p_customer_id)
  or exists(select 1 from public.marketplace_admin_test_customers c where c.project_id=p_project_id and c.customer_id=p_customer_id)
 then raise exception 'CARE_CUSTOMER_NOT_FOUND' using errcode='P0002'; end if;
 digest_value:=encode(extensions.digest(convert_to(jsonb_build_object('actor',actor,'customer',p_customer_id,
  'route_proof',p_route_proof_id,'origin_area',p_origin_area,'destination_area',p_destination_area,
  'duration_minutes',p_duration_minutes,'claim_deadline',p_claim_deadline,'mode',p_price_mode,
  'official',p_expected_official_price,'manual',p_manual_price,'reason',reason,'notes',notes_value)::text,'UTF8'),'sha256'),'hex');
 perform pg_advisory_xact_lock(hashtextextended('open-scheduled:prepare:'||p_project_id::text||':'||p_request_key::text,0));
 select * into o from app_private.marketplace_open_scheduled_offers a where a.project_id=p_project_id and a.request_key=p_request_key for update;
 if found then
  if o.payload_hash<>digest_value or o.actor_user_id<>actor then raise exception 'OPEN_SCHEDULED_IDEMPOTENCY_CONFLICT' using errcode='22023'; end if;
  return app_private.open_scheduled_offer_admin_json(o);
 end if;
 select * into proof from app_private.marketplace_open_scheduled_route_proofs p
  where p.project_id=p_project_id and p.id=p_route_proof_id and p.actor_user_id=actor for update;
 if not found or proof.expires_at<=clock_timestamp() or proof.consumed_at is not null
  or proof.official_price<>p_expected_official_price or p_duration_minutes*60<proof.duration_seconds
  or p_claim_deadline<=clock_timestamp()+interval '1 minute' or p_claim_deadline>=proof.pickup_at
 then raise exception 'OPEN_SCHEDULED_ROUTE_OR_PRICE_CHANGED' using errcode='42501'; end if;
 amount:=case when p_price_mode='platform' then proof.official_price else p_manual_price end;
 insert into app_private.marketplace_open_scheduled_offers(project_id,customer_id,actor_user_id,request_key,payload_hash,route_proof_id,
   pickup_at,claim_deadline,duration_minutes,vehicle_code,passenger_count,origin_area,destination_area,notes,
   price_mode,official_price,price_cup,manual_reason,quote_expires_at)
 values(p_project_id,p_customer_id,actor,p_request_key,digest_value,proof.id,proof.pickup_at,p_claim_deadline,p_duration_minutes,
   proof.vehicle_code,proof.passenger_count,p_origin_area,p_destination_area,notes_value,p_price_mode,proof.official_price,amount,reason,
   least(now()+interval '2 hours',p_claim_deadline)) returning * into o;
 update app_private.marketplace_open_scheduled_route_proofs set consumed_at=now() where id=proof.id;
 return app_private.open_scheduled_offer_admin_json(o);
end$$;

-- Private and open bookings use one customer advisory lock/recheck so a
-- later direct private assignment cannot silently double-book an open customer.
create function app_private.open_scheduled_customer_conflict(p_project uuid,p_customer uuid,p_start timestamptz,p_end timestamptz,p_exclude uuid default null)
returns boolean language sql stable set search_path='' as $$
 select exists(select 1 from app_private.marketplace_scheduled_assignments a
  where a.project_id=p_project and a.customer_id=p_customer
    and a.pickup_at<p_end and a.pickup_at+make_interval(mins=>a.duration_minutes)>p_start
    and (a.status='accepted' or (a.status='pending' and a.pickup_at>clock_timestamp())))
 or exists(select 1 from app_private.marketplace_open_scheduled_offers o
  where o.project_id=p_project and o.customer_id=p_customer and o.status='open' and o.claim_deadline>clock_timestamp()
    and (p_exclude is null or o.id<>p_exclude) and o.pickup_at<p_end and o.pickup_at+make_interval(mins=>o.duration_minutes)>p_start)
$$;
create function app_private.guard_private_against_open_booking() returns trigger
language plpgsql set search_path='' as $$
begin
 if new.status in ('pending','accepted') and app_private.open_scheduled_live(new.project_id) then
  perform pg_advisory_xact_lock(hashtextextended('scheduled-assignment:customer:'||new.customer_id::text,0));
  if exists(select 1 from app_private.marketplace_open_scheduled_offers o
   where o.project_id=new.project_id and o.customer_id=new.customer_id and o.status='open' and o.claim_deadline>clock_timestamp()
     and o.pickup_at<new.pickup_at+make_interval(mins=>new.duration_minutes)
     and o.pickup_at+make_interval(mins=>o.duration_minutes)>new.pickup_at)
  then raise exception 'OPEN_SCHEDULED_CUSTOMER_OVERLAP' using errcode='23P01'; end if;
 end if;
 return new;
end$$;
create trigger guard_private_against_open_booking before insert on app_private.marketplace_scheduled_assignments
 for each row execute function app_private.guard_private_against_open_booking();

create function public.admin_publish_marketplace_open_scheduled_offer(
 p_project_id uuid,p_offer_id uuid,p_accepted_price integer,p_accepted_pickup timestamptz,p_channel text,p_acceptance_excerpt text
) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid; o app_private.marketplace_open_scheduled_offers%rowtype; proof app_private.marketplace_open_scheduled_route_proofs%rowtype;
 q jsonb; excerpt text:=nullif(btrim(p_acceptance_excerpt),'');
begin
 actor:=app_private.require_open_scheduled_admin(p_project_id);
 select * into o from app_private.marketplace_open_scheduled_offers a where a.project_id=p_project_id and a.id=p_offer_id for update;
 if not found then raise exception 'OPEN_SCHEDULED_OFFER_NOT_FOUND' using errcode='P0002'; end if;
 if row(p_accepted_price,p_accepted_pickup) is distinct from row(o.price_cup,o.pickup_at)
 or p_channel is null or p_channel not in ('phone','whatsapp','sms','in_person')
 or excerpt is null or char_length(excerpt) not between 2 and 240
 then raise exception 'OPEN_SCHEDULED_CUSTOMER_ACCEPTANCE_INVALID' using errcode='22023'; end if;
 if o.status='open' then
  if o.confirmation_channel is distinct from p_channel or o.acceptance_excerpt is distinct from excerpt
   then raise exception 'OPEN_SCHEDULED_IDEMPOTENCY_CONFLICT' using errcode='22023'; end if;
  return app_private.open_scheduled_offer_admin_json(o);
 end if;
 if o.status<>'draft' or o.quote_expires_at<=clock_timestamp() or o.claim_deadline<=clock_timestamp()
 then raise exception 'OPEN_SCHEDULED_QUOTE_EXPIRED' using errcode='22023'; end if;
 perform pg_advisory_xact_lock(hashtextextended('scheduled-assignment:customer:'||o.customer_id::text,0));
 if app_private.open_scheduled_customer_conflict(o.project_id,o.customer_id,o.pickup_at,o.pickup_at+make_interval(mins=>o.duration_minutes),o.id)
 then raise exception 'OPEN_SCHEDULED_CUSTOMER_OVERLAP' using errcode='23P01'; end if;
 select * into strict proof from app_private.marketplace_open_scheduled_route_proofs p where p.project_id=o.project_id and p.id=o.route_proof_id;
 q:=app_private.calculate_marketplace_customer_quote_smart_v1(o.project_id,'passenger',o.vehicle_code,o.passenger_count,o.pickup_at,
     app_private.open_scheduled_route_details(proof.origin,proof.destination,proof.waypoints,proof.distance_m,proof.duration_seconds));
 if (q->>'recommended_price')::numeric is distinct from o.official_price::numeric
  or q->>'pricing_version' is distinct from proof.official_quote->>'pricing_version'
 then raise exception 'OPEN_SCHEDULED_ROUTE_OR_PRICE_CHANGED' using errcode='42501'; end if;
 update app_private.marketplace_open_scheduled_offers a set status='open',confirmed_at=clock_timestamp(),confirmed_by=actor,
  confirmation_channel=p_channel,acceptance_excerpt=excerpt,opened_at=clock_timestamp()
  where a.id=o.id returning * into o;
 -- Optional, web-only announcement. No APK events, no customer data, one per
 -- eligible driver/offer; dispatcher will revalidate open status and capacity.
 if exists(select 1 from app_private.marketplace_open_scheduled_policy p where p.project_id=o.project_id and p.enabled and p.push_web_enabled) then
  insert into public.notification_outbox(project_id,user_id,kind,notification_date,dedupe_key,title,body,data,next_attempt_at)
  select o.project_id,d.user_id,'marketplace_scheduled_open_offer',current_date,'marketplace_scheduled_open_offer:'||o.id::text,
   'Nueva reserva programada','Consulta la recogida, importe y modalidad en Reservas disponibles.',
   jsonb_build_object('event_type','marketplace_scheduled_open_offer','open_scheduled_offer_id',o.id,
     'target_platform','web','target_audience','client','claim_deadline',o.claim_deadline),clock_timestamp()
  from public.driver_profiles d where d.project_id=o.project_id
    and app_private.open_scheduled_actor_eligible(o.project_id,d.user_id,o.vehicle_code,o.passenger_count)
    and exists(select 1 from public.push_device_tokens t where t.project_id=o.project_id and t.user_id=d.user_id
      and t.enabled and t.platform='web' and t.app_scope='client')
  on conflict(project_id,user_id,kind,dedupe_key) do nothing;
 end if;
 return app_private.open_scheduled_offer_admin_json(o);
end$$;
create function public.admin_list_marketplace_open_scheduled_offers(p_project_id uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 perform app_private.require_open_scheduled_admin_actor(p_project_id);
 return coalesce((select jsonb_agg(app_private.open_scheduled_offer_admin_json(q.item) order by q.pickup_at,q.id) from
  (select a as item,a.pickup_at,a.id from app_private.marketplace_open_scheduled_offers a where a.project_id=p_project_id
    and a.pickup_at>=statement_timestamp()-interval '30 days' order by a.pickup_at limit 100) q),'[]'::jsonb);
end$$;

create function public.driver_marketplace_open_scheduled_ready() returns boolean
language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and exists(select 1 from public.projects p where p.slug='tuktuk-control'
  and app_private.open_scheduled_live(p.id) and app_private.marketplace_scheduled_pilot_driver_live(p.id,auth.uid()))
$$;
create function public.driver_list_marketplace_open_scheduled_offers() returns jsonb
language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(jsonb_build_object('id',o.id,'pickup_at',o.pickup_at,
  'pickup_local',to_char(app_private.marketplace_havana_official_time(o.pickup_at,'America/Havana'),'YYYY-MM-DD HH24:MI'),
  'claim_deadline',o.claim_deadline,
  'deadline_local',to_char(app_private.marketplace_havana_official_time(o.claim_deadline,'America/Havana'),'YYYY-MM-DD HH24:MI'),
  'origin_area',o.origin_area,'destination_area',o.destination_area,'passenger_count',o.passenger_count,
  'stop_count',jsonb_array_length(p.waypoints),'vehicle_code',o.vehicle_code,'distance_km',round(p.distance_m::numeric/1000,2),
  'duration_minutes',o.duration_minutes,'price_cup',o.price_cup) order by o.pickup_at,o.id),'[]'::jsonb)
 from (select a.* from app_private.marketplace_open_scheduled_offers a
  where a.status='open' and a.claim_deadline>statement_timestamp() and auth.uid() is not null
    and app_private.open_scheduled_live(a.project_id)
    and app_private.open_scheduled_actor_eligible(a.project_id,auth.uid(),a.vehicle_code,a.passenger_count)
  order by a.pickup_at,a.id limit 50) o
 join app_private.marketplace_open_scheduled_route_proofs p on p.project_id=o.project_id and p.id=o.route_proof_id
$$;
-- Only already-accepted, future open jobs belonging to the actor. Remains
-- available if the open-offer acquisition gate is turned off later.
create function public.driver_list_my_open_scheduled_reservations() returns jsonb
language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(jsonb_build_object('job_id',o.job_id,'assignment_id',o.assignment_id,'pickup_at',o.pickup_at,
  'pickup_local',to_char(app_private.marketplace_havana_official_time(o.pickup_at,'America/Havana'),'YYYY-MM-DD HH24:MI'),
  'waypoints',r.waypoints) order by o.pickup_at),'[]'::jsonb)
 from app_private.marketplace_open_scheduled_offers o
 join app_private.marketplace_open_scheduled_route_proofs r on r.project_id=o.project_id and r.id=o.route_proof_id
 join public.jobs j on j.project_id=o.project_id and j.id=o.job_id and j.assigned_driver_user_id=auth.uid() and j.status='accepted'
 where auth.uid() is not null and o.status='claimed' and o.claimed_driver_id=auth.uid() and o.pickup_at>statement_timestamp()
$$;
create function app_private.open_scheduled_skip_announcements(p_project uuid,p_offer uuid) returns void
language sql set search_path='' as $$
 update public.notification_outbox set delivery_status='skipped',last_error='Open scheduled offer no longer available',
  claim_id=null,claimed_at=null,next_attempt_at=null
 where project_id=p_project and kind='marketplace_scheduled_open_offer'
  and dedupe_key='marketplace_scheduled_open_offer:'||p_offer::text and delivery_status in ('pending','processing')
$$;

create function public.driver_claim_marketplace_open_scheduled_offer(p_offer_id uuid,p_vehicle_id text,p_idempotency_key uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); o app_private.marketplace_open_scheduled_offers%rowtype;
 proof app_private.marketplace_open_scheduled_route_proofs%rowtype; a_id uuid; route_id uuid; sr uuid; jid uuid;
 fee numeric; accepted public.jobs%rowtype; q jsonb; current_status text;
begin
 if actor is null or p_idempotency_key is null or nullif(btrim(p_vehicle_id),'') is null
 then raise exception 'OPEN_SCHEDULED_AUTH_REQUIRED' using errcode='42501'; end if;
 select * into o from app_private.marketplace_open_scheduled_offers a where a.id=p_offer_id for update;
 if not found then raise exception 'OPEN_SCHEDULED_NOT_AVAILABLE' using errcode='P0002'; end if;
 if o.status='claimed' and o.claimed_driver_id=actor and o.claim_key=p_idempotency_key and o.claimed_vehicle_id=p_vehicle_id then
  select j.status into strict current_status from public.jobs j where j.project_id=o.project_id and j.id=o.job_id and j.assigned_driver_user_id=actor;
  return jsonb_build_object('offer_id',o.id,'assignment_id',o.assignment_id,'job_id',o.job_id,'status',current_status,'repeated',true);
 end if;
 if o.status<>'open' or o.claim_deadline<=clock_timestamp() or not app_private.open_scheduled_live(o.project_id)
  or not app_private.open_scheduled_actor_eligible(o.project_id,actor,o.vehicle_code,o.passenger_count,p_vehicle_id)
 then raise exception 'OPEN_SCHEDULED_NOT_AVAILABLE' using errcode='42501'; end if;
 perform pg_advisory_xact_lock(hashtextextended('scheduled-assignment:driver:'||actor::text,0));
 perform pg_advisory_xact_lock(hashtextextended('scheduled-assignment:customer:'||o.customer_id::text,0));
 if o.claim_deadline<=clock_timestamp() or not app_private.open_scheduled_actor_eligible(o.project_id,actor,o.vehicle_code,o.passenger_count,p_vehicle_id)
 then raise exception 'OPEN_SCHEDULED_NOT_AVAILABLE' using errcode='42501'; end if;
 if app_private.open_scheduled_customer_conflict(o.project_id,o.customer_id,o.pickup_at,o.pickup_at+make_interval(mins=>o.duration_minutes),o.id)
 then raise exception 'OPEN_SCHEDULED_CUSTOMER_OVERLAP' using errcode='23P01'; end if;
 if exists(select 1 from app_private.marketplace_scheduled_assignments a
  where a.driver_id=actor and a.pickup_at<o.pickup_at+make_interval(mins=>o.duration_minutes)
   and a.pickup_at+make_interval(mins=>a.duration_minutes)>o.pickup_at
   and (a.status='accepted' or (a.status='pending' and a.pickup_at>clock_timestamp())))
 then raise exception 'OPEN_SCHEDULED_DRIVER_OVERLAP' using errcode='23P01'; end if;
 if exists(select 1 from app_private.marketplace_scheduled_commercial_links l where l.project_id=o.project_id and l.idempotency_key=p_idempotency_key)
 then raise exception 'OPEN_SCHEDULED_IDEMPOTENCY_CONFLICT' using errcode='22023'; end if;
 select * into strict proof from app_private.marketplace_open_scheduled_route_proofs p where p.project_id=o.project_id and p.id=o.route_proof_id;
 q:=proof.official_quote;
 if o.confirmed_at is null or o.confirmed_by is null or o.acceptance_excerpt is null
  or proof.pickup_at is distinct from o.pickup_at or proof.passenger_count<>o.passenger_count or proof.vehicle_code<>o.vehicle_code
  or proof.official_price<>o.official_price or (q->>'recommended_price')::numeric is distinct from o.official_price::numeric
 then raise exception 'OPEN_SCHEDULED_CUSTOMER_ACCEPTANCE_INVALID' using errcode='42501'; end if;
 -- Temporary state is invisible outside the transaction. It prevents the
 -- private-overlap trigger treating this very offer as a different booking.
 update app_private.marketplace_open_scheduled_offers set status='claiming' where id=o.id;
 insert into app_private.marketplace_scheduled_assignments(project_id,customer_id,driver_id,vehicle_code,actor_user_id,idempotency_key,
   origin_text,origin_lat,origin_lng,destination_text,destination_lat,destination_lng,pickup_at,duration_minutes,price_cup,notes)
 values(o.project_id,o.customer_id,actor,o.vehicle_code,o.actor_user_id,o.id,
   proof.origin->>'label',(proof.origin->>'lat')::numeric,(proof.origin->>'lon')::numeric,
   proof.destination->>'label',(proof.destination->>'lat')::numeric,(proof.destination->>'lon')::numeric,
   o.pickup_at,o.duration_minutes,o.price_cup,o.notes) returning id into a_id;
 insert into app_private.marketplace_scheduled_route_proofs(reservation_id,project_id,actor_user_id,
  origin_lat,origin_lng,destination_lat,destination_lng,distance_m,duration_seconds)
 values(a_id,o.project_id,o.actor_user_id,(proof.origin->>'lat')::numeric,(proof.origin->>'lon')::numeric,
  (proof.destination->>'lat')::numeric,(proof.destination->>'lon')::numeric,proof.distance_m,proof.duration_seconds) returning id into route_id;
 insert into app_private.marketplace_scheduled_customer_confirmations(project_id,reservation_id,price_cup,pickup_at,channel,recorded_by)
 values(o.project_id,a_id,o.price_cup,o.pickup_at,o.confirmation_channel,o.confirmed_by);
 select f.commission_rate into fee from public.project_marketplace_financial_settings f where f.project_id=o.project_id for share;
 if fee is null or fee<=0 or fee>1 then raise exception 'SCHEDULED_WALLET_POLICY_CHANGED' using errcode='40001'; end if;
 -- Extended adapter retains real passengers, ordered waypoints and official
 -- snapshot while preserving existing canonical finance/availability core.
 insert into public.service_requests(project_id,customer_id,service_code,origin_text,destination_text,scheduled_for,
  passenger_count,vehicle_category_code,notes,details)
 values(o.project_id,o.customer_id,'passenger',proof.origin->>'label',proof.destination->>'label',o.pickup_at,
  o.passenger_count,o.vehicle_code,o.notes,app_private.open_scheduled_route_details(proof.origin,proof.destination,proof.waypoints,
    proof.distance_m,proof.duration_seconds)||jsonb_build_object('booking_channel','admin_customer_care_open_scheduled',
     'contact_preference',o.confirmation_channel)) returning id into sr;
 insert into public.jobs(project_id,service_request_id,service_code,status,recommended_price,final_price,currency,pricing_version,
  pricing_breakdown,commission_rate_snapshot,pricing_vehicle_category_code,pricing_engine_version,pricing_tariff_id,
  pricing_total_usd,exchange_rate_snapshot,exchange_rate_source_snapshot,exchange_rate_updated_at_snapshot,
  exchange_rate_fallback_used,cup_before_rounding,rounding_mode_snapshot,rounding_increment_snapshot)
 values(o.project_id,sr,'passenger','requested',o.official_price,o.price_cup,'CUP',q->>'pricing_version',q->'pricing_breakdown',fee,
  o.vehicle_code,q->>'pricing_engine_version',(q->>'pricing_tariff_id')::uuid,(q->>'pricing_total_usd')::numeric,
  (q->>'exchange_rate_snapshot')::numeric,q->>'exchange_rate_source_snapshot',(q->>'exchange_rate_updated_at_snapshot')::timestamptz,
  (q->>'exchange_rate_fallback_used')::boolean,(q->>'cup_before_rounding')::numeric,q->>'rounding_mode_snapshot',
  (q->>'rounding_increment_snapshot')::numeric) returning id into jid;
 insert into app_private.marketplace_scheduled_commercial_links(assignment_id,project_id,job_id,driver_id,vehicle_id,route_proof_id,idempotency_key)
 values(a_id,o.project_id,jid,actor,p_vehicle_id,route_id,p_idempotency_key);
 insert into public.marketplace_admin_care_jobs(project_id,customer_id,job_id,actor_user_id,idempotency_key,payload_hash)
 values(o.project_id,o.customer_id,jid,o.actor_user_id,o.id,encode(extensions.digest(convert_to(jsonb_build_object(
  'kind','open_scheduled_offer_v1','offer_id',o.id,'assignment_id',a_id,'proof_id',proof.id,'price_cup',o.price_cup,
  'official_price',o.official_price,'pickup_at',o.pickup_at,'passenger_count',o.passenger_count,'waypoints',proof.waypoints)::text,'UTF8'),'sha256'),'hex'));
 perform app_private.capture_marketplace_scheduled_wallet_snapshot(jid);
 -- The same canonical acceptance reserves commission if due but does not debit
 -- wallet or seize driver availability for a future scheduled job.
 accepted:=app_private.accept_marketplace_job_core_v_schedule(jid,p_vehicle_id,p_idempotency_key,a_id);
 if accepted.id is distinct from jid or accepted.status is distinct from 'accepted'
  or accepted.assigned_driver_user_id is distinct from actor or accepted.assigned_vehicle_id is distinct from p_vehicle_id
  or accepted.final_price is distinct from o.price_cup::numeric
 then raise exception 'OPEN_SCHEDULED_CANONICAL_POSTCONDITION'; end if;
 update app_private.marketplace_scheduled_assignments set status='accepted',responded_at=clock_timestamp() where id=a_id;
 update app_private.marketplace_open_scheduled_offers set status='claimed',claimed_at=clock_timestamp(),
  claimed_driver_id=actor,claimed_vehicle_id=p_vehicle_id,claim_key=p_idempotency_key,assignment_id=a_id,job_id=jid where id=o.id;
 perform app_private.open_scheduled_skip_announcements(o.project_id,o.id);
 -- Pending private offer generated by the insert was invalidated on accepted
 -- before commit; only the established scheduled reminder may remain pending.
 return jsonb_build_object('offer_id',o.id,'assignment_id',a_id,'job_id',jid,'status','accepted','repeated',false);
end$$;

create function public.admin_cancel_marketplace_open_scheduled_offer(p_project_id uuid,p_offer_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid; o app_private.marketplace_open_scheduled_offers%rowtype;
begin
 actor:=app_private.require_open_scheduled_admin_actor(p_project_id);
 select * into o from app_private.marketplace_open_scheduled_offers a where a.project_id=p_project_id and a.id=p_offer_id for update;
 if not found then raise exception 'OPEN_SCHEDULED_OFFER_NOT_FOUND' using errcode='P0002'; end if;
 if o.status='claimed' then raise exception 'SCHEDULED_USE_LINKED_JOB_CANCELLATION' using errcode='42501'; end if;
 if o.status in ('draft','open') then
  update app_private.marketplace_open_scheduled_offers set status='cancelled',cancelled_at=clock_timestamp(),cancelled_by=actor
   where id=o.id returning * into o;
  perform app_private.open_scheduled_skip_announcements(o.project_id,o.id);
 end if;
 return app_private.open_scheduled_offer_admin_json(o);
end$$;

create function public.marketplace_open_scheduled_push_current(p_project_id uuid,p_notification_id bigint,p_claim_id uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.notification_outbox n
  join app_private.marketplace_open_scheduled_offers o on o.project_id=n.project_id
    and n.data->>'open_scheduled_offer_id'=o.id::text
  join app_private.marketplace_open_scheduled_policy p on p.project_id=o.project_id and p.enabled and p.push_web_enabled
  where n.project_id=p_project_id and n.id=p_notification_id and n.claim_id=p_claim_id and n.delivery_status='processing'
   and n.kind='marketplace_scheduled_open_offer' and n.data->>'target_platform'='web' and n.data->>'target_audience'='client'
   and o.status='open' and o.claim_deadline>statement_timestamp() and app_private.open_scheduled_live(o.project_id)
   and app_private.open_scheduled_actor_eligible(o.project_id,n.user_id,o.vehicle_code,o.passenger_count))
$$;

revoke all on function app_private.open_scheduled_live(uuid),app_private.require_open_scheduled_admin_actor(uuid),app_private.require_open_scheduled_admin(uuid),
 app_private.open_scheduled_actor_eligible(uuid,uuid,text,integer,text),app_private.open_scheduled_valid_point(jsonb),
 app_private.open_scheduled_valid_area(text),app_private.open_scheduled_route_details(jsonb,jsonb,jsonb,integer,integer),
 app_private.open_scheduled_offer_admin_json(app_private.marketplace_open_scheduled_offers),
 app_private.open_scheduled_customer_conflict(uuid,uuid,timestamptz,timestamptz,uuid),
 app_private.guard_private_against_open_booking(),app_private.open_scheduled_skip_announcements(uuid,uuid) from public,anon,authenticated;
revoke all on function public.admin_marketplace_open_scheduled_ready(uuid),
 public.service_record_marketplace_open_scheduled_route(uuid,uuid,timestamptz,text,integer,jsonb,jsonb,jsonb,integer,integer),
 public.admin_prepare_marketplace_open_scheduled_offer(uuid,uuid,uuid,uuid,text,text,integer,timestamptz,text,integer,integer,text,text),
 public.admin_publish_marketplace_open_scheduled_offer(uuid,uuid,integer,timestamptz,text,text),
 public.admin_list_marketplace_open_scheduled_offers(uuid),public.driver_marketplace_open_scheduled_ready(),
 public.driver_list_marketplace_open_scheduled_offers(),public.driver_list_my_open_scheduled_reservations(),
 public.driver_claim_marketplace_open_scheduled_offer(uuid,text,uuid),public.admin_cancel_marketplace_open_scheduled_offer(uuid,uuid),
 public.marketplace_open_scheduled_push_current(uuid,bigint,uuid) from public,anon,authenticated;
grant execute on function public.admin_marketplace_open_scheduled_ready(uuid),
 public.admin_prepare_marketplace_open_scheduled_offer(uuid,uuid,uuid,uuid,text,text,integer,timestamptz,text,integer,integer,text,text),
 public.admin_publish_marketplace_open_scheduled_offer(uuid,uuid,integer,timestamptz,text,text),
 public.admin_list_marketplace_open_scheduled_offers(uuid),public.driver_marketplace_open_scheduled_ready(),
 public.driver_list_marketplace_open_scheduled_offers(),public.driver_list_my_open_scheduled_reservations(),
 public.driver_claim_marketplace_open_scheduled_offer(uuid,text,uuid),public.admin_cancel_marketplace_open_scheduled_offer(uuid,uuid) to authenticated;
grant execute on function public.service_record_marketplace_open_scheduled_route(uuid,uuid,timestamptz,text,integer,jsonb,jsonb,jsonb,integer,integer),
 public.marketplace_open_scheduled_push_current(uuid,bigint,uuid) to service_role;
commit;
