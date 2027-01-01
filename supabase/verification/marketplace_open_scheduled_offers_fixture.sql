\set ON_ERROR_STOP on
-- Fresh disposable PostgreSQL database only. Pricing and wallet acceptance
-- dependencies are deterministic fixtures; existing departure and push/cancel
-- triggers below are the production definitions, not a live connection.
create role anon nologin;
create role authenticated nologin;
create role service_role nologin;
create schema auth;
create schema app_private;
create schema extensions;
create extension pgcrypto schema extensions;
create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
create table public.projects(id uuid primary key,slug text);
create table public.project_members(project_id uuid,user_id uuid,role text);
create table public.project_role_permissions(role_code text,permission_code text);
create table public.customers(project_id uuid,id uuid,display_name text,whatsapp_phone text,primary key(project_id,id));
create table public.marketplace_admin_test_customers(project_id uuid,customer_id uuid);
create table public.driver_profiles(project_id uuid,user_id uuid,status text,activated_at timestamptz,suspended_at timestamptz);
create table public.vehicles(project_id uuid,id text,category_code text,marketplace_status text,deleted_at timestamptz,passenger_capacity integer,owner_user_id uuid);
create table public.driver_vehicle_assignments(project_id uuid,driver_user_id uuid,vehicle_id text,is_active boolean,is_available boolean,accepting_jobs boolean default true);
create table public.vehicle_services(project_id uuid,vehicle_id text,service_code text,enabled boolean);
create table public.push_device_tokens(project_id uuid,user_id uuid,enabled boolean,platform text,app_scope text);
create table public.notification_outbox(id bigserial primary key,project_id uuid,user_id uuid,kind text,notification_date date,dedupe_key text,
 title text,body text,data jsonb,next_attempt_at timestamptz,delivery_status text default 'pending',last_error text,
 claim_id uuid,claimed_at timestamptz,unique(project_id,user_id,kind,dedupe_key));
create table public.service_requests(id uuid primary key default gen_random_uuid(),project_id uuid,customer_id uuid,service_code text,
 origin_text text,destination_text text,scheduled_for timestamptz,passenger_count int,vehicle_category_code text,notes text,details jsonb);
create table public.jobs(id uuid default gen_random_uuid(),project_id uuid,service_request_id uuid,service_code text,status text,
 recommended_price numeric,final_price numeric,currency text,pricing_version text,pricing_breakdown jsonb,
 commission_rate_snapshot numeric,pricing_vehicle_category_code text,pricing_engine_version text,pricing_tariff_id uuid,
 pricing_total_usd numeric,exchange_rate_snapshot numeric,exchange_rate_source_snapshot text,exchange_rate_updated_at_snapshot timestamptz,
 exchange_rate_fallback_used boolean,cup_before_rounding numeric,rounding_mode_snapshot text,rounding_increment_snapshot numeric,
 assigned_driver_user_id uuid,assigned_vehicle_id text,is_test boolean default false,test_deleted_at timestamptz,primary key(project_id,id));
create table public.project_marketplace_financial_settings(project_id uuid,commission_rate numeric);
create table public.marketplace_admin_care_jobs(project_id uuid,customer_id uuid,job_id uuid,actor_user_id uuid,idempotency_key uuid,payload_hash text,
 unique(project_id,idempotency_key));
create table public.commission_reservations(project_id uuid,job_id uuid,user_id uuid,amount numeric,final_price_snapshot numeric,
 commission_rate_snapshot numeric,status text default 'reserved');
create table public.fixture_wallet_ledger(job_id uuid,amount numeric);
create table app_private.marketplace_scheduled_assignments(id uuid default gen_random_uuid(),project_id uuid,customer_id uuid,driver_id uuid,
 vehicle_code text,actor_user_id uuid,idempotency_key uuid,origin_text text,origin_lat numeric,origin_lng numeric,destination_text text,
 destination_lat numeric,destination_lng numeric,pickup_at timestamptz,duration_minutes int,price_cup integer,notes text,status text default 'pending',
 responded_at timestamptz,cancelled_at timestamptz,primary key(project_id,id),unique(project_id,idempotency_key));
create table app_private.marketplace_scheduled_route_proofs(id uuid default gen_random_uuid(),reservation_id uuid,project_id uuid,actor_user_id uuid,
 origin_lat numeric,origin_lng numeric,destination_lat numeric,destination_lng numeric,distance_m integer,duration_seconds integer);
create table app_private.marketplace_scheduled_customer_confirmations(project_id uuid,reservation_id uuid,price_cup integer,pickup_at timestamptz,
 channel text,recorded_by uuid);
create table app_private.marketplace_scheduled_commercial_links(assignment_id uuid,project_id uuid,job_id uuid,driver_id uuid,vehicle_id text,
 route_proof_id uuid,idempotency_key uuid,unique(project_id,idempotency_key));
create function app_private.marketplace_scheduled_pilot_live(uuid) returns boolean language sql stable as $$select true$$;
create function app_private.marketplace_scheduled_push_enabled(uuid) returns boolean language sql stable as $$select true$$;
create function app_private.marketplace_scheduled_pilot_member(p uuid,u uuid,r text) returns boolean language sql stable as $$
 select exists(select 1 from public.project_members m where m.project_id=p and m.user_id=u and m.role in ('admin','owner') and r='admin')
$$;
create function app_private.require_marketplace_care_manual_admin(p uuid) returns uuid language plpgsql stable as $$
begin if not app_private.marketplace_scheduled_pilot_member(p,auth.uid(),'admin') then raise exception 'PERMISSION_DENIED' using errcode='42501';end if;return auth.uid();end$$;
create function app_private.marketplace_scheduled_admin_actor(p uuid) returns uuid language sql stable as $$select app_private.require_marketplace_care_manual_admin(p)$$;
create function app_private.marketplace_scheduled_pilot_driver_live(p uuid,u uuid) returns boolean language sql stable as $$
 select exists(select 1 from public.driver_profiles d where d.project_id=p and d.user_id=u and d.status='active' and d.activated_at is not null and d.suspended_at is null)
$$;
create function app_private.marketplace_scheduled_driver_eligible(p uuid,u uuid,c text) returns boolean language sql stable as $$
 select app_private.marketplace_scheduled_pilot_driver_live(p,u) and exists(select 1 from public.driver_vehicle_assignments a
 join public.vehicles v on v.project_id=a.project_id and v.id=a.vehicle_id
 where a.project_id=p and a.driver_user_id=u and a.is_active and v.category_code=c)
$$;
create function app_private.marketplace_onboarding_requirements_complete(uuid,text) returns boolean language sql stable as $$select true$$;
create function app_private.marketplace_havana_official_time(t timestamptz,z text) returns timestamp language sql stable as $$select t at time zone interval '-04:00'$$;
create function app_private.calculate_marketplace_customer_quote_smart_v1(p uuid,s text,v text,n int,t timestamptz,d jsonb)
returns jsonb language plpgsql stable as $$
declare amount integer;
begin
 if t is null or s<>'passenger' or n<1 or jsonb_typeof(d->'route_waypoints')<>'array' then raise exception 'Missing scheduled route facts';end if;
 amount:=1500+100*(n-1)+275*jsonb_array_length(d->'route_waypoints');
 return jsonb_build_object('currency','CUP','recommended_price',amount,'pricing_version','fixture-v1','pricing_engine_version','fixture',
 'pricing_breakdown',jsonb_build_object('passenger_count',n,'stop_count',jsonb_array_length(d->'route_waypoints')));
end$$;
create function app_private.capture_marketplace_scheduled_wallet_snapshot(uuid) returns boolean language sql as $$select true$$;
create function app_private.accept_marketplace_job_core_v_schedule(jid uuid,vehicle text,key uuid,assignment uuid)
returns public.jobs language plpgsql as $$
declare j public.jobs%rowtype; cap integer; pcount integer;
begin
 select * into strict j from public.jobs where id=jid and status='requested';
 select passenger_count into pcount from public.service_requests where id=j.service_request_id;
 select v.passenger_capacity into cap from public.vehicles v join public.driver_vehicle_assignments a
  on a.project_id=v.project_id and a.vehicle_id=v.id and a.driver_user_id=auth.uid()
  where v.project_id=j.project_id and v.id=vehicle and a.is_active;
 if cap is null or cap<pcount then raise exception 'VEHICLE_CAPACITY';end if;
 if not exists(select 1 from app_private.marketplace_scheduled_commercial_links l where l.assignment_id=assignment
    and l.job_id=jid and l.driver_id=auth.uid() and l.vehicle_id=vehicle and l.idempotency_key=key)
 then raise exception 'SCHEDULED_CANONICAL_LINK_REQUIRED';end if;
 insert into public.commission_reservations(project_id,job_id,user_id,amount,final_price_snapshot,commission_rate_snapshot)
 values(j.project_id,j.id,auth.uid(),round(j.final_price*j.commission_rate_snapshot,2),j.final_price,j.commission_rate_snapshot);
 update public.jobs set status='accepted',assigned_driver_user_id=auth.uid(),assigned_vehicle_id=vehicle where id=jid returning * into j;
 -- This stub deliberately models reserve, not debit/availability. Existing
 -- marketplace-scheduled-wallet-integration tests exercise the shared real core.
 return j;
end$$;
CREATE OR REPLACE FUNCTION app_private.claim_scheduled_marketplace_vehicle_on_departure()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$;

CREATE OR REPLACE FUNCTION app_private.marketplace_guard_scheduled_linked_cancellation()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if old.status='accepted' and new.status='cancelled' and exists(
    select 1 from app_private.marketplace_scheduled_commercial_links l
    join public.jobs j on j.project_id=l.project_id and j.id=l.job_id
    where l.project_id=old.project_id and l.assignment_id=old.id
      and j.status not in ('cancelled_by_driver','cancelled_by_customer','expired')
  ) then
    raise exception 'SCHEDULED_USE_LINKED_JOB_CANCELLATION' using errcode='42501';
  end if;
  return new;
end
$function$;

CREATE OR REPLACE FUNCTION app_private.marketplace_scheduled_pilot_write()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if tg_op='INSERT' then
   if not app_private.marketplace_scheduled_pilot_driver_live(new.project_id,new.driver_id)
      or not app_private.marketplace_scheduled_pilot_member(new.project_id,new.actor_user_id,'admin')
   then raise exception 'SCHEDULED_PILOT_NOT_AUTHORIZED' using errcode='42501'; end if;
 elsif old.status is distinct from new.status and new.status in ('accepted','rejected') then
   if not app_private.marketplace_scheduled_pilot_driver_live(new.project_id,new.driver_id)
     then raise exception 'SCHEDULED_PILOT_NOT_AUTHORIZED' using errcode='42501'; end if;
   if new.status='accepted' and not exists(
     select 1 from app_private.marketplace_scheduled_commercial_links x
     where x.project_id=new.project_id and x.assignment_id=new.id and x.driver_id=new.driver_id
   ) then raise exception 'SCHEDULED_USE_COMMERCIAL_ACCEPTANCE' using errcode='42501'; end if;
 end if;
 return new;
end
$function$;

CREATE OR REPLACE FUNCTION app_private.marketplace_scheduled_push_outbox()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$;

CREATE OR REPLACE FUNCTION app_private.marketplace_sync_scheduled_job_cancellation()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if new.status is distinct from old.status and new.status in
     ('cancelled_by_driver','cancelled_by_customer','expired') then
    update app_private.marketplace_scheduled_assignments a
      set status='cancelled',cancelled_at=clock_timestamp()
      from app_private.marketplace_scheduled_commercial_links l
      where l.job_id=new.id and l.project_id=new.project_id
        and a.project_id=l.project_id and a.id=l.assignment_id and a.status='accepted';
  end if;
  return new;
end
$function$;

create trigger fixture_departure before update of status on public.jobs for each row execute function app_private.claim_scheduled_marketplace_vehicle_on_departure();
create trigger fixture_sync_cancel after update of status on public.jobs for each row execute function app_private.marketplace_sync_scheduled_job_cancellation();
create trigger fixture_private_gate before insert or update of status on app_private.marketplace_scheduled_assignments for each row execute function app_private.marketplace_scheduled_pilot_write();
create trigger fixture_private_cancel before update of status on app_private.marketplace_scheduled_assignments for each row execute function app_private.marketplace_guard_scheduled_linked_cancellation();
create trigger fixture_private_push after insert or update of status on app_private.marketplace_scheduled_assignments for each row execute function app_private.marketplace_scheduled_push_outbox();
-- Production already installed the guarded departure recovery; test the exact patch first.
\ir ../migrations/20261226152200_marketplace_private_scheduled_departure_stale_tests.sql
\ir ../migrations/20261226150000_marketplace_open_scheduled_offers.sql
\ir ../migrations/20270101142842_marketplace_server_time_v1.sql
create table public.fixture_offer_ids(name text primary key,id uuid);
insert into public.projects values('00000000-0000-4000-8000-000000000001','tuktuk-control');
insert into public.project_members values('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000010','owner'),
 ('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000011','support');
insert into public.project_role_permissions values('owner','marketplace.manage'),('owner','customers.view');
insert into public.customers values
 ('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000020','Cliente ficticio A','+5350000000'),
 ('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000021','Cliente ficticio B','+5350000001'),
 ('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000022','Cliente ficticio C','+5350000002');
insert into public.driver_profiles values
 ('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000030','active',now(),null),
 ('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000031','active',now(),null),
 ('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000032','active',now(),null);
insert into public.vehicles values
 ('00000000-0000-4000-8000-000000000001','v1','tricycle','active',null,6),
 ('00000000-0000-4000-8000-000000000001','v2','tricycle','active',null,6),
 ('00000000-0000-4000-8000-000000000001','v3','tricycle','active',null,2);
insert into public.driver_vehicle_assignments values
 ('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000030','v1',true,true),
 ('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000031','v2',true,true),
 ('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000032','v3',true,true);
update public.vehicles v set owner_user_id=a.driver_user_id from public.driver_vehicle_assignments a where a.project_id=v.project_id and a.vehicle_id=v.id;
insert into public.vehicle_services select project_id,id,'passenger',true from public.vehicles;
insert into public.push_device_tokens select project_id,user_id,true,'web','client' from public.driver_profiles;
insert into public.push_device_tokens values('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000031',true,'android','client');
insert into public.project_marketplace_financial_settings values('00000000-0000-4000-8000-000000000001',.15);

do $tests$
declare
 p constant uuid:='00000000-0000-4000-8000-000000000001';
 owner_id constant uuid:='00000000-0000-4000-8000-000000000010'; support constant uuid:='00000000-0000-4000-8000-000000000011';
 c1 constant uuid:='00000000-0000-4000-8000-000000000020'; c2 constant uuid:='00000000-0000-4000-8000-000000000021'; c3 constant uuid:='00000000-0000-4000-8000-000000000022';
 d1 constant uuid:='00000000-0000-4000-8000-000000000030'; d2 constant uuid:='00000000-0000-4000-8000-000000000031'; d3 constant uuid:='00000000-0000-4000-8000-000000000032';
 origin constant jsonb:='{"lat":23.1,"lon":-82.4,"label":"Dirección privada A"}';
 destination constant jsonb:='{"lat":23.12,"lon":-82.42,"label":"Dirección privada B"}';
 stops constant jsonb:='[{"lat":23.11,"lon":-82.41,"label":"Parada privada"}]';
 pickup timestamptz:=now()+interval '2 hours';
 proof jsonb; o jsonb; reply jsonb; rows_data jsonb; offer_id uuid; jid uuid; request uuid:=gen_random_uuid(); claim uuid:=gen_random_uuid();
begin
 perform set_config('request.jwt.claim.sub',owner_id::text,true);
 if public.admin_marketplace_open_scheduled_ready(p) then raise exception 'gate not dormant';end if;
 if has_function_privilege('authenticated','public.service_record_marketplace_open_scheduled_route(uuid,uuid,timestamptz,text,integer,jsonb,jsonb,jsonb,integer,integer)','execute')
  or has_function_privilege('anon','public.driver_claim_marketplace_open_scheduled_offer(uuid,text,uuid)','execute')
  or has_table_privilege('authenticated','app_private.marketplace_open_scheduled_offers','SELECT') then raise exception 'bad ACL';end if;
 insert into app_private.marketplace_open_scheduled_policy values(p,true,true);
 if not public.admin_marketplace_open_scheduled_ready(p) then raise exception 'owner readiness';end if;
 perform set_config('request.jwt.claim.sub',support::text,true);
 if public.admin_marketplace_open_scheduled_ready(p) then raise exception 'support ready';end if;
 perform set_config('request.jwt.claim.sub',owner_id::text,true);
 proof:=public.service_record_marketplace_open_scheduled_route(p,owner_id,pickup,'tricycle',3,origin,destination,stops,3800,660);
 if (proof->>'official_price')::int<>1975 then raise exception 'incorrect official price';end if;
 o:=public.admin_prepare_marketplace_open_scheduled_offer(p,c1,request,(proof->>'route_proof_id')::uuid,
    'Centro Habana','Plaza de la Revolución',20,pickup-interval '15 minutes','manual',1975,2500,'Acuerdo fixture',null);
 offer_id:=(o->>'id')::uuid;
 if o->>'status'<>'draft' or (o->>'price_cup')::int<>2500 then raise exception 'bad manual draft';end if;
 reply:=public.admin_prepare_marketplace_open_scheduled_offer(p,c1,request,(proof->>'route_proof_id')::uuid,
    'Centro Habana','Plaza de la Revolución',20,pickup-interval '15 minutes','manual',1975,2500,'Acuerdo fixture',null);
 if reply->>'id'<>o->>'id' then raise exception 'duplicate draft';end if;
 if (select count(*) from public.jobs)<>0 or (select count(*) from public.notification_outbox)<>0 then raise exception 'draft created job/notification';end if;
 begin
  perform public.admin_publish_marketplace_open_scheduled_offer(p,offer_id,1975,pickup,'whatsapp','ACEPTO');
  raise exception 'wrong price accepted';
 exception when sqlstate '22023' then null;end;
 o:=public.admin_publish_marketplace_open_scheduled_offer(p,offer_id,2500,pickup,'whatsapp','ACEPTO 2500 y hora');
 perform public.admin_publish_marketplace_open_scheduled_offer(p,offer_id,2500,pickup,'whatsapp','ACEPTO 2500 y hora');
 if (select count(*) from public.notification_outbox where kind='marketplace_scheduled_open_offer')<>2 then raise exception 'push fanout/duplicate';end if;
 if exists(select 1 from public.notification_outbox where kind='marketplace_scheduled_open_offer' and (data->>'target_platform'<>'web' or data::text like '%privada%')) then raise exception 'push privacy/platform';end if;
 if (select count(*) from public.jobs)<>0 or (select count(*) from public.commission_reservations)<>0 then raise exception 'offer created job/reservation';end if;
 update public.notification_outbox set delivery_status='processing',claim_id='00000000-0000-4000-8000-000000000099' where user_id=d1 and kind='marketplace_scheduled_open_offer';
 if not public.marketplace_open_scheduled_push_current(p,(select id from public.notification_outbox where user_id=d1 and kind='marketplace_scheduled_open_offer'),'00000000-0000-4000-8000-000000000099')
 then raise exception 'current push wrongly denied';end if;
 begin
  insert into app_private.marketplace_scheduled_assignments(project_id,customer_id,driver_id,vehicle_code,actor_user_id,idempotency_key,
   pickup_at,duration_minutes,price_cup) values(p,c1,d2,'tricycle',owner_id,gen_random_uuid(),pickup,20,2500);
  raise exception 'private overlap allowed';
 exception when sqlstate '23P01' then null;end;
 perform set_config('request.jwt.claim.sub',d3::text,true);
 if jsonb_array_length(public.driver_list_marketplace_open_scheduled_offers())<>0 then raise exception 'low capacity visible';end if;
 begin
  perform public.driver_claim_marketplace_open_scheduled_offer(offer_id,'v3',gen_random_uuid());
  raise exception 'low capacity claimed';
 exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub',d1::text,true);
 rows_data:=public.driver_list_marketplace_open_scheduled_offers();
 if jsonb_array_length(rows_data)<>1 or rows_data::text like '%privada%' or rows_data::text like '%Cliente ficticio%'
 or rows_data::text like '%+535%' or (rows_data->0->>'passenger_count')::int<>3 or (rows_data->0->>'stop_count')::int<>1
 then raise exception 'offer privacy/facts';end if;
 reply:=public.driver_claim_marketplace_open_scheduled_offer(offer_id,'v1',claim);jid:=(reply->>'job_id')::uuid;
 if reply->>'status'<>'accepted' or reply->>'repeated'<>'false' then raise exception 'claim failed';end if;
 reply:=public.driver_claim_marketplace_open_scheduled_offer(offer_id,'v1',claim);
 if reply->>'job_id'<>jid::text or reply->>'repeated'<>'true' or (select count(*) from public.jobs)<>1 then raise exception 'duplicated claim';end if;
 if not exists(select 1 from public.jobs j join public.service_requests s on s.id=j.service_request_id where j.id=jid
    and j.final_price=2500 and j.recommended_price=1975 and s.passenger_count=3 and s.scheduled_for=pickup
    and s.details->'route_waypoints'=stops) then raise exception 'incorrect carried route/price/time';end if;
 if not exists(select 1 from public.commission_reservations where job_id=jid and amount=375 and status='reserved')
   or exists(select 1 from public.fixture_wallet_ledger) then raise exception 'commission reserve/debit mismatch';end if;
 if not (select is_available from public.driver_vehicle_assignments where driver_user_id=d1) then raise exception 'early availability lock';end if;
 if exists(select 1 from public.notification_outbox where kind in ('marketplace_scheduled_open_offer','marketplace_scheduled_assignment_offer') and delivery_status='pending')
  or (select count(*) from public.notification_outbox where kind='marketplace_scheduled_assignment_reminder' and delivery_status='pending')<>1
 then raise exception 'duplicate/incorrect reminder';end if;
 if jsonb_array_length(public.driver_list_my_open_scheduled_reservations())<>1
  or public.driver_list_my_open_scheduled_reservations()->0->'waypoints' is distinct from stops then raise exception 'missing authenticated itinerary marker';end if;
 if public.marketplace_open_scheduled_push_current(p,(select id from public.notification_outbox where user_id=d1 and kind='marketplace_scheduled_open_offer'),'00000000-0000-4000-8000-000000000099')
 then raise exception 'stale push survived claim';end if;
 perform set_config('request.jwt.claim.sub',d2::text,true);
 if jsonb_array_length(public.driver_list_my_open_scheduled_reservations())<>0 then raise exception 'marker leaked';end if;
 begin
  perform public.driver_claim_marketplace_open_scheduled_offer(offer_id,'v2',gen_random_uuid());
  raise exception 'loser claimed';
 exception when insufficient_privilege then null;end;
 begin
  update public.jobs set status='en_route' where id=jid;
  raise exception 'premature departure allowed';
 exception when sqlstate '22023' then null;end;
 perform set_config('request.jwt.claim.sub',owner_id::text,true);
 begin perform public.admin_cancel_marketplace_open_scheduled_offer(p,offer_id);raise exception 'claimed cancellation bypass';exception when insufficient_privilege then null;end;
 update app_private.marketplace_open_scheduled_policy set enabled=false,push_web_enabled=false where project_id=p;
 perform set_config('request.jwt.claim.sub',d1::text,true);
 if jsonb_array_length(public.driver_list_my_open_scheduled_reservations())<>1 or public.driver_marketplace_open_scheduled_ready()
 then raise exception 'gate disable lost accepted marker';end if;
 update app_private.marketplace_open_scheduled_policy set enabled=true,push_web_enabled=true where project_id=p;
 -- Separate automatic offer for actual concurrent test, non-overlapping.
 perform set_config('request.jwt.claim.sub',owner_id::text,true);
 pickup:=now()+interval '4 hours';
 proof:=public.service_record_marketplace_open_scheduled_route(p,owner_id,pickup,'tricycle',3,origin,destination,stops,3800,660);
 o:=public.admin_prepare_marketplace_open_scheduled_offer(p,c2,gen_random_uuid(),(proof->>'route_proof_id')::uuid,
    'Centro Habana','Plaza de la Revolución',20,pickup-interval '15 minutes','platform',1975,null,null,null);
 offer_id:=(o->>'id')::uuid;
 perform public.admin_publish_marketplace_open_scheduled_offer(p,offer_id,1975,pickup,'phone','ACEPTO precio y hora');
 insert into public.fixture_offer_ids values('concurrent',offer_id);
 -- Another independent draft/open cancellation, no jobs or reservations.
 pickup:=now()+interval '6 hours';
 proof:=public.service_record_marketplace_open_scheduled_route(p,owner_id,pickup,'tricycle',3,origin,destination,stops,3800,660);
 o:=public.admin_prepare_marketplace_open_scheduled_offer(p,c3,gen_random_uuid(),(proof->>'route_proof_id')::uuid,
    'Centro Habana','Plaza de la Revolución',20,pickup-interval '15 minutes','platform',1975,null,null,null);
 offer_id:=(o->>'id')::uuid;
 perform public.admin_publish_marketplace_open_scheduled_offer(p,offer_id,1975,pickup,'phone','ACEPTO precio y hora');
 perform public.admin_cancel_marketplace_open_scheduled_offer(p,offer_id);
 if (select status from app_private.marketplace_open_scheduled_offers where id=offer_id)<>'cancelled'
  or (select count(*) from public.jobs)<>1 or exists(select 1 from public.notification_outbox where dedupe_key='marketplace_scheduled_open_offer:'||offer_id::text and delivery_status='pending')
 then raise exception 'open cancellation created work or stale push';end if;
 -- Disabling the open rollout must not block ordinary private scheduling.
 pickup:=now()+interval '12 hours';
 proof:=public.service_record_marketplace_open_scheduled_route(p,owner_id,pickup,'tricycle',3,origin,destination,stops,3800,660);
 o:=public.admin_prepare_marketplace_open_scheduled_offer(p,c3,gen_random_uuid(),(proof->>'route_proof_id')::uuid,
    'Centro Habana','Plaza de la Revolución',20,pickup-interval '15 minutes','platform',1975,null,null,null);
 offer_id:=(o->>'id')::uuid;
 perform public.admin_publish_marketplace_open_scheduled_offer(p,offer_id,1975,pickup,'phone','ACEPTO precio y hora');
 update app_private.marketplace_open_scheduled_policy set enabled=false,push_web_enabled=false where project_id=p;
 insert into app_private.marketplace_scheduled_assignments(project_id,customer_id,driver_id,vehicle_code,actor_user_id,idempotency_key,
   origin_text,origin_lat,origin_lng,destination_text,destination_lat,destination_lng,pickup_at,duration_minutes,price_cup)
 values(p,c3,d2,'tricycle',owner_id,gen_random_uuid(),'Otro origen',23.1,-82.4,'Otro destino',23.12,-82.42,pickup,20,1975);
 update app_private.marketplace_open_scheduled_policy set enabled=true,push_web_enabled=true where project_id=p;
 perform set_config('request.jwt.claim.sub',d1::text,true);
 begin
  perform public.driver_claim_marketplace_open_scheduled_offer(offer_id,'v1',gen_random_uuid());
  raise exception 'reactivated offer double-booked private customer';
 exception when sqlstate '23P01' then null;end;
 perform set_config('request.jwt.claim.sub',owner_id::text,true);
 perform public.admin_cancel_marketplace_open_scheduled_offer(p,offer_id);
 raise notice 'open scheduled contract manual, privacy, capacity, price/time, overlap, no early lock/debit, reminder, cancel and replay passed';
end
$tests$;

-- The new open offer materializes the same linked reservation but must work
-- on the exact post-#500 departure trigger, even if the driver is resting.
-- Roll back all time and test-job changes so browser/concurrency fixtures stay intact.
begin;
do $departure$
declare p constant uuid:='00000000-0000-4000-8000-000000000001';
 d constant uuid:='00000000-0000-4000-8000-000000000030';
 j uuid; blocked_job uuid; stale_job uuid;
begin
 select id into strict j from public.jobs where assigned_driver_user_id=d and status='accepted';
 update public.service_requests set scheduled_for=clock_timestamp()-interval '1 minute'
 where id=(select service_request_id from public.jobs where id=j);
 update public.driver_vehicle_assignments set is_available=false,accepting_jobs=false where project_id=p and driver_user_id=d;
 insert into public.jobs(project_id,status,assigned_driver_user_id,assigned_vehicle_id) values(p,'accepted',d,'v1') returning id into blocked_job;
 begin
  update public.jobs set status='en_route' where id=j;
  raise exception 'open departure bypassed real immediate job';
 exception when sqlstate '22023' then
  if sqlerrm<>'SCHEDULED_DEPARTURE_DRIVER_OCCUPIED' then raise;end if;
 end;
 delete from public.jobs where id=blocked_job;
 insert into public.jobs(project_id,status,assigned_driver_user_id,assigned_vehicle_id,is_test,test_deleted_at)
 values(p,'en_route',d,'v1',true,clock_timestamp()) returning id into stale_job;
 update public.jobs set status='en_route' where id=j;
 if (select status from public.jobs where id=j)<>'en_route' then raise exception 'resting open departure blocked after stale test';end if;
 if (select status from public.jobs where id=stale_job)<>'en_route' then raise exception 'stale test modified';end if;
 raise notice 'open claimed departure works with #500 exact trigger; ordinary accepted blocks, deleted test does not';
end
$departure$;
rollback;
