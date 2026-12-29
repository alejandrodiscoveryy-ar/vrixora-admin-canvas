-- CANDIDATE ONLY. Disposable PostgreSQL verification; NOT a migration.
-- Depends on tuktuk-company-access-candidate.sql and onboarding candidate.
-- Persist submitted planning drafts and exact quotes; no jobs, drivers, payments, GPS, notifications, storage, or invitations.
-- Authoritative route eligibility/capacity/geometry must be validated separately before operational activation.
begin;

create table public.tuktuk_company_orders (
 id uuid primary key default gen_random_uuid(),
 company_id uuid not null,
 project_id uuid not null,
 request_key uuid not null,
 created_by uuid not null,
 created_at timestamptz not null default now(),
 unique(company_id,request_key), unique(company_id,project_id,id),
 foreign key(company_id,project_id) references public.tuktuk_company_accounts(id,project_id)
);
-- Private idempotency fingerprint; not a copy of delivery contacts.
create table app_private.tuktuk_company_order_requests (
 order_id uuid primary key references public.tuktuk_company_orders(id),
 payload_digest bytea not null check(octet_length(payload_digest)=32)
);
create table public.tuktuk_company_parcels (
 id uuid primary key default gen_random_uuid(),
 company_id uuid not null, project_id uuid not null, order_id uuid not null,
 parcel_key text not null check(length(parcel_key) between 1 and 80 and parcel_key=btrim(parcel_key)),
 recipient_name text not null check(length(btrim(recipient_name)) between 1 and 120),
 address text not null check(length(btrim(address)) between 1 and 300),
 phone text not null check(phone ~ '^[+]?[0-9]{8,15}
 reference text not null check(length(btrim(reference)) between 1 and 300),
 unique(order_id,parcel_key), unique(company_id,project_id,order_id,id),
 foreign key(company_id,project_id,order_id) references public.tuktuk_company_orders(company_id,project_id,id)
);
create table public.tuktuk_company_routes (
 id uuid primary key default gen_random_uuid(),
 company_id uuid not null, project_id uuid not null, order_id uuid not null,
 ordinal integer not null check(ordinal between 1 and 500),
 vehicle_type text not null check(vehicle_type in ('triciclo','moto','furgoneta','camion')),
 unique(order_id,ordinal), unique(company_id,project_id,order_id,id),
 foreign key(company_id,project_id,order_id) references public.tuktuk_company_orders(company_id,project_id,id)
);
create table public.tuktuk_company_route_stops (
 company_id uuid not null, project_id uuid not null, order_id uuid not null,
 route_id uuid not null, parcel_id uuid not null,
 ordinal integer not null check(ordinal between 1 and 500),
 primary key(route_id,ordinal), unique(order_id,parcel_id),
 foreign key(company_id,project_id,order_id,route_id) references public.tuktuk_company_routes(company_id,project_id,order_id,id),
 foreign key(company_id,project_id,order_id,parcel_id) references public.tuktuk_company_parcels(company_id,project_id,order_id,id)
);

-- Quote history is append-only. An acceptance refers to a specific immutable quote; it cannot be redirected.
-- Company-specific helper gross is charged per persisted route. Existing companies default to zero.
-- Commission rounds once on total gross; the entire net belongs to the driver.
-- Helper gross is merely support charged per route, never a separate helper payment or settlement.
create table app_private.tuktuk_company_order_quotes (
 id uuid primary key default gen_random_uuid(),
 company_id uuid not null, project_id uuid not null, order_id uuid not null,
 request_key uuid not null, created_by uuid not null, created_at timestamptz not null default now(),
 company_name text not null, contract_version integer not null check(contract_version>0),
 usd_cents_per_delivery integer not null check(usd_cents_per_delivery between 1 and 1000000),
 delivery_count integer not null check(delivery_count between 1 and 500),
 route_count integer not null check(route_count between 1 and delivery_count),
 exchange_source text not null check(exchange_source='elTOQUE'),
 exchange_rate numeric not null check(exchange_rate>0 and exchange_rate<=100000),
 exchange_updated_at timestamptz not null,
 usd_cents bigint not null check(usd_cents=usd_cents_per_delivery::bigint*delivery_count),
 delivery_cup_cents bigint not null check(delivery_cup_cents=round(usd_cents_per_delivery*exchange_rate)::bigint*delivery_count),
 helper_cup_cents_per_route bigint not null check(helper_cup_cents_per_route between 0 and 100000000),
 helper_gross_cup_cents bigint not null check(helper_gross_cup_cents=helper_cup_cents_per_route*route_count),
 cup_cents bigint not null check(cup_cents=delivery_cup_cents+helper_gross_cup_cents),
 commission_bps integer not null check(commission_bps between 0 and 10000),
 commission_cup_cents bigint not null check(commission_cup_cents=round(cup_cents::numeric*commission_bps/10000)::bigint),
 driver_net_cup_cents bigint not null check(driver_net_cup_cents=cup_cents-commission_cup_cents),
 unique(order_id,request_key), unique(company_id,project_id,order_id,id),
 foreign key(company_id,project_id,order_id) references public.tuktuk_company_orders(company_id,project_id,id),
 foreign key(company_id,contract_version) references app_private.tuktuk_company_contract_versions(company_id,version)
);
-- Immutable route accounting lines; future assigned-driver ticket can read only its CUP-only line.
create table app_private.tuktuk_company_quote_route_lines (
 company_id uuid not null, project_id uuid not null, order_id uuid not null,
 quote_id uuid not null, route_id uuid not null, ordinal integer not null check(ordinal between 1 and 500),
 delivery_count integer not null check(delivery_count between 1 and 500),
 delivery_cup_cents bigint not null check(delivery_cup_cents>=0),
 helper_gross_cup_cents bigint not null check(helper_gross_cup_cents>=0),
 gross_cup_cents bigint not null check(gross_cup_cents=delivery_cup_cents+helper_gross_cup_cents),
 commission_cup_cents bigint not null check(commission_cup_cents between 0 and gross_cup_cents),
 driver_net_cup_cents bigint not null check(driver_net_cup_cents=gross_cup_cents-commission_cup_cents),
 primary key(quote_id,route_id), unique(quote_id,ordinal),
 foreign key(company_id,project_id,order_id,quote_id) references app_private.tuktuk_company_order_quotes(company_id,project_id,order_id,id),
 foreign key(company_id,project_id,order_id,route_id) references public.tuktuk_company_routes(company_id,project_id,order_id,id)
);
create table app_private.tuktuk_company_quote_acceptances (
 order_id uuid primary key,
 company_id uuid not null, project_id uuid not null, quote_id uuid not null unique,
 request_key uuid not null, accepted_by uuid not null, accepted_at timestamptz not null default now(),
 unique(company_id,request_key),
 foreign key(company_id,project_id,order_id,quote_id)
   references app_private.tuktuk_company_order_quotes(company_id,project_id,order_id,id)
);
create index tuktuk_company_orders_company_idx on public.tuktuk_company_orders(company_id,created_at desc);
create index tuktuk_company_parcels_member_idx on public.tuktuk_company_parcels(company_id,order_id);
create index tuktuk_company_routes_member_idx on public.tuktuk_company_routes(company_id,order_id);
create index tuktuk_company_stops_member_idx on public.tuktuk_company_route_stops(company_id,order_id);
create index tuktuk_company_quotes_member_idx on app_private.tuktuk_company_order_quotes(company_id,order_id,created_at desc);

alter table public.tuktuk_company_orders enable row level security;
alter table public.tuktuk_company_parcels enable row level security;
alter table public.tuktuk_company_routes enable row level security;
alter table public.tuktuk_company_route_stops enable row level security;
alter table app_private.tuktuk_company_order_requests enable row level security;
alter table app_private.tuktuk_company_order_quotes enable row level security;
alter table app_private.tuktuk_company_quote_route_lines enable row level security;
alter table app_private.tuktuk_company_quote_acceptances enable row level security;
revoke all on public.tuktuk_company_orders,public.tuktuk_company_parcels,public.tuktuk_company_routes,
 public.tuktuk_company_route_stops,app_private.tuktuk_company_order_requests,app_private.tuktuk_company_order_quotes,app_private.tuktuk_company_quote_route_lines,
 app_private.tuktuk_company_quote_acceptances from public,anon,authenticated,service_role;
grant select on public.tuktuk_company_orders,public.tuktuk_company_parcels,public.tuktuk_company_routes,
 public.tuktuk_company_route_stops to authenticated;
-- Only the explicit empresa membership grants parcel/contact visibility. Commercial manager does not automatically see PII.
create policy tuktuk_company_orders_read on public.tuktuk_company_orders for select to authenticated
 using(app_private.tuktuk_company_member(company_id,project_id));
create policy tuktuk_company_parcels_read on public.tuktuk_company_parcels for select to authenticated
 using(app_private.tuktuk_company_member(company_id,project_id));
create policy tuktuk_company_routes_read on public.tuktuk_company_routes for select to authenticated
 using(app_private.tuktuk_company_member(company_id,project_id));
create policy tuktuk_company_route_stops_read on public.tuktuk_company_route_stops for select to authenticated
 using(app_private.tuktuk_company_member(company_id,project_id));

create function app_private.tuktuk_company_immutable_order_row() returns trigger
language plpgsql security invoker set search_path='' as $$
begin raise exception 'ORDER_HISTORY_IMMUTABLE' using errcode='55000'; end $$;
-- No UPDATE/DELETE after submission. An explicit, future revision protocol is required for editing drafts.
create trigger tuktuk_orders_immutable before update or delete on public.tuktuk_company_orders
 for each row execute function app_private.tuktuk_company_immutable_order_row();
create trigger tuktuk_parcels_immutable before update or delete on public.tuktuk_company_parcels
 for each row execute function app_private.tuktuk_company_immutable_order_row();
create trigger tuktuk_routes_immutable before update or delete on public.tuktuk_company_routes
 for each row execute function app_private.tuktuk_company_immutable_order_row();
create trigger tuktuk_stops_immutable before update or delete on public.tuktuk_company_route_stops
 for each row execute function app_private.tuktuk_company_immutable_order_row();
create trigger tuktuk_quote_immutable before update or delete on app_private.tuktuk_company_order_quotes
 for each row execute function app_private.tuktuk_company_immutable_order_row();
create trigger tuktuk_quote_route_lines_immutable before update or delete on app_private.tuktuk_company_quote_route_lines
 for each row execute function app_private.tuktuk_company_immutable_order_row();
create trigger tuktuk_acceptance_immutable before update or delete on app_private.tuktuk_company_quote_acceptances
 for each row execute function app_private.tuktuk_company_immutable_order_row();
create trigger tuktuk_order_requests_immutable before update or delete on app_private.tuktuk_company_order_requests
 for each row execute function app_private.tuktuk_company_immutable_order_row();

-- Helper is private and only callable inside the guarded transaction entry points.
-- Lock company first (same order as contract changes and membership revocations).
create function app_private.tuktuk_company_order_lock(p_company uuid) returns public.tuktuk_company_accounts
language plpgsql security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype;
begin
 select * into c from public.tuktuk_company_accounts
   where id=p_company and active and app_private.tuktuk_company_member(id,project_id) for update;
 if not found or not app_private.tuktuk_company_member(c.id,c.project_id) then
   raise exception 'COMPANY_FORBIDDEN' using errcode='42501';
 end if;
 return c;
end $$;

-- Client supplies addresses and planned membership of routes, never a price, delivery count, fee or commission.
-- Strict key validation rejects unknown financial fields, inconsistent plans and repeated assignments atomically.
create function app_private.tuktuk_company_create_order(p_company uuid,p_request_key uuid,p_deliveries jsonb,p_routes jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype;
 o uuid; digest bytea; previous_digest bytea; d jsonb; r jsonb; k jsonb;
 parcel uuid; rid uuid; route_no integer:=0; stop_no integer; phone_norm text; alternate_norm text; key_text text;
begin
 c:=app_private.tuktuk_company_order_lock(p_company);
 if p_request_key is null or jsonb_typeof(p_deliveries) is distinct from 'array' or jsonb_typeof(p_routes) is distinct from 'array'
   or pg_column_size(p_deliveries)>1000000 or pg_column_size(p_routes)>1000000 then
   raise exception 'INVALID_ORDER' using errcode='22023';
 end if;
 if jsonb_array_length(p_deliveries) not between 1 and 500
   or jsonb_array_length(p_routes) not between 1 and jsonb_array_length(p_deliveries) then
   raise exception 'INVALID_ORDER_SIZE' using errcode='22023';
 end if;
 digest:=sha256(convert_to(jsonb_build_array(p_deliveries,p_routes)::text,'UTF8'));
 select id into o from public.tuktuk_company_orders where company_id=c.id and request_key=p_request_key;
 if found then
   select payload_digest into strict previous_digest from app_private.tuktuk_company_order_requests where order_id=o;
   if previous_digest is distinct from digest then raise exception 'IDEMPOTENCY_CONFLICT' using errcode='22023'; end if;
   return o;
 end if;
 insert into public.tuktuk_company_orders(company_id,project_id,request_key,created_by)
 values(c.id,c.project_id,p_request_key,app_private.tuktuk_company_actor()) returning id into o;
 insert into app_private.tuktuk_company_order_requests values(o,digest);
 for d in select value from jsonb_array_elements(p_deliveries) loop
   if jsonb_typeof(d) is distinct from 'object' then raise exception 'INVALID_PARCEL_CONTACT' using errcode='22023'; end if;
   if d-array['parcel_key','recipient_name','address','phone','alternate_phone','reference']::text[] <> '{}'::jsonb
     or jsonb_typeof(d->'parcel_key') is distinct from 'string'
     or jsonb_typeof(d->'recipient_name') is distinct from 'string'
     or length(btrim(d->>'recipient_name')) not between 1 and 120
     or (d ? 'alternate_phone' and jsonb_typeof(d->'alternate_phone') not in ('string','null'))
     or length(coalesce(d->>'alternate_phone',''))>40
     or jsonb_typeof(d->'address') is distinct from 'string'
     or jsonb_typeof(d->'phone') is distinct from 'string'
     or jsonb_typeof(d->'reference') is distinct from 'string'
     or length(btrim(d->>'parcel_key')) not between 1 and 80
     or d->>'parcel_key' <> btrim(d->>'parcel_key')
     or length(btrim(d->>'address')) not between 1 and 300
     or length(btrim(d->>'reference')) not between 1 and 300
     or length(d->>'phone')>40 then raise exception 'INVALID_PARCEL_CONTACT' using errcode='22023'; end if;
   phone_norm:=regexp_replace(btrim(d->>'phone'),'[[:space:]().-]','','g');
   if phone_norm !~ '^[+]?[0-9]{8,15}$' then raise exception 'INVALID_PARCEL_PHONE' using errcode='22023'; end if;
   alternate_norm:=nullif(regexp_replace(btrim(coalesce(d->>'alternate_phone','')),'[[:space:]().-]','','g'),'');
   if alternate_norm is not null and alternate_norm !~ '^[+]?[0-9]{8,15}
 end loop;
 for r in select value from jsonb_array_elements(p_routes) loop
   if jsonb_typeof(r) is distinct from 'object' then raise exception 'INVALID_ROUTE' using errcode='22023'; end if;
   if r-array['vehicle_type','parcel_keys']::text[] <> '{}'::jsonb
     or jsonb_typeof(r->'vehicle_type') is distinct from 'string'
     or coalesce(r->>'vehicle_type','') not in ('triciclo','moto','furgoneta','camion')
     or jsonb_typeof(r->'parcel_keys') is distinct from 'array' then raise exception 'INVALID_ROUTE' using errcode='22023'; end if;
   if jsonb_array_length(r->'parcel_keys') not between 1 and 500 then raise exception 'EMPTY_OR_OVERSIZED_ROUTE' using errcode='22023'; end if;
   route_no:=route_no+1; stop_no:=0;
   insert into public.tuktuk_company_routes(company_id,project_id,order_id,ordinal,vehicle_type)
   values(c.id,c.project_id,o,route_no,r->>'vehicle_type') returning id into rid;
   for k in select value from jsonb_array_elements(r->'parcel_keys') loop
     if jsonb_typeof(k) is distinct from 'string' then raise exception 'INVALID_ROUTE_PARCEL' using errcode='22023'; end if;
     key_text:=k#>>'{}';
     select id into parcel from public.tuktuk_company_parcels where company_id=c.id and project_id=c.project_id and order_id=o and parcel_key=key_text;
     if not found then raise exception 'UNKNOWN_ORDER_PARCEL' using errcode='22023'; end if;
     stop_no:=stop_no+1;
     insert into public.tuktuk_company_route_stops values(c.id,c.project_id,o,rid,parcel,stop_no);
   end loop;
 end loop;
 if (select count(*) from public.tuktuk_company_route_stops where order_id=o) <>
    (select count(*) from public.tuktuk_company_parcels where order_id=o) then
   raise exception 'UNASSIGNED_PARCELS' using errcode='22023';
 end if;
 return o;
end $$;

-- Read only the same trusted, automatic, current-Havana-date elTOQUE integration as the prototype.
-- Lock the settings row during quote/accept so a concurrent refresh cannot change an accepted snapshot.
create function app_private.tuktuk_company_order_rate(p_project uuid) returns table(rate numeric,updated_at timestamptz)
language plpgsql security definer set search_path='' as $$
begin
 return query select s.current_rate::numeric,s.rate_updated_at
 from public.project_exchange_settings s
 where s.project_id=p_project and s.base_currency='USD' and s.charge_currency='CUP' and s.auto_currency='USD'
   and s.auto_sync_enabled and s.rate_mode='automatic' and s.rate_source='elTOQUE' and s.last_auto_sync_status='ok'
   and s.current_rate>0 and s.current_rate<=100000
   and timezone('America/Havana',s.rate_updated_at)::date=timezone('America/Havana',now())::date
   and s.rate_updated_at<=now() for share;
 if not found then raise exception 'ELTOQUE_RATE_UNAVAILABLE' using errcode='22023'; end if;
end $$;

-- Public company quote deliberately excludes commission/driver net. Internal commercial history only exposes
-- accounting aggregates, never parcel/contact rows or recipient evidence.
create function app_private.tuktuk_company_order_quote_json(q app_private.tuktuk_company_order_quotes, p_internal boolean)
returns jsonb language sql stable security invoker set search_path='' as $$
 select jsonb_build_object('quote_id',q.id,'order_id',q.order_id,'company_id',q.company_id,'company_name',q.company_name,
   'contract_version',q.contract_version,'created_at',q.created_at,'delivery_count',q.delivery_count,'route_count',q.route_count,
   'usd_cents_per_delivery',q.usd_cents_per_delivery,'usd_cents',q.usd_cents,'cup_cents',q.cup_cents,
   'delivery_cup_cents',q.delivery_cup_cents,'helper_cup_cents_per_route',q.helper_cup_cents_per_route,'helper_gross_cup_cents',q.helper_gross_cup_cents,
   'exchange_source',q.exchange_source,'exchange_rate',q.exchange_rate,'exchange_updated_at',q.exchange_updated_at,
   'routes',(select coalesce(jsonb_agg(jsonb_build_object('route_id',l.route_id,'ordinal',l.ordinal,'delivery_count',l.delivery_count,
       'delivery_cup_cents',l.delivery_cup_cents,'helper_gross_cup_cents',l.helper_gross_cup_cents,'gross_cup_cents',l.gross_cup_cents)
       ||case when p_internal then jsonb_build_object('commission_cup_cents',l.commission_cup_cents,'driver_net_cup_cents',l.driver_net_cup_cents)
         else '{}'::jsonb end order by l.ordinal),'[]'::jsonb)
     from app_private.tuktuk_company_quote_route_lines l where l.quote_id=q.id))
 || case when p_internal then jsonb_build_object('commission_bps',q.commission_bps,'commission_cup_cents',q.commission_cup_cents,'driver_net_cup_cents',q.driver_net_cup_cents,'net_cup_cents',q.cup_cents-q.commission_cup_cents)
    else '{}'::jsonb end
$$;
create function app_private.tuktuk_company_quote_order(p_company uuid,p_order uuid,p_request_key uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype; q app_private.tuktuk_company_order_quotes%rowtype;
 v app_private.tuktuk_company_contract_versions%rowtype; n integer; nr integer; fx numeric; fx_at timestamptz; cup bigint; delivery_gross bigint; helper_gross bigint; comm bigint;
begin
 c:=app_private.tuktuk_company_order_lock(p_company);
 if p_request_key is null then raise exception 'INVALID_QUOTE_KEY' using errcode='22023'; end if;
 perform 1 from public.tuktuk_company_orders where id=p_order and company_id=c.id and project_id=c.project_id;
 if not found then raise exception 'ORDER_FORBIDDEN' using errcode='42501'; end if;
 select * into q from app_private.tuktuk_company_order_quotes where order_id=p_order and request_key=p_request_key;
 if found then return app_private.tuktuk_company_order_quote_json(q,false); end if;
 if exists(select 1 from app_private.tuktuk_company_quote_acceptances where order_id=p_order) then raise exception 'ORDER_ALREADY_ACCEPTED' using errcode='55000'; end if;
 select count(*)::integer into n from public.tuktuk_company_parcels where order_id=p_order;
 select count(*)::integer into nr from public.tuktuk_company_routes where order_id=p_order;
 if n not between 1 and 500 or nr not between 1 and n
   or (select count(*) from public.tuktuk_company_route_stops where order_id=p_order)<>n
   or exists(select 1 from public.tuktuk_company_routes r where r.order_id=p_order and not exists(select 1 from public.tuktuk_company_route_stops s where s.route_id=r.id)) then
   raise exception 'INVALID_PERSISTED_PLAN' using errcode='22023';
 end if;
 select * into strict v from app_private.tuktuk_company_contract_versions where company_id=c.id and version=c.current_version;
 select rate,updated_at into strict fx,fx_at from app_private.tuktuk_company_order_rate(c.project_id);
 delivery_gross:=round(v.usd_cents_per_delivery*fx)::bigint*n;
 helper_gross:=v.helper_cup_cents*nr;
 cup:=delivery_gross+helper_gross;
 comm:=round(cup::numeric*v.commission_bps/10000)::bigint;
 insert into app_private.tuktuk_company_order_quotes(company_id,project_id,order_id,request_key,created_by,
   company_name,contract_version,usd_cents_per_delivery,delivery_count,route_count,exchange_source,exchange_rate,exchange_updated_at,
   usd_cents,delivery_cup_cents,helper_cup_cents_per_route,helper_gross_cup_cents,cup_cents,commission_bps,commission_cup_cents,driver_net_cup_cents)
 values(c.id,c.project_id,p_order,p_request_key,app_private.tuktuk_company_actor(),v.company_name,v.version,v.usd_cents_per_delivery,n,nr,
   'elTOQUE',fx,fx_at,v.usd_cents_per_delivery::bigint*n,delivery_gross,v.helper_cup_cents,helper_gross,cup,v.commission_bps,comm,cup-comm) returning * into q;
 -- Cumulative commission rounding assigns residue by stable route ordinal:
 -- the sum of line commissions exactly equals the once-rounded order commission, even at fractional cents.
 insert into app_private.tuktuk_company_quote_route_lines(company_id,project_id,order_id,quote_id,route_id,ordinal,
   delivery_count,delivery_cup_cents,helper_gross_cup_cents,gross_cup_cents,commission_cup_cents,driver_net_cup_cents)
 with amounts as (
   select r.id as route_id,r.ordinal,count(*)::integer as deliveries,
     round(v.usd_cents_per_delivery*fx)::bigint*count(*) as delivery_amount,
     v.helper_cup_cents as helper_amount,
     round(v.usd_cents_per_delivery*fx)::bigint*count(*)+v.helper_cup_cents as gross_amount
   from public.tuktuk_company_routes r join public.tuktuk_company_route_stops s on s.route_id=r.id
   where r.order_id=p_order group by r.id,r.ordinal
 ), cumulative as (
   select *,sum(gross_amount) over(order by ordinal rows unbounded preceding) as running_gross from amounts
 ), allocation as (
   select *, (round(running_gross*v.commission_bps/10000)-round((running_gross-gross_amount)*v.commission_bps/10000))::bigint as fee
   from cumulative
 )
 select c.id,c.project_id,p_order,q.id,route_id,ordinal,deliveries,delivery_amount,helper_amount,gross_amount,fee,gross_amount-fee from allocation;
 if not exists(select 1 from app_private.tuktuk_company_quote_route_lines where quote_id=q.id group by quote_id
     having count(*)=nr and sum(delivery_count)=n and sum(delivery_cup_cents)=q.delivery_cup_cents and sum(helper_gross_cup_cents)=q.helper_gross_cup_cents
       and sum(gross_cup_cents)=q.cup_cents and sum(commission_cup_cents)=q.commission_cup_cents and sum(driver_net_cup_cents)=q.driver_net_cup_cents) then
   raise exception 'QUOTE_ROUTE_ALLOCATION_MISMATCH' using errcode='22023';
 end if;
 return app_private.tuktuk_company_order_quote_json(q,false);
end $$;

create function app_private.tuktuk_company_accept_quote(p_company uuid,p_order uuid,p_quote uuid,p_request_key uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype; q app_private.tuktuk_company_order_quotes%rowtype;
 a app_private.tuktuk_company_quote_acceptances%rowtype; fx numeric; fx_at timestamptz;
begin
 c:=app_private.tuktuk_company_order_lock(p_company);
 if p_request_key is null then raise exception 'INVALID_ACCEPTANCE_KEY' using errcode='22023'; end if;
 select * into q from app_private.tuktuk_company_order_quotes
   where id=p_quote and order_id=p_order and company_id=c.id and project_id=c.project_id;
 if not found then raise exception 'QUOTE_FORBIDDEN' using errcode='42501'; end if;
 select * into a from app_private.tuktuk_company_quote_acceptances where company_id=c.id and request_key=p_request_key;
 if found then
   if a.order_id<>p_order or a.quote_id<>p_quote then raise exception 'IDEMPOTENCY_CONFLICT' using errcode='22023'; end if;
   return app_private.tuktuk_company_order_quote_json(q,false)||jsonb_build_object('accepted_at',a.accepted_at);
 end if;
 if exists(select 1 from app_private.tuktuk_company_quote_acceptances where order_id=p_order) then
   raise exception 'ORDER_ALREADY_ACCEPTED' using errcode='55000';
 end if;
 select rate,updated_at into strict fx,fx_at from app_private.tuktuk_company_order_rate(c.project_id);
 -- No silent repricing: acceptance requires the exact quote still match current contract and observed rate event.
 if q.contract_version<>c.current_version or q.exchange_rate is distinct from fx or q.exchange_updated_at is distinct from fx_at then
   raise exception 'QUOTE_STALE_REQUOTE_REQUIRED' using errcode='22023';
 end if;
 insert into app_private.tuktuk_company_quote_acceptances(order_id,company_id,project_id,quote_id,request_key,accepted_by)
 values(p_order,c.id,c.project_id,p_quote,p_request_key,app_private.tuktuk_company_actor()) returning * into a;
 return app_private.tuktuk_company_order_quote_json(q,false)||jsonb_build_object('accepted_at',a.accepted_at);
end $$;

create function app_private.tuktuk_company_order_quote_history(p_company uuid,p_order uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype; manager boolean;
begin
 select * into c from public.tuktuk_company_accounts where id=p_company and active;
 if not found then raise exception 'COMPANY_FORBIDDEN' using errcode='42501'; end if;
 manager:=app_private.tuktuk_company_manager(c.project_id);
 if not manager and not app_private.tuktuk_company_member(c.id,c.project_id) then raise exception 'COMPANY_FORBIDDEN' using errcode='42501'; end if;
 if not exists(select 1 from public.tuktuk_company_orders where id=p_order and company_id=c.id and project_id=c.project_id) then
   raise exception 'ORDER_FORBIDDEN' using errcode='42501';
 end if;
 return (select coalesce(jsonb_agg(app_private.tuktuk_company_order_quote_json(q,manager)||
   jsonb_build_object('accepted_at',a.accepted_at) order by q.created_at,q.id),'[]'::jsonb)
   from app_private.tuktuk_company_order_quotes q
   left join app_private.tuktuk_company_quote_acceptances a on a.quote_id=q.id
   where q.order_id=p_order and q.company_id=c.id and q.project_id=c.project_id);
end $$;

-- Explicit invoker wrappers. Private implementations guard actor+tenant; helpers cannot be invoked by authenticated.
create function public.tuktuk_company_create_order(p_company uuid,p_request_key uuid,p_deliveries jsonb,p_routes jsonb) returns uuid
language sql security invoker set search_path='' as $$select app_private.tuktuk_company_create_order($1,$2,$3,$4)$$;
create function public.tuktuk_company_quote_order(p_company uuid,p_order uuid,p_request_key uuid) returns jsonb
language sql security invoker set search_path='' as $$select app_private.tuktuk_company_quote_order($1,$2,$3)$$;
create function public.tuktuk_company_accept_quote(p_company uuid,p_order uuid,p_quote uuid,p_request_key uuid) returns jsonb
language sql security invoker set search_path='' as $$select app_private.tuktuk_company_accept_quote($1,$2,$3,$4)$$;
create function public.tuktuk_company_order_quote_history(p_company uuid,p_order uuid) returns jsonb
language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_order_quote_history($1,$2)$$;
do $$
declare f record;
begin
 for f in select p.oid::regprocedure as signature,p.proname from pg_proc p join pg_namespace n on n.oid=p.pronamespace
 where n.nspname in ('public','app_private') and p.proname in ('tuktuk_company_create_order','tuktuk_company_quote_order',
 'tuktuk_company_accept_quote','tuktuk_company_order_quote_history','tuktuk_company_order_lock','tuktuk_company_order_rate',
 'tuktuk_company_order_quote_json','tuktuk_company_immutable_order_row')
 loop
   execute format('revoke all on function %s from public,anon,authenticated,service_role',f.signature);
   if f.proname in ('tuktuk_company_create_order','tuktuk_company_quote_order','tuktuk_company_accept_quote','tuktuk_company_order_quote_history') then
     execute format('grant execute on function %s to authenticated',f.signature);
   end if;
 end loop;
end $$;
commit;
),
 alternate_phone text check(alternate_phone is null or alternate_phone ~ '^[+]?[0-9]{8,15}
 reference text not null check(length(btrim(reference)) between 1 and 300),
 unique(order_id,parcel_key), unique(company_id,project_id,order_id,id),
 foreign key(company_id,project_id,order_id) references public.tuktuk_company_orders(company_id,project_id,id)
);
create table public.tuktuk_company_routes (
 id uuid primary key default gen_random_uuid(),
 company_id uuid not null, project_id uuid not null, order_id uuid not null,
 ordinal integer not null check(ordinal between 1 and 500),
 vehicle_type text not null check(vehicle_type in ('triciclo','moto','furgoneta','camion')),
 unique(order_id,ordinal), unique(company_id,project_id,order_id,id),
 foreign key(company_id,project_id,order_id) references public.tuktuk_company_orders(company_id,project_id,id)
);
create table public.tuktuk_company_route_stops (
 company_id uuid not null, project_id uuid not null, order_id uuid not null,
 route_id uuid not null, parcel_id uuid not null,
 ordinal integer not null check(ordinal between 1 and 500),
 primary key(route_id,ordinal), unique(order_id,parcel_id),
 foreign key(company_id,project_id,order_id,route_id) references public.tuktuk_company_routes(company_id,project_id,order_id,id),
 foreign key(company_id,project_id,order_id,parcel_id) references public.tuktuk_company_parcels(company_id,project_id,order_id,id)
);

-- Quote history is append-only. An acceptance refers to a specific immutable quote; it cannot be redirected.
-- Company-specific helper gross is charged per persisted route. Existing companies default to zero.
-- Commission rounds once on total gross; the entire net belongs to the driver.
-- Helper gross is merely support charged per route, never a separate helper payment or settlement.
create table app_private.tuktuk_company_order_quotes (
 id uuid primary key default gen_random_uuid(),
 company_id uuid not null, project_id uuid not null, order_id uuid not null,
 request_key uuid not null, created_by uuid not null, created_at timestamptz not null default now(),
 company_name text not null, contract_version integer not null check(contract_version>0),
 usd_cents_per_delivery integer not null check(usd_cents_per_delivery between 1 and 1000000),
 delivery_count integer not null check(delivery_count between 1 and 500),
 route_count integer not null check(route_count between 1 and delivery_count),
 exchange_source text not null check(exchange_source='elTOQUE'),
 exchange_rate numeric not null check(exchange_rate>0 and exchange_rate<=100000),
 exchange_updated_at timestamptz not null,
 usd_cents bigint not null check(usd_cents=usd_cents_per_delivery::bigint*delivery_count),
 delivery_cup_cents bigint not null check(delivery_cup_cents=round(usd_cents_per_delivery*exchange_rate)::bigint*delivery_count),
 helper_cup_cents_per_route bigint not null check(helper_cup_cents_per_route between 0 and 100000000),
 helper_gross_cup_cents bigint not null check(helper_gross_cup_cents=helper_cup_cents_per_route*route_count),
 cup_cents bigint not null check(cup_cents=delivery_cup_cents+helper_gross_cup_cents),
 commission_bps integer not null check(commission_bps between 0 and 10000),
 commission_cup_cents bigint not null check(commission_cup_cents=round(cup_cents::numeric*commission_bps/10000)::bigint),
 driver_net_cup_cents bigint not null check(driver_net_cup_cents=cup_cents-commission_cup_cents),
 unique(order_id,request_key), unique(company_id,project_id,order_id,id),
 foreign key(company_id,project_id,order_id) references public.tuktuk_company_orders(company_id,project_id,id),
 foreign key(company_id,contract_version) references app_private.tuktuk_company_contract_versions(company_id,version)
);
-- Immutable route accounting lines; future assigned-driver ticket can read only its CUP-only line.
create table app_private.tuktuk_company_quote_route_lines (
 company_id uuid not null, project_id uuid not null, order_id uuid not null,
 quote_id uuid not null, route_id uuid not null, ordinal integer not null check(ordinal between 1 and 500),
 delivery_count integer not null check(delivery_count between 1 and 500),
 delivery_cup_cents bigint not null check(delivery_cup_cents>=0),
 helper_gross_cup_cents bigint not null check(helper_gross_cup_cents>=0),
 gross_cup_cents bigint not null check(gross_cup_cents=delivery_cup_cents+helper_gross_cup_cents),
 commission_cup_cents bigint not null check(commission_cup_cents between 0 and gross_cup_cents),
 driver_net_cup_cents bigint not null check(driver_net_cup_cents=gross_cup_cents-commission_cup_cents),
 primary key(quote_id,route_id), unique(quote_id,ordinal),
 foreign key(company_id,project_id,order_id,quote_id) references app_private.tuktuk_company_order_quotes(company_id,project_id,order_id,id),
 foreign key(company_id,project_id,order_id,route_id) references public.tuktuk_company_routes(company_id,project_id,order_id,id)
);
create table app_private.tuktuk_company_quote_acceptances (
 order_id uuid primary key,
 company_id uuid not null, project_id uuid not null, quote_id uuid not null unique,
 request_key uuid not null, accepted_by uuid not null, accepted_at timestamptz not null default now(),
 unique(company_id,request_key),
 foreign key(company_id,project_id,order_id,quote_id)
   references app_private.tuktuk_company_order_quotes(company_id,project_id,order_id,id)
);
create index tuktuk_company_orders_company_idx on public.tuktuk_company_orders(company_id,created_at desc);
create index tuktuk_company_parcels_member_idx on public.tuktuk_company_parcels(company_id,order_id);
create index tuktuk_company_routes_member_idx on public.tuktuk_company_routes(company_id,order_id);
create index tuktuk_company_stops_member_idx on public.tuktuk_company_route_stops(company_id,order_id);
create index tuktuk_company_quotes_member_idx on app_private.tuktuk_company_order_quotes(company_id,order_id,created_at desc);

alter table public.tuktuk_company_orders enable row level security;
alter table public.tuktuk_company_parcels enable row level security;
alter table public.tuktuk_company_routes enable row level security;
alter table public.tuktuk_company_route_stops enable row level security;
alter table app_private.tuktuk_company_order_requests enable row level security;
alter table app_private.tuktuk_company_order_quotes enable row level security;
alter table app_private.tuktuk_company_quote_route_lines enable row level security;
alter table app_private.tuktuk_company_quote_acceptances enable row level security;
revoke all on public.tuktuk_company_orders,public.tuktuk_company_parcels,public.tuktuk_company_routes,
 public.tuktuk_company_route_stops,app_private.tuktuk_company_order_requests,app_private.tuktuk_company_order_quotes,app_private.tuktuk_company_quote_route_lines,
 app_private.tuktuk_company_quote_acceptances from public,anon,authenticated,service_role;
grant select on public.tuktuk_company_orders,public.tuktuk_company_parcels,public.tuktuk_company_routes,
 public.tuktuk_company_route_stops to authenticated;
-- Only the explicit empresa membership grants parcel/contact visibility. Commercial manager does not automatically see PII.
create policy tuktuk_company_orders_read on public.tuktuk_company_orders for select to authenticated
 using(app_private.tuktuk_company_member(company_id,project_id));
create policy tuktuk_company_parcels_read on public.tuktuk_company_parcels for select to authenticated
 using(app_private.tuktuk_company_member(company_id,project_id));
create policy tuktuk_company_routes_read on public.tuktuk_company_routes for select to authenticated
 using(app_private.tuktuk_company_member(company_id,project_id));
create policy tuktuk_company_route_stops_read on public.tuktuk_company_route_stops for select to authenticated
 using(app_private.tuktuk_company_member(company_id,project_id));

create function app_private.tuktuk_company_immutable_order_row() returns trigger
language plpgsql security invoker set search_path='' as $$
begin raise exception 'ORDER_HISTORY_IMMUTABLE' using errcode='55000'; end $$;
-- No UPDATE/DELETE after submission. An explicit, future revision protocol is required for editing drafts.
create trigger tuktuk_orders_immutable before update or delete on public.tuktuk_company_orders
 for each row execute function app_private.tuktuk_company_immutable_order_row();
create trigger tuktuk_parcels_immutable before update or delete on public.tuktuk_company_parcels
 for each row execute function app_private.tuktuk_company_immutable_order_row();
create trigger tuktuk_routes_immutable before update or delete on public.tuktuk_company_routes
 for each row execute function app_private.tuktuk_company_immutable_order_row();
create trigger tuktuk_stops_immutable before update or delete on public.tuktuk_company_route_stops
 for each row execute function app_private.tuktuk_company_immutable_order_row();
create trigger tuktuk_quote_immutable before update or delete on app_private.tuktuk_company_order_quotes
 for each row execute function app_private.tuktuk_company_immutable_order_row();
create trigger tuktuk_quote_route_lines_immutable before update or delete on app_private.tuktuk_company_quote_route_lines
 for each row execute function app_private.tuktuk_company_immutable_order_row();
create trigger tuktuk_acceptance_immutable before update or delete on app_private.tuktuk_company_quote_acceptances
 for each row execute function app_private.tuktuk_company_immutable_order_row();
create trigger tuktuk_order_requests_immutable before update or delete on app_private.tuktuk_company_order_requests
 for each row execute function app_private.tuktuk_company_immutable_order_row();

-- Helper is private and only callable inside the guarded transaction entry points.
-- Lock company first (same order as contract changes and membership revocations).
create function app_private.tuktuk_company_order_lock(p_company uuid) returns public.tuktuk_company_accounts
language plpgsql security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype;
begin
 select * into c from public.tuktuk_company_accounts
   where id=p_company and active and app_private.tuktuk_company_member(id,project_id) for update;
 if not found or not app_private.tuktuk_company_member(c.id,c.project_id) then
   raise exception 'COMPANY_FORBIDDEN' using errcode='42501';
 end if;
 return c;
end $$;

-- Client supplies addresses and planned membership of routes, never a price, delivery count, fee or commission.
-- Strict key validation rejects unknown financial fields, inconsistent plans and repeated assignments atomically.
create function app_private.tuktuk_company_create_order(p_company uuid,p_request_key uuid,p_deliveries jsonb,p_routes jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype;
 o uuid; digest bytea; previous_digest bytea; d jsonb; r jsonb; k jsonb;
 parcel uuid; rid uuid; route_no integer:=0; stop_no integer; phone_norm text; key_text text;
begin
 c:=app_private.tuktuk_company_order_lock(p_company);
 if p_request_key is null or jsonb_typeof(p_deliveries) is distinct from 'array' or jsonb_typeof(p_routes) is distinct from 'array'
   or pg_column_size(p_deliveries)>1000000 or pg_column_size(p_routes)>1000000 then
   raise exception 'INVALID_ORDER' using errcode='22023';
 end if;
 if jsonb_array_length(p_deliveries) not between 1 and 500
   or jsonb_array_length(p_routes) not between 1 and jsonb_array_length(p_deliveries) then
   raise exception 'INVALID_ORDER_SIZE' using errcode='22023';
 end if;
 digest:=sha256(convert_to(jsonb_build_array(p_deliveries,p_routes)::text,'UTF8'));
 select id into o from public.tuktuk_company_orders where company_id=c.id and request_key=p_request_key;
 if found then
   select payload_digest into strict previous_digest from app_private.tuktuk_company_order_requests where order_id=o;
   if previous_digest is distinct from digest then raise exception 'IDEMPOTENCY_CONFLICT' using errcode='22023'; end if;
   return o;
 end if;
 insert into public.tuktuk_company_orders(company_id,project_id,request_key,created_by)
 values(c.id,c.project_id,p_request_key,app_private.tuktuk_company_actor()) returning id into o;
 insert into app_private.tuktuk_company_order_requests values(o,digest);
 for d in select value from jsonb_array_elements(p_deliveries) loop
   if jsonb_typeof(d) is distinct from 'object' then raise exception 'INVALID_PARCEL_CONTACT' using errcode='22023'; end if;
   if d-array['parcel_key','address','phone','reference']::text[] <> '{}'::jsonb
     or jsonb_typeof(d->'parcel_key') is distinct from 'string'
     or jsonb_typeof(d->'address') is distinct from 'string'
     or jsonb_typeof(d->'phone') is distinct from 'string'
     or jsonb_typeof(d->'reference') is distinct from 'string'
     or length(btrim(d->>'parcel_key')) not between 1 and 80
     or d->>'parcel_key' <> btrim(d->>'parcel_key')
     or length(btrim(d->>'address')) not between 1 and 300
     or length(btrim(d->>'reference')) not between 1 and 300
     or length(d->>'phone')>40 then raise exception 'INVALID_PARCEL_CONTACT' using errcode='22023'; end if;
   phone_norm:=regexp_replace(btrim(d->>'phone'),'[[:space:]().-]','','g');
   if phone_norm !~ '^[+]?[0-9]{8,15}$' then raise exception 'INVALID_PARCEL_PHONE' using errcode='22023'; end if;
   insert into public.tuktuk_company_parcels(company_id,project_id,order_id,parcel_key,address,phone,reference)
    values(c.id,c.project_id,o,d->>'parcel_key',btrim(d->>'address'),phone_norm,btrim(d->>'reference'));
 end loop;
 for r in select value from jsonb_array_elements(p_routes) loop
   if jsonb_typeof(r) is distinct from 'object' then raise exception 'INVALID_ROUTE' using errcode='22023'; end if;
   if r-array['vehicle_type','parcel_keys']::text[] <> '{}'::jsonb
     or jsonb_typeof(r->'vehicle_type') is distinct from 'string'
     or coalesce(r->>'vehicle_type','') not in ('triciclo','moto','furgoneta','camion')
     or jsonb_typeof(r->'parcel_keys') is distinct from 'array' then raise exception 'INVALID_ROUTE' using errcode='22023'; end if;
   if jsonb_array_length(r->'parcel_keys') not between 1 and 500 then raise exception 'EMPTY_OR_OVERSIZED_ROUTE' using errcode='22023'; end if;
   route_no:=route_no+1; stop_no:=0;
   insert into public.tuktuk_company_routes(company_id,project_id,order_id,ordinal,vehicle_type)
   values(c.id,c.project_id,o,route_no,r->>'vehicle_type') returning id into rid;
   for k in select value from jsonb_array_elements(r->'parcel_keys') loop
     if jsonb_typeof(k) is distinct from 'string' then raise exception 'INVALID_ROUTE_PARCEL' using errcode='22023'; end if;
     key_text:=k#>>'{}';
     select id into parcel from public.tuktuk_company_parcels where company_id=c.id and project_id=c.project_id and order_id=o and parcel_key=key_text;
     if not found then raise exception 'UNKNOWN_ORDER_PARCEL' using errcode='22023'; end if;
     stop_no:=stop_no+1;
     insert into public.tuktuk_company_route_stops values(c.id,c.project_id,o,rid,parcel,stop_no);
   end loop;
 end loop;
 if (select count(*) from public.tuktuk_company_route_stops where order_id=o) <>
    (select count(*) from public.tuktuk_company_parcels where order_id=o) then
   raise exception 'UNASSIGNED_PARCELS' using errcode='22023';
 end if;
 return o;
end $$;

-- Read only the same trusted, automatic, current-Havana-date elTOQUE integration as the prototype.
-- Lock the settings row during quote/accept so a concurrent refresh cannot change an accepted snapshot.
create function app_private.tuktuk_company_order_rate(p_project uuid) returns table(rate numeric,updated_at timestamptz)
language plpgsql security definer set search_path='' as $$
begin
 return query select s.current_rate::numeric,s.rate_updated_at
 from public.project_exchange_settings s
 where s.project_id=p_project and s.base_currency='USD' and s.charge_currency='CUP' and s.auto_currency='USD'
   and s.auto_sync_enabled and s.rate_mode='automatic' and s.rate_source='elTOQUE' and s.last_auto_sync_status='ok'
   and s.current_rate>0 and s.current_rate<=100000
   and timezone('America/Havana',s.rate_updated_at)::date=timezone('America/Havana',now())::date
   and s.rate_updated_at<=now() for share;
 if not found then raise exception 'ELTOQUE_RATE_UNAVAILABLE' using errcode='22023'; end if;
end $$;

-- Public company quote deliberately excludes commission/driver net. Internal commercial history only exposes
-- accounting aggregates, never parcel/contact rows or recipient evidence.
create function app_private.tuktuk_company_order_quote_json(q app_private.tuktuk_company_order_quotes, p_internal boolean)
returns jsonb language sql stable security invoker set search_path='' as $$
 select jsonb_build_object('quote_id',q.id,'order_id',q.order_id,'company_id',q.company_id,'company_name',q.company_name,
   'contract_version',q.contract_version,'created_at',q.created_at,'delivery_count',q.delivery_count,'route_count',q.route_count,
   'usd_cents_per_delivery',q.usd_cents_per_delivery,'usd_cents',q.usd_cents,'cup_cents',q.cup_cents,
   'delivery_cup_cents',q.delivery_cup_cents,'helper_cup_cents_per_route',q.helper_cup_cents_per_route,'helper_gross_cup_cents',q.helper_gross_cup_cents,
   'exchange_source',q.exchange_source,'exchange_rate',q.exchange_rate,'exchange_updated_at',q.exchange_updated_at,
   'routes',(select coalesce(jsonb_agg(jsonb_build_object('route_id',l.route_id,'ordinal',l.ordinal,'delivery_count',l.delivery_count,
       'delivery_cup_cents',l.delivery_cup_cents,'helper_gross_cup_cents',l.helper_gross_cup_cents,'gross_cup_cents',l.gross_cup_cents)
       ||case when p_internal then jsonb_build_object('commission_cup_cents',l.commission_cup_cents,'driver_net_cup_cents',l.driver_net_cup_cents)
         else '{}'::jsonb end order by l.ordinal),'[]'::jsonb)
     from app_private.tuktuk_company_quote_route_lines l where l.quote_id=q.id))
 || case when p_internal then jsonb_build_object('commission_bps',q.commission_bps,'commission_cup_cents',q.commission_cup_cents,'driver_net_cup_cents',q.driver_net_cup_cents,'net_cup_cents',q.cup_cents-q.commission_cup_cents)
    else '{}'::jsonb end
$$;
create function app_private.tuktuk_company_quote_order(p_company uuid,p_order uuid,p_request_key uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype; q app_private.tuktuk_company_order_quotes%rowtype;
 v app_private.tuktuk_company_contract_versions%rowtype; n integer; nr integer; fx numeric; fx_at timestamptz; cup bigint; delivery_gross bigint; helper_gross bigint; comm bigint;
begin
 c:=app_private.tuktuk_company_order_lock(p_company);
 if p_request_key is null then raise exception 'INVALID_QUOTE_KEY' using errcode='22023'; end if;
 perform 1 from public.tuktuk_company_orders where id=p_order and company_id=c.id and project_id=c.project_id;
 if not found then raise exception 'ORDER_FORBIDDEN' using errcode='42501'; end if;
 select * into q from app_private.tuktuk_company_order_quotes where order_id=p_order and request_key=p_request_key;
 if found then return app_private.tuktuk_company_order_quote_json(q,false); end if;
 if exists(select 1 from app_private.tuktuk_company_quote_acceptances where order_id=p_order) then raise exception 'ORDER_ALREADY_ACCEPTED' using errcode='55000'; end if;
 select count(*)::integer into n from public.tuktuk_company_parcels where order_id=p_order;
 select count(*)::integer into nr from public.tuktuk_company_routes where order_id=p_order;
 if n not between 1 and 500 or nr not between 1 and n
   or (select count(*) from public.tuktuk_company_route_stops where order_id=p_order)<>n
   or exists(select 1 from public.tuktuk_company_routes r where r.order_id=p_order and not exists(select 1 from public.tuktuk_company_route_stops s where s.route_id=r.id)) then
   raise exception 'INVALID_PERSISTED_PLAN' using errcode='22023';
 end if;
 select * into strict v from app_private.tuktuk_company_contract_versions where company_id=c.id and version=c.current_version;
 select rate,updated_at into strict fx,fx_at from app_private.tuktuk_company_order_rate(c.project_id);
 delivery_gross:=round(v.usd_cents_per_delivery*fx)::bigint*n;
 helper_gross:=v.helper_cup_cents*nr;
 cup:=delivery_gross+helper_gross;
 comm:=round(cup::numeric*v.commission_bps/10000)::bigint;
 insert into app_private.tuktuk_company_order_quotes(company_id,project_id,order_id,request_key,created_by,
   company_name,contract_version,usd_cents_per_delivery,delivery_count,route_count,exchange_source,exchange_rate,exchange_updated_at,
   usd_cents,delivery_cup_cents,helper_cup_cents_per_route,helper_gross_cup_cents,cup_cents,commission_bps,commission_cup_cents,driver_net_cup_cents)
 values(c.id,c.project_id,p_order,p_request_key,app_private.tuktuk_company_actor(),v.company_name,v.version,v.usd_cents_per_delivery,n,nr,
   'elTOQUE',fx,fx_at,v.usd_cents_per_delivery::bigint*n,delivery_gross,v.helper_cup_cents,helper_gross,cup,v.commission_bps,comm,cup-comm) returning * into q;
 -- Cumulative commission rounding assigns residue by stable route ordinal:
 -- the sum of line commissions exactly equals the once-rounded order commission, even at fractional cents.
 insert into app_private.tuktuk_company_quote_route_lines(company_id,project_id,order_id,quote_id,route_id,ordinal,
   delivery_count,delivery_cup_cents,helper_gross_cup_cents,gross_cup_cents,commission_cup_cents,driver_net_cup_cents)
 with amounts as (
   select r.id as route_id,r.ordinal,count(*)::integer as deliveries,
     round(v.usd_cents_per_delivery*fx)::bigint*count(*) as delivery_amount,
     v.helper_cup_cents as helper_amount,
     round(v.usd_cents_per_delivery*fx)::bigint*count(*)+v.helper_cup_cents as gross_amount
   from public.tuktuk_company_routes r join public.tuktuk_company_route_stops s on s.route_id=r.id
   where r.order_id=p_order group by r.id,r.ordinal
 ), cumulative as (
   select *,sum(gross_amount) over(order by ordinal rows unbounded preceding) as running_gross from amounts
 ), allocation as (
   select *, (round(running_gross*v.commission_bps/10000)-round((running_gross-gross_amount)*v.commission_bps/10000))::bigint as fee
   from cumulative
 )
 select c.id,c.project_id,p_order,q.id,route_id,ordinal,deliveries,delivery_amount,helper_amount,gross_amount,fee,gross_amount-fee from allocation;
 if not exists(select 1 from app_private.tuktuk_company_quote_route_lines where quote_id=q.id group by quote_id
     having count(*)=nr and sum(delivery_count)=n and sum(delivery_cup_cents)=q.delivery_cup_cents and sum(helper_gross_cup_cents)=q.helper_gross_cup_cents
       and sum(gross_cup_cents)=q.cup_cents and sum(commission_cup_cents)=q.commission_cup_cents and sum(driver_net_cup_cents)=q.driver_net_cup_cents) then
   raise exception 'QUOTE_ROUTE_ALLOCATION_MISMATCH' using errcode='22023';
 end if;
 return app_private.tuktuk_company_order_quote_json(q,false);
end $$;

create function app_private.tuktuk_company_accept_quote(p_company uuid,p_order uuid,p_quote uuid,p_request_key uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype; q app_private.tuktuk_company_order_quotes%rowtype;
 a app_private.tuktuk_company_quote_acceptances%rowtype; fx numeric; fx_at timestamptz;
begin
 c:=app_private.tuktuk_company_order_lock(p_company);
 if p_request_key is null then raise exception 'INVALID_ACCEPTANCE_KEY' using errcode='22023'; end if;
 select * into q from app_private.tuktuk_company_order_quotes
   where id=p_quote and order_id=p_order and company_id=c.id and project_id=c.project_id;
 if not found then raise exception 'QUOTE_FORBIDDEN' using errcode='42501'; end if;
 select * into a from app_private.tuktuk_company_quote_acceptances where company_id=c.id and request_key=p_request_key;
 if found then
   if a.order_id<>p_order or a.quote_id<>p_quote then raise exception 'IDEMPOTENCY_CONFLICT' using errcode='22023'; end if;
   return app_private.tuktuk_company_order_quote_json(q,false)||jsonb_build_object('accepted_at',a.accepted_at);
 end if;
 if exists(select 1 from app_private.tuktuk_company_quote_acceptances where order_id=p_order) then
   raise exception 'ORDER_ALREADY_ACCEPTED' using errcode='55000';
 end if;
 select rate,updated_at into strict fx,fx_at from app_private.tuktuk_company_order_rate(c.project_id);
 -- No silent repricing: acceptance requires the exact quote still match current contract and observed rate event.
 if q.contract_version<>c.current_version or q.exchange_rate is distinct from fx or q.exchange_updated_at is distinct from fx_at then
   raise exception 'QUOTE_STALE_REQUOTE_REQUIRED' using errcode='22023';
 end if;
 insert into app_private.tuktuk_company_quote_acceptances(order_id,company_id,project_id,quote_id,request_key,accepted_by)
 values(p_order,c.id,c.project_id,p_quote,p_request_key,app_private.tuktuk_company_actor()) returning * into a;
 return app_private.tuktuk_company_order_quote_json(q,false)||jsonb_build_object('accepted_at',a.accepted_at);
end $$;

create function app_private.tuktuk_company_order_quote_history(p_company uuid,p_order uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype; manager boolean;
begin
 select * into c from public.tuktuk_company_accounts where id=p_company and active;
 if not found then raise exception 'COMPANY_FORBIDDEN' using errcode='42501'; end if;
 manager:=app_private.tuktuk_company_manager(c.project_id);
 if not manager and not app_private.tuktuk_company_member(c.id,c.project_id) then raise exception 'COMPANY_FORBIDDEN' using errcode='42501'; end if;
 if not exists(select 1 from public.tuktuk_company_orders where id=p_order and company_id=c.id and project_id=c.project_id) then
   raise exception 'ORDER_FORBIDDEN' using errcode='42501';
 end if;
 return (select coalesce(jsonb_agg(app_private.tuktuk_company_order_quote_json(q,manager)||
   jsonb_build_object('accepted_at',a.accepted_at) order by q.created_at,q.id),'[]'::jsonb)
   from app_private.tuktuk_company_order_quotes q
   left join app_private.tuktuk_company_quote_acceptances a on a.quote_id=q.id
   where q.order_id=p_order and q.company_id=c.id and q.project_id=c.project_id);
end $$;

-- Explicit invoker wrappers. Private implementations guard actor+tenant; helpers cannot be invoked by authenticated.
create function public.tuktuk_company_create_order(p_company uuid,p_request_key uuid,p_deliveries jsonb,p_routes jsonb) returns uuid
language sql security invoker set search_path='' as $$select app_private.tuktuk_company_create_order($1,$2,$3,$4)$$;
create function public.tuktuk_company_quote_order(p_company uuid,p_order uuid,p_request_key uuid) returns jsonb
language sql security invoker set search_path='' as $$select app_private.tuktuk_company_quote_order($1,$2,$3)$$;
create function public.tuktuk_company_accept_quote(p_company uuid,p_order uuid,p_quote uuid,p_request_key uuid) returns jsonb
language sql security invoker set search_path='' as $$select app_private.tuktuk_company_accept_quote($1,$2,$3,$4)$$;
create function public.tuktuk_company_order_quote_history(p_company uuid,p_order uuid) returns jsonb
language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_order_quote_history($1,$2)$$;
do $$
declare f record;
begin
 for f in select p.oid::regprocedure as signature,p.proname from pg_proc p join pg_namespace n on n.oid=p.pronamespace
 where n.nspname in ('public','app_private') and p.proname in ('tuktuk_company_create_order','tuktuk_company_quote_order',
 'tuktuk_company_accept_quote','tuktuk_company_order_quote_history','tuktuk_company_order_lock','tuktuk_company_order_rate',
 'tuktuk_company_order_quote_json','tuktuk_company_immutable_order_row')
 loop
   execute format('revoke all on function %s from public,anon,authenticated,service_role',f.signature);
   if f.proname in ('tuktuk_company_create_order','tuktuk_company_quote_order','tuktuk_company_accept_quote','tuktuk_company_order_quote_history') then
     execute format('grant execute on function %s to authenticated',f.signature);
   end if;
 end loop;
end $$;
commit;
),
 reference text not null check(length(btrim(reference)) between 1 and 300),
 unique(order_id,parcel_key), unique(company_id,project_id,order_id,id),
 foreign key(company_id,project_id,order_id) references public.tuktuk_company_orders(company_id,project_id,id)
);
create table public.tuktuk_company_routes (
 id uuid primary key default gen_random_uuid(),
 company_id uuid not null, project_id uuid not null, order_id uuid not null,
 ordinal integer not null check(ordinal between 1 and 500),
 vehicle_type text not null check(vehicle_type in ('triciclo','moto','furgoneta','camion')),
 unique(order_id,ordinal), unique(company_id,project_id,order_id,id),
 foreign key(company_id,project_id,order_id) references public.tuktuk_company_orders(company_id,project_id,id)
);
create table public.tuktuk_company_route_stops (
 company_id uuid not null, project_id uuid not null, order_id uuid not null,
 route_id uuid not null, parcel_id uuid not null,
 ordinal integer not null check(ordinal between 1 and 500),
 primary key(route_id,ordinal), unique(order_id,parcel_id),
 foreign key(company_id,project_id,order_id,route_id) references public.tuktuk_company_routes(company_id,project_id,order_id,id),
 foreign key(company_id,project_id,order_id,parcel_id) references public.tuktuk_company_parcels(company_id,project_id,order_id,id)
);

-- Quote history is append-only. An acceptance refers to a specific immutable quote; it cannot be redirected.
-- Company-specific helper gross is charged per persisted route. Existing companies default to zero.
-- Commission rounds once on total gross; the entire net belongs to the driver.
-- Helper gross is merely support charged per route, never a separate helper payment or settlement.
create table app_private.tuktuk_company_order_quotes (
 id uuid primary key default gen_random_uuid(),
 company_id uuid not null, project_id uuid not null, order_id uuid not null,
 request_key uuid not null, created_by uuid not null, created_at timestamptz not null default now(),
 company_name text not null, contract_version integer not null check(contract_version>0),
 usd_cents_per_delivery integer not null check(usd_cents_per_delivery between 1 and 1000000),
 delivery_count integer not null check(delivery_count between 1 and 500),
 route_count integer not null check(route_count between 1 and delivery_count),
 exchange_source text not null check(exchange_source='elTOQUE'),
 exchange_rate numeric not null check(exchange_rate>0 and exchange_rate<=100000),
 exchange_updated_at timestamptz not null,
 usd_cents bigint not null check(usd_cents=usd_cents_per_delivery::bigint*delivery_count),
 delivery_cup_cents bigint not null check(delivery_cup_cents=round(usd_cents_per_delivery*exchange_rate)::bigint*delivery_count),
 helper_cup_cents_per_route bigint not null check(helper_cup_cents_per_route between 0 and 100000000),
 helper_gross_cup_cents bigint not null check(helper_gross_cup_cents=helper_cup_cents_per_route*route_count),
 cup_cents bigint not null check(cup_cents=delivery_cup_cents+helper_gross_cup_cents),
 commission_bps integer not null check(commission_bps between 0 and 10000),
 commission_cup_cents bigint not null check(commission_cup_cents=round(cup_cents::numeric*commission_bps/10000)::bigint),
 driver_net_cup_cents bigint not null check(driver_net_cup_cents=cup_cents-commission_cup_cents),
 unique(order_id,request_key), unique(company_id,project_id,order_id,id),
 foreign key(company_id,project_id,order_id) references public.tuktuk_company_orders(company_id,project_id,id),
 foreign key(company_id,contract_version) references app_private.tuktuk_company_contract_versions(company_id,version)
);
-- Immutable route accounting lines; future assigned-driver ticket can read only its CUP-only line.
create table app_private.tuktuk_company_quote_route_lines (
 company_id uuid not null, project_id uuid not null, order_id uuid not null,
 quote_id uuid not null, route_id uuid not null, ordinal integer not null check(ordinal between 1 and 500),
 delivery_count integer not null check(delivery_count between 1 and 500),
 delivery_cup_cents bigint not null check(delivery_cup_cents>=0),
 helper_gross_cup_cents bigint not null check(helper_gross_cup_cents>=0),
 gross_cup_cents bigint not null check(gross_cup_cents=delivery_cup_cents+helper_gross_cup_cents),
 commission_cup_cents bigint not null check(commission_cup_cents between 0 and gross_cup_cents),
 driver_net_cup_cents bigint not null check(driver_net_cup_cents=gross_cup_cents-commission_cup_cents),
 primary key(quote_id,route_id), unique(quote_id,ordinal),
 foreign key(company_id,project_id,order_id,quote_id) references app_private.tuktuk_company_order_quotes(company_id,project_id,order_id,id),
 foreign key(company_id,project_id,order_id,route_id) references public.tuktuk_company_routes(company_id,project_id,order_id,id)
);
create table app_private.tuktuk_company_quote_acceptances (
 order_id uuid primary key,
 company_id uuid not null, project_id uuid not null, quote_id uuid not null unique,
 request_key uuid not null, accepted_by uuid not null, accepted_at timestamptz not null default now(),
 unique(company_id,request_key),
 foreign key(company_id,project_id,order_id,quote_id)
   references app_private.tuktuk_company_order_quotes(company_id,project_id,order_id,id)
);
create index tuktuk_company_orders_company_idx on public.tuktuk_company_orders(company_id,created_at desc);
create index tuktuk_company_parcels_member_idx on public.tuktuk_company_parcels(company_id,order_id);
create index tuktuk_company_routes_member_idx on public.tuktuk_company_routes(company_id,order_id);
create index tuktuk_company_stops_member_idx on public.tuktuk_company_route_stops(company_id,order_id);
create index tuktuk_company_quotes_member_idx on app_private.tuktuk_company_order_quotes(company_id,order_id,created_at desc);

alter table public.tuktuk_company_orders enable row level security;
alter table public.tuktuk_company_parcels enable row level security;
alter table public.tuktuk_company_routes enable row level security;
alter table public.tuktuk_company_route_stops enable row level security;
alter table app_private.tuktuk_company_order_requests enable row level security;
alter table app_private.tuktuk_company_order_quotes enable row level security;
alter table app_private.tuktuk_company_quote_route_lines enable row level security;
alter table app_private.tuktuk_company_quote_acceptances enable row level security;
revoke all on public.tuktuk_company_orders,public.tuktuk_company_parcels,public.tuktuk_company_routes,
 public.tuktuk_company_route_stops,app_private.tuktuk_company_order_requests,app_private.tuktuk_company_order_quotes,app_private.tuktuk_company_quote_route_lines,
 app_private.tuktuk_company_quote_acceptances from public,anon,authenticated,service_role;
grant select on public.tuktuk_company_orders,public.tuktuk_company_parcels,public.tuktuk_company_routes,
 public.tuktuk_company_route_stops to authenticated;
-- Only the explicit empresa membership grants parcel/contact visibility. Commercial manager does not automatically see PII.
create policy tuktuk_company_orders_read on public.tuktuk_company_orders for select to authenticated
 using(app_private.tuktuk_company_member(company_id,project_id));
create policy tuktuk_company_parcels_read on public.tuktuk_company_parcels for select to authenticated
 using(app_private.tuktuk_company_member(company_id,project_id));
create policy tuktuk_company_routes_read on public.tuktuk_company_routes for select to authenticated
 using(app_private.tuktuk_company_member(company_id,project_id));
create policy tuktuk_company_route_stops_read on public.tuktuk_company_route_stops for select to authenticated
 using(app_private.tuktuk_company_member(company_id,project_id));

create function app_private.tuktuk_company_immutable_order_row() returns trigger
language plpgsql security invoker set search_path='' as $$
begin raise exception 'ORDER_HISTORY_IMMUTABLE' using errcode='55000'; end $$;
-- No UPDATE/DELETE after submission. An explicit, future revision protocol is required for editing drafts.
create trigger tuktuk_orders_immutable before update or delete on public.tuktuk_company_orders
 for each row execute function app_private.tuktuk_company_immutable_order_row();
create trigger tuktuk_parcels_immutable before update or delete on public.tuktuk_company_parcels
 for each row execute function app_private.tuktuk_company_immutable_order_row();
create trigger tuktuk_routes_immutable before update or delete on public.tuktuk_company_routes
 for each row execute function app_private.tuktuk_company_immutable_order_row();
create trigger tuktuk_stops_immutable before update or delete on public.tuktuk_company_route_stops
 for each row execute function app_private.tuktuk_company_immutable_order_row();
create trigger tuktuk_quote_immutable before update or delete on app_private.tuktuk_company_order_quotes
 for each row execute function app_private.tuktuk_company_immutable_order_row();
create trigger tuktuk_quote_route_lines_immutable before update or delete on app_private.tuktuk_company_quote_route_lines
 for each row execute function app_private.tuktuk_company_immutable_order_row();
create trigger tuktuk_acceptance_immutable before update or delete on app_private.tuktuk_company_quote_acceptances
 for each row execute function app_private.tuktuk_company_immutable_order_row();
create trigger tuktuk_order_requests_immutable before update or delete on app_private.tuktuk_company_order_requests
 for each row execute function app_private.tuktuk_company_immutable_order_row();

-- Helper is private and only callable inside the guarded transaction entry points.
-- Lock company first (same order as contract changes and membership revocations).
create function app_private.tuktuk_company_order_lock(p_company uuid) returns public.tuktuk_company_accounts
language plpgsql security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype;
begin
 select * into c from public.tuktuk_company_accounts
   where id=p_company and active and app_private.tuktuk_company_member(id,project_id) for update;
 if not found or not app_private.tuktuk_company_member(c.id,c.project_id) then
   raise exception 'COMPANY_FORBIDDEN' using errcode='42501';
 end if;
 return c;
end $$;

-- Client supplies addresses and planned membership of routes, never a price, delivery count, fee or commission.
-- Strict key validation rejects unknown financial fields, inconsistent plans and repeated assignments atomically.
create function app_private.tuktuk_company_create_order(p_company uuid,p_request_key uuid,p_deliveries jsonb,p_routes jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype;
 o uuid; digest bytea; previous_digest bytea; d jsonb; r jsonb; k jsonb;
 parcel uuid; rid uuid; route_no integer:=0; stop_no integer; phone_norm text; key_text text;
begin
 c:=app_private.tuktuk_company_order_lock(p_company);
 if p_request_key is null or jsonb_typeof(p_deliveries) is distinct from 'array' or jsonb_typeof(p_routes) is distinct from 'array'
   or pg_column_size(p_deliveries)>1000000 or pg_column_size(p_routes)>1000000 then
   raise exception 'INVALID_ORDER' using errcode='22023';
 end if;
 if jsonb_array_length(p_deliveries) not between 1 and 500
   or jsonb_array_length(p_routes) not between 1 and jsonb_array_length(p_deliveries) then
   raise exception 'INVALID_ORDER_SIZE' using errcode='22023';
 end if;
 digest:=sha256(convert_to(jsonb_build_array(p_deliveries,p_routes)::text,'UTF8'));
 select id into o from public.tuktuk_company_orders where company_id=c.id and request_key=p_request_key;
 if found then
   select payload_digest into strict previous_digest from app_private.tuktuk_company_order_requests where order_id=o;
   if previous_digest is distinct from digest then raise exception 'IDEMPOTENCY_CONFLICT' using errcode='22023'; end if;
   return o;
 end if;
 insert into public.tuktuk_company_orders(company_id,project_id,request_key,created_by)
 values(c.id,c.project_id,p_request_key,app_private.tuktuk_company_actor()) returning id into o;
 insert into app_private.tuktuk_company_order_requests values(o,digest);
 for d in select value from jsonb_array_elements(p_deliveries) loop
   if jsonb_typeof(d) is distinct from 'object' then raise exception 'INVALID_PARCEL_CONTACT' using errcode='22023'; end if;
   if d-array['parcel_key','address','phone','reference']::text[] <> '{}'::jsonb
     or jsonb_typeof(d->'parcel_key') is distinct from 'string'
     or jsonb_typeof(d->'address') is distinct from 'string'
     or jsonb_typeof(d->'phone') is distinct from 'string'
     or jsonb_typeof(d->'reference') is distinct from 'string'
     or length(btrim(d->>'parcel_key')) not between 1 and 80
     or d->>'parcel_key' <> btrim(d->>'parcel_key')
     or length(btrim(d->>'address')) not between 1 and 300
     or length(btrim(d->>'reference')) not between 1 and 300
     or length(d->>'phone')>40 then raise exception 'INVALID_PARCEL_CONTACT' using errcode='22023'; end if;
   phone_norm:=regexp_replace(btrim(d->>'phone'),'[[:space:]().-]','','g');
   if phone_norm !~ '^[+]?[0-9]{8,15}$' then raise exception 'INVALID_PARCEL_PHONE' using errcode='22023'; end if;
   insert into public.tuktuk_company_parcels(company_id,project_id,order_id,parcel_key,address,phone,reference)
    values(c.id,c.project_id,o,d->>'parcel_key',btrim(d->>'address'),phone_norm,btrim(d->>'reference'));
 end loop;
 for r in select value from jsonb_array_elements(p_routes) loop
   if jsonb_typeof(r) is distinct from 'object' then raise exception 'INVALID_ROUTE' using errcode='22023'; end if;
   if r-array['vehicle_type','parcel_keys']::text[] <> '{}'::jsonb
     or jsonb_typeof(r->'vehicle_type') is distinct from 'string'
     or coalesce(r->>'vehicle_type','') not in ('triciclo','moto','furgoneta','camion')
     or jsonb_typeof(r->'parcel_keys') is distinct from 'array' then raise exception 'INVALID_ROUTE' using errcode='22023'; end if;
   if jsonb_array_length(r->'parcel_keys') not between 1 and 500 then raise exception 'EMPTY_OR_OVERSIZED_ROUTE' using errcode='22023'; end if;
   route_no:=route_no+1; stop_no:=0;
   insert into public.tuktuk_company_routes(company_id,project_id,order_id,ordinal,vehicle_type)
   values(c.id,c.project_id,o,route_no,r->>'vehicle_type') returning id into rid;
   for k in select value from jsonb_array_elements(r->'parcel_keys') loop
     if jsonb_typeof(k) is distinct from 'string' then raise exception 'INVALID_ROUTE_PARCEL' using errcode='22023'; end if;
     key_text:=k#>>'{}';
     select id into parcel from public.tuktuk_company_parcels where company_id=c.id and project_id=c.project_id and order_id=o and parcel_key=key_text;
     if not found then raise exception 'UNKNOWN_ORDER_PARCEL' using errcode='22023'; end if;
     stop_no:=stop_no+1;
     insert into public.tuktuk_company_route_stops values(c.id,c.project_id,o,rid,parcel,stop_no);
   end loop;
 end loop;
 if (select count(*) from public.tuktuk_company_route_stops where order_id=o) <>
    (select count(*) from public.tuktuk_company_parcels where order_id=o) then
   raise exception 'UNASSIGNED_PARCELS' using errcode='22023';
 end if;
 return o;
end $$;

-- Read only the same trusted, automatic, current-Havana-date elTOQUE integration as the prototype.
-- Lock the settings row during quote/accept so a concurrent refresh cannot change an accepted snapshot.
create function app_private.tuktuk_company_order_rate(p_project uuid) returns table(rate numeric,updated_at timestamptz)
language plpgsql security definer set search_path='' as $$
begin
 return query select s.current_rate::numeric,s.rate_updated_at
 from public.project_exchange_settings s
 where s.project_id=p_project and s.base_currency='USD' and s.charge_currency='CUP' and s.auto_currency='USD'
   and s.auto_sync_enabled and s.rate_mode='automatic' and s.rate_source='elTOQUE' and s.last_auto_sync_status='ok'
   and s.current_rate>0 and s.current_rate<=100000
   and timezone('America/Havana',s.rate_updated_at)::date=timezone('America/Havana',now())::date
   and s.rate_updated_at<=now() for share;
 if not found then raise exception 'ELTOQUE_RATE_UNAVAILABLE' using errcode='22023'; end if;
end $$;

-- Public company quote deliberately excludes commission/driver net. Internal commercial history only exposes
-- accounting aggregates, never parcel/contact rows or recipient evidence.
create function app_private.tuktuk_company_order_quote_json(q app_private.tuktuk_company_order_quotes, p_internal boolean)
returns jsonb language sql stable security invoker set search_path='' as $$
 select jsonb_build_object('quote_id',q.id,'order_id',q.order_id,'company_id',q.company_id,'company_name',q.company_name,
   'contract_version',q.contract_version,'created_at',q.created_at,'delivery_count',q.delivery_count,'route_count',q.route_count,
   'usd_cents_per_delivery',q.usd_cents_per_delivery,'usd_cents',q.usd_cents,'cup_cents',q.cup_cents,
   'delivery_cup_cents',q.delivery_cup_cents,'helper_cup_cents_per_route',q.helper_cup_cents_per_route,'helper_gross_cup_cents',q.helper_gross_cup_cents,
   'exchange_source',q.exchange_source,'exchange_rate',q.exchange_rate,'exchange_updated_at',q.exchange_updated_at,
   'routes',(select coalesce(jsonb_agg(jsonb_build_object('route_id',l.route_id,'ordinal',l.ordinal,'delivery_count',l.delivery_count,
       'delivery_cup_cents',l.delivery_cup_cents,'helper_gross_cup_cents',l.helper_gross_cup_cents,'gross_cup_cents',l.gross_cup_cents)
       ||case when p_internal then jsonb_build_object('commission_cup_cents',l.commission_cup_cents,'driver_net_cup_cents',l.driver_net_cup_cents)
         else '{}'::jsonb end order by l.ordinal),'[]'::jsonb)
     from app_private.tuktuk_company_quote_route_lines l where l.quote_id=q.id))
 || case when p_internal then jsonb_build_object('commission_bps',q.commission_bps,'commission_cup_cents',q.commission_cup_cents,'driver_net_cup_cents',q.driver_net_cup_cents,'net_cup_cents',q.cup_cents-q.commission_cup_cents)
    else '{}'::jsonb end
$$;
create function app_private.tuktuk_company_quote_order(p_company uuid,p_order uuid,p_request_key uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype; q app_private.tuktuk_company_order_quotes%rowtype;
 v app_private.tuktuk_company_contract_versions%rowtype; n integer; nr integer; fx numeric; fx_at timestamptz; cup bigint; delivery_gross bigint; helper_gross bigint; comm bigint;
begin
 c:=app_private.tuktuk_company_order_lock(p_company);
 if p_request_key is null then raise exception 'INVALID_QUOTE_KEY' using errcode='22023'; end if;
 perform 1 from public.tuktuk_company_orders where id=p_order and company_id=c.id and project_id=c.project_id;
 if not found then raise exception 'ORDER_FORBIDDEN' using errcode='42501'; end if;
 select * into q from app_private.tuktuk_company_order_quotes where order_id=p_order and request_key=p_request_key;
 if found then return app_private.tuktuk_company_order_quote_json(q,false); end if;
 if exists(select 1 from app_private.tuktuk_company_quote_acceptances where order_id=p_order) then raise exception 'ORDER_ALREADY_ACCEPTED' using errcode='55000'; end if;
 select count(*)::integer into n from public.tuktuk_company_parcels where order_id=p_order;
 select count(*)::integer into nr from public.tuktuk_company_routes where order_id=p_order;
 if n not between 1 and 500 or nr not between 1 and n
   or (select count(*) from public.tuktuk_company_route_stops where order_id=p_order)<>n
   or exists(select 1 from public.tuktuk_company_routes r where r.order_id=p_order and not exists(select 1 from public.tuktuk_company_route_stops s where s.route_id=r.id)) then
   raise exception 'INVALID_PERSISTED_PLAN' using errcode='22023';
 end if;
 select * into strict v from app_private.tuktuk_company_contract_versions where company_id=c.id and version=c.current_version;
 select rate,updated_at into strict fx,fx_at from app_private.tuktuk_company_order_rate(c.project_id);
 delivery_gross:=round(v.usd_cents_per_delivery*fx)::bigint*n;
 helper_gross:=v.helper_cup_cents*nr;
 cup:=delivery_gross+helper_gross;
 comm:=round(cup::numeric*v.commission_bps/10000)::bigint;
 insert into app_private.tuktuk_company_order_quotes(company_id,project_id,order_id,request_key,created_by,
   company_name,contract_version,usd_cents_per_delivery,delivery_count,route_count,exchange_source,exchange_rate,exchange_updated_at,
   usd_cents,delivery_cup_cents,helper_cup_cents_per_route,helper_gross_cup_cents,cup_cents,commission_bps,commission_cup_cents,driver_net_cup_cents)
 values(c.id,c.project_id,p_order,p_request_key,app_private.tuktuk_company_actor(),v.company_name,v.version,v.usd_cents_per_delivery,n,nr,
   'elTOQUE',fx,fx_at,v.usd_cents_per_delivery::bigint*n,delivery_gross,v.helper_cup_cents,helper_gross,cup,v.commission_bps,comm,cup-comm) returning * into q;
 -- Cumulative commission rounding assigns residue by stable route ordinal:
 -- the sum of line commissions exactly equals the once-rounded order commission, even at fractional cents.
 insert into app_private.tuktuk_company_quote_route_lines(company_id,project_id,order_id,quote_id,route_id,ordinal,
   delivery_count,delivery_cup_cents,helper_gross_cup_cents,gross_cup_cents,commission_cup_cents,driver_net_cup_cents)
 with amounts as (
   select r.id as route_id,r.ordinal,count(*)::integer as deliveries,
     round(v.usd_cents_per_delivery*fx)::bigint*count(*) as delivery_amount,
     v.helper_cup_cents as helper_amount,
     round(v.usd_cents_per_delivery*fx)::bigint*count(*)+v.helper_cup_cents as gross_amount
   from public.tuktuk_company_routes r join public.tuktuk_company_route_stops s on s.route_id=r.id
   where r.order_id=p_order group by r.id,r.ordinal
 ), cumulative as (
   select *,sum(gross_amount) over(order by ordinal rows unbounded preceding) as running_gross from amounts
 ), allocation as (
   select *, (round(running_gross*v.commission_bps/10000)-round((running_gross-gross_amount)*v.commission_bps/10000))::bigint as fee
   from cumulative
 )
 select c.id,c.project_id,p_order,q.id,route_id,ordinal,deliveries,delivery_amount,helper_amount,gross_amount,fee,gross_amount-fee from allocation;
 if not exists(select 1 from app_private.tuktuk_company_quote_route_lines where quote_id=q.id group by quote_id
     having count(*)=nr and sum(delivery_count)=n and sum(delivery_cup_cents)=q.delivery_cup_cents and sum(helper_gross_cup_cents)=q.helper_gross_cup_cents
       and sum(gross_cup_cents)=q.cup_cents and sum(commission_cup_cents)=q.commission_cup_cents and sum(driver_net_cup_cents)=q.driver_net_cup_cents) then
   raise exception 'QUOTE_ROUTE_ALLOCATION_MISMATCH' using errcode='22023';
 end if;
 return app_private.tuktuk_company_order_quote_json(q,false);
end $$;

create function app_private.tuktuk_company_accept_quote(p_company uuid,p_order uuid,p_quote uuid,p_request_key uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype; q app_private.tuktuk_company_order_quotes%rowtype;
 a app_private.tuktuk_company_quote_acceptances%rowtype; fx numeric; fx_at timestamptz;
begin
 c:=app_private.tuktuk_company_order_lock(p_company);
 if p_request_key is null then raise exception 'INVALID_ACCEPTANCE_KEY' using errcode='22023'; end if;
 select * into q from app_private.tuktuk_company_order_quotes
   where id=p_quote and order_id=p_order and company_id=c.id and project_id=c.project_id;
 if not found then raise exception 'QUOTE_FORBIDDEN' using errcode='42501'; end if;
 select * into a from app_private.tuktuk_company_quote_acceptances where company_id=c.id and request_key=p_request_key;
 if found then
   if a.order_id<>p_order or a.quote_id<>p_quote then raise exception 'IDEMPOTENCY_CONFLICT' using errcode='22023'; end if;
   return app_private.tuktuk_company_order_quote_json(q,false)||jsonb_build_object('accepted_at',a.accepted_at);
 end if;
 if exists(select 1 from app_private.tuktuk_company_quote_acceptances where order_id=p_order) then
   raise exception 'ORDER_ALREADY_ACCEPTED' using errcode='55000';
 end if;
 select rate,updated_at into strict fx,fx_at from app_private.tuktuk_company_order_rate(c.project_id);
 -- No silent repricing: acceptance requires the exact quote still match current contract and observed rate event.
 if q.contract_version<>c.current_version or q.exchange_rate is distinct from fx or q.exchange_updated_at is distinct from fx_at then
   raise exception 'QUOTE_STALE_REQUOTE_REQUIRED' using errcode='22023';
 end if;
 insert into app_private.tuktuk_company_quote_acceptances(order_id,company_id,project_id,quote_id,request_key,accepted_by)
 values(p_order,c.id,c.project_id,p_quote,p_request_key,app_private.tuktuk_company_actor()) returning * into a;
 return app_private.tuktuk_company_order_quote_json(q,false)||jsonb_build_object('accepted_at',a.accepted_at);
end $$;

create function app_private.tuktuk_company_order_quote_history(p_company uuid,p_order uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype; manager boolean;
begin
 select * into c from public.tuktuk_company_accounts where id=p_company and active;
 if not found then raise exception 'COMPANY_FORBIDDEN' using errcode='42501'; end if;
 manager:=app_private.tuktuk_company_manager(c.project_id);
 if not manager and not app_private.tuktuk_company_member(c.id,c.project_id) then raise exception 'COMPANY_FORBIDDEN' using errcode='42501'; end if;
 if not exists(select 1 from public.tuktuk_company_orders where id=p_order and company_id=c.id and project_id=c.project_id) then
   raise exception 'ORDER_FORBIDDEN' using errcode='42501';
 end if;
 return (select coalesce(jsonb_agg(app_private.tuktuk_company_order_quote_json(q,manager)||
   jsonb_build_object('accepted_at',a.accepted_at) order by q.created_at,q.id),'[]'::jsonb)
   from app_private.tuktuk_company_order_quotes q
   left join app_private.tuktuk_company_quote_acceptances a on a.quote_id=q.id
   where q.order_id=p_order and q.company_id=c.id and q.project_id=c.project_id);
end $$;

-- Explicit invoker wrappers. Private implementations guard actor+tenant; helpers cannot be invoked by authenticated.
create function public.tuktuk_company_create_order(p_company uuid,p_request_key uuid,p_deliveries jsonb,p_routes jsonb) returns uuid
language sql security invoker set search_path='' as $$select app_private.tuktuk_company_create_order($1,$2,$3,$4)$$;
create function public.tuktuk_company_quote_order(p_company uuid,p_order uuid,p_request_key uuid) returns jsonb
language sql security invoker set search_path='' as $$select app_private.tuktuk_company_quote_order($1,$2,$3)$$;
create function public.tuktuk_company_accept_quote(p_company uuid,p_order uuid,p_quote uuid,p_request_key uuid) returns jsonb
language sql security invoker set search_path='' as $$select app_private.tuktuk_company_accept_quote($1,$2,$3,$4)$$;
create function public.tuktuk_company_order_quote_history(p_company uuid,p_order uuid) returns jsonb
language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_order_quote_history($1,$2)$$;
do $$
declare f record;
begin
 for f in select p.oid::regprocedure as signature,p.proname from pg_proc p join pg_namespace n on n.oid=p.pronamespace
 where n.nspname in ('public','app_private') and p.proname in ('tuktuk_company_create_order','tuktuk_company_quote_order',
 'tuktuk_company_accept_quote','tuktuk_company_order_quote_history','tuktuk_company_order_lock','tuktuk_company_order_rate',
 'tuktuk_company_order_quote_json','tuktuk_company_immutable_order_row')
 loop
   execute format('revoke all on function %s from public,anon,authenticated,service_role',f.signature);
   if f.proname in ('tuktuk_company_create_order','tuktuk_company_quote_order','tuktuk_company_accept_quote','tuktuk_company_order_quote_history') then
     execute format('grant execute on function %s to authenticated',f.signature);
   end if;
 end loop;
end $$;
commit;
 then raise exception 'INVALID_PARCEL_PHONE' using errcode='22023';end if;
   insert into public.tuktuk_company_parcels(company_id,project_id,order_id,parcel_key,recipient_name,address,phone,alternate_phone,reference)
    values(c.id,c.project_id,o,d->>'parcel_key',btrim(d->>'recipient_name'),btrim(d->>'address'),phone_norm,alternate_norm,btrim(d->>'reference'));
 end loop;
 for r in select value from jsonb_array_elements(p_routes) loop
   if jsonb_typeof(r) is distinct from 'object' then raise exception 'INVALID_ROUTE' using errcode='22023'; end if;
   if r-array['vehicle_type','parcel_keys']::text[] <> '{}'::jsonb
     or jsonb_typeof(r->'vehicle_type') is distinct from 'string'
     or coalesce(r->>'vehicle_type','') not in ('triciclo','moto','furgoneta','camion')
     or jsonb_typeof(r->'parcel_keys') is distinct from 'array' then raise exception 'INVALID_ROUTE' using errcode='22023'; end if;
   if jsonb_array_length(r->'parcel_keys') not between 1 and 500 then raise exception 'EMPTY_OR_OVERSIZED_ROUTE' using errcode='22023'; end if;
   route_no:=route_no+1; stop_no:=0;
   insert into public.tuktuk_company_routes(company_id,project_id,order_id,ordinal,vehicle_type)
   values(c.id,c.project_id,o,route_no,r->>'vehicle_type') returning id into rid;
   for k in select value from jsonb_array_elements(r->'parcel_keys') loop
     if jsonb_typeof(k) is distinct from 'string' then raise exception 'INVALID_ROUTE_PARCEL' using errcode='22023'; end if;
     key_text:=k#>>'{}';
     select id into parcel from public.tuktuk_company_parcels where company_id=c.id and project_id=c.project_id and order_id=o and parcel_key=key_text;
     if not found then raise exception 'UNKNOWN_ORDER_PARCEL' using errcode='22023'; end if;
     stop_no:=stop_no+1;
     insert into public.tuktuk_company_route_stops values(c.id,c.project_id,o,rid,parcel,stop_no);
   end loop;
 end loop;
 if (select count(*) from public.tuktuk_company_route_stops where order_id=o) <>
    (select count(*) from public.tuktuk_company_parcels where order_id=o) then
   raise exception 'UNASSIGNED_PARCELS' using errcode='22023';
 end if;
 return o;
end $$;

-- Read only the same trusted, automatic, current-Havana-date elTOQUE integration as the prototype.
-- Lock the settings row during quote/accept so a concurrent refresh cannot change an accepted snapshot.
create function app_private.tuktuk_company_order_rate(p_project uuid) returns table(rate numeric,updated_at timestamptz)
language plpgsql security definer set search_path='' as $$
begin
 return query select s.current_rate::numeric,s.rate_updated_at
 from public.project_exchange_settings s
 where s.project_id=p_project and s.base_currency='USD' and s.charge_currency='CUP' and s.auto_currency='USD'
   and s.auto_sync_enabled and s.rate_mode='automatic' and s.rate_source='elTOQUE' and s.last_auto_sync_status='ok'
   and s.current_rate>0 and s.current_rate<=100000
   and timezone('America/Havana',s.rate_updated_at)::date=timezone('America/Havana',now())::date
   and s.rate_updated_at<=now() for share;
 if not found then raise exception 'ELTOQUE_RATE_UNAVAILABLE' using errcode='22023'; end if;
end $$;

-- Public company quote deliberately excludes commission/driver net. Internal commercial history only exposes
-- accounting aggregates, never parcel/contact rows or recipient evidence.
create function app_private.tuktuk_company_order_quote_json(q app_private.tuktuk_company_order_quotes, p_internal boolean)
returns jsonb language sql stable security invoker set search_path='' as $$
 select jsonb_build_object('quote_id',q.id,'order_id',q.order_id,'company_id',q.company_id,'company_name',q.company_name,
   'contract_version',q.contract_version,'created_at',q.created_at,'delivery_count',q.delivery_count,'route_count',q.route_count,
   'usd_cents_per_delivery',q.usd_cents_per_delivery,'usd_cents',q.usd_cents,'cup_cents',q.cup_cents,
   'delivery_cup_cents',q.delivery_cup_cents,'helper_cup_cents_per_route',q.helper_cup_cents_per_route,'helper_gross_cup_cents',q.helper_gross_cup_cents,
   'exchange_source',q.exchange_source,'exchange_rate',q.exchange_rate,'exchange_updated_at',q.exchange_updated_at,
   'routes',(select coalesce(jsonb_agg(jsonb_build_object('route_id',l.route_id,'ordinal',l.ordinal,'delivery_count',l.delivery_count,
       'delivery_cup_cents',l.delivery_cup_cents,'helper_gross_cup_cents',l.helper_gross_cup_cents,'gross_cup_cents',l.gross_cup_cents)
       ||case when p_internal then jsonb_build_object('commission_cup_cents',l.commission_cup_cents,'driver_net_cup_cents',l.driver_net_cup_cents)
         else '{}'::jsonb end order by l.ordinal),'[]'::jsonb)
     from app_private.tuktuk_company_quote_route_lines l where l.quote_id=q.id))
 || case when p_internal then jsonb_build_object('commission_bps',q.commission_bps,'commission_cup_cents',q.commission_cup_cents,'driver_net_cup_cents',q.driver_net_cup_cents,'net_cup_cents',q.cup_cents-q.commission_cup_cents)
    else '{}'::jsonb end
$$;
create function app_private.tuktuk_company_quote_order(p_company uuid,p_order uuid,p_request_key uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype; q app_private.tuktuk_company_order_quotes%rowtype;
 v app_private.tuktuk_company_contract_versions%rowtype; n integer; nr integer; fx numeric; fx_at timestamptz; cup bigint; delivery_gross bigint; helper_gross bigint; comm bigint;
begin
 c:=app_private.tuktuk_company_order_lock(p_company);
 if p_request_key is null then raise exception 'INVALID_QUOTE_KEY' using errcode='22023'; end if;
 perform 1 from public.tuktuk_company_orders where id=p_order and company_id=c.id and project_id=c.project_id;
 if not found then raise exception 'ORDER_FORBIDDEN' using errcode='42501'; end if;
 select * into q from app_private.tuktuk_company_order_quotes where order_id=p_order and request_key=p_request_key;
 if found then return app_private.tuktuk_company_order_quote_json(q,false); end if;
 if exists(select 1 from app_private.tuktuk_company_quote_acceptances where order_id=p_order) then raise exception 'ORDER_ALREADY_ACCEPTED' using errcode='55000'; end if;
 select count(*)::integer into n from public.tuktuk_company_parcels where order_id=p_order;
 select count(*)::integer into nr from public.tuktuk_company_routes where order_id=p_order;
 if n not between 1 and 500 or nr not between 1 and n
   or (select count(*) from public.tuktuk_company_route_stops where order_id=p_order)<>n
   or exists(select 1 from public.tuktuk_company_routes r where r.order_id=p_order and not exists(select 1 from public.tuktuk_company_route_stops s where s.route_id=r.id)) then
   raise exception 'INVALID_PERSISTED_PLAN' using errcode='22023';
 end if;
 select * into strict v from app_private.tuktuk_company_contract_versions where company_id=c.id and version=c.current_version;
 select rate,updated_at into strict fx,fx_at from app_private.tuktuk_company_order_rate(c.project_id);
 delivery_gross:=round(v.usd_cents_per_delivery*fx)::bigint*n;
 helper_gross:=v.helper_cup_cents*nr;
 cup:=delivery_gross+helper_gross;
 comm:=round(cup::numeric*v.commission_bps/10000)::bigint;
 insert into app_private.tuktuk_company_order_quotes(company_id,project_id,order_id,request_key,created_by,
   company_name,contract_version,usd_cents_per_delivery,delivery_count,route_count,exchange_source,exchange_rate,exchange_updated_at,
   usd_cents,delivery_cup_cents,helper_cup_cents_per_route,helper_gross_cup_cents,cup_cents,commission_bps,commission_cup_cents,driver_net_cup_cents)
 values(c.id,c.project_id,p_order,p_request_key,app_private.tuktuk_company_actor(),v.company_name,v.version,v.usd_cents_per_delivery,n,nr,
   'elTOQUE',fx,fx_at,v.usd_cents_per_delivery::bigint*n,delivery_gross,v.helper_cup_cents,helper_gross,cup,v.commission_bps,comm,cup-comm) returning * into q;
 -- Cumulative commission rounding assigns residue by stable route ordinal:
 -- the sum of line commissions exactly equals the once-rounded order commission, even at fractional cents.
 insert into app_private.tuktuk_company_quote_route_lines(company_id,project_id,order_id,quote_id,route_id,ordinal,
   delivery_count,delivery_cup_cents,helper_gross_cup_cents,gross_cup_cents,commission_cup_cents,driver_net_cup_cents)
 with amounts as (
   select r.id as route_id,r.ordinal,count(*)::integer as deliveries,
     round(v.usd_cents_per_delivery*fx)::bigint*count(*) as delivery_amount,
     v.helper_cup_cents as helper_amount,
     round(v.usd_cents_per_delivery*fx)::bigint*count(*)+v.helper_cup_cents as gross_amount
   from public.tuktuk_company_routes r join public.tuktuk_company_route_stops s on s.route_id=r.id
   where r.order_id=p_order group by r.id,r.ordinal
 ), cumulative as (
   select *,sum(gross_amount) over(order by ordinal rows unbounded preceding) as running_gross from amounts
 ), allocation as (
   select *, (round(running_gross*v.commission_bps/10000)-round((running_gross-gross_amount)*v.commission_bps/10000))::bigint as fee
   from cumulative
 )
 select c.id,c.project_id,p_order,q.id,route_id,ordinal,deliveries,delivery_amount,helper_amount,gross_amount,fee,gross_amount-fee from allocation;
 if not exists(select 1 from app_private.tuktuk_company_quote_route_lines where quote_id=q.id group by quote_id
     having count(*)=nr and sum(delivery_count)=n and sum(delivery_cup_cents)=q.delivery_cup_cents and sum(helper_gross_cup_cents)=q.helper_gross_cup_cents
       and sum(gross_cup_cents)=q.cup_cents and sum(commission_cup_cents)=q.commission_cup_cents and sum(driver_net_cup_cents)=q.driver_net_cup_cents) then
   raise exception 'QUOTE_ROUTE_ALLOCATION_MISMATCH' using errcode='22023';
 end if;
 return app_private.tuktuk_company_order_quote_json(q,false);
end $$;

create function app_private.tuktuk_company_accept_quote(p_company uuid,p_order uuid,p_quote uuid,p_request_key uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype; q app_private.tuktuk_company_order_quotes%rowtype;
 a app_private.tuktuk_company_quote_acceptances%rowtype; fx numeric; fx_at timestamptz;
begin
 c:=app_private.tuktuk_company_order_lock(p_company);
 if p_request_key is null then raise exception 'INVALID_ACCEPTANCE_KEY' using errcode='22023'; end if;
 select * into q from app_private.tuktuk_company_order_quotes
   where id=p_quote and order_id=p_order and company_id=c.id and project_id=c.project_id;
 if not found then raise exception 'QUOTE_FORBIDDEN' using errcode='42501'; end if;
 select * into a from app_private.tuktuk_company_quote_acceptances where company_id=c.id and request_key=p_request_key;
 if found then
   if a.order_id<>p_order or a.quote_id<>p_quote then raise exception 'IDEMPOTENCY_CONFLICT' using errcode='22023'; end if;
   return app_private.tuktuk_company_order_quote_json(q,false)||jsonb_build_object('accepted_at',a.accepted_at);
 end if;
 if exists(select 1 from app_private.tuktuk_company_quote_acceptances where order_id=p_order) then
   raise exception 'ORDER_ALREADY_ACCEPTED' using errcode='55000';
 end if;
 select rate,updated_at into strict fx,fx_at from app_private.tuktuk_company_order_rate(c.project_id);
 -- No silent repricing: acceptance requires the exact quote still match current contract and observed rate event.
 if q.contract_version<>c.current_version or q.exchange_rate is distinct from fx or q.exchange_updated_at is distinct from fx_at then
   raise exception 'QUOTE_STALE_REQUOTE_REQUIRED' using errcode='22023';
 end if;
 insert into app_private.tuktuk_company_quote_acceptances(order_id,company_id,project_id,quote_id,request_key,accepted_by)
 values(p_order,c.id,c.project_id,p_quote,p_request_key,app_private.tuktuk_company_actor()) returning * into a;
 return app_private.tuktuk_company_order_quote_json(q,false)||jsonb_build_object('accepted_at',a.accepted_at);
end $$;

create function app_private.tuktuk_company_order_quote_history(p_company uuid,p_order uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype; manager boolean;
begin
 select * into c from public.tuktuk_company_accounts where id=p_company and active;
 if not found then raise exception 'COMPANY_FORBIDDEN' using errcode='42501'; end if;
 manager:=app_private.tuktuk_company_manager(c.project_id);
 if not manager and not app_private.tuktuk_company_member(c.id,c.project_id) then raise exception 'COMPANY_FORBIDDEN' using errcode='42501'; end if;
 if not exists(select 1 from public.tuktuk_company_orders where id=p_order and company_id=c.id and project_id=c.project_id) then
   raise exception 'ORDER_FORBIDDEN' using errcode='42501';
 end if;
 return (select coalesce(jsonb_agg(app_private.tuktuk_company_order_quote_json(q,manager)||
   jsonb_build_object('accepted_at',a.accepted_at) order by q.created_at,q.id),'[]'::jsonb)
   from app_private.tuktuk_company_order_quotes q
   left join app_private.tuktuk_company_quote_acceptances a on a.quote_id=q.id
   where q.order_id=p_order and q.company_id=c.id and q.project_id=c.project_id);
end $$;

-- Explicit invoker wrappers. Private implementations guard actor+tenant; helpers cannot be invoked by authenticated.
create function public.tuktuk_company_create_order(p_company uuid,p_request_key uuid,p_deliveries jsonb,p_routes jsonb) returns uuid
language sql security invoker set search_path='' as $$select app_private.tuktuk_company_create_order($1,$2,$3,$4)$$;
create function public.tuktuk_company_quote_order(p_company uuid,p_order uuid,p_request_key uuid) returns jsonb
language sql security invoker set search_path='' as $$select app_private.tuktuk_company_quote_order($1,$2,$3)$$;
create function public.tuktuk_company_accept_quote(p_company uuid,p_order uuid,p_quote uuid,p_request_key uuid) returns jsonb
language sql security invoker set search_path='' as $$select app_private.tuktuk_company_accept_quote($1,$2,$3,$4)$$;
create function public.tuktuk_company_order_quote_history(p_company uuid,p_order uuid) returns jsonb
language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_order_quote_history($1,$2)$$;
do $$
declare f record;
begin
 for f in select p.oid::regprocedure as signature,p.proname from pg_proc p join pg_namespace n on n.oid=p.pronamespace
 where n.nspname in ('public','app_private') and p.proname in ('tuktuk_company_create_order','tuktuk_company_quote_order',
 'tuktuk_company_accept_quote','tuktuk_company_order_quote_history','tuktuk_company_order_lock','tuktuk_company_order_rate',
 'tuktuk_company_order_quote_json','tuktuk_company_immutable_order_row')
 loop
   execute format('revoke all on function %s from public,anon,authenticated,service_role',f.signature);
   if f.proname in ('tuktuk_company_create_order','tuktuk_company_quote_order','tuktuk_company_accept_quote','tuktuk_company_order_quote_history') then
     execute format('grant execute on function %s to authenticated',f.signature);
   end if;
 end loop;
end $$;
commit;
),
 alternate_phone text check(alternate_phone is null or alternate_phone ~ '^[+]?[0-9]{8,15}
 reference text not null check(length(btrim(reference)) between 1 and 300),
 unique(order_id,parcel_key), unique(company_id,project_id,order_id,id),
 foreign key(company_id,project_id,order_id) references public.tuktuk_company_orders(company_id,project_id,id)
);
create table public.tuktuk_company_routes (
 id uuid primary key default gen_random_uuid(),
 company_id uuid not null, project_id uuid not null, order_id uuid not null,
 ordinal integer not null check(ordinal between 1 and 500),
 vehicle_type text not null check(vehicle_type in ('triciclo','moto','furgoneta','camion')),
 unique(order_id,ordinal), unique(company_id,project_id,order_id,id),
 foreign key(company_id,project_id,order_id) references public.tuktuk_company_orders(company_id,project_id,id)
);
create table public.tuktuk_company_route_stops (
 company_id uuid not null, project_id uuid not null, order_id uuid not null,
 route_id uuid not null, parcel_id uuid not null,
 ordinal integer not null check(ordinal between 1 and 500),
 primary key(route_id,ordinal), unique(order_id,parcel_id),
 foreign key(company_id,project_id,order_id,route_id) references public.tuktuk_company_routes(company_id,project_id,order_id,id),
 foreign key(company_id,project_id,order_id,parcel_id) references public.tuktuk_company_parcels(company_id,project_id,order_id,id)
);

-- Quote history is append-only. An acceptance refers to a specific immutable quote; it cannot be redirected.
-- Company-specific helper gross is charged per persisted route. Existing companies default to zero.
-- Commission rounds once on total gross; the entire net belongs to the driver.
-- Helper gross is merely support charged per route, never a separate helper payment or settlement.
create table app_private.tuktuk_company_order_quotes (
 id uuid primary key default gen_random_uuid(),
 company_id uuid not null, project_id uuid not null, order_id uuid not null,
 request_key uuid not null, created_by uuid not null, created_at timestamptz not null default now(),
 company_name text not null, contract_version integer not null check(contract_version>0),
 usd_cents_per_delivery integer not null check(usd_cents_per_delivery between 1 and 1000000),
 delivery_count integer not null check(delivery_count between 1 and 500),
 route_count integer not null check(route_count between 1 and delivery_count),
 exchange_source text not null check(exchange_source='elTOQUE'),
 exchange_rate numeric not null check(exchange_rate>0 and exchange_rate<=100000),
 exchange_updated_at timestamptz not null,
 usd_cents bigint not null check(usd_cents=usd_cents_per_delivery::bigint*delivery_count),
 delivery_cup_cents bigint not null check(delivery_cup_cents=round(usd_cents_per_delivery*exchange_rate)::bigint*delivery_count),
 helper_cup_cents_per_route bigint not null check(helper_cup_cents_per_route between 0 and 100000000),
 helper_gross_cup_cents bigint not null check(helper_gross_cup_cents=helper_cup_cents_per_route*route_count),
 cup_cents bigint not null check(cup_cents=delivery_cup_cents+helper_gross_cup_cents),
 commission_bps integer not null check(commission_bps between 0 and 10000),
 commission_cup_cents bigint not null check(commission_cup_cents=round(cup_cents::numeric*commission_bps/10000)::bigint),
 driver_net_cup_cents bigint not null check(driver_net_cup_cents=cup_cents-commission_cup_cents),
 unique(order_id,request_key), unique(company_id,project_id,order_id,id),
 foreign key(company_id,project_id,order_id) references public.tuktuk_company_orders(company_id,project_id,id),
 foreign key(company_id,contract_version) references app_private.tuktuk_company_contract_versions(company_id,version)
);
-- Immutable route accounting lines; future assigned-driver ticket can read only its CUP-only line.
create table app_private.tuktuk_company_quote_route_lines (
 company_id uuid not null, project_id uuid not null, order_id uuid not null,
 quote_id uuid not null, route_id uuid not null, ordinal integer not null check(ordinal between 1 and 500),
 delivery_count integer not null check(delivery_count between 1 and 500),
 delivery_cup_cents bigint not null check(delivery_cup_cents>=0),
 helper_gross_cup_cents bigint not null check(helper_gross_cup_cents>=0),
 gross_cup_cents bigint not null check(gross_cup_cents=delivery_cup_cents+helper_gross_cup_cents),
 commission_cup_cents bigint not null check(commission_cup_cents between 0 and gross_cup_cents),
 driver_net_cup_cents bigint not null check(driver_net_cup_cents=gross_cup_cents-commission_cup_cents),
 primary key(quote_id,route_id), unique(quote_id,ordinal),
 foreign key(company_id,project_id,order_id,quote_id) references app_private.tuktuk_company_order_quotes(company_id,project_id,order_id,id),
 foreign key(company_id,project_id,order_id,route_id) references public.tuktuk_company_routes(company_id,project_id,order_id,id)
);
create table app_private.tuktuk_company_quote_acceptances (
 order_id uuid primary key,
 company_id uuid not null, project_id uuid not null, quote_id uuid not null unique,
 request_key uuid not null, accepted_by uuid not null, accepted_at timestamptz not null default now(),
 unique(company_id,request_key),
 foreign key(company_id,project_id,order_id,quote_id)
   references app_private.tuktuk_company_order_quotes(company_id,project_id,order_id,id)
);
create index tuktuk_company_orders_company_idx on public.tuktuk_company_orders(company_id,created_at desc);
create index tuktuk_company_parcels_member_idx on public.tuktuk_company_parcels(company_id,order_id);
create index tuktuk_company_routes_member_idx on public.tuktuk_company_routes(company_id,order_id);
create index tuktuk_company_stops_member_idx on public.tuktuk_company_route_stops(company_id,order_id);
create index tuktuk_company_quotes_member_idx on app_private.tuktuk_company_order_quotes(company_id,order_id,created_at desc);

alter table public.tuktuk_company_orders enable row level security;
alter table public.tuktuk_company_parcels enable row level security;
alter table public.tuktuk_company_routes enable row level security;
alter table public.tuktuk_company_route_stops enable row level security;
alter table app_private.tuktuk_company_order_requests enable row level security;
alter table app_private.tuktuk_company_order_quotes enable row level security;
alter table app_private.tuktuk_company_quote_route_lines enable row level security;
alter table app_private.tuktuk_company_quote_acceptances enable row level security;
revoke all on public.tuktuk_company_orders,public.tuktuk_company_parcels,public.tuktuk_company_routes,
 public.tuktuk_company_route_stops,app_private.tuktuk_company_order_requests,app_private.tuktuk_company_order_quotes,app_private.tuktuk_company_quote_route_lines,
 app_private.tuktuk_company_quote_acceptances from public,anon,authenticated,service_role;
grant select on public.tuktuk_company_orders,public.tuktuk_company_parcels,public.tuktuk_company_routes,
 public.tuktuk_company_route_stops to authenticated;
-- Only the explicit empresa membership grants parcel/contact visibility. Commercial manager does not automatically see PII.
create policy tuktuk_company_orders_read on public.tuktuk_company_orders for select to authenticated
 using(app_private.tuktuk_company_member(company_id,project_id));
create policy tuktuk_company_parcels_read on public.tuktuk_company_parcels for select to authenticated
 using(app_private.tuktuk_company_member(company_id,project_id));
create policy tuktuk_company_routes_read on public.tuktuk_company_routes for select to authenticated
 using(app_private.tuktuk_company_member(company_id,project_id));
create policy tuktuk_company_route_stops_read on public.tuktuk_company_route_stops for select to authenticated
 using(app_private.tuktuk_company_member(company_id,project_id));

create function app_private.tuktuk_company_immutable_order_row() returns trigger
language plpgsql security invoker set search_path='' as $$
begin raise exception 'ORDER_HISTORY_IMMUTABLE' using errcode='55000'; end $$;
-- No UPDATE/DELETE after submission. An explicit, future revision protocol is required for editing drafts.
create trigger tuktuk_orders_immutable before update or delete on public.tuktuk_company_orders
 for each row execute function app_private.tuktuk_company_immutable_order_row();
create trigger tuktuk_parcels_immutable before update or delete on public.tuktuk_company_parcels
 for each row execute function app_private.tuktuk_company_immutable_order_row();
create trigger tuktuk_routes_immutable before update or delete on public.tuktuk_company_routes
 for each row execute function app_private.tuktuk_company_immutable_order_row();
create trigger tuktuk_stops_immutable before update or delete on public.tuktuk_company_route_stops
 for each row execute function app_private.tuktuk_company_immutable_order_row();
create trigger tuktuk_quote_immutable before update or delete on app_private.tuktuk_company_order_quotes
 for each row execute function app_private.tuktuk_company_immutable_order_row();
create trigger tuktuk_quote_route_lines_immutable before update or delete on app_private.tuktuk_company_quote_route_lines
 for each row execute function app_private.tuktuk_company_immutable_order_row();
create trigger tuktuk_acceptance_immutable before update or delete on app_private.tuktuk_company_quote_acceptances
 for each row execute function app_private.tuktuk_company_immutable_order_row();
create trigger tuktuk_order_requests_immutable before update or delete on app_private.tuktuk_company_order_requests
 for each row execute function app_private.tuktuk_company_immutable_order_row();

-- Helper is private and only callable inside the guarded transaction entry points.
-- Lock company first (same order as contract changes and membership revocations).
create function app_private.tuktuk_company_order_lock(p_company uuid) returns public.tuktuk_company_accounts
language plpgsql security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype;
begin
 select * into c from public.tuktuk_company_accounts
   where id=p_company and active and app_private.tuktuk_company_member(id,project_id) for update;
 if not found or not app_private.tuktuk_company_member(c.id,c.project_id) then
   raise exception 'COMPANY_FORBIDDEN' using errcode='42501';
 end if;
 return c;
end $$;

-- Client supplies addresses and planned membership of routes, never a price, delivery count, fee or commission.
-- Strict key validation rejects unknown financial fields, inconsistent plans and repeated assignments atomically.
create function app_private.tuktuk_company_create_order(p_company uuid,p_request_key uuid,p_deliveries jsonb,p_routes jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype;
 o uuid; digest bytea; previous_digest bytea; d jsonb; r jsonb; k jsonb;
 parcel uuid; rid uuid; route_no integer:=0; stop_no integer; phone_norm text; key_text text;
begin
 c:=app_private.tuktuk_company_order_lock(p_company);
 if p_request_key is null or jsonb_typeof(p_deliveries) is distinct from 'array' or jsonb_typeof(p_routes) is distinct from 'array'
   or pg_column_size(p_deliveries)>1000000 or pg_column_size(p_routes)>1000000 then
   raise exception 'INVALID_ORDER' using errcode='22023';
 end if;
 if jsonb_array_length(p_deliveries) not between 1 and 500
   or jsonb_array_length(p_routes) not between 1 and jsonb_array_length(p_deliveries) then
   raise exception 'INVALID_ORDER_SIZE' using errcode='22023';
 end if;
 digest:=sha256(convert_to(jsonb_build_array(p_deliveries,p_routes)::text,'UTF8'));
 select id into o from public.tuktuk_company_orders where company_id=c.id and request_key=p_request_key;
 if found then
   select payload_digest into strict previous_digest from app_private.tuktuk_company_order_requests where order_id=o;
   if previous_digest is distinct from digest then raise exception 'IDEMPOTENCY_CONFLICT' using errcode='22023'; end if;
   return o;
 end if;
 insert into public.tuktuk_company_orders(company_id,project_id,request_key,created_by)
 values(c.id,c.project_id,p_request_key,app_private.tuktuk_company_actor()) returning id into o;
 insert into app_private.tuktuk_company_order_requests values(o,digest);
 for d in select value from jsonb_array_elements(p_deliveries) loop
   if jsonb_typeof(d) is distinct from 'object' then raise exception 'INVALID_PARCEL_CONTACT' using errcode='22023'; end if;
   if d-array['parcel_key','address','phone','reference']::text[] <> '{}'::jsonb
     or jsonb_typeof(d->'parcel_key') is distinct from 'string'
     or jsonb_typeof(d->'address') is distinct from 'string'
     or jsonb_typeof(d->'phone') is distinct from 'string'
     or jsonb_typeof(d->'reference') is distinct from 'string'
     or length(btrim(d->>'parcel_key')) not between 1 and 80
     or d->>'parcel_key' <> btrim(d->>'parcel_key')
     or length(btrim(d->>'address')) not between 1 and 300
     or length(btrim(d->>'reference')) not between 1 and 300
     or length(d->>'phone')>40 then raise exception 'INVALID_PARCEL_CONTACT' using errcode='22023'; end if;
   phone_norm:=regexp_replace(btrim(d->>'phone'),'[[:space:]().-]','','g');
   if phone_norm !~ '^[+]?[0-9]{8,15}$' then raise exception 'INVALID_PARCEL_PHONE' using errcode='22023'; end if;
   insert into public.tuktuk_company_parcels(company_id,project_id,order_id,parcel_key,address,phone,reference)
    values(c.id,c.project_id,o,d->>'parcel_key',btrim(d->>'address'),phone_norm,btrim(d->>'reference'));
 end loop;
 for r in select value from jsonb_array_elements(p_routes) loop
   if jsonb_typeof(r) is distinct from 'object' then raise exception 'INVALID_ROUTE' using errcode='22023'; end if;
   if r-array['vehicle_type','parcel_keys']::text[] <> '{}'::jsonb
     or jsonb_typeof(r->'vehicle_type') is distinct from 'string'
     or coalesce(r->>'vehicle_type','') not in ('triciclo','moto','furgoneta','camion')
     or jsonb_typeof(r->'parcel_keys') is distinct from 'array' then raise exception 'INVALID_ROUTE' using errcode='22023'; end if;
   if jsonb_array_length(r->'parcel_keys') not between 1 and 500 then raise exception 'EMPTY_OR_OVERSIZED_ROUTE' using errcode='22023'; end if;
   route_no:=route_no+1; stop_no:=0;
   insert into public.tuktuk_company_routes(company_id,project_id,order_id,ordinal,vehicle_type)
   values(c.id,c.project_id,o,route_no,r->>'vehicle_type') returning id into rid;
   for k in select value from jsonb_array_elements(r->'parcel_keys') loop
     if jsonb_typeof(k) is distinct from 'string' then raise exception 'INVALID_ROUTE_PARCEL' using errcode='22023'; end if;
     key_text:=k#>>'{}';
     select id into parcel from public.tuktuk_company_parcels where company_id=c.id and project_id=c.project_id and order_id=o and parcel_key=key_text;
     if not found then raise exception 'UNKNOWN_ORDER_PARCEL' using errcode='22023'; end if;
     stop_no:=stop_no+1;
     insert into public.tuktuk_company_route_stops values(c.id,c.project_id,o,rid,parcel,stop_no);
   end loop;
 end loop;
 if (select count(*) from public.tuktuk_company_route_stops where order_id=o) <>
    (select count(*) from public.tuktuk_company_parcels where order_id=o) then
   raise exception 'UNASSIGNED_PARCELS' using errcode='22023';
 end if;
 return o;
end $$;

-- Read only the same trusted, automatic, current-Havana-date elTOQUE integration as the prototype.
-- Lock the settings row during quote/accept so a concurrent refresh cannot change an accepted snapshot.
create function app_private.tuktuk_company_order_rate(p_project uuid) returns table(rate numeric,updated_at timestamptz)
language plpgsql security definer set search_path='' as $$
begin
 return query select s.current_rate::numeric,s.rate_updated_at
 from public.project_exchange_settings s
 where s.project_id=p_project and s.base_currency='USD' and s.charge_currency='CUP' and s.auto_currency='USD'
   and s.auto_sync_enabled and s.rate_mode='automatic' and s.rate_source='elTOQUE' and s.last_auto_sync_status='ok'
   and s.current_rate>0 and s.current_rate<=100000
   and timezone('America/Havana',s.rate_updated_at)::date=timezone('America/Havana',now())::date
   and s.rate_updated_at<=now() for share;
 if not found then raise exception 'ELTOQUE_RATE_UNAVAILABLE' using errcode='22023'; end if;
end $$;

-- Public company quote deliberately excludes commission/driver net. Internal commercial history only exposes
-- accounting aggregates, never parcel/contact rows or recipient evidence.
create function app_private.tuktuk_company_order_quote_json(q app_private.tuktuk_company_order_quotes, p_internal boolean)
returns jsonb language sql stable security invoker set search_path='' as $$
 select jsonb_build_object('quote_id',q.id,'order_id',q.order_id,'company_id',q.company_id,'company_name',q.company_name,
   'contract_version',q.contract_version,'created_at',q.created_at,'delivery_count',q.delivery_count,'route_count',q.route_count,
   'usd_cents_per_delivery',q.usd_cents_per_delivery,'usd_cents',q.usd_cents,'cup_cents',q.cup_cents,
   'delivery_cup_cents',q.delivery_cup_cents,'helper_cup_cents_per_route',q.helper_cup_cents_per_route,'helper_gross_cup_cents',q.helper_gross_cup_cents,
   'exchange_source',q.exchange_source,'exchange_rate',q.exchange_rate,'exchange_updated_at',q.exchange_updated_at,
   'routes',(select coalesce(jsonb_agg(jsonb_build_object('route_id',l.route_id,'ordinal',l.ordinal,'delivery_count',l.delivery_count,
       'delivery_cup_cents',l.delivery_cup_cents,'helper_gross_cup_cents',l.helper_gross_cup_cents,'gross_cup_cents',l.gross_cup_cents)
       ||case when p_internal then jsonb_build_object('commission_cup_cents',l.commission_cup_cents,'driver_net_cup_cents',l.driver_net_cup_cents)
         else '{}'::jsonb end order by l.ordinal),'[]'::jsonb)
     from app_private.tuktuk_company_quote_route_lines l where l.quote_id=q.id))
 || case when p_internal then jsonb_build_object('commission_bps',q.commission_bps,'commission_cup_cents',q.commission_cup_cents,'driver_net_cup_cents',q.driver_net_cup_cents,'net_cup_cents',q.cup_cents-q.commission_cup_cents)
    else '{}'::jsonb end
$$;
create function app_private.tuktuk_company_quote_order(p_company uuid,p_order uuid,p_request_key uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype; q app_private.tuktuk_company_order_quotes%rowtype;
 v app_private.tuktuk_company_contract_versions%rowtype; n integer; nr integer; fx numeric; fx_at timestamptz; cup bigint; delivery_gross bigint; helper_gross bigint; comm bigint;
begin
 c:=app_private.tuktuk_company_order_lock(p_company);
 if p_request_key is null then raise exception 'INVALID_QUOTE_KEY' using errcode='22023'; end if;
 perform 1 from public.tuktuk_company_orders where id=p_order and company_id=c.id and project_id=c.project_id;
 if not found then raise exception 'ORDER_FORBIDDEN' using errcode='42501'; end if;
 select * into q from app_private.tuktuk_company_order_quotes where order_id=p_order and request_key=p_request_key;
 if found then return app_private.tuktuk_company_order_quote_json(q,false); end if;
 if exists(select 1 from app_private.tuktuk_company_quote_acceptances where order_id=p_order) then raise exception 'ORDER_ALREADY_ACCEPTED' using errcode='55000'; end if;
 select count(*)::integer into n from public.tuktuk_company_parcels where order_id=p_order;
 select count(*)::integer into nr from public.tuktuk_company_routes where order_id=p_order;
 if n not between 1 and 500 or nr not between 1 and n
   or (select count(*) from public.tuktuk_company_route_stops where order_id=p_order)<>n
   or exists(select 1 from public.tuktuk_company_routes r where r.order_id=p_order and not exists(select 1 from public.tuktuk_company_route_stops s where s.route_id=r.id)) then
   raise exception 'INVALID_PERSISTED_PLAN' using errcode='22023';
 end if;
 select * into strict v from app_private.tuktuk_company_contract_versions where company_id=c.id and version=c.current_version;
 select rate,updated_at into strict fx,fx_at from app_private.tuktuk_company_order_rate(c.project_id);
 delivery_gross:=round(v.usd_cents_per_delivery*fx)::bigint*n;
 helper_gross:=v.helper_cup_cents*nr;
 cup:=delivery_gross+helper_gross;
 comm:=round(cup::numeric*v.commission_bps/10000)::bigint;
 insert into app_private.tuktuk_company_order_quotes(company_id,project_id,order_id,request_key,created_by,
   company_name,contract_version,usd_cents_per_delivery,delivery_count,route_count,exchange_source,exchange_rate,exchange_updated_at,
   usd_cents,delivery_cup_cents,helper_cup_cents_per_route,helper_gross_cup_cents,cup_cents,commission_bps,commission_cup_cents,driver_net_cup_cents)
 values(c.id,c.project_id,p_order,p_request_key,app_private.tuktuk_company_actor(),v.company_name,v.version,v.usd_cents_per_delivery,n,nr,
   'elTOQUE',fx,fx_at,v.usd_cents_per_delivery::bigint*n,delivery_gross,v.helper_cup_cents,helper_gross,cup,v.commission_bps,comm,cup-comm) returning * into q;
 -- Cumulative commission rounding assigns residue by stable route ordinal:
 -- the sum of line commissions exactly equals the once-rounded order commission, even at fractional cents.
 insert into app_private.tuktuk_company_quote_route_lines(company_id,project_id,order_id,quote_id,route_id,ordinal,
   delivery_count,delivery_cup_cents,helper_gross_cup_cents,gross_cup_cents,commission_cup_cents,driver_net_cup_cents)
 with amounts as (
   select r.id as route_id,r.ordinal,count(*)::integer as deliveries,
     round(v.usd_cents_per_delivery*fx)::bigint*count(*) as delivery_amount,
     v.helper_cup_cents as helper_amount,
     round(v.usd_cents_per_delivery*fx)::bigint*count(*)+v.helper_cup_cents as gross_amount
   from public.tuktuk_company_routes r join public.tuktuk_company_route_stops s on s.route_id=r.id
   where r.order_id=p_order group by r.id,r.ordinal
 ), cumulative as (
   select *,sum(gross_amount) over(order by ordinal rows unbounded preceding) as running_gross from amounts
 ), allocation as (
   select *, (round(running_gross*v.commission_bps/10000)-round((running_gross-gross_amount)*v.commission_bps/10000))::bigint as fee
   from cumulative
 )
 select c.id,c.project_id,p_order,q.id,route_id,ordinal,deliveries,delivery_amount,helper_amount,gross_amount,fee,gross_amount-fee from allocation;
 if not exists(select 1 from app_private.tuktuk_company_quote_route_lines where quote_id=q.id group by quote_id
     having count(*)=nr and sum(delivery_count)=n and sum(delivery_cup_cents)=q.delivery_cup_cents and sum(helper_gross_cup_cents)=q.helper_gross_cup_cents
       and sum(gross_cup_cents)=q.cup_cents and sum(commission_cup_cents)=q.commission_cup_cents and sum(driver_net_cup_cents)=q.driver_net_cup_cents) then
   raise exception 'QUOTE_ROUTE_ALLOCATION_MISMATCH' using errcode='22023';
 end if;
 return app_private.tuktuk_company_order_quote_json(q,false);
end $$;

create function app_private.tuktuk_company_accept_quote(p_company uuid,p_order uuid,p_quote uuid,p_request_key uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype; q app_private.tuktuk_company_order_quotes%rowtype;
 a app_private.tuktuk_company_quote_acceptances%rowtype; fx numeric; fx_at timestamptz;
begin
 c:=app_private.tuktuk_company_order_lock(p_company);
 if p_request_key is null then raise exception 'INVALID_ACCEPTANCE_KEY' using errcode='22023'; end if;
 select * into q from app_private.tuktuk_company_order_quotes
   where id=p_quote and order_id=p_order and company_id=c.id and project_id=c.project_id;
 if not found then raise exception 'QUOTE_FORBIDDEN' using errcode='42501'; end if;
 select * into a from app_private.tuktuk_company_quote_acceptances where company_id=c.id and request_key=p_request_key;
 if found then
   if a.order_id<>p_order or a.quote_id<>p_quote then raise exception 'IDEMPOTENCY_CONFLICT' using errcode='22023'; end if;
   return app_private.tuktuk_company_order_quote_json(q,false)||jsonb_build_object('accepted_at',a.accepted_at);
 end if;
 if exists(select 1 from app_private.tuktuk_company_quote_acceptances where order_id=p_order) then
   raise exception 'ORDER_ALREADY_ACCEPTED' using errcode='55000';
 end if;
 select rate,updated_at into strict fx,fx_at from app_private.tuktuk_company_order_rate(c.project_id);
 -- No silent repricing: acceptance requires the exact quote still match current contract and observed rate event.
 if q.contract_version<>c.current_version or q.exchange_rate is distinct from fx or q.exchange_updated_at is distinct from fx_at then
   raise exception 'QUOTE_STALE_REQUOTE_REQUIRED' using errcode='22023';
 end if;
 insert into app_private.tuktuk_company_quote_acceptances(order_id,company_id,project_id,quote_id,request_key,accepted_by)
 values(p_order,c.id,c.project_id,p_quote,p_request_key,app_private.tuktuk_company_actor()) returning * into a;
 return app_private.tuktuk_company_order_quote_json(q,false)||jsonb_build_object('accepted_at',a.accepted_at);
end $$;

create function app_private.tuktuk_company_order_quote_history(p_company uuid,p_order uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype; manager boolean;
begin
 select * into c from public.tuktuk_company_accounts where id=p_company and active;
 if not found then raise exception 'COMPANY_FORBIDDEN' using errcode='42501'; end if;
 manager:=app_private.tuktuk_company_manager(c.project_id);
 if not manager and not app_private.tuktuk_company_member(c.id,c.project_id) then raise exception 'COMPANY_FORBIDDEN' using errcode='42501'; end if;
 if not exists(select 1 from public.tuktuk_company_orders where id=p_order and company_id=c.id and project_id=c.project_id) then
   raise exception 'ORDER_FORBIDDEN' using errcode='42501';
 end if;
 return (select coalesce(jsonb_agg(app_private.tuktuk_company_order_quote_json(q,manager)||
   jsonb_build_object('accepted_at',a.accepted_at) order by q.created_at,q.id),'[]'::jsonb)
   from app_private.tuktuk_company_order_quotes q
   left join app_private.tuktuk_company_quote_acceptances a on a.quote_id=q.id
   where q.order_id=p_order and q.company_id=c.id and q.project_id=c.project_id);
end $$;

-- Explicit invoker wrappers. Private implementations guard actor+tenant; helpers cannot be invoked by authenticated.
create function public.tuktuk_company_create_order(p_company uuid,p_request_key uuid,p_deliveries jsonb,p_routes jsonb) returns uuid
language sql security invoker set search_path='' as $$select app_private.tuktuk_company_create_order($1,$2,$3,$4)$$;
create function public.tuktuk_company_quote_order(p_company uuid,p_order uuid,p_request_key uuid) returns jsonb
language sql security invoker set search_path='' as $$select app_private.tuktuk_company_quote_order($1,$2,$3)$$;
create function public.tuktuk_company_accept_quote(p_company uuid,p_order uuid,p_quote uuid,p_request_key uuid) returns jsonb
language sql security invoker set search_path='' as $$select app_private.tuktuk_company_accept_quote($1,$2,$3,$4)$$;
create function public.tuktuk_company_order_quote_history(p_company uuid,p_order uuid) returns jsonb
language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_order_quote_history($1,$2)$$;
do $$
declare f record;
begin
 for f in select p.oid::regprocedure as signature,p.proname from pg_proc p join pg_namespace n on n.oid=p.pronamespace
 where n.nspname in ('public','app_private') and p.proname in ('tuktuk_company_create_order','tuktuk_company_quote_order',
 'tuktuk_company_accept_quote','tuktuk_company_order_quote_history','tuktuk_company_order_lock','tuktuk_company_order_rate',
 'tuktuk_company_order_quote_json','tuktuk_company_immutable_order_row')
 loop
   execute format('revoke all on function %s from public,anon,authenticated,service_role',f.signature);
   if f.proname in ('tuktuk_company_create_order','tuktuk_company_quote_order','tuktuk_company_accept_quote','tuktuk_company_order_quote_history') then
     execute format('grant execute on function %s to authenticated',f.signature);
   end if;
 end loop;
end $$;
commit;
),
 reference text not null check(length(btrim(reference)) between 1 and 300),
 unique(order_id,parcel_key), unique(company_id,project_id,order_id,id),
 foreign key(company_id,project_id,order_id) references public.tuktuk_company_orders(company_id,project_id,id)
);
create table public.tuktuk_company_routes (
 id uuid primary key default gen_random_uuid(),
 company_id uuid not null, project_id uuid not null, order_id uuid not null,
 ordinal integer not null check(ordinal between 1 and 500),
 vehicle_type text not null check(vehicle_type in ('triciclo','moto','furgoneta','camion')),
 unique(order_id,ordinal), unique(company_id,project_id,order_id,id),
 foreign key(company_id,project_id,order_id) references public.tuktuk_company_orders(company_id,project_id,id)
);
create table public.tuktuk_company_route_stops (
 company_id uuid not null, project_id uuid not null, order_id uuid not null,
 route_id uuid not null, parcel_id uuid not null,
 ordinal integer not null check(ordinal between 1 and 500),
 primary key(route_id,ordinal), unique(order_id,parcel_id),
 foreign key(company_id,project_id,order_id,route_id) references public.tuktuk_company_routes(company_id,project_id,order_id,id),
 foreign key(company_id,project_id,order_id,parcel_id) references public.tuktuk_company_parcels(company_id,project_id,order_id,id)
);

-- Quote history is append-only. An acceptance refers to a specific immutable quote; it cannot be redirected.
-- Company-specific helper gross is charged per persisted route. Existing companies default to zero.
-- Commission rounds once on total gross; the entire net belongs to the driver.
-- Helper gross is merely support charged per route, never a separate helper payment or settlement.
create table app_private.tuktuk_company_order_quotes (
 id uuid primary key default gen_random_uuid(),
 company_id uuid not null, project_id uuid not null, order_id uuid not null,
 request_key uuid not null, created_by uuid not null, created_at timestamptz not null default now(),
 company_name text not null, contract_version integer not null check(contract_version>0),
 usd_cents_per_delivery integer not null check(usd_cents_per_delivery between 1 and 1000000),
 delivery_count integer not null check(delivery_count between 1 and 500),
 route_count integer not null check(route_count between 1 and delivery_count),
 exchange_source text not null check(exchange_source='elTOQUE'),
 exchange_rate numeric not null check(exchange_rate>0 and exchange_rate<=100000),
 exchange_updated_at timestamptz not null,
 usd_cents bigint not null check(usd_cents=usd_cents_per_delivery::bigint*delivery_count),
 delivery_cup_cents bigint not null check(delivery_cup_cents=round(usd_cents_per_delivery*exchange_rate)::bigint*delivery_count),
 helper_cup_cents_per_route bigint not null check(helper_cup_cents_per_route between 0 and 100000000),
 helper_gross_cup_cents bigint not null check(helper_gross_cup_cents=helper_cup_cents_per_route*route_count),
 cup_cents bigint not null check(cup_cents=delivery_cup_cents+helper_gross_cup_cents),
 commission_bps integer not null check(commission_bps between 0 and 10000),
 commission_cup_cents bigint not null check(commission_cup_cents=round(cup_cents::numeric*commission_bps/10000)::bigint),
 driver_net_cup_cents bigint not null check(driver_net_cup_cents=cup_cents-commission_cup_cents),
 unique(order_id,request_key), unique(company_id,project_id,order_id,id),
 foreign key(company_id,project_id,order_id) references public.tuktuk_company_orders(company_id,project_id,id),
 foreign key(company_id,contract_version) references app_private.tuktuk_company_contract_versions(company_id,version)
);
-- Immutable route accounting lines; future assigned-driver ticket can read only its CUP-only line.
create table app_private.tuktuk_company_quote_route_lines (
 company_id uuid not null, project_id uuid not null, order_id uuid not null,
 quote_id uuid not null, route_id uuid not null, ordinal integer not null check(ordinal between 1 and 500),
 delivery_count integer not null check(delivery_count between 1 and 500),
 delivery_cup_cents bigint not null check(delivery_cup_cents>=0),
 helper_gross_cup_cents bigint not null check(helper_gross_cup_cents>=0),
 gross_cup_cents bigint not null check(gross_cup_cents=delivery_cup_cents+helper_gross_cup_cents),
 commission_cup_cents bigint not null check(commission_cup_cents between 0 and gross_cup_cents),
 driver_net_cup_cents bigint not null check(driver_net_cup_cents=gross_cup_cents-commission_cup_cents),
 primary key(quote_id,route_id), unique(quote_id,ordinal),
 foreign key(company_id,project_id,order_id,quote_id) references app_private.tuktuk_company_order_quotes(company_id,project_id,order_id,id),
 foreign key(company_id,project_id,order_id,route_id) references public.tuktuk_company_routes(company_id,project_id,order_id,id)
);
create table app_private.tuktuk_company_quote_acceptances (
 order_id uuid primary key,
 company_id uuid not null, project_id uuid not null, quote_id uuid not null unique,
 request_key uuid not null, accepted_by uuid not null, accepted_at timestamptz not null default now(),
 unique(company_id,request_key),
 foreign key(company_id,project_id,order_id,quote_id)
   references app_private.tuktuk_company_order_quotes(company_id,project_id,order_id,id)
);
create index tuktuk_company_orders_company_idx on public.tuktuk_company_orders(company_id,created_at desc);
create index tuktuk_company_parcels_member_idx on public.tuktuk_company_parcels(company_id,order_id);
create index tuktuk_company_routes_member_idx on public.tuktuk_company_routes(company_id,order_id);
create index tuktuk_company_stops_member_idx on public.tuktuk_company_route_stops(company_id,order_id);
create index tuktuk_company_quotes_member_idx on app_private.tuktuk_company_order_quotes(company_id,order_id,created_at desc);

alter table public.tuktuk_company_orders enable row level security;
alter table public.tuktuk_company_parcels enable row level security;
alter table public.tuktuk_company_routes enable row level security;
alter table public.tuktuk_company_route_stops enable row level security;
alter table app_private.tuktuk_company_order_requests enable row level security;
alter table app_private.tuktuk_company_order_quotes enable row level security;
alter table app_private.tuktuk_company_quote_route_lines enable row level security;
alter table app_private.tuktuk_company_quote_acceptances enable row level security;
revoke all on public.tuktuk_company_orders,public.tuktuk_company_parcels,public.tuktuk_company_routes,
 public.tuktuk_company_route_stops,app_private.tuktuk_company_order_requests,app_private.tuktuk_company_order_quotes,app_private.tuktuk_company_quote_route_lines,
 app_private.tuktuk_company_quote_acceptances from public,anon,authenticated,service_role;
grant select on public.tuktuk_company_orders,public.tuktuk_company_parcels,public.tuktuk_company_routes,
 public.tuktuk_company_route_stops to authenticated;
-- Only the explicit empresa membership grants parcel/contact visibility. Commercial manager does not automatically see PII.
create policy tuktuk_company_orders_read on public.tuktuk_company_orders for select to authenticated
 using(app_private.tuktuk_company_member(company_id,project_id));
create policy tuktuk_company_parcels_read on public.tuktuk_company_parcels for select to authenticated
 using(app_private.tuktuk_company_member(company_id,project_id));
create policy tuktuk_company_routes_read on public.tuktuk_company_routes for select to authenticated
 using(app_private.tuktuk_company_member(company_id,project_id));
create policy tuktuk_company_route_stops_read on public.tuktuk_company_route_stops for select to authenticated
 using(app_private.tuktuk_company_member(company_id,project_id));

create function app_private.tuktuk_company_immutable_order_row() returns trigger
language plpgsql security invoker set search_path='' as $$
begin raise exception 'ORDER_HISTORY_IMMUTABLE' using errcode='55000'; end $$;
-- No UPDATE/DELETE after submission. An explicit, future revision protocol is required for editing drafts.
create trigger tuktuk_orders_immutable before update or delete on public.tuktuk_company_orders
 for each row execute function app_private.tuktuk_company_immutable_order_row();
create trigger tuktuk_parcels_immutable before update or delete on public.tuktuk_company_parcels
 for each row execute function app_private.tuktuk_company_immutable_order_row();
create trigger tuktuk_routes_immutable before update or delete on public.tuktuk_company_routes
 for each row execute function app_private.tuktuk_company_immutable_order_row();
create trigger tuktuk_stops_immutable before update or delete on public.tuktuk_company_route_stops
 for each row execute function app_private.tuktuk_company_immutable_order_row();
create trigger tuktuk_quote_immutable before update or delete on app_private.tuktuk_company_order_quotes
 for each row execute function app_private.tuktuk_company_immutable_order_row();
create trigger tuktuk_quote_route_lines_immutable before update or delete on app_private.tuktuk_company_quote_route_lines
 for each row execute function app_private.tuktuk_company_immutable_order_row();
create trigger tuktuk_acceptance_immutable before update or delete on app_private.tuktuk_company_quote_acceptances
 for each row execute function app_private.tuktuk_company_immutable_order_row();
create trigger tuktuk_order_requests_immutable before update or delete on app_private.tuktuk_company_order_requests
 for each row execute function app_private.tuktuk_company_immutable_order_row();

-- Helper is private and only callable inside the guarded transaction entry points.
-- Lock company first (same order as contract changes and membership revocations).
create function app_private.tuktuk_company_order_lock(p_company uuid) returns public.tuktuk_company_accounts
language plpgsql security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype;
begin
 select * into c from public.tuktuk_company_accounts
   where id=p_company and active and app_private.tuktuk_company_member(id,project_id) for update;
 if not found or not app_private.tuktuk_company_member(c.id,c.project_id) then
   raise exception 'COMPANY_FORBIDDEN' using errcode='42501';
 end if;
 return c;
end $$;

-- Client supplies addresses and planned membership of routes, never a price, delivery count, fee or commission.
-- Strict key validation rejects unknown financial fields, inconsistent plans and repeated assignments atomically.
create function app_private.tuktuk_company_create_order(p_company uuid,p_request_key uuid,p_deliveries jsonb,p_routes jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype;
 o uuid; digest bytea; previous_digest bytea; d jsonb; r jsonb; k jsonb;
 parcel uuid; rid uuid; route_no integer:=0; stop_no integer; phone_norm text; key_text text;
begin
 c:=app_private.tuktuk_company_order_lock(p_company);
 if p_request_key is null or jsonb_typeof(p_deliveries) is distinct from 'array' or jsonb_typeof(p_routes) is distinct from 'array'
   or pg_column_size(p_deliveries)>1000000 or pg_column_size(p_routes)>1000000 then
   raise exception 'INVALID_ORDER' using errcode='22023';
 end if;
 if jsonb_array_length(p_deliveries) not between 1 and 500
   or jsonb_array_length(p_routes) not between 1 and jsonb_array_length(p_deliveries) then
   raise exception 'INVALID_ORDER_SIZE' using errcode='22023';
 end if;
 digest:=sha256(convert_to(jsonb_build_array(p_deliveries,p_routes)::text,'UTF8'));
 select id into o from public.tuktuk_company_orders where company_id=c.id and request_key=p_request_key;
 if found then
   select payload_digest into strict previous_digest from app_private.tuktuk_company_order_requests where order_id=o;
   if previous_digest is distinct from digest then raise exception 'IDEMPOTENCY_CONFLICT' using errcode='22023'; end if;
   return o;
 end if;
 insert into public.tuktuk_company_orders(company_id,project_id,request_key,created_by)
 values(c.id,c.project_id,p_request_key,app_private.tuktuk_company_actor()) returning id into o;
 insert into app_private.tuktuk_company_order_requests values(o,digest);
 for d in select value from jsonb_array_elements(p_deliveries) loop
   if jsonb_typeof(d) is distinct from 'object' then raise exception 'INVALID_PARCEL_CONTACT' using errcode='22023'; end if;
   if d-array['parcel_key','address','phone','reference']::text[] <> '{}'::jsonb
     or jsonb_typeof(d->'parcel_key') is distinct from 'string'
     or jsonb_typeof(d->'address') is distinct from 'string'
     or jsonb_typeof(d->'phone') is distinct from 'string'
     or jsonb_typeof(d->'reference') is distinct from 'string'
     or length(btrim(d->>'parcel_key')) not between 1 and 80
     or d->>'parcel_key' <> btrim(d->>'parcel_key')
     or length(btrim(d->>'address')) not between 1 and 300
     or length(btrim(d->>'reference')) not between 1 and 300
     or length(d->>'phone')>40 then raise exception 'INVALID_PARCEL_CONTACT' using errcode='22023'; end if;
   phone_norm:=regexp_replace(btrim(d->>'phone'),'[[:space:]().-]','','g');
   if phone_norm !~ '^[+]?[0-9]{8,15}$' then raise exception 'INVALID_PARCEL_PHONE' using errcode='22023'; end if;
   insert into public.tuktuk_company_parcels(company_id,project_id,order_id,parcel_key,address,phone,reference)
    values(c.id,c.project_id,o,d->>'parcel_key',btrim(d->>'address'),phone_norm,btrim(d->>'reference'));
 end loop;
 for r in select value from jsonb_array_elements(p_routes) loop
   if jsonb_typeof(r) is distinct from 'object' then raise exception 'INVALID_ROUTE' using errcode='22023'; end if;
   if r-array['vehicle_type','parcel_keys']::text[] <> '{}'::jsonb
     or jsonb_typeof(r->'vehicle_type') is distinct from 'string'
     or coalesce(r->>'vehicle_type','') not in ('triciclo','moto','furgoneta','camion')
     or jsonb_typeof(r->'parcel_keys') is distinct from 'array' then raise exception 'INVALID_ROUTE' using errcode='22023'; end if;
   if jsonb_array_length(r->'parcel_keys') not between 1 and 500 then raise exception 'EMPTY_OR_OVERSIZED_ROUTE' using errcode='22023'; end if;
   route_no:=route_no+1; stop_no:=0;
   insert into public.tuktuk_company_routes(company_id,project_id,order_id,ordinal,vehicle_type)
   values(c.id,c.project_id,o,route_no,r->>'vehicle_type') returning id into rid;
   for k in select value from jsonb_array_elements(r->'parcel_keys') loop
     if jsonb_typeof(k) is distinct from 'string' then raise exception 'INVALID_ROUTE_PARCEL' using errcode='22023'; end if;
     key_text:=k#>>'{}';
     select id into parcel from public.tuktuk_company_parcels where company_id=c.id and project_id=c.project_id and order_id=o and parcel_key=key_text;
     if not found then raise exception 'UNKNOWN_ORDER_PARCEL' using errcode='22023'; end if;
     stop_no:=stop_no+1;
     insert into public.tuktuk_company_route_stops values(c.id,c.project_id,o,rid,parcel,stop_no);
   end loop;
 end loop;
 if (select count(*) from public.tuktuk_company_route_stops where order_id=o) <>
    (select count(*) from public.tuktuk_company_parcels where order_id=o) then
   raise exception 'UNASSIGNED_PARCELS' using errcode='22023';
 end if;
 return o;
end $$;

-- Read only the same trusted, automatic, current-Havana-date elTOQUE integration as the prototype.
-- Lock the settings row during quote/accept so a concurrent refresh cannot change an accepted snapshot.
create function app_private.tuktuk_company_order_rate(p_project uuid) returns table(rate numeric,updated_at timestamptz)
language plpgsql security definer set search_path='' as $$
begin
 return query select s.current_rate::numeric,s.rate_updated_at
 from public.project_exchange_settings s
 where s.project_id=p_project and s.base_currency='USD' and s.charge_currency='CUP' and s.auto_currency='USD'
   and s.auto_sync_enabled and s.rate_mode='automatic' and s.rate_source='elTOQUE' and s.last_auto_sync_status='ok'
   and s.current_rate>0 and s.current_rate<=100000
   and timezone('America/Havana',s.rate_updated_at)::date=timezone('America/Havana',now())::date
   and s.rate_updated_at<=now() for share;
 if not found then raise exception 'ELTOQUE_RATE_UNAVAILABLE' using errcode='22023'; end if;
end $$;

-- Public company quote deliberately excludes commission/driver net. Internal commercial history only exposes
-- accounting aggregates, never parcel/contact rows or recipient evidence.
create function app_private.tuktuk_company_order_quote_json(q app_private.tuktuk_company_order_quotes, p_internal boolean)
returns jsonb language sql stable security invoker set search_path='' as $$
 select jsonb_build_object('quote_id',q.id,'order_id',q.order_id,'company_id',q.company_id,'company_name',q.company_name,
   'contract_version',q.contract_version,'created_at',q.created_at,'delivery_count',q.delivery_count,'route_count',q.route_count,
   'usd_cents_per_delivery',q.usd_cents_per_delivery,'usd_cents',q.usd_cents,'cup_cents',q.cup_cents,
   'delivery_cup_cents',q.delivery_cup_cents,'helper_cup_cents_per_route',q.helper_cup_cents_per_route,'helper_gross_cup_cents',q.helper_gross_cup_cents,
   'exchange_source',q.exchange_source,'exchange_rate',q.exchange_rate,'exchange_updated_at',q.exchange_updated_at,
   'routes',(select coalesce(jsonb_agg(jsonb_build_object('route_id',l.route_id,'ordinal',l.ordinal,'delivery_count',l.delivery_count,
       'delivery_cup_cents',l.delivery_cup_cents,'helper_gross_cup_cents',l.helper_gross_cup_cents,'gross_cup_cents',l.gross_cup_cents)
       ||case when p_internal then jsonb_build_object('commission_cup_cents',l.commission_cup_cents,'driver_net_cup_cents',l.driver_net_cup_cents)
         else '{}'::jsonb end order by l.ordinal),'[]'::jsonb)
     from app_private.tuktuk_company_quote_route_lines l where l.quote_id=q.id))
 || case when p_internal then jsonb_build_object('commission_bps',q.commission_bps,'commission_cup_cents',q.commission_cup_cents,'driver_net_cup_cents',q.driver_net_cup_cents,'net_cup_cents',q.cup_cents-q.commission_cup_cents)
    else '{}'::jsonb end
$$;
create function app_private.tuktuk_company_quote_order(p_company uuid,p_order uuid,p_request_key uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype; q app_private.tuktuk_company_order_quotes%rowtype;
 v app_private.tuktuk_company_contract_versions%rowtype; n integer; nr integer; fx numeric; fx_at timestamptz; cup bigint; delivery_gross bigint; helper_gross bigint; comm bigint;
begin
 c:=app_private.tuktuk_company_order_lock(p_company);
 if p_request_key is null then raise exception 'INVALID_QUOTE_KEY' using errcode='22023'; end if;
 perform 1 from public.tuktuk_company_orders where id=p_order and company_id=c.id and project_id=c.project_id;
 if not found then raise exception 'ORDER_FORBIDDEN' using errcode='42501'; end if;
 select * into q from app_private.tuktuk_company_order_quotes where order_id=p_order and request_key=p_request_key;
 if found then return app_private.tuktuk_company_order_quote_json(q,false); end if;
 if exists(select 1 from app_private.tuktuk_company_quote_acceptances where order_id=p_order) then raise exception 'ORDER_ALREADY_ACCEPTED' using errcode='55000'; end if;
 select count(*)::integer into n from public.tuktuk_company_parcels where order_id=p_order;
 select count(*)::integer into nr from public.tuktuk_company_routes where order_id=p_order;
 if n not between 1 and 500 or nr not between 1 and n
   or (select count(*) from public.tuktuk_company_route_stops where order_id=p_order)<>n
   or exists(select 1 from public.tuktuk_company_routes r where r.order_id=p_order and not exists(select 1 from public.tuktuk_company_route_stops s where s.route_id=r.id)) then
   raise exception 'INVALID_PERSISTED_PLAN' using errcode='22023';
 end if;
 select * into strict v from app_private.tuktuk_company_contract_versions where company_id=c.id and version=c.current_version;
 select rate,updated_at into strict fx,fx_at from app_private.tuktuk_company_order_rate(c.project_id);
 delivery_gross:=round(v.usd_cents_per_delivery*fx)::bigint*n;
 helper_gross:=v.helper_cup_cents*nr;
 cup:=delivery_gross+helper_gross;
 comm:=round(cup::numeric*v.commission_bps/10000)::bigint;
 insert into app_private.tuktuk_company_order_quotes(company_id,project_id,order_id,request_key,created_by,
   company_name,contract_version,usd_cents_per_delivery,delivery_count,route_count,exchange_source,exchange_rate,exchange_updated_at,
   usd_cents,delivery_cup_cents,helper_cup_cents_per_route,helper_gross_cup_cents,cup_cents,commission_bps,commission_cup_cents,driver_net_cup_cents)
 values(c.id,c.project_id,p_order,p_request_key,app_private.tuktuk_company_actor(),v.company_name,v.version,v.usd_cents_per_delivery,n,nr,
   'elTOQUE',fx,fx_at,v.usd_cents_per_delivery::bigint*n,delivery_gross,v.helper_cup_cents,helper_gross,cup,v.commission_bps,comm,cup-comm) returning * into q;
 -- Cumulative commission rounding assigns residue by stable route ordinal:
 -- the sum of line commissions exactly equals the once-rounded order commission, even at fractional cents.
 insert into app_private.tuktuk_company_quote_route_lines(company_id,project_id,order_id,quote_id,route_id,ordinal,
   delivery_count,delivery_cup_cents,helper_gross_cup_cents,gross_cup_cents,commission_cup_cents,driver_net_cup_cents)
 with amounts as (
   select r.id as route_id,r.ordinal,count(*)::integer as deliveries,
     round(v.usd_cents_per_delivery*fx)::bigint*count(*) as delivery_amount,
     v.helper_cup_cents as helper_amount,
     round(v.usd_cents_per_delivery*fx)::bigint*count(*)+v.helper_cup_cents as gross_amount
   from public.tuktuk_company_routes r join public.tuktuk_company_route_stops s on s.route_id=r.id
   where r.order_id=p_order group by r.id,r.ordinal
 ), cumulative as (
   select *,sum(gross_amount) over(order by ordinal rows unbounded preceding) as running_gross from amounts
 ), allocation as (
   select *, (round(running_gross*v.commission_bps/10000)-round((running_gross-gross_amount)*v.commission_bps/10000))::bigint as fee
   from cumulative
 )
 select c.id,c.project_id,p_order,q.id,route_id,ordinal,deliveries,delivery_amount,helper_amount,gross_amount,fee,gross_amount-fee from allocation;
 if not exists(select 1 from app_private.tuktuk_company_quote_route_lines where quote_id=q.id group by quote_id
     having count(*)=nr and sum(delivery_count)=n and sum(delivery_cup_cents)=q.delivery_cup_cents and sum(helper_gross_cup_cents)=q.helper_gross_cup_cents
       and sum(gross_cup_cents)=q.cup_cents and sum(commission_cup_cents)=q.commission_cup_cents and sum(driver_net_cup_cents)=q.driver_net_cup_cents) then
   raise exception 'QUOTE_ROUTE_ALLOCATION_MISMATCH' using errcode='22023';
 end if;
 return app_private.tuktuk_company_order_quote_json(q,false);
end $$;

create function app_private.tuktuk_company_accept_quote(p_company uuid,p_order uuid,p_quote uuid,p_request_key uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype; q app_private.tuktuk_company_order_quotes%rowtype;
 a app_private.tuktuk_company_quote_acceptances%rowtype; fx numeric; fx_at timestamptz;
begin
 c:=app_private.tuktuk_company_order_lock(p_company);
 if p_request_key is null then raise exception 'INVALID_ACCEPTANCE_KEY' using errcode='22023'; end if;
 select * into q from app_private.tuktuk_company_order_quotes
   where id=p_quote and order_id=p_order and company_id=c.id and project_id=c.project_id;
 if not found then raise exception 'QUOTE_FORBIDDEN' using errcode='42501'; end if;
 select * into a from app_private.tuktuk_company_quote_acceptances where company_id=c.id and request_key=p_request_key;
 if found then
   if a.order_id<>p_order or a.quote_id<>p_quote then raise exception 'IDEMPOTENCY_CONFLICT' using errcode='22023'; end if;
   return app_private.tuktuk_company_order_quote_json(q,false)||jsonb_build_object('accepted_at',a.accepted_at);
 end if;
 if exists(select 1 from app_private.tuktuk_company_quote_acceptances where order_id=p_order) then
   raise exception 'ORDER_ALREADY_ACCEPTED' using errcode='55000';
 end if;
 select rate,updated_at into strict fx,fx_at from app_private.tuktuk_company_order_rate(c.project_id);
 -- No silent repricing: acceptance requires the exact quote still match current contract and observed rate event.
 if q.contract_version<>c.current_version or q.exchange_rate is distinct from fx or q.exchange_updated_at is distinct from fx_at then
   raise exception 'QUOTE_STALE_REQUOTE_REQUIRED' using errcode='22023';
 end if;
 insert into app_private.tuktuk_company_quote_acceptances(order_id,company_id,project_id,quote_id,request_key,accepted_by)
 values(p_order,c.id,c.project_id,p_quote,p_request_key,app_private.tuktuk_company_actor()) returning * into a;
 return app_private.tuktuk_company_order_quote_json(q,false)||jsonb_build_object('accepted_at',a.accepted_at);
end $$;

create function app_private.tuktuk_company_order_quote_history(p_company uuid,p_order uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype; manager boolean;
begin
 select * into c from public.tuktuk_company_accounts where id=p_company and active;
 if not found then raise exception 'COMPANY_FORBIDDEN' using errcode='42501'; end if;
 manager:=app_private.tuktuk_company_manager(c.project_id);
 if not manager and not app_private.tuktuk_company_member(c.id,c.project_id) then raise exception 'COMPANY_FORBIDDEN' using errcode='42501'; end if;
 if not exists(select 1 from public.tuktuk_company_orders where id=p_order and company_id=c.id and project_id=c.project_id) then
   raise exception 'ORDER_FORBIDDEN' using errcode='42501';
 end if;
 return (select coalesce(jsonb_agg(app_private.tuktuk_company_order_quote_json(q,manager)||
   jsonb_build_object('accepted_at',a.accepted_at) order by q.created_at,q.id),'[]'::jsonb)
   from app_private.tuktuk_company_order_quotes q
   left join app_private.tuktuk_company_quote_acceptances a on a.quote_id=q.id
   where q.order_id=p_order and q.company_id=c.id and q.project_id=c.project_id);
end $$;

-- Explicit invoker wrappers. Private implementations guard actor+tenant; helpers cannot be invoked by authenticated.
create function public.tuktuk_company_create_order(p_company uuid,p_request_key uuid,p_deliveries jsonb,p_routes jsonb) returns uuid
language sql security invoker set search_path='' as $$select app_private.tuktuk_company_create_order($1,$2,$3,$4)$$;
create function public.tuktuk_company_quote_order(p_company uuid,p_order uuid,p_request_key uuid) returns jsonb
language sql security invoker set search_path='' as $$select app_private.tuktuk_company_quote_order($1,$2,$3)$$;
create function public.tuktuk_company_accept_quote(p_company uuid,p_order uuid,p_quote uuid,p_request_key uuid) returns jsonb
language sql security invoker set search_path='' as $$select app_private.tuktuk_company_accept_quote($1,$2,$3,$4)$$;
create function public.tuktuk_company_order_quote_history(p_company uuid,p_order uuid) returns jsonb
language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_order_quote_history($1,$2)$$;
do $$
declare f record;
begin
 for f in select p.oid::regprocedure as signature,p.proname from pg_proc p join pg_namespace n on n.oid=p.pronamespace
 where n.nspname in ('public','app_private') and p.proname in ('tuktuk_company_create_order','tuktuk_company_quote_order',
 'tuktuk_company_accept_quote','tuktuk_company_order_quote_history','tuktuk_company_order_lock','tuktuk_company_order_rate',
 'tuktuk_company_order_quote_json','tuktuk_company_immutable_order_row')
 loop
   execute format('revoke all on function %s from public,anon,authenticated,service_role',f.signature);
   if f.proname in ('tuktuk_company_create_order','tuktuk_company_quote_order','tuktuk_company_accept_quote','tuktuk_company_order_quote_history') then
     execute format('grant execute on function %s to authenticated',f.signature);
   end if;
 end loop;
end $$;
commit;
