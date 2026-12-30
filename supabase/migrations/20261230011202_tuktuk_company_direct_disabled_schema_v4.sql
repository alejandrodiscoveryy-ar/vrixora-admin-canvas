-- Disabled company-only package; no data, grant, native trigger, job or wallet write.
-- Built from tested candidate source; no reapplication of earlier live migrations.
begin;
-- exact candidate source tuktuk-company-orders-candidate.sql
-- CANDIDATE ONLY. Disposable PostgreSQL verification; NOT a migration.
-- Depends on tuktuk-company-access-candidate.sql and onboarding candidate.
-- Persist submitted planning drafts and exact quotes; no jobs, drivers, payments, GPS, notifications, storage, or invitations.
-- Authoritative route eligibility/capacity/geometry must be validated separately before operational activation.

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
 phone text not null check(phone ~ '^[+]?[0-9]{8,15}$'),
 alternate_phone text check(alternate_phone is null or alternate_phone ~ '^[+]?[0-9]{8,15}$'),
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
   if alternate_norm is not null and alternate_norm !~ '^[+]?[0-9]{8,15}$' then raise exception 'INVALID_PARCEL_PHONE' using errcode='22023'; end if;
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


-- exact candidate source tuktuk-company-route-proof-candidate.sql
-- CANDIDATE ONLY, disposable PostgreSQL after the company orders candidate. NOT a migration.
-- No actual geocoding/provider calls, job, assignment, GPS, payment or notification. The future
-- authenticated Edge adapter must validate the session, read the immutable order's addresses,
-- geocode server-side using the existing project credentials, and call the service-only recorders.

create table public.tuktuk_company_route_plans (
 id uuid primary key default gen_random_uuid(), company_id uuid not null, project_id uuid not null, order_id uuid not null unique,
 actor_user_id uuid not null, request_key uuid not null, created_at timestamptz not null default clock_timestamp(),
 pickup_address text not null check(length(btrim(pickup_address)) between 1 and 160),
 depart_at timestamptz not null, unique(company_id,request_key), unique(company_id,project_id,order_id,id),
 foreign key(company_id,project_id,order_id) references public.tuktuk_company_orders(company_id,project_id,id)
);
create table app_private.tuktuk_company_route_plan_requests (
 plan_id uuid primary key references public.tuktuk_company_route_plans(id),
 payload_digest bytea not null check(octet_length(payload_digest)=32)
);
create table public.tuktuk_company_route_plan_parcels (
 company_id uuid not null, project_id uuid not null, order_id uuid not null, plan_id uuid not null, parcel_id uuid not null,
 weight_g integer not null check(weight_g between 1 and 100000000),
 length_mm integer not null check(length_mm between 1 and 20000),
 width_mm integer not null check(width_mm between 1 and 20000),
 height_mm integer not null check(height_mm between 1 and 20000),
 window_start timestamptz not null, window_end timestamptz not null check(window_end>window_start and window_end<=window_start+interval '24 hours'),
 primary key(plan_id,parcel_id), unique(company_id,project_id,order_id,plan_id,parcel_id),
 foreign key(company_id,project_id,order_id,plan_id) references public.tuktuk_company_route_plans(company_id,project_id,order_id,id),
 foreign key(company_id,project_id,order_id,parcel_id) references public.tuktuk_company_parcels(company_id,project_id,order_id,id)
);
-- Trusted geocoding batch is separate from the user-supplied inputs. No client can write it.
create table app_private.tuktuk_company_geocode_batches (
 id uuid primary key default gen_random_uuid(), company_id uuid not null, project_id uuid not null, order_id uuid not null, plan_id uuid not null,
 actor_user_id uuid not null, created_at timestamptz not null, expires_at timestamptz not null,
 pickup_lat numeric not null check(pickup_lat between 22.7 and 23.35), pickup_lon numeric not null check(pickup_lon between -82.75 and -81.95),
 pickup_source text not null check(pickup_source in ('mapbox','openstreetmap')),
 pickup_label text not null check(length(btrim(pickup_label)) between 1 and 240),
 unique(company_id,project_id,order_id,plan_id,id),
 foreign key(company_id,project_id,order_id,plan_id) references public.tuktuk_company_route_plans(company_id,project_id,order_id,id),
 check(expires_at>created_at and expires_at<=created_at+interval '15 minutes')
);
create table app_private.tuktuk_company_geocode_parcels (
 company_id uuid not null, project_id uuid not null, order_id uuid not null, plan_id uuid not null, batch_id uuid not null,
 parcel_id uuid not null, lat numeric not null check(lat between 22.7 and 23.35), lon numeric not null check(lon between -82.75 and -81.95),
 source text not null check(source in ('mapbox','openstreetmap')), label text not null check(length(btrim(label)) between 1 and 240),
 primary key(batch_id,parcel_id),
 unique(company_id,project_id,order_id,plan_id,batch_id,parcel_id),
 foreign key(company_id,project_id,order_id,plan_id,batch_id) references app_private.tuktuk_company_geocode_batches(company_id,project_id,order_id,plan_id,id),
 foreign key(company_id,project_id,order_id,plan_id,parcel_id) references public.tuktuk_company_route_plan_parcels(company_id,project_id,order_id,plan_id,parcel_id)
);
create table app_private.tuktuk_company_route_proofs (
 id uuid primary key default gen_random_uuid(), company_id uuid not null, project_id uuid not null, order_id uuid not null, plan_id uuid not null, batch_id uuid not null,
 actor_user_id uuid not null, provider text not null check(provider='mapbox'), algorithm text not null check(algorithm='deadline-nearest-v1'),
 created_at timestamptz not null, expires_at timestamptz not null check(expires_at>created_at and expires_at<=created_at+interval '15 minutes'),
 unique(batch_id), unique(company_id,project_id,order_id,plan_id,batch_id,id),
 foreign key(company_id,project_id,order_id,plan_id,batch_id) references app_private.tuktuk_company_geocode_batches(company_id,project_id,order_id,plan_id,id)
);
create table app_private.tuktuk_company_route_proof_routes (
 company_id uuid not null, project_id uuid not null, order_id uuid not null, plan_id uuid not null, batch_id uuid not null, proof_id uuid not null, route_id uuid not null,
 capacity_reference_vehicle_id text not null, -- private planning evidence, NOT assigned/reserved vehicle
 category_code text not null check(category_code in ('motorcycle','tricycle','van','truck')),
 capacity_weight_g bigint not null check(capacity_weight_g>0),
 capacity_volume_mm3 bigint not null check(capacity_volume_mm3>0),
 capacity_length_mm integer not null check(capacity_length_mm>0),
 capacity_width_mm integer not null check(capacity_width_mm>0),
 capacity_height_mm integer not null check(capacity_height_mm>0),
 load_weight_g bigint not null check(load_weight_g between 1 and capacity_weight_g),
 load_volume_mm3 bigint not null check(load_volume_mm3 between 1 and capacity_volume_mm3),
 distance_m integer not null check(distance_m between 0 and 500000),
 driving_seconds integer not null check(driving_seconds between 0 and 86400),
 completion_at timestamptz not null, geometry jsonb not null check(jsonb_typeof(geometry)='array'),
 primary key(proof_id,route_id), unique(company_id,project_id,order_id,plan_id,batch_id,proof_id,route_id),
 foreign key(company_id,project_id,order_id,plan_id,batch_id,proof_id) references app_private.tuktuk_company_route_proofs(company_id,project_id,order_id,plan_id,batch_id,id),
 foreign key(company_id,project_id,order_id,route_id) references public.tuktuk_company_routes(company_id,project_id,order_id,id)
);
create table app_private.tuktuk_company_route_proof_stops (
 company_id uuid not null, project_id uuid not null, order_id uuid not null, plan_id uuid not null, batch_id uuid not null, proof_id uuid not null, route_id uuid not null,
 ordinal integer not null check(ordinal between 1 and 500), parcel_id uuid not null,
 leg_m integer not null check(leg_m between 0 and 500000), leg_seconds integer not null check(leg_seconds between 0 and 86400),
 arrival_at timestamptz not null, service_start timestamptz not null check(service_start>=arrival_at),
 completed_at timestamptz not null check(completed_at>=service_start),
 primary key(proof_id,route_id,ordinal), unique(proof_id,parcel_id),
 foreign key(company_id,project_id,order_id,plan_id,batch_id,proof_id,route_id) references app_private.tuktuk_company_route_proof_routes(company_id,project_id,order_id,plan_id,batch_id,proof_id,route_id) deferrable initially deferred,
 foreign key(company_id,project_id,order_id,plan_id,batch_id,parcel_id) references app_private.tuktuk_company_geocode_parcels(company_id,project_id,order_id,plan_id,batch_id,parcel_id)
);

alter table public.tuktuk_company_route_plans enable row level security;
alter table public.tuktuk_company_route_plan_parcels enable row level security;
alter table app_private.tuktuk_company_route_plan_requests enable row level security;
alter table app_private.tuktuk_company_geocode_batches enable row level security;
alter table app_private.tuktuk_company_geocode_parcels enable row level security;
alter table app_private.tuktuk_company_route_proofs enable row level security;
alter table app_private.tuktuk_company_route_proof_routes enable row level security;
alter table app_private.tuktuk_company_route_proof_stops enable row level security;
revoke all on public.tuktuk_company_route_plans,public.tuktuk_company_route_plan_parcels,app_private.tuktuk_company_route_plan_requests,
 app_private.tuktuk_company_geocode_batches,app_private.tuktuk_company_geocode_parcels,app_private.tuktuk_company_route_proofs,
 app_private.tuktuk_company_route_proof_routes,app_private.tuktuk_company_route_proof_stops from public,anon,authenticated,service_role;
grant select on public.tuktuk_company_route_plans,public.tuktuk_company_route_plan_parcels to authenticated;
create policy tuktuk_company_route_plans_read on public.tuktuk_company_route_plans for select to authenticated
 using(app_private.tuktuk_company_member(company_id,project_id));
create policy tuktuk_company_route_plan_parcels_read on public.tuktuk_company_route_plan_parcels for select to authenticated
 using(app_private.tuktuk_company_member(company_id,project_id));
do $$declare t regclass;
begin
 foreach t in array array['public.tuktuk_company_route_plans','public.tuktuk_company_route_plan_parcels',
 'app_private.tuktuk_company_route_plan_requests','app_private.tuktuk_company_geocode_batches','app_private.tuktuk_company_geocode_parcels',
 'app_private.tuktuk_company_route_proofs','app_private.tuktuk_company_route_proof_routes','app_private.tuktuk_company_route_proof_stops']::regclass[]
 loop execute format('create trigger company_route_immutable before update or delete on %s for each row execute function app_private.tuktuk_company_immutable_order_row()',t); end loop;
end $$;

-- Service actor check: explicit actor comes only from validated session at the Edge, never from browser body.
-- Recheck live identity + membership under company lock (revocation uses same lock), exact order ownership.
create function app_private.tuktuk_company_route_actor_lock(p_actor uuid,p_company uuid,p_order uuid)
returns public.tuktuk_company_orders language plpgsql security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype; o public.tuktuk_company_orders%rowtype;
begin
 if not exists(select 1 from auth.users u where u.id=p_actor and u.email_confirmed_at is not null and u.deleted_at is null
     and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=now()) then
   raise exception 'COMPANY_ROUTE_FORBIDDEN' using errcode='42501'; end if;
 select * into c from public.tuktuk_company_accounts a where a.id=p_company and a.active and exists(select 1 from public.projects p where p.id=a.project_id and p.slug='tuktuk-control') for update;
 if not found or not exists(select 1 from public.tuktuk_company_memberships m where m.company_id=c.id and m.project_id=c.project_id and m.user_id=p_actor and m.active) then
   raise exception 'COMPANY_ROUTE_FORBIDDEN' using errcode='42501';end if;
 select * into o from public.tuktuk_company_orders where id=p_order and company_id=c.id and project_id=c.project_id and created_by=p_actor;
 if not found then raise exception 'COMPANY_ROUTE_FORBIDDEN' using errcode='42501';end if;
 return o;
end $$;

-- Browser may submit physical facts / schedule only. No coordinates, provider response, distance,
-- capacity, assigned vehicle, proof ID, stop order or other priced fields are accepted here.
create function app_private.tuktuk_company_submit_route_plan(p_company uuid,p_order uuid,p_request_key uuid,p_pickup_address text,p_depart_at timestamptz,p_parcels jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare actor uuid:=app_private.tuktuk_company_actor(); o public.tuktuk_company_orders%rowtype;
 id_plan uuid; digest bytea; prior_digest bytea; d jsonb; id_parcel uuid; w integer; l integer; wi integer; h integer; ws timestamptz; we timestamptz;
 k text;
begin
 o:=app_private.tuktuk_company_route_actor_lock(actor,p_company,p_order);
 if p_request_key is null or p_pickup_address is null or length(btrim(p_pickup_address)) not between 1 and 160 or p_depart_at is null
  or jsonb_typeof(p_parcels) is distinct from 'array' or pg_column_size(p_parcels)>1000000 then raise exception 'INVALID_ROUTE_PLAN' using errcode='22023';end if;
 if jsonb_array_length(p_parcels) not between 1 and 500 then raise exception 'INVALID_ROUTE_PLAN' using errcode='22023';end if;
 digest:=sha256(convert_to(jsonb_build_array(p_order,btrim(p_pickup_address),extract(epoch from p_depart_at),p_parcels)::text,'UTF8'));
 select id into id_plan from public.tuktuk_company_route_plans where company_id=o.company_id and request_key=p_request_key;
 if found then
   select payload_digest into strict prior_digest from app_private.tuktuk_company_route_plan_requests where plan_id=id_plan;
   if prior_digest is distinct from digest then raise exception 'ROUTE_PLAN_KEY_CONFLICT' using errcode='22023';end if;
   return id_plan;
 end if;
 if p_depart_at<clock_timestamp()+interval '2 minutes' or p_depart_at>clock_timestamp()+interval '90 days'
   or exists(select 1 from app_private.tuktuk_company_quote_acceptances where order_id=o.id)
   or exists(select 1 from public.tuktuk_company_route_plans where order_id=o.id) then raise exception 'ROUTE_PLAN_NOT_OPEN' using errcode='22023';end if;
 if exists(select 1 from public.tuktuk_company_parcels where order_id=o.id and length(address)>160) then raise exception 'ADDRESS_EXCEEDS_EXISTING_GEOCODER_LIMIT' using errcode='22023';end if;
 insert into public.tuktuk_company_route_plans(company_id,project_id,order_id,actor_user_id,request_key,pickup_address,depart_at)
 values(o.company_id,o.project_id,o.id,actor,p_request_key,btrim(p_pickup_address),p_depart_at) returning id into id_plan;
 insert into app_private.tuktuk_company_route_plan_requests values(id_plan,digest);
 for d in select value from jsonb_array_elements(p_parcels) loop
   if jsonb_typeof(d) is distinct from 'object' then raise exception 'INVALID_PARCEL_PLAN' using errcode='22023';end if;
   if d-array['parcel_id','weight_g','length_mm','width_mm','height_mm','window_start','window_end']::text[]<>'{}'::jsonb
    or jsonb_typeof(d->'parcel_id') is distinct from 'string' or coalesce(d->>'parcel_id','') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    then raise exception 'INVALID_PARCEL_PLAN' using errcode='22023';end if;
   foreach k in array array['weight_g','length_mm','width_mm','height_mm'] loop
     if jsonb_typeof(d->k) is distinct from 'number' or coalesce(d->>k,'') !~ '^[0-9]{1,9}$' then raise exception 'INVALID_PARCEL_DIMENSIONS' using errcode='22023';end if;
   end loop;
   w:=(d->>'weight_g')::integer; l:=(d->>'length_mm')::integer; wi:=(d->>'width_mm')::integer; h:=(d->>'height_mm')::integer;
   if w not between 1 and 100000000 or l not between 1 and 20000 or wi not between 1 and 20000 or h not between 1 and 20000 then raise exception 'INVALID_PARCEL_DIMENSIONS' using errcode='22023';end if;
   foreach k in array array['window_start','window_end'] loop
     if jsonb_typeof(d->k) is distinct from 'string' or coalesce(d->>k,'') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}([.][0-9]{1,6})?(Z|[+-][0-9]{2}:[0-9]{2})$' then
      raise exception 'INVALID_DELIVERY_WINDOW' using errcode='22023';end if;
   end loop;
   ws:=(d->>'window_start')::timestamptz; we:=(d->>'window_end')::timestamptz;
   if we<=ws or we<=p_depart_at or we>p_depart_at+interval '24 hours' or ws<p_depart_at-interval '24 hours' or we>ws+interval '24 hours' then
    raise exception 'INVALID_DELIVERY_WINDOW' using errcode='22023';end if;
   id_parcel:=(d->>'parcel_id')::uuid;
   if not exists(select 1 from public.tuktuk_company_parcels where id=id_parcel and company_id=o.company_id and project_id=o.project_id and order_id=o.id) then
     raise exception 'ROUTE_PARCEL_FORBIDDEN' using errcode='42501';end if;
   insert into public.tuktuk_company_route_plan_parcels values(o.company_id,o.project_id,o.id,id_plan,id_parcel,w,l,wi,h,ws,we);
 end loop;
 if (select count(*) from public.tuktuk_company_route_plan_parcels where plan_id=id_plan)<>(select count(*) from public.tuktuk_company_parcels where order_id=o.id) then
  raise exception 'INCOMPLETE_ROUTE_PLAN' using errcode='22023';end if;
 return id_plan;
end $$;
create function public.tuktuk_company_submit_route_plan(p_company uuid,p_order uuid,p_request_key uuid,p_pickup_address text,p_depart_at timestamptz,p_parcels jsonb)
returns uuid language sql security invoker set search_path='' as $$select app_private.tuktuk_company_submit_route_plan($1,$2,$3,$4,$5,$6)$$;

-- Scope-limited existing member read for the future authenticated Edge adapter (no phone, no reference, no contract).
create function app_private.tuktuk_company_route_input(p_company uuid,p_order uuid,p_plan uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare o public.tuktuk_company_orders%rowtype; p public.tuktuk_company_route_plans%rowtype; actor uuid:=app_private.tuktuk_company_actor();
begin
 o:=app_private.tuktuk_company_route_actor_lock(actor,p_company,p_order);
 select * into p from public.tuktuk_company_route_plans where id=p_plan and company_id=o.company_id and project_id=o.project_id and order_id=o.id and actor_user_id=actor;
 if not found then raise exception 'ROUTE_PLAN_FORBIDDEN' using errcode='42501';end if;
 return jsonb_build_object('company_id',o.company_id,'project_id',o.project_id,'order_id',o.id,'plan_id',p.id,'pickup_address',p.pickup_address,'depart_at',p.depart_at,
 'parcels',(select jsonb_agg(jsonb_build_object('parcel_id',x.parcel_id,'address',d.address,'weight_g',x.weight_g,'length_mm',x.length_mm,'width_mm',x.width_mm,'height_mm',x.height_mm,'window_start',x.window_start,'window_end',x.window_end) order by x.parcel_id)
  from public.tuktuk_company_route_plan_parcels x join public.tuktuk_company_parcels d on d.id=x.parcel_id where x.plan_id=p.id));
end $$;
create function public.tuktuk_company_route_input(p_company uuid,p_order uuid,p_plan uuid) returns jsonb
 language sql security invoker set search_path='' as $$select app_private.tuktuk_company_route_input($1,$2,$3)$$;

-- Strict coordinate checks mirror existing public Havana geocoding bbox; no caller-selected lat/lon.
create function app_private.tuktuk_company_valid_geocode(p_point jsonb,p_parcel boolean) returns boolean
language plpgsql immutable security invoker set search_path='' as $$
declare permitted text[];
begin
 if jsonb_typeof(p_point) is distinct from 'object' then return false;end if;
 permitted:=case when p_parcel then array['parcel_id','lat','lon','source','label'] else array['lat','lon','source','label'] end;
 if p_point-permitted<>'{}'::jsonb or jsonb_typeof(p_point->'lat') is distinct from 'number' or jsonb_typeof(p_point->'lon') is distinct from 'number'
  or jsonb_typeof(p_point->'source') is distinct from 'string' or jsonb_typeof(p_point->'label') is distinct from 'string'
  or coalesce(p_point->>'source','') not in ('mapbox','openstreetmap') or length(btrim(p_point->>'label')) not between 1 and 240 then return false;end if;
 if p_parcel and (jsonb_typeof(p_point->'parcel_id') is distinct from 'string' or coalesce(p_point->>'parcel_id','') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$') then return false;end if;
 return (p_point->>'lat')::numeric between 22.7 and 23.35 and (p_point->>'lon')::numeric between -82.75 and -81.95;
end $$;

-- SERVICE ROLE ONLY: selected results must be returned by the existing geocoder for stored addresses.
-- An Edge adapter must not copy direct browser coordinates, even when a user selects a pin.
create function public.service_tuktuk_company_record_geocodes(p_actor uuid,p_company uuid,p_order uuid,p_plan uuid,p_pickup jsonb,p_parcels jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare o public.tuktuk_company_orders%rowtype; p public.tuktuk_company_route_plans%rowtype; id_batch uuid; d jsonb; pid uuid; stamp timestamptz;
begin
 o:=app_private.tuktuk_company_route_actor_lock(p_actor,p_company,p_order);
 select * into p from public.tuktuk_company_route_plans where id=p_plan and order_id=o.id and company_id=o.company_id and project_id=o.project_id and actor_user_id=p_actor;
 if not found then raise exception 'ROUTE_PLAN_FORBIDDEN' using errcode='42501';end if;
 stamp:=clock_timestamp();
 if p.depart_at<=stamp or exists(select 1 from app_private.tuktuk_company_quote_acceptances where order_id=o.id) then raise exception 'ROUTE_PLAN_NOT_OPEN' using errcode='22023';end if;
 if not app_private.tuktuk_company_valid_geocode(p_pickup,false) or jsonb_typeof(p_parcels) is distinct from 'array' or pg_column_size(p_parcels)>1000000 then
  raise exception 'INVALID_GEOCODE_BATCH' using errcode='22023';end if;
 if jsonb_array_length(p_parcels) not between 1 and 500 then raise exception 'INVALID_GEOCODE_BATCH' using errcode='22023';end if;
 insert into app_private.tuktuk_company_geocode_batches(company_id,project_id,order_id,plan_id,actor_user_id,created_at,expires_at,pickup_lat,pickup_lon,pickup_source,pickup_label)
 values(o.company_id,o.project_id,o.id,p.id,p_actor,stamp,least(p.depart_at,stamp+interval '15 minutes'),(p_pickup->>'lat')::numeric,(p_pickup->>'lon')::numeric,p_pickup->>'source',btrim(p_pickup->>'label')) returning id into id_batch;
 for d in select value from jsonb_array_elements(p_parcels) loop
   if not app_private.tuktuk_company_valid_geocode(d,true) then raise exception 'INVALID_PARCEL_GEOCODE' using errcode='22023';end if;
   pid:=(d->>'parcel_id')::uuid;
   if not exists(select 1 from public.tuktuk_company_route_plan_parcels where plan_id=p.id and parcel_id=pid) then raise exception 'ROUTE_PARCEL_FORBIDDEN' using errcode='42501';end if;
   insert into app_private.tuktuk_company_geocode_parcels values(o.company_id,o.project_id,o.id,p.id,id_batch,pid,(d->>'lat')::numeric,(d->>'lon')::numeric,d->>'source',btrim(d->>'label'));
 end loop;
 if (select count(*) from app_private.tuktuk_company_geocode_parcels where batch_id=id_batch)<>(select count(*) from public.tuktuk_company_route_plan_parcels where plan_id=p.id) then
  raise exception 'INCOMPLETE_GEOCODE_BATCH' using errcode='22023';end if;
 return id_batch;
end $$;

-- Deterministic candidate order: earliest window deadline first, then local proximity from the previous point,
-- UUID breaks ties. Never accepts a caller stop order. Real travel times below decide feasibility; not globally optimal.
create function app_private.tuktuk_company_compute_route_order(p_plan uuid,p_batch uuid,p_route uuid) returns uuid[]
language plpgsql stable security definer set search_path='' as $$
declare chosen uuid[]:=array[]::uuid[]; step record; lat0 numeric; lon0 numeric; n integer;
begin
 select pickup_lat,pickup_lon into strict lat0,lon0 from app_private.tuktuk_company_geocode_batches where id=p_batch and plan_id=p_plan;
 select count(*)::integer into n from public.tuktuk_company_route_stops where route_id=p_route;
 if n not between 1 and 21 then raise exception 'ROUTE_PROVIDER_STOP_LIMIT' using errcode='22023';end if;
 loop
  select g.parcel_id,g.lat,g.lon into step from app_private.tuktuk_company_geocode_parcels g
  join public.tuktuk_company_route_plan_parcels p on p.plan_id=p_plan and p.parcel_id=g.parcel_id
  join public.tuktuk_company_route_stops s on s.route_id=p_route and s.parcel_id=g.parcel_id
  where g.plan_id=p_plan and g.batch_id=p_batch and not (g.parcel_id=any(chosen))
  order by p.window_end,((g.lat-lat0)^2+(g.lon-lon0)^2*0.85),g.parcel_id limit 1;
  exit when not found;
  chosen:=array_append(chosen,step.parcel_id); lat0:=step.lat;lon0:=step.lon;
 end loop;
 if cardinality(chosen)<>n then raise exception 'INCOMPLETE_ROUTE_GEOMETRY' using errcode='22023';end if;
 return chosen;
end $$;

-- Service-only route points for the provider request. Server supplies exact route IDs and sequence.
create function public.service_tuktuk_company_route_bundle(p_actor uuid,p_company uuid,p_order uuid,p_plan uuid,p_batch uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare o public.tuktuk_company_orders%rowtype; b app_private.tuktuk_company_geocode_batches%rowtype;
begin
 o:=app_private.tuktuk_company_route_actor_lock(p_actor,p_company,p_order);
 select * into b from app_private.tuktuk_company_geocode_batches where id=p_batch and company_id=o.company_id and project_id=o.project_id and order_id=o.id and plan_id=p_plan and actor_user_id=p_actor;
 if not found or b.expires_at<=clock_timestamp() then raise exception 'GEOCODE_BATCH_EXPIRED_OR_FORBIDDEN' using errcode='22023';end if;
 return jsonb_build_object('pickup',jsonb_build_object('lat',b.pickup_lat,'lon',b.pickup_lon),'batch_id',b.id,'expires_at',b.expires_at,
 'routes',(select jsonb_agg(jsonb_build_object('route_id',r.id,'vehicle_type',r.vehicle_type,'stops',
   (select jsonb_agg(jsonb_build_object('parcel_id',g.parcel_id,'lat',g.lat,'lon',g.lon) order by z.ordinality)
    from unnest(app_private.tuktuk_company_compute_route_order(p_plan,p_batch,r.id)) with ordinality z(parcel_id,ordinality)
    join app_private.tuktuk_company_geocode_parcels g on g.batch_id=b.id and g.parcel_id=z.parcel_id)) order by r.ordinal)
   from public.tuktuk_company_routes r where r.order_id=o.id));
end $$;

-- Validate trusted provider legs, exact computed order, windows, and conservative physical capacity.
-- The capacity reference is an existing fleet vehicle with matching category/cargo service; no assignment
-- or availability reservation. Future dispatch must independently revalidate actual assigned vehicle and driver.
create function public.service_tuktuk_company_record_route_proof(p_actor uuid,p_company uuid,p_order uuid,p_plan uuid,p_batch uuid,p_results jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare o public.tuktuk_company_orders%rowtype; b app_private.tuktuk_company_geocode_batches%rowtype; p public.tuktuk_company_route_plans%rowtype;
 r public.tuktuk_company_routes%rowtype; v record; rr jsonb; leg jsonb; g jsonb; point1 jsonb; point2 jsonb; u uuid; id_route uuid; id_proof uuid;
 expected uuid[]; seen uuid[]:=array[]::uuid[]; i integer; category text; stamp timestamptz; t timestamptz; started timestamptz; finished timestamptz;
 ws timestamptz; we timestamptz; lat0 numeric; lon0 numeric; lat1 numeric; lon1 numeric; d integer; sec integer; total_d bigint; total_sec bigint;
 cap_w bigint; cap_vol bigint; cap_l integer; cap_wi integer; cap_h integer; max_dims integer[]; load_w bigint; load_vol bigint;
begin
 o:=app_private.tuktuk_company_route_actor_lock(p_actor,p_company,p_order);
 select * into p from public.tuktuk_company_route_plans where id=p_plan and company_id=o.company_id and project_id=o.project_id and order_id=o.id and actor_user_id=p_actor;
 if not found then raise exception 'ROUTE_PLAN_FORBIDDEN' using errcode='42501';end if;
 select * into b from app_private.tuktuk_company_geocode_batches where id=p_batch and company_id=o.company_id and project_id=o.project_id and order_id=o.id and plan_id=p.id and actor_user_id=p_actor;
 stamp:=clock_timestamp();
 if not found or b.expires_at<=stamp or p.depart_at<=stamp or exists(select 1 from app_private.tuktuk_company_quote_acceptances where order_id=o.id) then raise exception 'GEOCODE_BATCH_EXPIRED_OR_FORBIDDEN' using errcode='22023';end if;
 if exists(select 1 from app_private.tuktuk_company_route_proofs where batch_id=b.id) then raise exception 'ROUTE_PROOF_ALREADY_RECORDED' using errcode='55000';end if;
 if jsonb_typeof(p_results) is distinct from 'array' or pg_column_size(p_results)>8000000 then raise exception 'INVALID_PROVIDER_ROUTES' using errcode='22023';end if;
 if jsonb_array_length(p_results) not between 1 and 500 or jsonb_array_length(p_results)<>(select count(*) from public.tuktuk_company_routes where order_id=o.id) then
  raise exception 'INCOMPLETE_PROVIDER_ROUTES' using errcode='22023';end if;
 insert into app_private.tuktuk_company_route_proofs(company_id,project_id,order_id,plan_id,batch_id,actor_user_id,provider,algorithm,created_at,expires_at)
 values(o.company_id,o.project_id,o.id,p.id,b.id,p_actor,'mapbox','deadline-nearest-v1',stamp,least(b.expires_at,p.depart_at,stamp+interval '15 minutes')) returning id into id_proof;
 for rr in select value from jsonb_array_elements(p_results) loop
   if jsonb_typeof(rr) is distinct from 'object' then raise exception 'INVALID_PROVIDER_ROUTE' using errcode='22023';end if;
   if rr-array['route_id','capacity_reference_vehicle_id','legs','geometry']::text[]<>'{}'::jsonb
     or jsonb_typeof(rr->'route_id') is distinct from 'string' or coalesce(rr->>'route_id','') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     or jsonb_typeof(rr->'capacity_reference_vehicle_id') is distinct from 'string' or length(rr->>'capacity_reference_vehicle_id') not between 1 and 160
     or jsonb_typeof(rr->'legs') is distinct from 'array' or jsonb_typeof(rr->'geometry') is distinct from 'array' then
     raise exception 'INVALID_PROVIDER_ROUTE' using errcode='22023';end if;
   id_route:=(rr->>'route_id')::uuid;
   if id_route=any(seen) then raise exception 'DUPLICATE_PROVIDER_ROUTE' using errcode='22023';end if;
   seen:=array_append(seen,id_route);
   select * into r from public.tuktuk_company_routes where id=id_route and company_id=o.company_id and project_id=o.project_id and order_id=o.id;
   if not found then raise exception 'ROUTE_FORBIDDEN' using errcode='42501';end if;
   expected:=app_private.tuktuk_company_compute_route_order(p.id,b.id,r.id);
   if jsonb_array_length(rr->'legs')<>cardinality(expected) or jsonb_array_length(rr->'geometry') not between 2 and 5000 then raise exception 'PROVIDER_ROUTE_SHAPE_INVALID' using errcode='22023';end if;
   category:=case r.vehicle_type when 'moto' then 'motorcycle' when 'triciclo' then 'tricycle' when 'furgoneta' then 'van' when 'camion' then 'truck' end;
   select x.cargo_capacity_kg,x.cargo_volume_m3,x.cargo_length_cm,x.cargo_width_cm,x.cargo_height_cm into v
    from public.vehicles x where x.project_id=o.project_id and x.id=rr->>'capacity_reference_vehicle_id' and x.category_code=category
    and x.marketplace_status='active' and x.deleted_at is null
    and exists(select 1 from public.vehicle_services vs where vs.project_id=x.project_id and vs.vehicle_id=x.id and vs.enabled and vs.service_code in ('cargo','courier')) for share;
   if not found or v.cargo_capacity_kg is null or v.cargo_capacity_kg not between 0.001 and 1000000
    or v.cargo_volume_m3 is null or v.cargo_volume_m3 not between 0.000000001 and 1000000
    or v.cargo_length_cm is null or v.cargo_length_cm not between 0.1 and 100000
    or v.cargo_width_cm is null or v.cargo_width_cm not between 0.1 and 100000
    or v.cargo_height_cm is null or v.cargo_height_cm not between 0.1 and 100000 then raise exception 'CAPACITY_REFERENCE_UNAVAILABLE' using errcode='22023';end if;
   cap_w:=floor(v.cargo_capacity_kg*1000)::bigint; cap_vol:=floor(v.cargo_volume_m3*1000000000)::bigint;
   cap_l:=floor(v.cargo_length_cm*10)::integer;cap_wi:=floor(v.cargo_width_cm*10)::integer;cap_h:=floor(v.cargo_height_cm*10)::integer;
   select array_agg(z order by z) into max_dims from unnest(array[cap_l,cap_wi,cap_h]) z;
   select sum(x.weight_g)::bigint,sum(x.length_mm::bigint*x.width_mm*x.height_mm)::bigint into load_w,load_vol
   from public.tuktuk_company_route_plan_parcels x where x.plan_id=p.id and x.parcel_id=any(expected);
   if load_w>cap_w or load_vol>cap_vol or exists(select 1 from public.tuktuk_company_route_plan_parcels x where x.plan_id=p.id and x.parcel_id=any(expected)
    and exists(select 1 from (select array_agg(z order by z) as dims from unnest(array[x.length_mm,x.width_mm,x.height_mm]) z) f
    where f.dims[1]>max_dims[1] or f.dims[2]>max_dims[2] or f.dims[3]>max_dims[3]))
    then raise exception 'ROUTE_CAPACITY_EXCEEDED' using errcode='22023';end if;
   -- Each point from the server's Mapbox geometry is bounded to Cuba; snaps at endpoints within roughly 300 m.
   for g in select value from jsonb_array_elements(rr->'geometry') loop
    if jsonb_typeof(g) is distinct from 'object' then raise exception 'INVALID_PROVIDER_GEOMETRY' using errcode='22023';end if;
    if g-array['lat','lon']::text[]<>'{}'::jsonb or jsonb_typeof(g->'lat') is distinct from 'number' or jsonb_typeof(g->'lon') is distinct from 'number'
     or (g->>'lat')::numeric not between 18 and 24.5 or (g->>'lon')::numeric not between -85.5 and -73 then raise exception 'INVALID_PROVIDER_GEOMETRY' using errcode='22023';end if;
   end loop;
   point1:=rr->'geometry'->0; point2:=rr->'geometry'->(jsonb_array_length(rr->'geometry')-1);
   select lat,lon into strict lat1,lon1 from app_private.tuktuk_company_geocode_parcels where batch_id=b.id and parcel_id=expected[cardinality(expected)];
   if abs((point1->>'lat')::numeric-b.pickup_lat)>0.003 or abs((point1->>'lon')::numeric-b.pickup_lon)>0.003
    or abs((point2->>'lat')::numeric-lat1)>0.003 or abs((point2->>'lon')::numeric-lon1)>0.003 then raise exception 'PROVIDER_GEOMETRY_ENDPOINT_MISMATCH' using errcode='22023';end if;
   t:=p.depart_at; total_d:=0; total_sec:=0; i:=0; lat0:=b.pickup_lat;lon0:=b.pickup_lon;
   for leg in select value from jsonb_array_elements(rr->'legs') loop
     i:=i+1;
     if jsonb_typeof(leg) is distinct from 'object' then raise exception 'INVALID_PROVIDER_LEG' using errcode='22023';end if;
     if leg-array['parcel_id','distance_m','duration_seconds']::text[]<>'{}'::jsonb
       or jsonb_typeof(leg->'parcel_id') is distinct from 'string' or coalesce(leg->>'parcel_id','') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
       or jsonb_typeof(leg->'distance_m') is distinct from 'number' or coalesce(leg->>'distance_m','') !~ '^[0-9]{1,6}$'
       or jsonb_typeof(leg->'duration_seconds') is distinct from 'number' or coalesce(leg->>'duration_seconds','') !~ '^[0-9]{1,5}$' then raise exception 'INVALID_PROVIDER_LEG' using errcode='22023';end if;
     u:=(leg->>'parcel_id')::uuid; d:=(leg->>'distance_m')::integer;sec:=(leg->>'duration_seconds')::integer;
     if u<>expected[i] or d not between 0 and 500000 or sec not between 0 and 86400 then raise exception 'PROVIDER_ORDER_OR_METRICS_MISMATCH' using errcode='22023';end if;
     select g1.lat,g1.lon,x.window_start,x.window_end into strict lat1,lon1,ws,we
       from app_private.tuktuk_company_geocode_parcels g1 join public.tuktuk_company_route_plan_parcels x on x.plan_id=p.id and x.parcel_id=g1.parcel_id
       where g1.batch_id=b.id and g1.parcel_id=u;
     if (sec=0 or d=0) and row(lat0,lon0) is distinct from row(lat1,lon1) then raise exception 'PROVIDER_ZERO_LEG_INVALID' using errcode='22023';end if;
     if not exists(select 1 from jsonb_array_elements(rr->'geometry') x where abs((x->>'lat')::numeric-lat1)<=0.003 and abs((x->>'lon')::numeric-lon1)<=0.003) then raise exception 'PROVIDER_GEOMETRY_STOP_MISMATCH' using errcode='22023';end if;
     t:=t+make_interval(secs=>sec); started:=greatest(t,ws);finished:=started+interval '5 minutes'; -- candidate service allowance, not live SLA
     if finished>we or finished>p.depart_at+interval '24 hours' then raise exception 'DELIVERY_WINDOW_INFEASIBLE' using errcode='22023';end if;
     insert into app_private.tuktuk_company_route_proof_stops values(o.company_id,o.project_id,o.id,p.id,b.id,id_proof,r.id,i,u,d,sec,t,started,finished);
     t:=finished; total_d:=total_d+d;total_sec:=total_sec+sec;lat0:=lat1;lon0:=lon1;
   end loop;
   if total_d>500000 or total_sec>86400 then raise exception 'PROVIDER_ROUTE_LIMITS_EXCEEDED' using errcode='22023';end if;
   insert into app_private.tuktuk_company_route_proof_routes values(o.company_id,o.project_id,o.id,p.id,b.id,id_proof,r.id,rr->>'capacity_reference_vehicle_id',category,
    cap_w,cap_vol,cap_l,cap_wi,cap_h,load_w,load_vol,total_d::integer,total_sec::integer,t,rr->'geometry');
 end loop;
 if (select count(*) from app_private.tuktuk_company_route_proof_stops where proof_id=id_proof)<>(select count(*) from public.tuktuk_company_parcels where order_id=o.id) then
  raise exception 'PROVIDER_COVERAGE_MISMATCH' using errcode='22023';end if;
 return id_proof;
end $$;

-- Service-only future dispatch gate, no dispatch performed. No caller-supplied proof data.
create function public.service_tuktuk_company_require_route_proof(p_actor uuid,p_company uuid,p_order uuid,p_plan uuid,p_proof uuid) returns boolean
language plpgsql security definer set search_path='' as $$
declare o public.tuktuk_company_orders%rowtype; p app_private.tuktuk_company_route_proofs%rowtype;
begin
 o:=app_private.tuktuk_company_route_actor_lock(p_actor,p_company,p_order);
 select * into p from app_private.tuktuk_company_route_proofs where id=p_proof and company_id=o.company_id and project_id=o.project_id and order_id=o.id and plan_id=p_plan and actor_user_id=p_actor;
 if not found or p.expires_at<=clock_timestamp() then raise exception 'ROUTE_PROOF_EXPIRED_OR_FORBIDDEN' using errcode='22023';end if;
 if (select count(*) from app_private.tuktuk_company_route_proof_routes where proof_id=p.id)<>(select count(*) from public.tuktuk_company_routes where order_id=o.id)
   or (select count(*) from app_private.tuktuk_company_route_proof_stops where proof_id=p.id)<>(select count(*) from public.tuktuk_company_parcels where order_id=o.id) then
   raise exception 'ROUTE_PROOF_INCOMPLETE' using errcode='22023';end if;
 return true;
end $$;

-- Member reads only its own sanitized route proof (not provider token, private capacity vehicle ID, driver or financial terms).
create function app_private.tuktuk_company_route_proof_view(p_company uuid,p_order uuid,p_plan uuid,p_proof uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare o public.tuktuk_company_orders%rowtype; p app_private.tuktuk_company_route_proofs%rowtype; b app_private.tuktuk_company_geocode_batches%rowtype;
 actor uuid:=app_private.tuktuk_company_actor();
begin
 o:=app_private.tuktuk_company_route_actor_lock(actor,p_company,p_order);
 select * into p from app_private.tuktuk_company_route_proofs where id=p_proof and company_id=o.company_id and project_id=o.project_id and order_id=o.id and plan_id=p_plan and actor_user_id=actor;
 if not found then raise exception 'ROUTE_PROOF_FORBIDDEN' using errcode='42501';end if;
 select * into strict b from app_private.tuktuk_company_geocode_batches where id=p.batch_id;
 return jsonb_build_object('proof_id',p.id,'order_id',o.id,'plan_id',p.plan_id,'created_at',p.created_at,'expires_at',p.expires_at,'fresh',p.expires_at>clock_timestamp(),
 'pickup',jsonb_build_object('lat',b.pickup_lat,'lon',b.pickup_lon,'label',b.pickup_label),
 'routes',(select coalesce(jsonb_agg(jsonb_build_object('route_id',r.route_id,'category_code',r.category_code,
   'distance_m',r.distance_m,'driving_seconds',r.driving_seconds,'completion_at',r.completion_at,'geometry',r.geometry,
   'load_weight_g',r.load_weight_g,'load_volume_mm3',r.load_volume_mm3,
   'stops',(select jsonb_agg(jsonb_build_object('parcel_id',s.parcel_id,'ordinal',s.ordinal,'lat',g.lat,'lon',g.lon,'label',g.label,
     'arrival_at',s.arrival_at,'service_start',s.service_start,'completed_at',s.completed_at) order by s.ordinal)
     from app_private.tuktuk_company_route_proof_stops s join app_private.tuktuk_company_geocode_parcels g on g.batch_id=s.batch_id and g.parcel_id=s.parcel_id
     where s.proof_id=p.id and s.route_id=r.route_id)) order by d.ordinal),'[]'::jsonb)
   from app_private.tuktuk_company_route_proof_routes r join public.tuktuk_company_routes d on d.id=r.route_id where r.proof_id=p.id));
end $$;
create function public.tuktuk_company_route_proof_view(p_company uuid,p_order uuid,p_plan uuid,p_proof uuid) returns jsonb
 language sql security invoker set search_path='' as $$select app_private.tuktuk_company_route_proof_view($1,$2,$3,$4)$$;

do $$declare f record;
begin
 for f in select p.oid::regprocedure as signature,p.proname from pg_proc p join pg_namespace n on n.oid=p.pronamespace
 where n.nspname in ('public','app_private') and p.proname in ('tuktuk_company_route_actor_lock','tuktuk_company_submit_route_plan','tuktuk_company_route_input',
 'tuktuk_company_valid_geocode','tuktuk_company_compute_route_order','tuktuk_company_route_proof_view','service_tuktuk_company_record_geocodes','service_tuktuk_company_route_bundle',
 'service_tuktuk_company_record_route_proof','service_tuktuk_company_require_route_proof')
 loop
  execute format('revoke all on function %s from public,anon,authenticated,service_role',f.signature);
  if f.proname in ('tuktuk_company_submit_route_plan','tuktuk_company_route_input','tuktuk_company_route_proof_view') then
    execute format('grant execute on function %s to authenticated',f.signature);
  elsif f.proname like 'service_tuktuk_company_%' then
    execute format('grant execute on function %s to service_role',f.signature);
  end if;
 end loop;
end $$;


-- exact candidate source tuktuk-company-verified-quote-candidate.sql
-- CANDIDATE ONLY. Proof-bound commercial authorization layer; NOT a migration.
-- Load after access, onboarding, financial prototypes AND server route-proof candidate.
-- Earlier quote-only RPCs are non-operational fixture stages; this layer removes public/direct
-- authenticated access to them and exposes only proof-verified entry points.

-- Existing acceptance gets a composite key so no verified reference can cross tenant/order/quote.
alter table app_private.tuktuk_company_quote_acceptances
 add constraint company_acceptance_scope_unique unique(company_id,project_id,order_id,quote_id);
-- Use actual statement-time audit stamps for the final layer, even in one transaction.
alter table app_private.tuktuk_company_quote_acceptances alter column accepted_at set default clock_timestamp();
alter table app_private.tuktuk_company_order_quotes alter column created_at set default clock_timestamp();

create table app_private.tuktuk_company_verified_quote_bindings (
 quote_id uuid primary key,
 company_id uuid not null, project_id uuid not null, order_id uuid not null, plan_id uuid not null, batch_id uuid not null, proof_id uuid not null unique,
 actor_user_id uuid not null, bound_at timestamptz not null,
 proof_expires_at timestamptz not null check(proof_expires_at>bound_at),
 snapshot_digest bytea not null check(octet_length(snapshot_digest)=32),
 unique(company_id,project_id,order_id,plan_id,batch_id,proof_id,quote_id),
 foreign key(company_id,project_id,order_id,quote_id)
   references app_private.tuktuk_company_order_quotes(company_id,project_id,order_id,id),
 foreign key(company_id,project_id,order_id,plan_id,batch_id,proof_id)
   references app_private.tuktuk_company_route_proofs(company_id,project_id,order_id,plan_id,batch_id,id)
);
create table app_private.tuktuk_company_verified_acceptances (
 order_id uuid primary key, company_id uuid not null, project_id uuid not null, plan_id uuid not null, batch_id uuid not null,
 proof_id uuid not null unique, quote_id uuid not null unique, actor_user_id uuid not null, request_key uuid not null,
 accepted_at timestamptz not null, proof_expires_at timestamptz not null check(accepted_at<proof_expires_at),
 snapshot_digest bytea not null check(octet_length(snapshot_digest)=32),
 unique(company_id,request_key),
 foreign key(company_id,project_id,order_id,plan_id,batch_id,proof_id,quote_id)
   references app_private.tuktuk_company_verified_quote_bindings(company_id,project_id,order_id,plan_id,batch_id,proof_id,quote_id),
 foreign key(company_id,project_id,order_id,quote_id)
   references app_private.tuktuk_company_quote_acceptances(company_id,project_id,order_id,quote_id)
);
create index company_verified_quotes_order_idx on app_private.tuktuk_company_verified_quote_bindings(company_id,order_id,bound_at);
alter table app_private.tuktuk_company_verified_quote_bindings enable row level security;
alter table app_private.tuktuk_company_verified_acceptances enable row level security;
revoke all on app_private.tuktuk_company_verified_quote_bindings,app_private.tuktuk_company_verified_acceptances
 from public,anon,authenticated,service_role;
create trigger company_verified_quote_immutable before update or delete on app_private.tuktuk_company_verified_quote_bindings
 for each row execute function app_private.tuktuk_company_immutable_order_row();
create trigger company_verified_acceptance_immutable before update or delete on app_private.tuktuk_company_verified_acceptances
 for each row execute function app_private.tuktuk_company_immutable_order_row();

-- Recheck proof tenant+actor+plan+immutable structure, not merely a claimed hash or count.
-- Private invocations only, with current actor supplied by authenticated wrapper or verified service.
create function app_private.tuktuk_company_verified_proof(p_actor uuid,p_company uuid,p_order uuid,p_plan uuid,p_proof uuid,p_fresh boolean)
returns app_private.tuktuk_company_route_proofs
language plpgsql security definer set search_path='' as $$
declare o public.tuktuk_company_orders%rowtype; p public.tuktuk_company_route_plans%rowtype;
 e app_private.tuktuk_company_route_proofs%rowtype; b app_private.tuktuk_company_geocode_batches%rowtype;
 stamp timestamptz:=clock_timestamp(); r record;
begin
 o:=app_private.tuktuk_company_route_actor_lock(p_actor,p_company,p_order);
 select * into p from public.tuktuk_company_route_plans
  where id=p_plan and order_id=o.id and company_id=o.company_id and project_id=o.project_id and actor_user_id=p_actor;
 if not found then raise exception 'VERIFIED_PLAN_FORBIDDEN' using errcode='42501';end if;
 select * into e from app_private.tuktuk_company_route_proofs
  where id=p_proof and order_id=o.id and company_id=o.company_id and project_id=o.project_id and plan_id=p.id and actor_user_id=p_actor;
 if not found then raise exception 'VERIFIED_PROOF_FORBIDDEN' using errcode='42501';end if;
 select * into b from app_private.tuktuk_company_geocode_batches where id=e.batch_id and order_id=o.id
  and company_id=o.company_id and project_id=o.project_id and plan_id=p.id and actor_user_id=p_actor;
 if not found or e.created_at<b.created_at or e.expires_at>b.expires_at or e.expires_at>p.depart_at or e.created_at>stamp
  or (coalesce(p_fresh,true) and (e.expires_at<=stamp or b.expires_at<=stamp or p.depart_at<=stamp))
  then raise exception 'VERIFIED_PROOF_STALE_OR_INVALID' using errcode='22023';end if;
 if exists(
   (select id from public.tuktuk_company_parcels where order_id=o.id
    except select parcel_id from public.tuktuk_company_route_plan_parcels where plan_id=p.id)
   union all
   (select parcel_id from public.tuktuk_company_route_plan_parcels where plan_id=p.id
    except select id from public.tuktuk_company_parcels where order_id=o.id)
 ) or exists(
   (select id from public.tuktuk_company_parcels where order_id=o.id
    except select parcel_id from app_private.tuktuk_company_geocode_parcels where batch_id=b.id)
   union all
   (select parcel_id from app_private.tuktuk_company_geocode_parcels where batch_id=b.id
    except select id from public.tuktuk_company_parcels where order_id=o.id)
 ) or exists(
   (select id from public.tuktuk_company_routes where order_id=o.id
    except select route_id from app_private.tuktuk_company_route_proof_routes where proof_id=e.id)
   union all
   (select route_id from app_private.tuktuk_company_route_proof_routes where proof_id=e.id
    except select id from public.tuktuk_company_routes where order_id=o.id)
 ) or exists(
   (select route_id,parcel_id from public.tuktuk_company_route_stops where order_id=o.id
    except select route_id,parcel_id from app_private.tuktuk_company_route_proof_stops where proof_id=e.id)
   union all
   (select route_id,parcel_id from app_private.tuktuk_company_route_proof_stops where proof_id=e.id
    except select route_id,parcel_id from public.tuktuk_company_route_stops where order_id=o.id)
 ) then raise exception 'VERIFIED_PROOF_COVERAGE_MISMATCH' using errcode='22023';end if;
 for r in select id from public.tuktuk_company_routes where order_id=o.id loop
   if (select array_agg(parcel_id order by ordinal) from app_private.tuktuk_company_route_proof_stops where proof_id=e.id and route_id=r.id)
      is distinct from app_private.tuktuk_company_compute_route_order(p.id,b.id,r.id)
    then raise exception 'VERIFIED_STOP_ORDER_MISMATCH' using errcode='22023';end if;
 end loop;
 return e;
end $$;

-- Audit fingerprint over the actual private persisted snapshots; never provided by browser.
-- UTC makes timestamp JSON serialization deterministic across client time zones.
create function app_private.tuktuk_company_verified_snapshot(p_quote uuid,p_proof uuid) returns bytea
language plpgsql stable security definer set search_path='' set timezone='UTC' as $$
declare q app_private.tuktuk_company_order_quotes%rowtype; e app_private.tuktuk_company_route_proofs%rowtype;
begin
 select * into q from app_private.tuktuk_company_order_quotes where id=p_quote;
 if not found then raise exception 'VERIFIED_QUOTE_FORBIDDEN' using errcode='42501';end if;
 select * into e from app_private.tuktuk_company_route_proofs where id=p_proof and company_id=q.company_id and project_id=q.project_id and order_id=q.order_id;
 if not found then raise exception 'VERIFIED_PROOF_FORBIDDEN' using errcode='42501';end if;
 -- Exact row identities, contacts, route assignments, plan facts/windows, approved coordinates,
 -- validated geometry/legs/schedule/capacity, contract version, FX event and all integer-cent accounting lines.
 return sha256(convert_to(jsonb_build_object(
  'quote',to_jsonb(q),'proof',to_jsonb(e),
  'order',(select to_jsonb(o) from public.tuktuk_company_orders o where o.id=q.order_id),
  'parcels',(select jsonb_agg(to_jsonb(x) order by x.id) from public.tuktuk_company_parcels x where x.order_id=q.order_id),
  'routes',(select jsonb_agg(to_jsonb(x) order by x.ordinal) from public.tuktuk_company_routes x where x.order_id=q.order_id),
  'draft_stops',(select jsonb_agg(to_jsonb(x) order by x.route_id,x.ordinal) from public.tuktuk_company_route_stops x where x.order_id=q.order_id),
  'plan',(select to_jsonb(x) from public.tuktuk_company_route_plans x where x.id=e.plan_id),
  'plan_parcels',(select jsonb_agg(to_jsonb(x) order by x.parcel_id) from public.tuktuk_company_route_plan_parcels x where x.plan_id=e.plan_id),
  'batch',(select to_jsonb(x) from app_private.tuktuk_company_geocode_batches x where x.id=e.batch_id),
  'geocodes',(select jsonb_agg(to_jsonb(x) order by x.parcel_id) from app_private.tuktuk_company_geocode_parcels x where x.batch_id=e.batch_id),
  'proof_routes',(select jsonb_agg(to_jsonb(x) order by x.route_id) from app_private.tuktuk_company_route_proof_routes x where x.proof_id=e.id),
  'proof_stops',(select jsonb_agg(to_jsonb(x) order by x.route_id,x.ordinal) from app_private.tuktuk_company_route_proof_stops x where x.proof_id=e.id),
  'quote_lines',(select jsonb_agg(to_jsonb(x) order by x.ordinal) from app_private.tuktuk_company_quote_route_lines x where x.quote_id=q.id))::text,'UTF8'));
end $$;

create function app_private.tuktuk_company_verified_quote_result(b app_private.tuktuk_company_verified_quote_bindings,p_internal boolean)
returns jsonb language plpgsql stable security definer set search_path='' set timezone='UTC' as $$
declare q app_private.tuktuk_company_order_quotes%rowtype; a app_private.tuktuk_company_verified_acceptances%rowtype; result jsonb;
begin
 select * into strict q from app_private.tuktuk_company_order_quotes where id=b.quote_id;
 result:=app_private.tuktuk_company_order_quote_json(q,p_internal)||jsonb_build_object('verified',true,'plan_id',b.plan_id,'route_proof_id',b.proof_id,
 'proof_expires_at',b.proof_expires_at,'bound_at',b.bound_at);
 select * into a from app_private.tuktuk_company_verified_acceptances where quote_id=b.quote_id;
 if found then result:=result||jsonb_build_object('accepted_at',a.accepted_at);end if;
 return result;
end $$;

create function app_private.tuktuk_company_quote_verified_order(p_company uuid,p_order uuid,p_plan uuid,p_proof uuid,p_request_key uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=app_private.tuktuk_company_actor(); e app_private.tuktuk_company_route_proofs%rowtype;
 q app_private.tuktuk_company_order_quotes%rowtype; b app_private.tuktuk_company_verified_quote_bindings%rowtype;
 quote_json jsonb; stamp timestamptz;
begin
 if p_request_key is null then raise exception 'INVALID_QUOTE_KEY' using errcode='22023';end if;
 e:=app_private.tuktuk_company_verified_proof(actor,p_company,p_order,p_plan,p_proof,true);
 -- Existing same quote key can replay only the same already-bound, still-fresh proof/actor.
 select * into q from app_private.tuktuk_company_order_quotes where order_id=p_order and request_key=p_request_key;
 if found then
   select * into b from app_private.tuktuk_company_verified_quote_bindings where quote_id=q.id;
   if not found or b.proof_id<>e.id or b.actor_user_id<>actor or b.plan_id<>p_plan or b.company_id<>p_company then
     raise exception 'VERIFIED_QUOTE_KEY_CONFLICT' using errcode='22023';end if;
   if b.snapshot_digest is distinct from app_private.tuktuk_company_verified_snapshot(q.id,e.id) then
     raise exception 'VERIFIED_SNAPSHOT_MISMATCH' using errcode='22023';end if;
   return app_private.tuktuk_company_verified_quote_result(b,false);
 end if;
 if exists(select 1 from app_private.tuktuk_company_verified_quote_bindings where proof_id=e.id) then
    raise exception 'VERIFIED_PROOF_ALREADY_BOUND' using errcode='55000';end if;
 -- Authoritative existing finance code computes exact server counts, rate event and version, helper gross,
 -- total commission, net driver amount and reconciled route accounting; no caller amount.
 quote_json:=app_private.tuktuk_company_quote_order(p_company,p_order,p_request_key);
 select * into strict q from app_private.tuktuk_company_order_quotes where id=(quote_json->>'quote_id')::uuid and company_id=p_company and order_id=p_order;
 if q.delivery_count<>(select count(*) from app_private.tuktuk_company_route_proof_stops where proof_id=e.id)
    or q.route_count<>(select count(*) from app_private.tuktuk_company_route_proof_routes where proof_id=e.id)
    or exists((select route_id from app_private.tuktuk_company_quote_route_lines where quote_id=q.id except select route_id from app_private.tuktuk_company_route_proof_routes where proof_id=e.id) union all (select route_id from app_private.tuktuk_company_route_proof_routes where proof_id=e.id except select route_id from app_private.tuktuk_company_quote_route_lines where quote_id=q.id))
    or exists(select 1 from app_private.tuktuk_company_quote_route_lines l where l.quote_id=q.id and l.delivery_count<>
      (select count(*) from app_private.tuktuk_company_route_proof_stops s where s.proof_id=e.id and s.route_id=l.route_id))
    then raise exception 'VERIFIED_QUOTE_COUNT_MISMATCH' using errcode='22023';end if;
 stamp:=clock_timestamp();
 if stamp>=e.expires_at then raise exception 'VERIFIED_PROOF_EXPIRED' using errcode='22023';end if;
 insert into app_private.tuktuk_company_verified_quote_bindings(quote_id,company_id,project_id,order_id,plan_id,batch_id,proof_id,actor_user_id,bound_at,proof_expires_at,snapshot_digest)
 values(q.id,q.company_id,q.project_id,q.order_id,e.plan_id,e.batch_id,e.id,actor,stamp,e.expires_at,app_private.tuktuk_company_verified_snapshot(q.id,e.id)) returning * into b;
 return app_private.tuktuk_company_verified_quote_result(b,false);
end $$;

create function app_private.tuktuk_company_accept_verified_quote(p_company uuid,p_order uuid,p_plan uuid,p_proof uuid,p_quote uuid,p_request_key uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=app_private.tuktuk_company_actor(); e app_private.tuktuk_company_route_proofs%rowtype;
 b app_private.tuktuk_company_verified_quote_bindings%rowtype; a app_private.tuktuk_company_verified_acceptances%rowtype;
 commercial app_private.tuktuk_company_quote_acceptances%rowtype; stamp timestamptz;
begin
 if p_request_key is null then raise exception 'INVALID_ACCEPTANCE_KEY' using errcode='22023';end if;
 -- Check membership/actor/exact structure even for a retry of an accepted historical receipt.
 -- Freshness is checked before every NEW acceptance below; a committed exact retry is only a read, no work/money.
 e:=app_private.tuktuk_company_verified_proof(actor,p_company,p_order,p_plan,p_proof,false);
 select * into b from app_private.tuktuk_company_verified_quote_bindings
  where quote_id=p_quote and company_id=p_company and project_id=e.project_id and order_id=p_order and plan_id=p_plan and batch_id=e.batch_id and proof_id=e.id and actor_user_id=actor;
 if not found then raise exception 'VERIFIED_QUOTE_FORBIDDEN' using errcode='42501';end if;
 if b.proof_expires_at is distinct from e.expires_at or b.snapshot_digest is distinct from app_private.tuktuk_company_verified_snapshot(p_quote,e.id)
   then raise exception 'VERIFIED_SNAPSHOT_MISMATCH' using errcode='22023';end if;
 select * into a from app_private.tuktuk_company_verified_acceptances where company_id=p_company and request_key=p_request_key;
 if found then
   if a.order_id<>p_order or a.quote_id<>p_quote or a.proof_id<>p_proof or a.actor_user_id<>actor
      or a.snapshot_digest is distinct from b.snapshot_digest then raise exception 'VERIFIED_ACCEPTANCE_KEY_CONFLICT' using errcode='22023';end if;
   return app_private.tuktuk_company_verified_quote_result(b,false);
 end if;
 if exists(select 1 from app_private.tuktuk_company_quote_acceptances where order_id=p_order) then
   raise exception 'ORDER_ALREADY_ACCEPTED' using errcode='55000';end if;
 stamp:=clock_timestamp();
 if stamp>=e.expires_at or stamp>=b.proof_expires_at then raise exception 'VERIFIED_PROOF_EXPIRED' using errcode='22023';end if;
 -- Base financial guard verifies current contract + exact elTOQUE event at first acceptance, no silent repricing.
 perform app_private.tuktuk_company_accept_quote(p_company,p_order,p_quote,p_request_key);
 select * into strict commercial from app_private.tuktuk_company_quote_acceptances where order_id=p_order and quote_id=p_quote and accepted_by=actor and company_id=p_company;
 if clock_timestamp()>=e.expires_at or commercial.accepted_at>=e.expires_at or commercial.accepted_at<b.bound_at then raise exception 'VERIFIED_PROOF_EXPIRED' using errcode='22023';end if;
 insert into app_private.tuktuk_company_verified_acceptances(order_id,company_id,project_id,plan_id,batch_id,proof_id,quote_id,actor_user_id,request_key,accepted_at,proof_expires_at,snapshot_digest)
 values(p_order,p_company,e.project_id,p_plan,e.batch_id,e.id,p_quote,actor,p_request_key,commercial.accepted_at,b.proof_expires_at,b.snapshot_digest);
 return app_private.tuktuk_company_verified_quote_result(b,false);
end $$;

-- Verified history is tenant-specific and manager sees financial totals only; no proof geodata or addresses.
create function app_private.tuktuk_company_verified_quote_history(p_company uuid,p_order uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype; manager boolean;
begin
 select * into c from public.tuktuk_company_accounts where id=p_company and active;
 if not found then raise exception 'COMPANY_FORBIDDEN' using errcode='42501';end if;
 manager:=app_private.tuktuk_company_manager(c.project_id);
 if not manager and not app_private.tuktuk_company_member(c.id,c.project_id) then raise exception 'COMPANY_FORBIDDEN' using errcode='42501';end if;
 if not exists(select 1 from public.tuktuk_company_orders where id=p_order and company_id=c.id and project_id=c.project_id) then
   raise exception 'ORDER_FORBIDDEN' using errcode='42501';end if;
 return (select coalesce(jsonb_agg(app_private.tuktuk_company_verified_quote_result(b,manager) order by b.bound_at,b.quote_id),'[]'::jsonb)
  from app_private.tuktuk_company_verified_quote_bindings b where b.company_id=c.id and b.project_id=c.project_id and b.order_id=p_order);
end $$;

-- Future dispatch must call this service-only guard, never the preliminary route-proof gate or old quote-only RPC.
-- No actual dispatch, job, vehicle reservation, proof upload, invoice, wallet or driver payment is performed.
-- This gate rechecks live actor/membership/proof freshness and exact accepted snapshot, NOT current rate after acceptance.
create function public.service_tuktuk_company_require_accepted_route_quote(p_actor uuid,p_company uuid,p_order uuid,p_plan uuid,p_proof uuid,p_quote uuid)
returns boolean language plpgsql security definer set search_path='' as $$
declare e app_private.tuktuk_company_route_proofs%rowtype; b app_private.tuktuk_company_verified_quote_bindings%rowtype;
 a app_private.tuktuk_company_verified_acceptances%rowtype; commercial app_private.tuktuk_company_quote_acceptances%rowtype;
begin
 e:=app_private.tuktuk_company_verified_proof(p_actor,p_company,p_order,p_plan,p_proof,true);
 select * into b from app_private.tuktuk_company_verified_quote_bindings
  where quote_id=p_quote and company_id=p_company and project_id=e.project_id and order_id=p_order and plan_id=p_plan and batch_id=e.batch_id and proof_id=e.id and actor_user_id=p_actor;
 if not found then raise exception 'VERIFIED_QUOTE_FORBIDDEN' using errcode='42501';end if;
 select * into a from app_private.tuktuk_company_verified_acceptances
  where order_id=p_order and company_id=p_company and project_id=e.project_id and quote_id=p_quote and proof_id=e.id and actor_user_id=p_actor;
 if not found then raise exception 'VERIFIED_ACCEPTANCE_REQUIRED' using errcode='42501';end if;
 select * into commercial from app_private.tuktuk_company_quote_acceptances where order_id=p_order and company_id=p_company and project_id=e.project_id and quote_id=p_quote;
 if not found or commercial.accepted_by<>p_actor or commercial.accepted_at is distinct from a.accepted_at or commercial.request_key<>a.request_key
    or a.proof_expires_at is distinct from b.proof_expires_at or b.proof_expires_at is distinct from e.expires_at
    or a.snapshot_digest is distinct from b.snapshot_digest or b.snapshot_digest is distinct from app_private.tuktuk_company_verified_snapshot(p_quote,e.id) then
    raise exception 'VERIFIED_SNAPSHOT_MISMATCH' using errcode='22023';end if;
 return true;
end $$;

create function public.tuktuk_company_quote_verified_order(p_company uuid,p_order uuid,p_plan uuid,p_proof uuid,p_request_key uuid) returns jsonb
language sql security invoker set search_path='' as $$select app_private.tuktuk_company_quote_verified_order($1,$2,$3,$4,$5)$$;
create function public.tuktuk_company_accept_verified_quote(p_company uuid,p_order uuid,p_plan uuid,p_proof uuid,p_quote uuid,p_request_key uuid) returns jsonb
language sql security invoker set search_path='' as $$select app_private.tuktuk_company_accept_verified_quote($1,$2,$3,$4,$5,$6)$$;
create function public.tuktuk_company_verified_quote_history(p_company uuid,p_order uuid) returns jsonb
language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_verified_quote_history($1,$2)$$;

-- Financial prototype wrappers can no longer create or accept anything directly in this layered candidate.
revoke all on function public.tuktuk_company_quote_order(uuid,uuid,uuid),public.tuktuk_company_accept_quote(uuid,uuid,uuid,uuid),
 app_private.tuktuk_company_quote_order(uuid,uuid,uuid),app_private.tuktuk_company_accept_quote(uuid,uuid,uuid,uuid)
 from public,anon,authenticated,service_role;
-- Prototype history still provides commercial review, but actual portal must use verified history.
revoke all on function public.service_tuktuk_company_require_route_proof(uuid,uuid,uuid,uuid,uuid) from public,anon,authenticated,service_role;
do $$declare f record;
begin
 for f in select p.oid::regprocedure as signature,p.proname from pg_proc p join pg_namespace n on n.oid=p.pronamespace
 where n.nspname in ('public','app_private') and p.proname in ('tuktuk_company_verified_proof','tuktuk_company_verified_snapshot','tuktuk_company_verified_quote_result',
 'tuktuk_company_quote_verified_order','tuktuk_company_accept_verified_quote','tuktuk_company_verified_quote_history','service_tuktuk_company_require_accepted_route_quote')
 loop
  execute format('revoke all on function %s from public,anon,authenticated,service_role',f.signature);
  if f.proname in ('tuktuk_company_quote_verified_order','tuktuk_company_accept_verified_quote','tuktuk_company_verified_quote_history') then
    execute format('grant execute on function %s to authenticated',f.signature);
  elsif f.proname='service_tuktuk_company_require_accepted_route_quote' then
    execute format('grant execute on function %s to service_role',f.signature);
  end if;
 end loop;
end $$;


-- exact candidate source tuktuk-company-delivery-evidence-candidate.sql
-- CANDIDATE ONLY, no production migration or storage change.
-- Depends on company access/orders candidates. Dispatch must first validate an accepted verified route proof
-- and be explicitly integrated with the existing TukTuk native jobs/assignments. This file exposes NO method
-- to create operational links; only a future reviewed dispatch transaction may insert one. Existing billing
-- modes cannot satisfy the candidate binding. No vehicle, job, wallet, charge, GPS or storage write is made.

create table app_private.tuktuk_company_execution_links (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null, project_id uuid not null, order_id uuid not null, route_id uuid not null, quote_id uuid not null, proof_id uuid not null references app_private.tuktuk_company_verified_acceptances(proof_id),
  native_job_id uuid not null, native_assignment_id uuid not null,
  created_at timestamptz not null default now(),
  unique(route_id), unique(native_job_id), unique(native_assignment_id),
  foreign key(company_id,project_id,order_id,route_id) references public.tuktuk_company_routes(company_id,project_id,order_id,id),
  foreign key(company_id,project_id,order_id,quote_id) references app_private.tuktuk_company_order_quotes(company_id,project_id,order_id,id),
  foreign key(project_id,native_job_id) references public.jobs(project_id,id),
  foreign key(project_id,native_assignment_id) references public.job_assignments(project_id,id)
);
create table app_private.tuktuk_company_delivery_intents (
  id uuid primary key default gen_random_uuid(),
  execution_id uuid not null references app_private.tuktuk_company_execution_links(id),
  parcel_id uuid not null references public.tuktuk_company_parcels(id),
  driver_id uuid not null, request_key uuid not null,
  created_at timestamptz not null default now(), expires_at timestamptz not null,
  check(expires_at>created_at and expires_at<=created_at+interval '15 minutes'),
  unique(execution_id,parcel_id,request_key), unique(id,execution_id,parcel_id)
);
create table app_private.tuktuk_company_delivery_assets (
  intent_id uuid not null references app_private.tuktuk_company_delivery_intents(id),
  kind text not null check(kind in ('signature','photo')),
  object_id uuid not null unique,
  storage_bucket text not null check(storage_bucket='marketplace-media'),
  storage_path text not null unique,
  mime_type text not null,
  byte_size integer not null check(byte_size>0 and byte_size<=5242880),
  sha256 text not null check(sha256 ~ '^[0-9a-f]{64}$'),
  verified_at timestamptz not null default now(),
  check((kind='signature' and mime_type='image/png' and byte_size<=1048576) or (kind='photo' and mime_type='image/jpeg')),
  primary key(intent_id,kind)
);
create table app_private.tuktuk_company_delivery_receipts (
  id uuid primary key default gen_random_uuid(),
  execution_id uuid not null references app_private.tuktuk_company_execution_links(id),
  parcel_id uuid not null references public.tuktuk_company_parcels(id),
  intent_id uuid not null unique, actor_id uuid not null, request_key uuid not null,
  recipient_name text not null check(length(btrim(recipient_name)) between 1 and 120),
  delivered_at timestamptz not null default now(),
  unique(execution_id,parcel_id), unique(execution_id,request_key),
  foreign key(intent_id,execution_id,parcel_id) references app_private.tuktuk_company_delivery_intents(id,execution_id,parcel_id),
  foreign key(intent_id) references app_private.tuktuk_company_delivery_intents(id)
);
alter table app_private.tuktuk_company_execution_links enable row level security;
alter table app_private.tuktuk_company_delivery_intents enable row level security;
alter table app_private.tuktuk_company_delivery_assets enable row level security;
alter table app_private.tuktuk_company_delivery_receipts enable row level security;
revoke all on app_private.tuktuk_company_execution_links,app_private.tuktuk_company_delivery_intents,
 app_private.tuktuk_company_delivery_assets,app_private.tuktuk_company_delivery_receipts from public,anon,authenticated,service_role;
create index tuktuk_company_intents_parcel on app_private.tuktuk_company_delivery_intents(execution_id,parcel_id,expires_at);
create index tuktuk_company_receipts_parcel on app_private.tuktuk_company_delivery_receipts(execution_id,parcel_id);
-- Future audited redaction/retention is an explicit pre-activation gate; ordinary writes cannot rewrite receipts.
create trigger tuktuk_company_receipt_immutable before update or delete on app_private.tuktuk_company_delivery_receipts
 for each row execute function app_private.tuktuk_company_immutable_order_row();
create trigger tuktuk_company_delivery_asset_immutable before update or delete on app_private.tuktuk_company_delivery_assets
 for each row execute function app_private.tuktuk_company_immutable_order_row();

-- Driver is resolved from the canonical native assignment, not caller-supplied vehicle or company role.
-- Gate fails closed against existing real jobs because company_net_paid is a proposed future billing mode.
create function app_private.tuktuk_company_require_execution(p_execution uuid,p_actor uuid,p_in_progress boolean)
returns app_private.tuktuk_company_execution_links language plpgsql security definer set search_path='' as $$
declare x app_private.tuktuk_company_execution_links%rowtype;
begin
 if p_actor is null or not exists(select 1 from auth.users u where u.id=p_actor and u.email_confirmed_at is not null
    and u.deleted_at is null and not u.is_anonymous and coalesce(u.banned_until,'-infinity'::timestamptz)<=now()) then
   raise exception 'DELIVERY_FORBIDDEN' using errcode='42501'; end if;
 select e.* into x from app_private.tuktuk_company_execution_links e
 join public.tuktuk_company_accounts c on c.id=e.company_id and c.project_id=e.project_id and c.active
 join app_private.tuktuk_company_quote_acceptances z on z.order_id=e.order_id and z.company_id=e.company_id and z.project_id=e.project_id and z.quote_id=e.quote_id
 join app_private.tuktuk_company_verified_acceptances va on va.order_id=e.order_id and va.company_id=e.company_id and va.project_id=e.project_id and va.quote_id=e.quote_id and va.proof_id=e.proof_id
 join app_private.tuktuk_company_quote_route_lines l on l.quote_id=e.quote_id and l.route_id=e.route_id and l.order_id=e.order_id
 join public.jobs j on j.id=e.native_job_id and j.project_id=e.project_id
 join public.job_assignments a on a.id=e.native_assignment_id and a.project_id=e.project_id and a.job_id=j.id
 join public.driver_profiles d on d.project_id=e.project_id and d.user_id=a.driver_user_id and d.status='active' and d.suspended_at is null and d.activated_at is not null
 join app_private.marketplace_impulsa_applications imp on imp.project_id=e.project_id and imp.driver_user_id=d.user_id and imp.status='approved'
 join public.vehicles v on v.project_id=e.project_id and v.id=a.vehicle_id and v.deleted_at is null and v.marketplace_status='active'
 where e.id=p_execution and a.driver_user_id=p_actor and a.accepted_at<=now() and not j.is_test and j.test_deleted_at is null
 and j.currency='CUP' and j.final_price=l.driver_net_cup_cents::numeric/100
 and a.billing_mode='company_net_paid' and a.commission_amount_snapshot=0
 and ((p_in_progress and j.status='in_progress' and a.completed_at is null) or
      (not p_in_progress and j.status in ('in_progress','completed','settled')))
 for update of j,a;
 if not found then raise exception 'DELIVERY_FORBIDDEN' using errcode='42501'; end if;
 return x;
end $$;
create function app_private.tuktuk_company_delivery_asset_path(p_intent uuid,p_kind text)
returns text language sql stable security definer set search_path='' as $$
 select 'empresas/'||x.project_id||'/'||x.company_id||'/'||x.route_id||'/'||i.parcel_id||'/'||i.id||'/'||
 case p_kind when 'signature' then 'signature.png' when 'photo' then 'photo.jpg' else null end
 from app_private.tuktuk_company_delivery_intents i join app_private.tuktuk_company_execution_links x on x.id=i.execution_id
 where i.id=p_intent
$$;
-- Only a trusted Edge handler may prepare an intent after verifying the driver's Auth identity.
-- Handler exposes ONLY the opaque intent ID/expiry; private paths stay server-side.
-- Validate and proxy authenticated image upload via existing Storage API with upsert disabled;
-- do not expose a signed upload token that could remain valid for two hours after revocation.
create function public.service_tuktuk_company_prepare_delivery(p_actor uuid,p_execution uuid,p_parcel uuid,p_request uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare x app_private.tuktuk_company_execution_links%rowtype; i app_private.tuktuk_company_delivery_intents%rowtype;
begin
 x:=app_private.tuktuk_company_require_execution(p_execution,p_actor,true);
 if p_request is null or not exists(select 1 from public.tuktuk_company_route_stops s where s.company_id=x.company_id and s.project_id=x.project_id and s.order_id=x.order_id and s.route_id=x.route_id and s.parcel_id=p_parcel) then
   raise exception 'DELIVERY_FORBIDDEN' using errcode='42501'; end if;
 if exists(select 1 from app_private.tuktuk_company_delivery_receipts where execution_id=x.id and parcel_id=p_parcel) then
   raise exception 'ALREADY_DELIVERED' using errcode='22023'; end if;
 select * into i from app_private.tuktuk_company_delivery_intents where execution_id=x.id and parcel_id=p_parcel and request_key=p_request;
 if found then
   if i.driver_id<>p_actor or i.expires_at<=now() then raise exception 'DELIVERY_INTENT_EXPIRED' using errcode='22023';end if;
 else
   if (select count(*) from app_private.tuktuk_company_delivery_intents where execution_id=x.id and parcel_id=p_parcel and expires_at>now())>=3 then raise exception 'DELIVERY_INTENT_LIMIT' using errcode='22023';end if;
   insert into app_private.tuktuk_company_delivery_intents(execution_id,parcel_id,driver_id,request_key,expires_at)
    values(x.id,p_parcel,p_actor,p_request,now()+interval '15 minutes') returning * into i;
 end if;
 return jsonb_build_object('intent_id',i.id,'expires_at',i.expires_at,'bucket','marketplace-media',
   'signature_path',app_private.tuktuk_company_delivery_asset_path(i.id,'signature'),
   'photo_path',app_private.tuktuk_company_delivery_asset_path(i.id,'photo'));
end $$;

-- Called ONLY after Edge retrieves/decodes actual bytes through private Storage API, validates PNG signature is nonblank,
-- photo is normalized JPEG, checks magic/MIME/dimensions/size and calculates SHA-256 server-side.
-- Client metadata and client hash alone are not evidence. DB checks the exact immutable object metadata as an extra guard.
create function public.service_tuktuk_company_verify_delivery_asset(p_actor uuid,p_intent uuid,p_kind text,p_object uuid,p_mime text,p_size integer,p_sha text)
returns boolean language plpgsql security definer set search_path='' as $$
declare i app_private.tuktuk_company_delivery_intents%rowtype; x app_private.tuktuk_company_execution_links%rowtype; path text; a app_private.tuktuk_company_delivery_assets%rowtype;
begin
 select * into i from app_private.tuktuk_company_delivery_intents where id=p_intent;
 if not found or i.driver_id is distinct from p_actor or i.expires_at<=now() then raise exception 'DELIVERY_FORBIDDEN' using errcode='42501';end if;
 x:=app_private.tuktuk_company_require_execution(i.execution_id,p_actor,true);
 if p_kind not in ('signature','photo') or p_kind is null or p_sha is null or p_sha !~ '^[0-9a-f]{64}$' or p_size is null or p_size<=0 or p_size>5242880
   or (p_kind='signature' and (p_mime is distinct from 'image/png' or p_size>1048576))
   or (p_kind='photo' and p_mime is distinct from 'image/jpeg') then raise exception 'DELIVERY_ASSET_INVALID' using errcode='22023';end if;
 path:=app_private.tuktuk_company_delivery_asset_path(i.id,p_kind);
 if not exists(select 1 from storage.objects o where o.id=p_object and o.bucket_id='marketplace-media' and o.name=path
   and o.metadata->>'mimetype'=p_mime and o.metadata->>'size'=p_size::text) then raise exception 'DELIVERY_ASSET_INVALID' using errcode='22023';end if;
 select * into a from app_private.tuktuk_company_delivery_assets where intent_id=i.id and kind=p_kind;
 if found then
   if a.object_id is distinct from p_object or a.sha256 is distinct from p_sha or a.byte_size is distinct from p_size or a.mime_type is distinct from p_mime then
    raise exception 'DELIVERY_ASSET_IMMUTABLE' using errcode='22023';end if;
 else
   insert into app_private.tuktuk_company_delivery_assets(intent_id,kind,object_id,storage_bucket,storage_path,mime_type,byte_size,sha256)
    values(i.id,p_kind,p_object,'marketplace-media',path,p_mime,p_size,p_sha);
 end if;
 return true;
end $$;
create function app_private.tuktuk_company_confirm_delivery(p_execution uuid,p_parcel uuid,p_intent uuid,p_name text,p_request uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=app_private.tuktuk_company_actor(); x app_private.tuktuk_company_execution_links%rowtype; i app_private.tuktuk_company_delivery_intents%rowtype; r app_private.tuktuk_company_delivery_receipts%rowtype;
begin
 x:=app_private.tuktuk_company_require_execution(p_execution,actor,false);
 if p_name is null or length(btrim(p_name)) not between 1 and 120 or p_request is null then raise exception 'DELIVERY_RECIPIENT_REQUIRED' using errcode='22023';end if;
 select * into r from app_private.tuktuk_company_delivery_receipts where execution_id=x.id and request_key=p_request;
 if found then
   if r.parcel_id is distinct from p_parcel or r.intent_id is distinct from p_intent or r.actor_id is distinct from actor or r.recipient_name is distinct from btrim(p_name) then raise exception 'DELIVERY_IDEMPOTENCY_CONFLICT' using errcode='22023';end if;
   return jsonb_build_object('receipt_id',r.id,'delivered_at',r.delivered_at);
 end if;
 x:=app_private.tuktuk_company_require_execution(p_execution,actor,true);
 select * into i from app_private.tuktuk_company_delivery_intents where id=p_intent and execution_id=x.id and parcel_id=p_parcel and driver_id=actor for update;
 if not found or i.expires_at<=now() or not exists(select 1 from public.tuktuk_company_route_stops s where s.company_id=x.company_id and s.project_id=x.project_id and s.order_id=x.order_id and s.route_id=x.route_id and s.parcel_id=p_parcel) then raise exception 'DELIVERY_FORBIDDEN' using errcode='42501';end if;
 if (select count(*) from app_private.tuktuk_company_delivery_assets a join storage.objects o on o.id=a.object_id and o.bucket_id=a.storage_bucket and o.name=a.storage_path and o.metadata->>'mimetype'=a.mime_type and o.metadata->>'size'=a.byte_size::text
   where a.intent_id=i.id and a.kind in ('signature','photo'))<>2 then raise exception 'DELIVERY_SIGNATURE_AND_PHOTO_REQUIRED' using errcode='22023';end if;
 if exists(select 1 from app_private.tuktuk_company_delivery_receipts where execution_id=x.id and parcel_id=p_parcel) then raise exception 'ALREADY_DELIVERED' using errcode='22023';end if;
 insert into app_private.tuktuk_company_delivery_receipts(execution_id,parcel_id,intent_id,actor_id,request_key,recipient_name)
 values(x.id,p_parcel,i.id,actor,p_request,btrim(p_name)) returning * into r;
 return jsonb_build_object('receipt_id',r.id,'delivered_at',r.delivered_at);
end $$;
create function public.tuktuk_company_confirm_delivery(p_execution uuid,p_parcel uuid,p_intent uuid,p_name text,p_request uuid)
returns jsonb language sql security invoker set search_path='' as $$select app_private.tuktuk_company_confirm_delivery($1,$2,$3,$4,$5)$$;

-- Empresa reads receipt metadata only for current active own membership. No signature/photo paths or URLs in this result.
create function app_private.tuktuk_company_list_delivery_receipts(p_company uuid,p_order uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype;
begin
 select * into c from public.tuktuk_company_accounts where id=p_company and active;
 if not found or not app_private.tuktuk_company_member(c.id,c.project_id) or not exists(select 1 from public.tuktuk_company_orders where id=p_order and company_id=c.id and project_id=c.project_id) then raise exception 'COMPANY_FORBIDDEN' using errcode='42501';end if;
 return (select coalesce(jsonb_agg(jsonb_build_object('receipt_id',r.id,'parcel_id',r.parcel_id,'recipient_name',r.recipient_name,'delivered_at',r.delivered_at,'signature',true,'photo',true) order by r.delivered_at,r.id),'[]'::jsonb)
 from app_private.tuktuk_company_delivery_receipts r join app_private.tuktuk_company_execution_links x on x.id=r.execution_id
 where x.company_id=c.id and x.project_id=c.project_id and x.order_id=p_order);
end $$;
create function public.tuktuk_company_list_delivery_receipts(p_company uuid,p_order uuid)
returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_list_delivery_receipts($1,$2)$$;

-- Trusted media proxy only: after verifying JWT, derive actor ID and request one asset of one receipt.
-- Recheck access on every download and stream via Storage API with Cache-Control: no-store;
-- never expose a signed bearer URL, private path, service key or file contents in logs.
create function public.service_tuktuk_company_receipt_asset(p_actor uuid,p_receipt uuid,p_kind text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare asset app_private.tuktuk_company_delivery_assets%rowtype;
begin
 if p_kind not in ('signature','photo') or p_kind is null then raise exception 'DELIVERY_FORBIDDEN' using errcode='42501';end if;
 select a.* into asset from app_private.tuktuk_company_delivery_receipts r
 join app_private.tuktuk_company_execution_links x on x.id=r.execution_id
 join public.tuktuk_company_accounts c on c.id=x.company_id and c.project_id=x.project_id and c.active
 join public.tuktuk_company_memberships m on m.company_id=c.id and m.project_id=c.project_id and m.active and m.user_id=p_actor
 join auth.users u on u.id=m.user_id and u.email_confirmed_at is not null and u.deleted_at is null and not u.is_anonymous and coalesce(u.banned_until,'-infinity'::timestamptz)<=now()
 join app_private.tuktuk_company_delivery_assets a on a.intent_id=r.intent_id and a.kind=p_kind
 join storage.objects o on o.id=a.object_id and o.name=a.storage_path and o.bucket_id=a.storage_bucket and o.metadata->>'mimetype'=a.mime_type and o.metadata->>'size'=a.byte_size::text
 where r.id=p_receipt;
 if not found then raise exception 'DELIVERY_FORBIDDEN' using errcode='42501';end if;
 return jsonb_build_object('bucket',asset.storage_bucket,'path',asset.storage_path,'object_id',asset.object_id,'sha256',asset.sha256,'byte_size',asset.byte_size,'mime_type',asset.mime_type);
end $$;
revoke all on function app_private.tuktuk_company_require_execution(uuid,uuid,boolean),app_private.tuktuk_company_delivery_asset_path(uuid,text) from public,anon,authenticated,service_role;
revoke all on function public.service_tuktuk_company_prepare_delivery(uuid,uuid,uuid,uuid),public.service_tuktuk_company_verify_delivery_asset(uuid,uuid,text,uuid,text,integer,text),public.service_tuktuk_company_receipt_asset(uuid,uuid,text) from public,anon,authenticated,service_role;
grant execute on function public.service_tuktuk_company_prepare_delivery(uuid,uuid,uuid,uuid),public.service_tuktuk_company_verify_delivery_asset(uuid,uuid,text,uuid,text,integer,text),public.service_tuktuk_company_receipt_asset(uuid,uuid,text) to service_role;
revoke all on function app_private.tuktuk_company_confirm_delivery(uuid,uuid,uuid,text,uuid),public.tuktuk_company_confirm_delivery(uuid,uuid,uuid,text,uuid),app_private.tuktuk_company_list_delivery_receipts(uuid,uuid),public.tuktuk_company_list_delivery_receipts(uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function app_private.tuktuk_company_confirm_delivery(uuid,uuid,uuid,text,uuid),public.tuktuk_company_confirm_delivery(uuid,uuid,uuid,text,uuid),app_private.tuktuk_company_list_delivery_receipts(uuid,uuid),public.tuktuk_company_list_delivery_receipts(uuid,uuid) to authenticated;


-- exact candidate source tuktuk-company-native-dispatch-candidate.sql
-- REVIEW ONLY. NOT a migration. Requires entire verified quote and evidence candidate chain.
-- No native jobs, grants, vehicle assignments, wallet reservations, wallet debits, payouts or outbox writes.
-- All functions are internal owner-only. Native integration MUST be atomic, and has no callable entry point here.

create table app_private.tuktuk_company_dispatch_approvals(
 id uuid primary key default gen_random_uuid(), company_id uuid not null,project_id uuid not null,
 order_id uuid not null,route_id uuid not null unique,plan_id uuid not null,proof_id uuid not null,
 quote_id uuid not null,approved_by uuid not null,request_key uuid not null,
 approved_at timestamptz not null default clock_timestamp(),
 unique(project_id,request_key),
 foreign key(company_id,project_id,order_id,route_id) references public.tuktuk_company_routes(company_id,project_id,order_id,id),
 foreign key(company_id,project_id,order_id,quote_id) references app_private.tuktuk_company_order_quotes(company_id,project_id,order_id,id),
 foreign key(proof_id) references app_private.tuktuk_company_verified_acceptances(proof_id)
);
create table app_private.tuktuk_company_native_offers(
 approval_id uuid primary key references app_private.tuktuk_company_dispatch_approvals(id),
 project_id uuid not null,native_job_id uuid not null unique,created_at timestamptz not null default clock_timestamp(),
 foreign key(project_id,native_job_id) references public.jobs(project_id,id)
);
-- This is a discharge-proof payable specification, not a financial ledger or real payment.
create table app_private.tuktuk_company_net_payable_candidates(
 execution_id uuid primary key references app_private.tuktuk_company_execution_links(id),
 project_id uuid not null,native_job_id uuid not null unique,native_assignment_id uuid not null unique,
 driver_user_id uuid not null,net_cup_cents bigint not null check(net_cup_cents>0),
 request_key uuid not null,created_at timestamptz not null default clock_timestamp(),
 unique(project_id,request_key),
 foreign key(project_id,native_job_id) references public.jobs(project_id,id),
 foreign key(project_id,native_assignment_id) references public.job_assignments(project_id,id)
);
create trigger company_execution_link_immutable before update or delete on app_private.tuktuk_company_execution_links
 for each row execute function app_private.tuktuk_company_immutable_order_row();
do $$declare t regclass;begin
 foreach t in array array['app_private.tuktuk_company_dispatch_approvals','app_private.tuktuk_company_native_offers','app_private.tuktuk_company_net_payable_candidates']::regclass[]
 loop execute format('alter table %s enable row level security',t);execute format('revoke all on %s from public,anon,authenticated,service_role',t);
 execute format('create trigger company_dispatch_immutable before update or delete on %s for each row execute function app_private.tuktuk_company_immutable_order_row()',t);end loop;end $$;

-- Admin commercial approval; not public, no job creation. Exact proof must still be fresh on initial approval.
create function app_private.tuktuk_company_dispatch_approve(p_company uuid,p_order uuid,p_plan uuid,p_proof uuid,p_quote uuid,p_route uuid,p_key uuid)
returns uuid language plpgsql security invoker set search_path='' as $$
declare va app_private.tuktuk_company_verified_acceptances%rowtype; a app_private.tuktuk_company_dispatch_approvals%rowtype; actor uuid:=auth.uid();
begin
 if actor is null or p_key is null then raise exception 'DISPATCH_APPROVAL_REQUIRED' using errcode='42501';end if;
 select * into va from app_private.tuktuk_company_verified_acceptances where company_id=p_company and order_id=p_order and plan_id=p_plan and proof_id=p_proof and quote_id=p_quote;
 if not found or not app_private.tuktuk_company_manager(va.project_id) then raise exception 'DISPATCH_APPROVAL_REQUIRED' using errcode='42501';end if;
 -- Serialize within immutable company order, including competing route approval.
 perform 1 from public.tuktuk_company_accounts where id=p_company and project_id=va.project_id and active for update;
 if not found then raise exception 'DISPATCH_APPROVAL_REQUIRED' using errcode='42501';end if;
 perform 1 from public.tuktuk_company_orders where id=p_order and company_id=p_company for update;
 select * into a from app_private.tuktuk_company_dispatch_approvals where project_id=va.project_id and request_key=p_key;
 if found then
  if row(a.company_id,a.order_id,a.plan_id,a.proof_id,a.quote_id,a.route_id,a.approved_by) is distinct from row(p_company,p_order,p_plan,p_proof,p_quote,p_route,actor) then raise exception 'DISPATCH_KEY_REUSED' using errcode='22023';end if;
  return a.id;
 end if;
 if exists(select 1 from app_private.tuktuk_company_dispatch_approvals where route_id=p_route) then raise exception 'ROUTE_ALREADY_APPROVED' using errcode='22023';end if;
 if not public.service_tuktuk_company_require_accepted_route_quote(va.actor_user_id,p_company,p_order,p_plan,p_proof,p_quote)
 or not exists(select 1 from app_private.tuktuk_company_quote_route_lines l join app_private.tuktuk_company_route_proof_routes r on r.route_id=l.route_id and r.proof_id=p_proof and r.plan_id=p_plan where l.quote_id=p_quote and l.route_id=p_route and l.company_id=p_company and l.order_id=p_order and l.project_id=va.project_id and l.driver_net_cup_cents>0)
 then raise exception 'DISPATCH_ROUTE_UNVERIFIED' using errcode='22023';end if;
 insert into app_private.tuktuk_company_dispatch_approvals(company_id,project_id,order_id,route_id,plan_id,proof_id,quote_id,approved_by,request_key)
 values(p_company,va.project_id,p_order,p_route,p_plan,p_proof,p_quote,actor,p_key) returning * into a;
 return a.id;
end $$;
-- Strict private read of the native job specification; caller cannot supply price/commission.
create function app_private.tuktuk_company_native_job_spec(p_approval uuid)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare a app_private.tuktuk_company_dispatch_approvals%rowtype; va app_private.tuktuk_company_verified_acceptances%rowtype; l app_private.tuktuk_company_quote_route_lines%rowtype;r app_private.tuktuk_company_route_proof_routes%rowtype;
begin
 select * into a from app_private.tuktuk_company_dispatch_approvals where id=p_approval;
 if not found then raise exception 'DISPATCH_APPROVAL_REQUIRED' using errcode='42501';end if;
 select * into va from app_private.tuktuk_company_verified_acceptances where order_id=a.order_id and company_id=a.company_id and project_id=a.project_id and proof_id=a.proof_id and quote_id=a.quote_id and plan_id=a.plan_id;
 if not found or not public.service_tuktuk_company_require_accepted_route_quote(va.actor_user_id,a.company_id,a.order_id,a.plan_id,a.proof_id,a.quote_id) then raise exception 'DISPATCH_ROUTE_UNVERIFIED' using errcode='22023';end if;
 select * into strict l from app_private.tuktuk_company_quote_route_lines where quote_id=a.quote_id and route_id=a.route_id;
 select * into strict r from app_private.tuktuk_company_route_proof_routes where proof_id=a.proof_id and route_id=a.route_id;
 return jsonb_build_object('project_id',a.project_id,'route_id',a.route_id,'currency','CUP','final_price',l.driver_net_cup_cents::numeric/100,
 'commission_rate_snapshot',0,'billing_mode','company_net_paid','category_code',r.category_code,'cargo_weight_kg',r.load_weight_g::numeric/1000,'cargo_volume_m3',r.load_volume_mm3::numeric/1000000000,
 'stop_count',l.delivery_count,'support_cup_cents',l.helper_gross_cup_cents,'support_included',true);
end $$;
-- Native publish integration must write the job and link atomically, suppress ordinary feed/outbox BEFORE publication.
-- Candidate only validates and records the link against a synthetic native-shaped job; cannot create one.
create function app_private.tuktuk_company_bind_native_offer(p_approval uuid,p_job uuid)
returns uuid language plpgsql security invoker set search_path='' as $$
declare a app_private.tuktuk_company_dispatch_approvals%rowtype; n app_private.tuktuk_company_native_offers%rowtype; j public.jobs%rowtype; spec jsonb;
begin
 select * into a from app_private.tuktuk_company_dispatch_approvals where id=p_approval for update;
 if not found then raise exception 'DISPATCH_APPROVAL_REQUIRED' using errcode='42501';end if;
 select * into n from app_private.tuktuk_company_native_offers where approval_id=a.id;
 if found then if n.native_job_id<>p_job then raise exception 'NATIVE_OFFER_ALREADY_LINKED' using errcode='22023';end if;return n.native_job_id;end if;
 spec:=app_private.tuktuk_company_native_job_spec(a.id);
 select * into j from public.jobs where project_id=a.project_id and id=p_job for update;
 if not found or j.status<>'published' or j.final_price<>(spec->>'final_price')::numeric or j.currency<>'CUP' or j.commission_rate_snapshot<>0 or j.is_test or j.test_deleted_at is not null or j.service_code not in ('cargo','courier') or j.assigned_driver_user_id is not null or j.assigned_vehicle_id is not null
 or exists(select 1 from public.job_assignments where project_id=a.project_id and job_id=p_job)
 or exists(select 1 from public.commission_reservations where project_id=a.project_id and job_id=p_job)
 or exists(select 1 from public.wallet_transactions where project_id=a.project_id and source_id=p_job::text and source_type in ('job_commission','job_commission_reversal'))
 then raise exception 'NATIVE_OFFER_MISMATCH' using errcode='22023';end if;
 insert into app_private.tuktuk_company_native_offers(approval_id,project_id,native_job_id) values(a.id,a.project_id,p_job);
 return p_job;
end $$;

-- Current positive available wallet balance is eligibility only: no reservation/debit whatsoever.
-- No caller-supplied eligibility flags. Exact vehicle physical capacity rechecked against plan.
create function app_private.tuktuk_company_driver_eligible(p_approval uuid,p_driver uuid,p_vehicle text,p_accepting boolean)
returns boolean language plpgsql security invoker set search_path='' as $$
declare a app_private.tuktuk_company_dispatch_approvals%rowtype; r app_private.tuktuk_company_route_proof_routes%rowtype; v public.vehicles%rowtype; dims integer[];
begin
 select * into a from app_private.tuktuk_company_dispatch_approvals where id=p_approval;
 if not found or p_driver is null then return false;end if;
 if not exists(select 1 from auth.users u where u.id=p_driver and u.email_confirmed_at is not null and u.deleted_at is null and not u.is_anonymous and coalesce(u.banned_until,'-infinity'::timestamptz)<=now())
 or not exists(select 1 from public.driver_profiles d where d.project_id=a.project_id and d.user_id=p_driver and d.status='active' and d.activated_at is not null and d.suspended_at is null)
 or not exists(select 1 from app_private.marketplace_impulsa_applications i where i.project_id=a.project_id and i.driver_user_id=p_driver and i.status='approved')
 or not coalesce(app_private.marketplace_driver_identity_verified_v1(a.project_id,p_driver),false)
 or not coalesce(app_private.marketplace_onboarding_requirements_complete(p_driver,p_vehicle),false)
 or coalesce(app_private.marketplace_wallet_available_balance(a.project_id,p_driver),0)<=0
 or coalesce(app_private.wallet_debt(a.project_id,p_driver),1)<>0
 or not exists(select 1 from public.driver_vehicle_assignments dva where dva.project_id=a.project_id and dva.driver_user_id=p_driver and dva.vehicle_id=p_vehicle and dva.is_active and dva.accepting_jobs and (not p_accepting or dva.is_available))
 then return false;end if;
 select * into r from app_private.tuktuk_company_route_proof_routes where proof_id=a.proof_id and route_id=a.route_id;
 if not found then return false;end if;
 select * into v from public.vehicles where project_id=a.project_id and id=p_vehicle and category_code=r.category_code and marketplace_status='active' and deleted_at is null
 and exists(select 1 from public.vehicle_services vs where vs.project_id=a.project_id and vs.vehicle_id=p_vehicle and vs.enabled and vs.service_code in ('cargo','courier')) for share;
 if not found or v.cargo_capacity_kg is null or v.cargo_volume_m3 is null or v.cargo_length_cm is null or v.cargo_width_cm is null or v.cargo_height_cm is null
 or v.cargo_capacity_kg not between 0.001 and 1000000 or v.cargo_volume_m3 not between 0.000000001 and 1000000
 or v.cargo_length_cm not between 0.1 and 100000 or v.cargo_width_cm not between 0.1 and 100000 or v.cargo_height_cm not between 0.1 and 100000 then return false;end if;
 select array_agg(z order by z) into dims from unnest(array[floor(v.cargo_length_cm*10)::integer,floor(v.cargo_width_cm*10)::integer,floor(v.cargo_height_cm*10)::integer]) z;
 if r.load_weight_g>floor(v.cargo_capacity_kg*1000) or r.load_volume_mm3>floor(v.cargo_volume_m3*1000000000) or exists(
 select 1 from app_private.tuktuk_company_route_proof_stops s join public.tuktuk_company_route_plan_parcels p on p.plan_id=a.plan_id and p.parcel_id=s.parcel_id
 where s.proof_id=a.proof_id and s.route_id=a.route_id and exists(select 1 from (select array_agg(z order by z) as d from unnest(array[p.length_mm,p.width_mm,p.height_mm]) z) q where q.d[1]>dims[1] or q.d[2]>dims[2] or q.d[3]>dims[3]))
 then return false;end if;
 return true;
end $$;

-- Before accepting, native transaction must lock driver vehicle/profile/wallet and job; then recheck all predicates.
-- This private projection is the ONLY offer shape: no contact, USD, FX, gross delivery/total, commission or other tenants.
create function app_private.tuktuk_company_driver_offer_ticket(p_approval uuid,p_vehicle text)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare a app_private.tuktuk_company_dispatch_approvals%rowtype; n app_private.tuktuk_company_native_offers%rowtype; s jsonb; actor uuid:=auth.uid();
begin
 select * into a from app_private.tuktuk_company_dispatch_approvals where id=p_approval;
 select * into n from app_private.tuktuk_company_native_offers where approval_id=p_approval;
 if not found or not app_private.tuktuk_company_driver_eligible(p_approval,actor,p_vehicle,true)
 or not exists(select 1 from public.jobs j where j.project_id=a.project_id and j.id=n.native_job_id and j.status='published' and j.expires_at>clock_timestamp() and j.assigned_driver_user_id is null and j.commission_rate_snapshot=0 and not j.is_test and j.test_deleted_at is null)
 then raise exception 'COMPANY_OFFER_FORBIDDEN' using errcode='42501';end if;
 s:=app_private.tuktuk_company_native_job_spec(a.id);
 if not exists(select 1 from public.jobs j where j.project_id=a.project_id and j.id=n.native_job_id and j.final_price=(s->>'final_price')::numeric and j.currency='CUP' and j.service_code in ('cargo','courier')) or exists(select 1 from public.commission_reservations where project_id=a.project_id and job_id=n.native_job_id) or exists(select 1 from public.wallet_transactions where project_id=a.project_id and source_id=n.native_job_id::text and source_type in ('job_commission','job_commission_reversal')) then raise exception 'COMPANY_OFFER_FORBIDDEN' using errcode='42501';end if;
 return jsonb_build_object('offer_id',n.native_job_id,'currency','CUP','net_cup_cents',((s->>'final_price')::numeric*100)::bigint,
 'support_cup_cents',(s->>'support_cup_cents')::bigint,'support_included',true,'stop_count',(s->>'stop_count')::integer,'vehicle_type',s->>'category_code');
end $$;

-- Native accepted assignment must already exist IN THE SAME future atomic transaction.
-- Never call legacy accept_job for this mode. Recheck actual driver, accepted quote, assignment identity and no financial side effect.
create function app_private.tuktuk_company_bind_native_assignment(p_approval uuid,p_assignment uuid,p_key uuid)
returns uuid language plpgsql security invoker set search_path='' as $$
declare a app_private.tuktuk_company_dispatch_approvals%rowtype; n app_private.tuktuk_company_native_offers%rowtype; x public.job_assignments%rowtype;j public.jobs%rowtype;e app_private.tuktuk_company_execution_links%rowtype; actor uuid:=auth.uid();s jsonb;
begin
 select * into a from app_private.tuktuk_company_dispatch_approvals where id=p_approval for update;
 select * into n from app_private.tuktuk_company_native_offers where approval_id=p_approval;
 if not found or actor is null or p_key is null then raise exception 'COMPANY_ASSIGNMENT_FORBIDDEN' using errcode='42501';end if;
 select * into j from public.jobs where id=n.native_job_id and project_id=a.project_id for update;
 select * into x from public.job_assignments where id=p_assignment and project_id=a.project_id and job_id=j.id for update;
 if not found or x.driver_user_id<>actor or x.acceptance_idempotency_key<>p_key or x.vehicle_id is distinct from j.assigned_vehicle_id or actor is distinct from j.assigned_driver_user_id or x.billing_mode<>'company_net_paid' or x.commission_amount_snapshot<>0 or j.commission_rate_snapshot<>0
 or exists(select 1 from public.commission_reservations where project_id=a.project_id and job_id=j.id)
 or exists(select 1 from public.wallet_transactions where project_id=a.project_id and source_id=j.id::text and source_type in ('job_commission','job_commission_reversal'))
 then raise exception 'COMPANY_ASSIGNMENT_FORBIDDEN' using errcode='42501';end if;
 select * into e from app_private.tuktuk_company_execution_links where route_id=a.route_id;
 if found then if e.native_assignment_id<>p_assignment or e.native_job_id<>j.id or e.quote_id<>a.quote_id or e.proof_id<>a.proof_id then raise exception 'COMPANY_ASSIGNMENT_CONFLICT' using errcode='22023';end if;return e.id;end if;
 s:=app_private.tuktuk_company_native_job_spec(a.id);
 if j.status<>'accepted' or j.final_price<>(s->>'final_price')::numeric or j.currency<>'CUP' or j.is_test or j.test_deleted_at is not null or x.completed_at is not null or x.cancelled_at is not null or x.accepted_at>clock_timestamp()
 or not app_private.tuktuk_company_driver_eligible(p_approval,actor,x.vehicle_id,false) then raise exception 'COMPANY_ASSIGNMENT_FORBIDDEN' using errcode='42501';end if;
 insert into app_private.tuktuk_company_execution_links(company_id,project_id,order_id,route_id,quote_id,proof_id,native_job_id,native_assignment_id)
 values(a.company_id,a.project_id,a.order_id,a.route_id,a.quote_id,a.proof_id,j.id,x.id) returning * into e;return e.id;
end $$;
-- Only assigned driver, only exact proof stop sequence; contact is NEVER in broad offer/job views.
create function app_private.tuktuk_company_assigned_itinerary(p_execution uuid)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare e app_private.tuktuk_company_execution_links%rowtype;b jsonb;actor uuid:=auth.uid();
begin
 select x.* into e from app_private.tuktuk_company_execution_links x
 join app_private.tuktuk_company_dispatch_approvals a on a.route_id=x.route_id and a.quote_id=x.quote_id and a.proof_id=x.proof_id
 join app_private.tuktuk_company_native_offers n on n.approval_id=a.id and n.native_job_id=x.native_job_id
 join public.jobs j on j.id=x.native_job_id and j.project_id=x.project_id
 join public.job_assignments y on y.id=x.native_assignment_id and y.job_id=j.id and y.project_id=j.project_id and y.driver_user_id=actor and y.billing_mode='company_net_paid'
 where x.id=p_execution and actor=j.assigned_driver_user_id
 and exists(select 1 from auth.users u where u.id=actor and u.email_confirmed_at is not null and u.deleted_at is null and not u.is_anonymous and coalesce(u.banned_until,'-infinity'::timestamptz)<=now())
 and exists(select 1 from public.driver_profiles d where d.project_id=x.project_id and d.user_id=actor and d.status='active' and d.activated_at is not null and d.suspended_at is null)
 and app_private.marketplace_driver_identity_verified_v1(x.project_id,actor)
 and exists(select 1 from app_private.tuktuk_company_quote_route_lines l where l.quote_id=x.quote_id and l.route_id=x.route_id and j.final_price=l.driver_net_cup_cents::numeric/100 and j.currency='CUP')
 and j.status in ('accepted','en_route','pickup','in_progress') and y.cancelled_at is null and y.completed_at is null and j.commission_rate_snapshot=0 and y.commission_amount_snapshot=0;
 if not found then raise exception 'COMPANY_ITINERARY_FORBIDDEN' using errcode='42501';end if;
 select jsonb_agg(jsonb_build_object('parcel_id',s.parcel_id,'ordinal',s.ordinal,'recipient_name',p.recipient_name,'address',p.address,'phone',p.phone,'alternate_phone',p.alternate_phone,'reference',p.reference,'lat',g.lat,'lon',g.lon,'scheduled_at',s.service_start) order by s.ordinal) into b
 from app_private.tuktuk_company_route_proof_stops s join public.tuktuk_company_parcels p on p.id=s.parcel_id and p.order_id=e.order_id and p.company_id=e.company_id
 join app_private.tuktuk_company_geocode_parcels g on g.batch_id=s.batch_id and g.parcel_id=s.parcel_id
 where s.proof_id=e.proof_id and s.route_id=e.route_id;
 return jsonb_build_object('execution_id',e.id,'stops',b,'pickup',(select jsonb_build_object('address',p.pickup_address,'lat',g.pickup_lat,'lon',g.pickup_lon) from app_private.tuktuk_company_route_proofs f join public.tuktuk_company_route_plans p on p.id=f.plan_id join app_private.tuktuk_company_geocode_batches g on g.id=f.batch_id where f.id=e.proof_id));
end $$;

-- Reusable pre-completion gate, to be called in native transaction before any finish or recovery.
create function app_private.tuktuk_company_require_all_deliveries(p_execution uuid)
returns boolean language plpgsql security invoker set search_path='' as $$
declare e app_private.tuktuk_company_execution_links%rowtype;j public.jobs%rowtype;x public.job_assignments%rowtype;l app_private.tuktuk_company_quote_route_lines%rowtype;
begin
 select * into e from app_private.tuktuk_company_execution_links where id=p_execution for update;
 if not found then raise exception 'COMPANY_DELIVERIES_REQUIRED' using errcode='22023';end if;
 select * into strict j from public.jobs where project_id=e.project_id and id=e.native_job_id for update;
 select * into strict x from public.job_assignments where project_id=e.project_id and id=e.native_assignment_id and job_id=j.id for update;
 select * into strict l from app_private.tuktuk_company_quote_route_lines where route_id=e.route_id and quote_id=e.quote_id;
 if j.status not in ('in_progress','completed','settled') or x.cancelled_at is not null or j.assigned_driver_user_id is distinct from x.driver_user_id or j.assigned_vehicle_id is distinct from x.vehicle_id or j.final_price<>l.driver_net_cup_cents::numeric/100 or j.currency<>'CUP' or j.commission_rate_snapshot<>0 or x.billing_mode<>'company_net_paid' or x.commission_amount_snapshot<>0 or j.is_test or j.test_deleted_at is not null
 or exists(select 1 from public.commission_reservations where project_id=e.project_id and job_id=j.id)
 or exists(select 1 from public.wallet_transactions where project_id=e.project_id and source_id=j.id::text and source_type in ('job_commission','job_commission_reversal'))
 or (select count(*) from app_private.tuktuk_company_route_proof_stops where proof_id=e.proof_id and route_id=e.route_id)<>l.delivery_count
 or exists(select 1 from app_private.tuktuk_company_route_proof_stops s where s.proof_id=e.proof_id and s.route_id=e.route_id and not exists(
 select 1 from app_private.tuktuk_company_delivery_receipts r where r.execution_id=e.id and r.parcel_id=s.parcel_id and r.actor_id=x.driver_user_id and length(btrim(r.recipient_name))>0 and (select count(*) from app_private.tuktuk_company_delivery_assets z join storage.objects o on o.id=z.object_id and o.bucket_id=z.storage_bucket and o.name=z.storage_path and o.metadata->>'mimetype'=z.mime_type and o.metadata->>'size'=z.byte_size::text where z.intent_id=r.intent_id and z.kind in ('photo','signature'))=2))
 then raise exception 'COMPANY_DELIVERIES_REQUIRED' using errcode='22023';end if;
 return true;
end $$;
-- Post-finish due candidate only. The real finish transaction must run the same evidence gate BEFORE status transition.
-- Never claims payment sent. Cancel/incident/refund/partial delivery has no automatic net payable.
create function app_private.tuktuk_company_record_net_due_candidate(p_execution uuid,p_key uuid)
returns uuid language plpgsql security invoker set search_path='' as $$
declare e app_private.tuktuk_company_execution_links%rowtype;j public.jobs%rowtype;x public.job_assignments%rowtype;l app_private.tuktuk_company_quote_route_lines%rowtype; due app_private.tuktuk_company_net_payable_candidates%rowtype;
begin
 if p_key is null then raise exception 'COMPANY_PAYABLE_FORBIDDEN' using errcode='42501';end if;
 select * into e from app_private.tuktuk_company_execution_links where id=p_execution for update;
 if not found or not exists(select 1 from app_private.tuktuk_company_native_offers n join app_private.tuktuk_company_dispatch_approvals a on a.id=n.approval_id where n.native_job_id=e.native_job_id and a.route_id=e.route_id and a.proof_id=e.proof_id and a.quote_id=e.quote_id) then raise exception 'COMPANY_PAYABLE_FORBIDDEN' using errcode='42501';end if;
 select * into strict j from public.jobs where project_id=e.project_id and id=e.native_job_id for update;
 select * into strict x from public.job_assignments where project_id=e.project_id and id=e.native_assignment_id and job_id=j.id for update;
 select * into strict l from app_private.tuktuk_company_quote_route_lines where route_id=e.route_id and quote_id=e.quote_id;
 if j.status<>'settled' or x.completed_at is null or x.cancelled_at is not null or j.assigned_driver_user_id is distinct from x.driver_user_id or j.assigned_vehicle_id is distinct from x.vehicle_id or j.final_price<>l.driver_net_cup_cents::numeric/100 or j.currency<>'CUP' or j.commission_rate_snapshot<>0 or x.billing_mode<>'company_net_paid' or x.commission_amount_snapshot<>0 or j.is_test or j.test_deleted_at is not null
 or exists(select 1 from public.commission_reservations where project_id=e.project_id and job_id=j.id)
 or exists(select 1 from public.wallet_transactions where project_id=e.project_id and source_id=j.id::text and source_type in ('job_commission','job_commission_reversal'))
 or (select count(*) from app_private.tuktuk_company_route_proof_stops where proof_id=e.proof_id and route_id=e.route_id)<>l.delivery_count
 or exists(select 1 from app_private.tuktuk_company_route_proof_stops s where s.proof_id=e.proof_id and s.route_id=e.route_id and not exists(
 select 1 from app_private.tuktuk_company_delivery_receipts r where r.execution_id=e.id and r.parcel_id=s.parcel_id and r.actor_id=x.driver_user_id and length(btrim(r.recipient_name))>0 and (select count(*) from app_private.tuktuk_company_delivery_assets z where z.intent_id=r.intent_id and z.kind in ('photo','signature'))=2))
 then raise exception 'COMPANY_PAYABLE_PRECONDITION_FAILED' using errcode='22023';end if;
 perform app_private.tuktuk_company_require_all_deliveries(e.id);
 select * into due from app_private.tuktuk_company_net_payable_candidates where execution_id=e.id;
 if found then if due.request_key<>p_key then raise exception 'COMPANY_PAYABLE_ALREADY_RECORDED' using errcode='22023';end if;return due.execution_id;end if;
 insert into app_private.tuktuk_company_net_payable_candidates(execution_id,project_id,native_job_id,native_assignment_id,driver_user_id,net_cup_cents,request_key)
 values(e.id,e.project_id,j.id,x.id,x.driver_user_id,l.driver_net_cup_cents,p_key);return e.id;
end $$;
do $$declare f record;begin
 for f in select p.oid::regprocedure as sig from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='app_private' and p.proname in ('tuktuk_company_dispatch_approve','tuktuk_company_native_job_spec','tuktuk_company_bind_native_offer','tuktuk_company_driver_eligible','tuktuk_company_driver_offer_ticket','tuktuk_company_bind_native_assignment','tuktuk_company_assigned_itinerary','tuktuk_company_require_all_deliveries','tuktuk_company_record_net_due_candidate')
 loop execute format('revoke all on function %s from public,anon,authenticated,service_role',f.sig);end loop;
end $$;


-- exact candidate source tuktuk-company-verified-roster-candidate.sql
-- CANDIDATE ONLY. Read-only approved-route driver roster; depends on #546 proof/quote/approval.
-- No native jobs, assignments, offers, wallet writes, contact details, or grants to callers.

create function app_private.tuktuk_company_admin_verified_roster(p_project uuid,p_approval uuid,p_prefix text default '',p_limit integer default 20)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare a app_private.tuktuk_company_dispatch_approvals%rowtype; va app_private.tuktuk_company_verified_acceptances%rowtype;
 r app_private.tuktuk_company_route_proof_routes%rowtype; p public.tuktuk_company_route_plans%rowtype;
 e app_private.tuktuk_company_route_proofs%rowtype; b app_private.tuktuk_company_geocode_batches%rowtype;
 q text:=lower(btrim(coalesce(p_prefix,''))); result jsonb;
begin
 if not app_private.tuktuk_company_manager(p_project) then raise exception 'ROSTER_FORBIDDEN' using errcode='42501';end if;
 if p_limit is null or p_limit not between 1 and 20 or length(q)>80 or length(q)=1 then raise exception 'ROSTER_QUERY_INVALID' using errcode='22023';end if;
 select * into a from app_private.tuktuk_company_dispatch_approvals where id=p_approval and project_id=p_project;
 if not found or exists(select 1 from app_private.tuktuk_company_native_offers o where o.approval_id=a.id)
 or exists(select 1 from app_private.tuktuk_company_execution_links l where l.project_id=a.project_id and l.route_id=a.route_id)
 then raise exception 'ROSTER_APPROVAL_UNAVAILABLE' using errcode='42501';end if;
 select * into va from app_private.tuktuk_company_verified_acceptances where company_id=a.company_id and project_id=a.project_id and order_id=a.order_id and plan_id=a.plan_id and proof_id=a.proof_id and quote_id=a.quote_id;
 if not found then raise exception 'ROSTER_APPROVAL_UNAVAILABLE' using errcode='42501';end if;
 select * into e from app_private.tuktuk_company_route_proofs where id=a.proof_id and company_id=a.company_id and project_id=a.project_id and order_id=a.order_id and plan_id=a.plan_id and actor_user_id=va.actor_user_id and expires_at>statement_timestamp();
 if not found then raise exception 'ROSTER_PROOF_STALE' using errcode='22023';end if;
 select * into p from public.tuktuk_company_route_plans where id=a.plan_id and company_id=a.company_id and project_id=a.project_id and order_id=a.order_id and actor_user_id=va.actor_user_id and depart_at>statement_timestamp();
 if not found then raise exception 'ROSTER_PROOF_STALE' using errcode='22023';end if;
 select * into b from app_private.tuktuk_company_geocode_batches where id=e.batch_id and company_id=a.company_id and project_id=a.project_id and order_id=a.order_id and plan_id=p.id and actor_user_id=va.actor_user_id and expires_at>statement_timestamp();
 if not found or e.expires_at>b.expires_at or e.expires_at>p.depart_at or e.created_at>statement_timestamp()
 or va.proof_expires_at is distinct from e.expires_at
 or va.snapshot_digest is distinct from app_private.tuktuk_company_verified_snapshot(a.quote_id,a.proof_id)
 or not exists(select 1 from app_private.tuktuk_company_verified_quote_bindings x where x.quote_id=a.quote_id and x.company_id=a.company_id and x.project_id=a.project_id and x.order_id=a.order_id and x.plan_id=a.plan_id and x.proof_id=a.proof_id and x.batch_id=b.id and x.actor_user_id=va.actor_user_id and x.snapshot_digest=va.snapshot_digest and x.proof_expires_at=e.expires_at)
 or not exists(select 1 from app_private.tuktuk_company_quote_acceptances x where x.quote_id=a.quote_id and x.company_id=a.company_id and x.project_id=a.project_id and x.order_id=a.order_id and x.accepted_by=va.actor_user_id and x.request_key=va.request_key and x.accepted_at=va.accepted_at)
 or not exists(select 1 from public.tuktuk_company_accounts c join public.tuktuk_company_memberships m on m.company_id=c.id and m.project_id=c.project_id join auth.users u on u.id=m.user_id where c.id=a.company_id and c.project_id=a.project_id and c.active and m.user_id=va.actor_user_id and m.active and m.role='empresa' and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=statement_timestamp())
 then raise exception 'ROSTER_PROOF_INVALID' using errcode='42501';end if;
 select * into r from app_private.tuktuk_company_route_proof_routes where proof_id=a.proof_id and route_id=a.route_id and project_id=a.project_id and company_id=a.company_id and order_id=a.order_id and plan_id=p.id and batch_id=b.id;
 if not found or r.completion_at<=p.depart_at then raise exception 'ROSTER_PROOF_INVALID' using errcode='42501';end if;
 -- First bound the matching category/active/verified/approved pool, then run wallet/
 -- dimensional/window checks against at most 100 vehicles. Explicit incomplete marker.
 with pool as materialized (
 select d.user_id,v.id as vehicle_id,v.category_code,trim(pr.display_name) as display_name,
  v.cargo_capacity_kg,v.cargo_volume_m3,v.cargo_length_cm,v.cargo_width_cm,v.cargo_height_cm
 from public.driver_profiles d
 join auth.users u on u.id=d.user_id
 join public.profiles pr on pr.id=d.user_id
 join public.driver_vehicle_assignments dva on dva.project_id=d.project_id and dva.driver_user_id=d.user_id
 join public.vehicles v on v.project_id=dva.project_id and v.id=dva.vehicle_id and v.owner_user_id=d.user_id
 join public.vehicle_categories vc on vc.project_id=v.project_id and vc.code=v.category_code
 where d.project_id=a.project_id and d.status='active' and d.activated_at is not null and d.suspended_at is null
 and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=statement_timestamp()
 and dva.is_active and dva.accepting_jobs and dva.is_available and vc.active and v.category_code=r.category_code and v.marketplace_status='active' and v.deleted_at is null
 and length(btrim(pr.display_name))>0 and (q='' or left(lower(trim(pr.display_name)),length(q))=q)
 and exists(select 1 from public.vehicle_services vs where vs.project_id=v.project_id and vs.vehicle_id=v.id and vs.enabled and vs.service_code in ('cargo','courier'))
 and exists(select 1 from app_private.marketplace_impulsa_applications i where i.project_id=d.project_id and i.driver_user_id=d.user_id and i.status='approved')
 and v.cargo_capacity_kg between 0.001 and 1000000 and v.cargo_volume_m3 between 0.000000001 and 1000000
 and v.cargo_length_cm between 0.1 and 100000 and v.cargo_width_cm between 0.1 and 100000 and v.cargo_height_cm between 0.1 and 100000
 and r.load_weight_g<=floor(v.cargo_capacity_kg*1000) and r.load_volume_mm3<=floor(v.cargo_volume_m3*1000000000)
 order by trim(pr.display_name),d.user_id,v.id limit 101
 ), bounded as materialized (select * from pool order by display_name,user_id,vehicle_id limit 100),
 eligible as materialized (
 select x.user_id,x.vehicle_id,x.category_code,x.display_name from bounded x
 cross join lateral (select array_agg(z order by z) dims from unnest(array[floor(x.cargo_length_cm*10)::integer,floor(x.cargo_width_cm*10)::integer,floor(x.cargo_height_cm*10)::integer]) z) cargo
 where coalesce(app_private.marketplace_driver_identity_verified_v1(a.project_id,x.user_id),false)
 and coalesce(app_private.marketplace_onboarding_requirements_complete(x.user_id,x.vehicle_id),false)
 and coalesce(app_private.marketplace_wallet_available_balance(a.project_id,x.user_id),0)>0 and coalesce(app_private.wallet_debt(a.project_id,x.user_id),1)=0
 and not exists(select 1 from app_private.tuktuk_company_route_proof_stops s join public.tuktuk_company_route_plan_parcels pp on pp.plan_id=a.plan_id and pp.parcel_id=s.parcel_id cross join lateral(select array_agg(z order by z) d from unnest(array[pp.length_mm,pp.width_mm,pp.height_mm]) z) package
 where s.proof_id=a.proof_id and s.route_id=a.route_id and (package.d[1]>cargo.dims[1] or package.d[2]>cargo.dims[2] or package.d[3]>cargo.dims[3]))
 and not exists(select 1 from public.job_assignments j where j.project_id=a.project_id and (j.driver_user_id=x.user_id or j.vehicle_id=x.vehicle_id) and j.completed_at is null and j.cancelled_at is null)
 and not exists(select 1 from app_private.marketplace_scheduled_assignments s where s.project_id=a.project_id and s.driver_id=x.user_id and s.status in ('pending','accepted') and s.cancelled_at is null
 and s.pickup_at<r.completion_at and s.pickup_at+make_interval(mins=>s.duration_minutes)>p.depart_at)
 and not exists(select 1 from app_private.marketplace_open_scheduled_offers s where s.project_id=a.project_id and (s.claimed_driver_id=x.user_id or s.claimed_vehicle_id=x.vehicle_id) and s.status in ('claiming','claimed') and s.cancelled_at is null
 and s.pickup_at<r.completion_at and s.pickup_at+make_interval(mins=>s.duration_minutes)>p.depart_at)
 order by x.display_name,x.user_id,x.vehicle_id limit (p_limit+1)
 )
 select jsonb_build_object('approval_id',a.id,'route_id',a.route_id,'snapshot_only',true,'checked_at',statement_timestamp(),'truncated',(select count(*)>100 from pool) or (select count(*)>p_limit from eligible),
 'candidates',(select coalesce(jsonb_agg(jsonb_build_object('driver_id',z.user_id,'display_name',z.display_name,'vehicle_id',z.vehicle_id,'category_code',z.category_code) order by z.display_name,z.user_id,z.vehicle_id),'[]'::jsonb) from (select * from eligible order by display_name,user_id,vehicle_id limit p_limit) z)) into result;
 return result;
end $$;
create function public.admin_tuktuk_company_verified_roster(p_project uuid,p_approval uuid,p_prefix text default '',p_limit integer default 20)
returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_admin_verified_roster($1,$2,$3,$4)$$;
-- No callable grant before approved route/native activation review, even service_role.
revoke all on function app_private.tuktuk_company_admin_verified_roster(uuid,uuid,text,integer),public.admin_tuktuk_company_verified_roster(uuid,uuid,text,integer) from public,anon,authenticated,service_role;


-- exact candidate source tuktuk-company-personal-selection-candidate.sql
-- CANDIDATE ONLY. Depends on #560 and #546. Personal selection/daily allowance
-- intent only; no native job, reservation, payment, wallet, notification or grants.

create table app_private.tuktuk_company_personal_selection_candidates(
 approval_id uuid primary key references app_private.tuktuk_company_dispatch_approvals(id),
 company_id uuid not null,project_id uuid not null,driver_id uuid not null,vehicle_id text not null,
 service_day date not null,request_key uuid not null,actor uuid not null,
 accepted_quote_id uuid not null,accepted_digest bytea not null,
 helper_gross_cup_cents bigint not null check(helper_gross_cup_cents>=0),
 driver_net_cup_cents bigint not null check(driver_net_cup_cents>0),
 recorded_at timestamptz not null default clock_timestamp(),unique(project_id,request_key)
);
create table app_private.tuktuk_company_daily_helper_candidates(
 project_id uuid not null,driver_id uuid not null,service_day date not null,company_id uuid not null,
 first_approval_id uuid not null unique references app_private.tuktuk_company_dispatch_approvals(id),
 helper_gross_cup_cents bigint not null check(helper_gross_cup_cents>=0),
 recorded_at timestamptz not null default clock_timestamp(),primary key(project_id,driver_id,service_day)
);
alter table app_private.tuktuk_company_personal_selection_candidates enable row level security;
alter table app_private.tuktuk_company_daily_helper_candidates enable row level security;
revoke all on app_private.tuktuk_company_personal_selection_candidates,app_private.tuktuk_company_daily_helper_candidates from public,anon,authenticated,service_role;
create trigger company_personal_selection_immutable before update or delete on app_private.tuktuk_company_personal_selection_candidates for each row execute function app_private.tuktuk_company_immutable_order_row();
create trigger company_daily_helper_immutable before update or delete on app_private.tuktuk_company_daily_helper_candidates for each row execute function app_private.tuktuk_company_immutable_order_row();

create function app_private.tuktuk_company_daily_helper_expected(p_existing_company uuid,p_existing_approval uuid,p_existing_gross bigint,p_company uuid,p_approval uuid,p_contract_helper bigint)
returns bigint language plpgsql immutable set search_path='' as $$
begin
 if p_company is null or p_approval is null or p_contract_helper is null or p_contract_helper<0
 or (p_existing_company is not null and (p_existing_approval is null or p_existing_gross is null or p_existing_gross<0)) then raise exception 'SELECTION_INVALID' using errcode='22023';end if;
 if p_existing_company is null then return p_contract_helper;end if;
 -- Single-company pilot: cross-company allocation deliberately unresolved; fail closed.
 if p_existing_company<>p_company then raise exception 'HELPER_DAY_COMPANY_CONFLICT' using errcode='22023';end if;
 if p_existing_approval=p_approval then return p_existing_gross;end if;
 return 0;
end $$;
create function app_private.tuktuk_company_personal_selection_preview(p_project uuid,p_approval uuid,p_driver uuid,p_vehicle text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare a app_private.tuktuk_company_dispatch_approvals%rowtype; q app_private.tuktuk_company_order_quotes%rowtype;
 l app_private.tuktuk_company_quote_route_lines%rowtype; d app_private.tuktuk_company_daily_helper_candidates%rowtype;
 day date; driver_name text; eligible jsonb; expected bigint;
begin
 if not app_private.tuktuk_company_manager(p_project) or p_driver is null or p_vehicle is null then raise exception 'SELECTION_FORBIDDEN' using errcode='42501';end if;
 select * into a from app_private.tuktuk_company_dispatch_approvals where id=p_approval and project_id=p_project;
 if not found then raise exception 'SELECTION_FORBIDDEN' using errcode='42501';end if;
 -- Require that exact driver+vehicle appear in bounded authoritative approved-proof roster,
 -- not an arbitrary authenticated account or synthetic slot. Ambiguous/truncated search
 -- fails closed rather than authorizing a pair absent from the validated list.
 select btrim(display_name) into driver_name from public.profiles where id=p_driver;
 if driver_name is null or length(driver_name)<2 or length(driver_name)>80 then raise exception 'SELECTION_DRIVER_UNAVAILABLE' using errcode='42501';end if;
 eligible:=app_private.tuktuk_company_admin_verified_roster(p_project,p_approval,driver_name,20);
 if eligible->>'snapshot_only'<>'true' or not exists(select 1 from jsonb_array_elements(eligible->'candidates') x where x->>'driver_id'=p_driver::text and x->>'vehicle_id'=p_vehicle) then raise exception 'SELECTION_DRIVER_UNAVAILABLE' using errcode='42501';end if;
 select (p.depart_at at time zone 'America/Havana')::date into day from public.tuktuk_company_route_plans p where p.id=a.plan_id and p.company_id=a.company_id and p.project_id=a.project_id and p.order_id=a.order_id;
 if day is null then raise exception 'SELECTION_FORBIDDEN' using errcode='42501';end if;
 select * into q from app_private.tuktuk_company_order_quotes where id=a.quote_id and project_id=p_project and company_id=a.company_id and order_id=a.order_id;
 if not found then raise exception 'SELECTION_FORBIDDEN' using errcode='42501';end if;
 select * into l from app_private.tuktuk_company_quote_route_lines where quote_id=q.id and route_id=a.route_id and project_id=p_project and company_id=a.company_id and order_id=a.order_id;
 if not found then raise exception 'SELECTION_FORBIDDEN' using errcode='42501';end if;
 select * into d from app_private.tuktuk_company_daily_helper_candidates where project_id=p_project and driver_id=p_driver and service_day=day;
 expected:=app_private.tuktuk_company_daily_helper_expected(d.company_id,d.first_approval_id,d.helper_gross_cup_cents,a.company_id,a.id,q.helper_cup_cents_per_route);
 -- Do NOT recompute per-route commissions independently: accepted quote carries
 -- cumulative cent allocation across all lines; a differing helper needs new accepted snapshot.
 return jsonb_build_object('approval_id',a.id,'route_id',a.route_id,'driver_id',p_driver,'vehicle_id',p_vehicle,'service_day',day,
 'accepted_helper_cup_cents',l.helper_gross_cup_cents,'expected_helper_cup_cents',expected,
 'requires_requote',l.helper_gross_cup_cents<>expected,'candidate_only',true);
end $$;
create function app_private.tuktuk_company_record_personal_selection(p_project uuid,p_approval uuid,p_driver uuid,p_vehicle text,p_key uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare a app_private.tuktuk_company_dispatch_approvals%rowtype; old app_private.tuktuk_company_personal_selection_candidates%rowtype;
 va app_private.tuktuk_company_verified_acceptances%rowtype; l app_private.tuktuk_company_quote_route_lines%rowtype;
 day date; data jsonb; allocation app_private.tuktuk_company_daily_helper_candidates%rowtype; contract_helper bigint; actor uuid:=app_private.tuktuk_company_actor();
begin
 if actor is null or not app_private.tuktuk_company_manager(p_project) or p_key is null or p_driver is null or p_vehicle is null then raise exception 'SELECTION_FORBIDDEN' using errcode='42501';end if;
 select * into a from app_private.tuktuk_company_dispatch_approvals where id=p_approval and project_id=p_project for update;
 if not found then raise exception 'SELECTION_FORBIDDEN' using errcode='42501';end if;
 select * into old from app_private.tuktuk_company_personal_selection_candidates where project_id=p_project and request_key=p_key;
 if found then
  if row(old.approval_id,old.driver_id,old.vehicle_id,old.actor) is distinct from row(a.id,p_driver,p_vehicle,actor) then raise exception 'SELECTION_KEY_CONFLICT' using errcode='22023';end if;
  return old.approval_id;
 end if;
 if exists(select 1 from app_private.tuktuk_company_personal_selection_candidates where approval_id=a.id) then raise exception 'SELECTION_ALREADY_RECORDED' using errcode='22023';end if;
 select (p.depart_at at time zone 'America/Havana')::date into day from public.tuktuk_company_route_plans p where p.id=a.plan_id and p.company_id=a.company_id and p.project_id=a.project_id and p.order_id=a.order_id;
 if day is null then raise exception 'SELECTION_FORBIDDEN' using errcode='42501';end if;
 -- Serialize allocation across different routes/companies, including absent first row.
 perform pg_advisory_xact_lock(hashtextextended(p_project::text||':'||p_driver::text||':'||(day-date '2000-01-01')::text,0));
 data:=app_private.tuktuk_company_personal_selection_preview(p_project,p_approval,p_driver,p_vehicle);
 if data->>'requires_requote'<>'false' then raise exception 'SELECTION_FRESH_ACCEPTED_QUOTE_REQUIRED' using errcode='22023';end if;
 select * into va from app_private.tuktuk_company_verified_acceptances where proof_id=a.proof_id and quote_id=a.quote_id and company_id=a.company_id and project_id=a.project_id and order_id=a.order_id and plan_id=a.plan_id;
 if not found then raise exception 'SELECTION_FORBIDDEN' using errcode='42501';end if;
 select * into l from app_private.tuktuk_company_quote_route_lines where quote_id=a.quote_id and route_id=a.route_id and company_id=a.company_id and project_id=a.project_id and order_id=a.order_id;
 if not found or l.driver_net_cup_cents<=0 then raise exception 'SELECTION_FORBIDDEN' using errcode='42501';end if;
 insert into app_private.tuktuk_company_daily_helper_candidates(project_id,driver_id,service_day,company_id,first_approval_id,helper_gross_cup_cents)
 values(p_project,p_driver,day,a.company_id,a.id,l.helper_gross_cup_cents)
 on conflict(project_id,driver_id,service_day) do nothing;
 select * into allocation from app_private.tuktuk_company_daily_helper_candidates where project_id=p_project and driver_id=p_driver and service_day=day for update;
 select helper_cup_cents_per_route into strict contract_helper from app_private.tuktuk_company_order_quotes where id=a.quote_id;
 if allocation.project_id is null or l.helper_gross_cup_cents<>app_private.tuktuk_company_daily_helper_expected(allocation.company_id,allocation.first_approval_id,allocation.helper_gross_cup_cents,a.company_id,a.id,contract_helper) then raise exception 'SELECTION_FRESH_ACCEPTED_QUOTE_REQUIRED' using errcode='22023';end if;
 insert into app_private.tuktuk_company_personal_selection_candidates(approval_id,company_id,project_id,driver_id,vehicle_id,service_day,request_key,actor,accepted_quote_id,accepted_digest,helper_gross_cup_cents,driver_net_cup_cents)
 values(a.id,a.company_id,a.project_id,p_driver,p_vehicle,day,p_key,actor,a.quote_id,va.snapshot_digest,l.helper_gross_cup_cents,l.driver_net_cup_cents);
 return a.id;
end $$;
revoke all on function app_private.tuktuk_company_daily_helper_expected(uuid,uuid,bigint,uuid,uuid,bigint),app_private.tuktuk_company_personal_selection_preview(uuid,uuid,uuid,text),app_private.tuktuk_company_record_personal_selection(uuid,uuid,uuid,text,uuid) from public,anon,authenticated,service_role;


-- exact candidate source tuktuk-company-quote-revision-v2-candidate.sql
-- CANDIDATE ONLY: immutable quote revision v2; requires #561/#560/#546.
-- No operational mode, assignments, payment, actual allocation or granted endpoint.

create table app_private.tuktuk_company_quote_revisions_v2(
 id uuid primary key default gen_random_uuid(),company_id uuid not null,project_id uuid not null,order_id uuid not null,
 v1_quote_id uuid not null references app_private.tuktuk_company_order_quotes(id),proof_id uuid not null,
 revision integer not null check(revision>0),previous_id uuid references app_private.tuktuk_company_quote_revisions_v2(id),
 proposal_key uuid not null,proposed_by uuid not null,inputs jsonb not null,
 contract_version integer not null,usd_cents_per_delivery integer not null,exchange_rate numeric not null,exchange_updated_at timestamptz not null,
 helper_contract_cents bigint not null,commission_bps integer not null,
 delivery_cup_cents bigint not null,helper_cup_cents bigint not null,gross_cup_cents bigint not null,fee_cup_cents bigint not null,net_cup_cents bigint not null,
 created_at timestamptz not null default clock_timestamp(),
 unique(order_id,revision),unique(project_id,proposal_key),
 check(gross_cup_cents=delivery_cup_cents+helper_cup_cents),check(net_cup_cents=gross_cup_cents-fee_cup_cents),
 check(fee_cup_cents=round(gross_cup_cents::numeric*commission_bps/10000)::bigint)
);
create table app_private.tuktuk_company_quote_revision_lines_v2(
 revision_id uuid not null references app_private.tuktuk_company_quote_revisions_v2(id),
 route_id uuid not null,approval_id uuid not null references app_private.tuktuk_company_dispatch_approvals(id),ordinal integer not null,
 driver_id uuid not null,vehicle_id text not null,service_day date not null,delivery_count integer not null,
 delivery_cup_cents bigint not null,helper_cup_cents bigint not null,gross_cup_cents bigint not null,fee_cup_cents bigint not null,net_cup_cents bigint not null,
 primary key(revision_id,route_id),unique(revision_id,driver_id),unique(revision_id,vehicle_id),unique(revision_id,ordinal),
 check(gross_cup_cents=delivery_cup_cents+helper_cup_cents),check(net_cup_cents=gross_cup_cents-fee_cup_cents)
);
create table app_private.tuktuk_company_quote_revision_acceptances_v2(
 revision_id uuid primary key references app_private.tuktuk_company_quote_revisions_v2(id),company_id uuid not null,
 actor uuid not null,request_key uuid not null,accepted_at timestamptz not null default clock_timestamp(),snapshot_digest bytea not null,
 unique(company_id,request_key)
);
do $$declare t regclass;begin
 foreach t in array array['app_private.tuktuk_company_quote_revisions_v2','app_private.tuktuk_company_quote_revision_lines_v2','app_private.tuktuk_company_quote_revision_acceptances_v2']::regclass[] loop
 execute format('alter table %s enable row level security',t);execute format('revoke all on %s from public,anon,authenticated,service_role',t);
 execute format('create trigger company_revision_immutable before update or delete on %s for each row execute function app_private.tuktuk_company_immutable_order_row()',t);
 end loop;
end $$;
create function app_private.tuktuk_company_revision_digest_v2(p_id uuid)
returns bytea language sql stable security definer set search_path='' set timezone='UTC' as $$
 select sha256(convert_to(jsonb_build_object('revision',to_jsonb(q),'lines',(select jsonb_agg(to_jsonb(l) order by l.ordinal) from app_private.tuktuk_company_quote_revision_lines_v2 l where l.revision_id=q.id))::text,'UTF8'))
 from app_private.tuktuk_company_quote_revisions_v2 q where q.id=p_id
$$;
create function app_private.tuktuk_company_revision_view_v2(p_id uuid)
returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('revision_id',q.id,'revision',q.revision,'supersedes_v1',q.v1_quote_id,'previous_revision',q.previous_id,'gross_cup_cents',q.gross_cup_cents,'accepted_at',a.accepted_at,
 'routes',(select jsonb_agg(jsonb_build_object('route_id',l.route_id,'delivery_count',l.delivery_count,'gross_cup_cents',l.gross_cup_cents) order by l.ordinal) from app_private.tuktuk_company_quote_revision_lines_v2 l where l.revision_id=q.id))
 from app_private.tuktuk_company_quote_revisions_v2 q left join app_private.tuktuk_company_quote_revision_acceptances_v2 a on a.revision_id=q.id where q.id=p_id
$$;
create function app_private.tuktuk_company_propose_revision_v2(p_project uuid,p_order uuid,p_inputs jsonb,p_key uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare va app_private.tuktuk_company_verified_acceptances%rowtype;c public.tuktuk_company_accounts%rowtype;
 v app_private.tuktuk_company_contract_versions%rowtype; prev app_private.tuktuk_company_quote_revisions_v2%rowtype;
 q app_private.tuktuk_company_quote_revisions_v2%rowtype;a app_private.tuktuk_company_dispatch_approvals%rowtype;
 d app_private.tuktuk_company_daily_helper_candidates%rowtype; item jsonb; elig jsonb; name text;driver uuid;vehicle text;day date;
 n integer;ord integer;fx numeric;fx_at timestamptz;helper bigint;delivery bigint;gross bigint;fee bigint;dg bigint:=0;hg bigint:=0;running bigint:=0;
 lines jsonb:='[]'::jsonb;actor uuid:=app_private.tuktuk_company_actor();
begin
 if not app_private.tuktuk_company_manager(p_project) or actor is null or p_key is null then raise exception 'REVISION_FORBIDDEN' using errcode='42501';end if;
 if p_inputs is null or jsonb_typeof(p_inputs)<>'array' or jsonb_array_length(p_inputs) not between 1 and 20 then raise exception 'REVISION_INVALID' using errcode='22023';end if;
 select * into va from app_private.tuktuk_company_verified_acceptances where order_id=p_order and project_id=p_project;
 if not found then raise exception 'REVISION_FORBIDDEN' using errcode='42501';end if;
 select * into c from public.tuktuk_company_accounts where id=va.company_id and project_id=p_project and active for update;
 if not found then raise exception 'REVISION_FORBIDDEN' using errcode='42501';end if;
 perform 1 from public.tuktuk_company_orders where id=p_order and company_id=c.id for update;
 select * into q from app_private.tuktuk_company_quote_revisions_v2 where project_id=p_project and proposal_key=p_key;
 if found then
 if q.order_id<>p_order or q.inputs<>p_inputs or q.proposed_by<>actor then raise exception 'REVISION_KEY_CONFLICT' using errcode='22023';end if;
 return app_private.tuktuk_company_revision_view_v2(q.id);end if;
 if not public.service_tuktuk_company_require_accepted_route_quote(va.actor_user_id,c.id,p_order,va.plan_id,va.proof_id,va.quote_id) then raise exception 'REVISION_FORBIDDEN' using errcode='42501';end if;
 if exists(select 1 from app_private.tuktuk_company_dispatch_approvals a1 join app_private.tuktuk_company_personal_selection_candidates s on s.approval_id=a1.id where a1.order_id=p_order)
 or exists(select 1 from app_private.tuktuk_company_execution_links where order_id=p_order)
 then raise exception 'REVISION_ALREADY_SELECTED' using errcode='22023';end if;
 select * into strict v from app_private.tuktuk_company_contract_versions where company_id=c.id and version=c.current_version;
 select rate,updated_at into strict fx,fx_at from app_private.tuktuk_company_order_rate(p_project);
 select (depart_at at time zone 'America/Havana')::date into strict day from public.tuktuk_company_route_plans where id=va.plan_id;
 select count(*) into n from app_private.tuktuk_company_route_proof_routes where proof_id=va.proof_id;
 if jsonb_array_length(p_inputs)<>n then raise exception 'REVISION_ROUTE_COVERAGE' using errcode='22023';end if;
 for item in select z from jsonb_array_elements(p_inputs) z loop
 if jsonb_typeof(item)<>'object' or item-array['approval_id','driver_id','vehicle_id']::text[]<>'{}'::jsonb or not item ?& array['approval_id','driver_id','vehicle_id'] then raise exception 'REVISION_INPUT_INVALID' using errcode='22023';end if;
 driver:=(item->>'driver_id')::uuid;vehicle:=item->>'vehicle_id';
 select * into a from app_private.tuktuk_company_dispatch_approvals where id=(item->>'approval_id')::uuid and project_id=p_project and company_id=c.id and order_id=p_order and proof_id=va.proof_id and quote_id=va.quote_id and plan_id=va.plan_id;
 if not found or driver is null or vehicle is null or exists(select 1 from jsonb_array_elements(lines) x where x->>'route_id'=a.route_id::text or x->>'driver_id'=driver::text or x->>'vehicle_id'=vehicle) then raise exception 'REVISION_ROUTE_DUPLICATE' using errcode='22023';end if;
 select trim(display_name) into name from public.profiles where id=driver;
 elig:=app_private.tuktuk_company_admin_verified_roster(p_project,a.id,name,20);
 if not exists(select 1 from jsonb_array_elements(elig->'candidates') x where x->>'driver_id'=driver::text and x->>'vehicle_id'=vehicle) then raise exception 'REVISION_DRIVER_UNAVAILABLE' using errcode='42501';end if;
 select * into d from app_private.tuktuk_company_daily_helper_candidates where project_id=p_project and driver_id=driver and service_day=day;
 helper:=app_private.tuktuk_company_daily_helper_expected(d.company_id,d.first_approval_id,d.helper_gross_cup_cents,c.id,a.id,v.helper_cup_cents);
 select r.ordinal,count(s.*)::integer into ord,n from public.tuktuk_company_routes r join app_private.tuktuk_company_route_proof_stops s on s.route_id=r.id and s.proof_id=va.proof_id where r.id=a.route_id group by r.ordinal;
 if n is null or n<1 then raise exception 'REVISION_ROUTE_COVERAGE' using errcode='22023';end if;
 delivery:=round(v.usd_cents_per_delivery*fx)::bigint*n;gross:=delivery+helper;dg:=dg+delivery;hg:=hg+helper;
 lines:=lines||jsonb_build_array(jsonb_build_object('approval_id',a.id,'route_id',a.route_id,'driver_id',driver,'vehicle_id',vehicle,'ordinal',ord,'delivery_count',n,'delivery',delivery,'helper',helper,'gross',gross));
 end loop;
 select * into prev from app_private.tuktuk_company_quote_revisions_v2 where order_id=p_order order by revision desc limit 1;
 fee:=round((dg+hg)::numeric*v.commission_bps/10000)::bigint;
 insert into app_private.tuktuk_company_quote_revisions_v2(company_id,project_id,order_id,v1_quote_id,proof_id,revision,previous_id,proposal_key,proposed_by,inputs,contract_version,usd_cents_per_delivery,exchange_rate,exchange_updated_at,helper_contract_cents,commission_bps,delivery_cup_cents,helper_cup_cents,gross_cup_cents,fee_cup_cents,net_cup_cents)
 values(c.id,p_project,p_order,va.quote_id,va.proof_id,coalesce(prev.revision,0)+1,prev.id,p_key,actor,p_inputs,v.version,v.usd_cents_per_delivery,fx,fx_at,v.helper_cup_cents,v.commission_bps,dg,hg,dg+hg,fee,dg+hg-fee) returning * into q;
 for item in select z from jsonb_array_elements(lines) z order by (z->>'ordinal')::integer loop
 gross:=(item->>'gross')::bigint;fee:=(round((running+gross)::numeric*v.commission_bps/10000)-round(running::numeric*v.commission_bps/10000))::bigint;running:=running+gross;
 insert into app_private.tuktuk_company_quote_revision_lines_v2 values(q.id,(item->>'route_id')::uuid,(item->>'approval_id')::uuid,(item->>'ordinal')::integer,(item->>'driver_id')::uuid,item->>'vehicle_id',day,(item->>'delivery_count')::integer,(item->>'delivery')::bigint,(item->>'helper')::bigint,gross,fee,gross-fee);
 end loop;
 if not exists(select 1 from app_private.tuktuk_company_quote_revision_lines_v2 where revision_id=q.id group by revision_id having sum(gross_cup_cents)=q.gross_cup_cents and sum(fee_cup_cents)=q.fee_cup_cents and sum(net_cup_cents)=q.net_cup_cents and sum(helper_cup_cents)=q.helper_cup_cents) then raise exception 'REVISION_ARITHMETIC' using errcode='22023';end if;
 return app_private.tuktuk_company_revision_view_v2(q.id);
end $$;
create function app_private.tuktuk_company_accept_revision_v2(p_company uuid,p_revision uuid,p_key uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare q app_private.tuktuk_company_quote_revisions_v2%rowtype;c public.tuktuk_company_accounts%rowtype;va app_private.tuktuk_company_verified_acceptances%rowtype;
 old app_private.tuktuk_company_quote_revision_acceptances_v2%rowtype;l app_private.tuktuk_company_quote_revision_lines_v2%rowtype;
 d app_private.tuktuk_company_daily_helper_candidates%rowtype;fx numeric;fx_at timestamptz;actor uuid:=app_private.tuktuk_company_actor();
begin
 if actor is null or p_key is null then raise exception 'REVISION_FORBIDDEN' using errcode='42501';end if;
 select * into c from public.tuktuk_company_accounts where id=p_company and active for update;
 if not found or not app_private.tuktuk_company_member(c.id,c.project_id) then raise exception 'REVISION_FORBIDDEN' using errcode='42501';end if;
 select * into q from app_private.tuktuk_company_quote_revisions_v2 where id=p_revision and company_id=c.id and project_id=c.project_id;
 if not found then raise exception 'REVISION_FORBIDDEN' using errcode='42501';end if;
 select * into old from app_private.tuktuk_company_quote_revision_acceptances_v2 where company_id=c.id and request_key=p_key;
 if found then if old.revision_id<>q.id or old.actor<>actor then raise exception 'REVISION_KEY_CONFLICT' using errcode='22023';end if;return app_private.tuktuk_company_revision_view_v2(q.id);end if;
 if exists(select 1 from app_private.tuktuk_company_quote_revision_acceptances_v2 where revision_id=q.id) or exists(select 1 from app_private.tuktuk_company_quote_revisions_v2 where order_id=q.order_id and revision>q.revision) then raise exception 'REVISION_STALE' using errcode='22023';end if;
 select * into va from app_private.tuktuk_company_verified_acceptances where order_id=q.order_id and company_id=c.id and project_id=c.project_id and proof_id=q.proof_id and quote_id=q.v1_quote_id and actor_user_id=actor;
 if not found or not public.service_tuktuk_company_require_accepted_route_quote(actor,c.id,q.order_id,va.plan_id,va.proof_id,va.quote_id) then raise exception 'REVISION_FORBIDDEN' using errcode='42501';end if;
 select rate,updated_at into strict fx,fx_at from app_private.tuktuk_company_order_rate(c.project_id);
 if c.current_version<>q.contract_version or fx is distinct from q.exchange_rate or fx_at is distinct from q.exchange_updated_at then raise exception 'REVISION_STALE' using errcode='22023';end if;
 -- Lock days deterministically; only verify candidate allocation; no financial or driver reservation.
 for l in select * from app_private.tuktuk_company_quote_revision_lines_v2 where revision_id=q.id order by driver_id,service_day loop
 perform pg_advisory_xact_lock(hashtextextended(q.project_id::text||':'||l.driver_id::text||':'||(l.service_day-date '2000-01-01')::text,0));
 if exists(select 1 from app_private.tuktuk_company_personal_selection_candidates where approval_id=l.approval_id) or exists(select 1 from app_private.tuktuk_company_native_offers where approval_id=l.approval_id) then raise exception 'REVISION_ALREADY_SELECTED' using errcode='22023';end if;
 select * into d from app_private.tuktuk_company_daily_helper_candidates where project_id=q.project_id and driver_id=l.driver_id and service_day=l.service_day;
 if l.helper_cup_cents<>app_private.tuktuk_company_daily_helper_expected(d.company_id,d.first_approval_id,d.helper_gross_cup_cents,c.id,l.approval_id,q.helper_contract_cents) then raise exception 'REVISION_HELPER_STALE' using errcode='22023';end if;
 end loop;
 insert into app_private.tuktuk_company_quote_revision_acceptances_v2(revision_id,company_id,actor,request_key,snapshot_digest) values(q.id,c.id,actor,p_key,app_private.tuktuk_company_revision_digest_v2(q.id));
 return app_private.tuktuk_company_revision_view_v2(q.id);
end $$;
revoke all on function app_private.tuktuk_company_revision_digest_v2(uuid),app_private.tuktuk_company_revision_view_v2(uuid),app_private.tuktuk_company_propose_revision_v2(uuid,uuid,jsonb,uuid),app_private.tuktuk_company_accept_revision_v2(uuid,uuid,uuid) from public,anon,authenticated,service_role;


-- exact candidate source tuktuk-company-dispatch-selection-v2-candidate.sql
-- CANDIDATE ONLY: v2 accepted revision → exact personal selection and private ticket.
-- No native job, native assignment, payout, notification, or callable grant.

create table app_private.tuktuk_company_dispatch_selections_v2(
 revision_id uuid not null references app_private.tuktuk_company_quote_revision_acceptances_v2(revision_id),
 route_id uuid not null, approval_id uuid not null unique references app_private.tuktuk_company_dispatch_approvals(id),
 project_id uuid not null, company_id uuid not null, driver_id uuid not null, vehicle_id text not null,
 service_day date not null, snapshot_digest bytea not null, selected_by uuid not null, request_key uuid not null,
 helper_cup_cents bigint not null check(helper_cup_cents>=0), net_cup_cents bigint not null check(net_cup_cents>0),
 selected_at timestamptz not null default clock_timestamp(),
 primary key(revision_id,route_id),
 foreign key(revision_id,route_id) references app_private.tuktuk_company_quote_revision_lines_v2(revision_id,route_id)
);
create index company_selection_v2_request on app_private.tuktuk_company_dispatch_selections_v2(project_id,request_key);
alter table app_private.tuktuk_company_dispatch_selections_v2 enable row level security;
revoke all on app_private.tuktuk_company_dispatch_selections_v2 from public,anon,authenticated,service_role;
create trigger company_selection_v2_immutable before update or delete on app_private.tuktuk_company_dispatch_selections_v2
 for each row execute function app_private.tuktuk_company_immutable_order_row();
-- v1 paths must never proceed after a revision has been proposed, even if the revision is not yet accepted.
create function app_private.tuktuk_company_reject_superseded_v1_selection() returns trigger
 language plpgsql security definer set search_path='' as $$
declare a app_private.tuktuk_company_dispatch_approvals%rowtype;
begin
 select * into strict a from app_private.tuktuk_company_dispatch_approvals where id=new.approval_id;
 perform 1 from public.tuktuk_company_accounts where id=a.company_id for update;
 perform 1 from public.tuktuk_company_orders where id=a.order_id for update;
 if exists(select 1 from app_private.tuktuk_company_quote_revisions_v2 where order_id=a.order_id) then raise exception 'V1_SUPERSEDED' using errcode='22023';end if;
 return new;
end $$;
create trigger company_no_superseded_v1_selection before insert on app_private.tuktuk_company_personal_selection_candidates
 for each row execute function app_private.tuktuk_company_reject_superseded_v1_selection();
create trigger company_no_superseded_v1_offer before insert on app_private.tuktuk_company_native_offers
 for each row execute function app_private.tuktuk_company_reject_superseded_v1_selection();
create function app_private.tuktuk_company_reject_revision_after_selection_v2() returns trigger
 language plpgsql security definer set search_path='' as $$
begin
 if exists(select 1 from app_private.tuktuk_company_dispatch_selections_v2 s join app_private.tuktuk_company_quote_revisions_v2 q on q.id=s.revision_id where q.order_id=new.order_id) then raise exception 'REVISION_ALREADY_SELECTED' using errcode='22023';end if;
 return new;
end $$;
create trigger company_no_revision_after_selection_v2 before insert on app_private.tuktuk_company_quote_revisions_v2
 for each row execute function app_private.tuktuk_company_reject_revision_after_selection_v2();

create function app_private.tuktuk_company_select_accepted_revision_v2(p_project uuid,p_revision uuid,p_key uuid)
 returns uuid language plpgsql security definer set search_path='' as $$
declare q app_private.tuktuk_company_quote_revisions_v2%rowtype;
 a app_private.tuktuk_company_quote_revision_acceptances_v2%rowtype; l app_private.tuktuk_company_quote_revision_lines_v2%rowtype;
 d app_private.tuktuk_company_daily_helper_candidates%rowtype; actor uuid:=app_private.tuktuk_company_actor();
 va app_private.tuktuk_company_verified_acceptances%rowtype; n integer; driver_name text; roster jsonb;
begin
 if actor is null or p_key is null or not app_private.tuktuk_company_manager(p_project) then raise exception 'V2_SELECTION_FORBIDDEN' using errcode='42501';end if;
 perform pg_advisory_xact_lock(hashtextextended('company-v2-key:'||p_project::text||':'||p_key::text,0));
 select * into q from app_private.tuktuk_company_quote_revisions_v2 where id=p_revision and project_id=p_project;
 if not found then raise exception 'V2_SELECTION_FORBIDDEN' using errcode='42501';end if;
 perform 1 from public.tuktuk_company_accounts where id=q.company_id and project_id=p_project and active for update;
 if not found then raise exception 'V2_SELECTION_FORBIDDEN' using errcode='42501';end if;
 perform 1 from public.tuktuk_company_orders where id=q.order_id and company_id=q.company_id for update;
 if not found then raise exception 'V2_SELECTION_FORBIDDEN' using errcode='42501';end if;
 select * into a from app_private.tuktuk_company_quote_revision_acceptances_v2 where revision_id=q.id and company_id=q.company_id;
 if not found or a.snapshot_digest is distinct from app_private.tuktuk_company_revision_digest_v2(q.id)
 or exists(select 1 from app_private.tuktuk_company_quote_revisions_v2 where order_id=q.order_id and revision>q.revision) then raise exception 'V2_SELECTION_NOT_ACCEPTED' using errcode='22023';end if;
 select count(*) into n from app_private.tuktuk_company_quote_revision_lines_v2 where revision_id=q.id;
 if n<1 then raise exception 'V2_SELECTION_INVALID' using errcode='22023';end if;
 if exists(select 1 from app_private.tuktuk_company_dispatch_selections_v2 where project_id=p_project and request_key=p_key and (revision_id<>q.id or selected_by<>actor)) then raise exception 'V2_SELECTION_KEY_CONFLICT' using errcode='22023';end if;
 if exists(select 1 from app_private.tuktuk_company_dispatch_selections_v2 where revision_id=q.id) then
  if (select count(*) from app_private.tuktuk_company_dispatch_selections_v2 where revision_id=q.id and request_key=p_key and selected_by=actor)=n then return q.id;end if;
  raise exception 'V2_SELECTION_ALREADY_RECORDED' using errcode='22023';
 end if;
 select * into va from app_private.tuktuk_company_verified_acceptances where order_id=q.order_id and project_id=q.project_id and company_id=q.company_id and proof_id=q.proof_id and quote_id=q.v1_quote_id and actor_user_id=a.actor;
 if not found or not public.service_tuktuk_company_require_accepted_route_quote(va.actor_user_id,q.company_id,q.order_id,va.plan_id,q.proof_id,q.v1_quote_id) then raise exception 'V2_SELECTION_PROOF_INVALID' using errcode='42501';end if;
 -- Serialize the same funding day across companies and routes, in deterministic order.
 for l in select * from app_private.tuktuk_company_quote_revision_lines_v2 where revision_id=q.id order by driver_id,service_day loop
  perform pg_advisory_xact_lock(hashtextextended(p_project::text||':'||l.driver_id::text||':'||(l.service_day-date '2000-01-01')::text,0));
  perform 1 from public.driver_profiles where project_id=p_project and user_id=l.driver_id for update;
  if not found then raise exception 'V2_SELECTION_DRIVER_UNAVAILABLE' using errcode='42501';end if;
  perform 1 from public.vehicles where project_id=p_project and id=l.vehicle_id and owner_user_id=l.driver_id for update;
  if not found then raise exception 'V2_SELECTION_DRIVER_UNAVAILABLE' using errcode='42501';end if;
  perform 1 from public.driver_vehicle_assignments where project_id=p_project and driver_user_id=l.driver_id and vehicle_id=l.vehicle_id for update;
  if not found then raise exception 'V2_SELECTION_DRIVER_UNAVAILABLE' using errcode='42501';end if;
  select trim(display_name) into driver_name from public.profiles where id=l.driver_id;
  roster:=app_private.tuktuk_company_admin_verified_roster(p_project,l.approval_id,driver_name,20);
  if not exists(select 1 from jsonb_array_elements(roster->'candidates') c where c->>'driver_id'=l.driver_id::text and c->>'vehicle_id'=l.vehicle_id)
  or exists(select 1 from app_private.tuktuk_company_personal_selection_candidates where approval_id=l.approval_id)
  or exists(select 1 from app_private.tuktuk_company_native_offers where approval_id=l.approval_id)
  or exists(select 1 from app_private.tuktuk_company_execution_links where route_id=l.route_id)
  then raise exception 'V2_SELECTION_DRIVER_UNAVAILABLE' using errcode='42501';end if;
  if exists(
    select 1 from app_private.tuktuk_company_dispatch_selections_v2 z
    join app_private.tuktuk_company_quote_revisions_v2 oldq on oldq.id=z.revision_id
    join app_private.tuktuk_company_verified_acceptances oldva on oldva.order_id=oldq.order_id
    join public.tuktuk_company_route_plans oldp on oldp.id=oldva.plan_id
    join app_private.tuktuk_company_route_proof_routes oldr on oldr.proof_id=oldq.proof_id and oldr.route_id=z.route_id
    join public.tuktuk_company_route_plans newp on newp.id=va.plan_id
    join app_private.tuktuk_company_route_proof_routes newr on newr.proof_id=q.proof_id and newr.route_id=l.route_id
    where z.project_id=p_project and (z.driver_id=l.driver_id or z.vehicle_id=l.vehicle_id)
      and oldp.depart_at<newr.completion_at and newp.depart_at<oldr.completion_at
  ) then raise exception 'V2_SELECTION_OVERLAP' using errcode='22023';end if;
  select * into d from app_private.tuktuk_company_daily_helper_candidates where project_id=p_project and driver_id=l.driver_id and service_day=l.service_day for update;
  if l.net_cup_cents<=0 or l.helper_cup_cents<>app_private.tuktuk_company_daily_helper_expected(d.company_id,d.first_approval_id,d.helper_gross_cup_cents,q.company_id,l.approval_id,q.helper_contract_cents) then raise exception 'V2_SELECTION_REQUOTE_REQUIRED' using errcode='22023';end if;
  insert into app_private.tuktuk_company_daily_helper_candidates(project_id,driver_id,service_day,company_id,first_approval_id,helper_gross_cup_cents)
  values(p_project,l.driver_id,l.service_day,q.company_id,l.approval_id,l.helper_cup_cents) on conflict(project_id,driver_id,service_day) do nothing;
  insert into app_private.tuktuk_company_dispatch_selections_v2(revision_id,route_id,approval_id,project_id,company_id,driver_id,vehicle_id,service_day,snapshot_digest,selected_by,request_key,helper_cup_cents,net_cup_cents)
  values(q.id,l.route_id,l.approval_id,p_project,q.company_id,l.driver_id,l.vehicle_id,l.service_day,a.snapshot_digest,actor,p_key,l.helper_cup_cents,l.net_cup_cents);
 end loop;
 return q.id;
end $$;
-- Internal-only ticket specification: cannot be projected to another driver and is not a job.
create function app_private.tuktuk_company_selected_ticket_v2(p_project uuid,p_approval uuid,p_vehicle text)
 returns jsonb language plpgsql security definer set search_path='' as $$
declare s app_private.tuktuk_company_dispatch_selections_v2%rowtype; actor uuid:=app_private.tuktuk_company_actor(); l app_private.tuktuk_company_quote_revision_lines_v2%rowtype;
begin
 select * into s from app_private.tuktuk_company_dispatch_selections_v2 where project_id=p_project and approval_id=p_approval and driver_id=actor and vehicle_id=p_vehicle;
 if not found or not app_private.tuktuk_company_driver_eligible(s.approval_id,actor,p_vehicle,true) then raise exception 'V2_PRIVATE_TICKET_FORBIDDEN' using errcode='42501';end if;
 select * into strict l from app_private.tuktuk_company_quote_revision_lines_v2 where revision_id=s.revision_id and route_id=s.route_id;
 return jsonb_build_object('route_id',s.route_id,'currency','CUP','net_cup_cents',s.net_cup_cents,'support_cup_cents',s.helper_cup_cents,'support_included',true,'stop_count',l.delivery_count,'candidate_only',true);
end $$;
revoke all on function app_private.tuktuk_company_reject_superseded_v1_selection(),app_private.tuktuk_company_reject_revision_after_selection_v2(),app_private.tuktuk_company_select_accepted_revision_v2(uuid,uuid,uuid),app_private.tuktuk_company_selected_ticket_v2(uuid,uuid,text) from public,anon,authenticated,service_role;


-- exact candidate source tuktuk-company-real-inbox-candidate.sql
-- CANDIDATE ONLY: actual persisted commercial submissions, not synthetic review summaries.
-- Requires entire v2 candidate chain. No operational writes or callable grants.

create index company_verified_acceptance_inbox on app_private.tuktuk_company_verified_acceptances(project_id,accepted_at desc,order_id desc);
create function app_private.tuktuk_company_admin_real_inbox(p_project uuid,p_limit integer default 25,p_before timestamptz default null,p_before_order uuid default null)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
 if not app_private.tuktuk_company_manager(p_project) then raise exception 'COMPANY_INBOX_FORBIDDEN' using errcode='42501';end if;
 if p_limit is null or p_limit not between 1 and 50 or (p_before is null)<>(p_before_order is null) then raise exception 'COMPANY_INBOX_INVALID' using errcode='22023';end if;
 with page as materialized (
  select v.*,c.name,q.delivery_count,q.route_count,q.cup_cents as v1_total,p.depart_at,c.active as company_active,
   (proof.expires_at>statement_timestamp() and p.depart_at>statement_timestamp() and v.proof_expires_at=proof.expires_at) as proof_time_current,
   (exists(select 1 from public.tuktuk_company_memberships m join auth.users u on u.id=m.user_id where m.company_id=v.company_id and m.project_id=v.project_id and m.user_id=v.actor_user_id and m.active and m.role='empresa' and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=statement_timestamp())) as member_current
  from app_private.tuktuk_company_verified_acceptances v
  join public.tuktuk_company_accounts c on c.id=v.company_id and c.project_id=v.project_id
  join app_private.tuktuk_company_order_quotes q on q.id=v.quote_id and q.order_id=v.order_id and q.company_id=v.company_id and q.project_id=v.project_id
  join app_private.tuktuk_company_route_proofs proof on proof.id=v.proof_id and proof.order_id=v.order_id and proof.company_id=v.company_id and proof.plan_id=v.plan_id
  join public.tuktuk_company_route_plans p on p.id=v.plan_id and p.order_id=v.order_id and p.company_id=v.company_id and p.project_id=v.project_id
  where v.project_id=p_project and (p_before is null or (v.accepted_at,v.order_id)<(p_before,p_before_order))
  order by v.accepted_at desc,v.order_id desc limit p_limit+1
 ), projected as (
  select page.order_id,page.company_id,page.name,page.accepted_at,page.depart_at,page.delivery_count,page.route_count,page.v1_total,page.proof_time_current,
   rev.id as revision_id, rev.revision as revision_number,rev.gross_cup_cents as revision_total, ra.accepted_at as revision_accepted_at,
   counts.approved,counts.selected,
   case
    when not page.company_active or not page.member_current then 'access_unavailable'
    when counts.selected>0 then 'selection_candidate'
    when not page.proof_time_current then 'proof_time_expired'
    when counts.approved<page.route_count then 'pending_review'
    when rev.id is null then 'pending_revision'
    when ra.revision_id is null then 'pending_revision_acceptance'
    else 'ready_for_selection_recheck'
   end as review_state
  from page
  left join lateral (select r.id,r.revision,r.gross_cup_cents from app_private.tuktuk_company_quote_revisions_v2 r where r.order_id=page.order_id and r.company_id=page.company_id and r.project_id=page.project_id order by r.revision desc limit 1) rev on true
  left join app_private.tuktuk_company_quote_revision_acceptances_v2 ra on ra.revision_id=rev.id and ra.company_id=page.company_id
  cross join lateral (
    select count(a.id)::int as approved,count(s.approval_id)::int as selected
    from app_private.tuktuk_company_dispatch_approvals a
    left join app_private.tuktuk_company_dispatch_selections_v2 s on s.approval_id=a.id
    where a.order_id=page.order_id and a.company_id=page.company_id and a.project_id=page.project_id and a.proof_id=page.proof_id and a.quote_id=page.quote_id
  ) counts
  order by page.accepted_at desc,page.order_id desc limit p_limit
 )
 select jsonb_build_object('candidate_only',true,'more',(select count(*)>p_limit from page),
   'requests',coalesce((select jsonb_agg(jsonb_build_object('order_id',x.order_id,'company_id',x.company_id,'company_name',x.name,'submitted_at',x.accepted_at,'departure_at',x.depart_at,'delivery_count',x.delivery_count,'route_count',x.route_count,'v1_total_cup_cents',x.v1_total,'revision_id',x.revision_id,'revision_number',x.revision_number,'revision_total_cup_cents',x.revision_total,'revision_accepted_at',x.revision_accepted_at,'approved_routes',x.approved,'selected_routes',x.selected,'proof_time_current',x.proof_time_current,'requires_native_recheck',true,'state',x.review_state) order by x.accepted_at desc,x.order_id desc) from projected x),'[]'::jsonb)) into result;
 return result;
end $$;
-- Summary/detail only: no exact recipient contact or geometry in the list. Select separate itinerary under reviewed authority.
create function app_private.tuktuk_company_admin_real_inbox_routes(p_project uuid,p_order uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v app_private.tuktuk_company_verified_acceptances%rowtype; n integer; rv uuid;
begin
 if not app_private.tuktuk_company_manager(p_project) then raise exception 'COMPANY_INBOX_FORBIDDEN' using errcode='42501';end if;
 select * into v from app_private.tuktuk_company_verified_acceptances where project_id=p_project and order_id=p_order;
 if not found then raise exception 'COMPANY_INBOX_FORBIDDEN' using errcode='42501';end if;
 select route_count into strict n from app_private.tuktuk_company_order_quotes where id=v.quote_id and company_id=v.company_id and project_id=p_project and order_id=v.order_id;
 if n>20 then raise exception 'COMPANY_INBOX_ROUTE_LIMIT' using errcode='22023';end if;
 select id into rv from app_private.tuktuk_company_quote_revisions_v2 where order_id=v.order_id and company_id=v.company_id and project_id=p_project order by revision desc limit 1;
 return (select jsonb_build_object('candidate_only',true,'order_id',v.order_id,'routes',coalesce(jsonb_agg(jsonb_build_object('route_id',r.route_id,'ordinal',l.ordinal,'category',r.category_code,'delivery_count',l.delivery_count,'distance_m',r.distance_m,'load_weight_g',r.load_weight_g,'load_volume_mm3',r.load_volume_mm3,'completion_at',r.completion_at,'approval_id',a.id,'proposed_driver_id',rl.driver_id,'proposed_vehicle_id',rl.vehicle_id,'selected_driver_id',s.driver_id,'selected_vehicle_id',s.vehicle_id,'net_cup_cents',rl.net_cup_cents,'helper_cup_cents',rl.helper_cup_cents) order by l.ordinal),'[]'::jsonb))
 from app_private.tuktuk_company_route_proof_routes r
 join app_private.tuktuk_company_quote_route_lines l on l.route_id=r.route_id and l.quote_id=v.quote_id and l.project_id=v.project_id
 left join app_private.tuktuk_company_dispatch_approvals a on a.route_id=r.route_id and a.quote_id=v.quote_id and a.proof_id=v.proof_id
 left join app_private.tuktuk_company_quote_revision_lines_v2 rl on rl.revision_id=rv and rl.route_id=r.route_id and rl.approval_id=a.id
 left join app_private.tuktuk_company_dispatch_selections_v2 s on s.approval_id=a.id and s.revision_id=rv
 where r.proof_id=v.proof_id and r.order_id=v.order_id and r.company_id=v.company_id and r.project_id=v.project_id);
end $$;
revoke all on function app_private.tuktuk_company_admin_real_inbox(uuid,integer,timestamptz,uuid),app_private.tuktuk_company_admin_real_inbox_routes(uuid,uuid) from public,anon,authenticated,service_role;


-- exact candidate source tuktuk-company-real-inbox-operator-candidate.sql
-- CANDIDATE ONLY: review/roster/proposal/selection APIs for native admin inbox.
-- Internal SECURITY DEFINER with verified auth and both company & operations permissions.
-- No callable grant until full staging/activation review. No native jobs or notifications.

create function app_private.tuktuk_company_admin_inbox_operator(p_project uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select app_private.tuktuk_company_manager(p_project) and coalesce(app_private.has_project_permission(p_project,'marketplace.manage'),false)
$$;
create function app_private.tuktuk_company_admin_review_exact_route(p_project uuid,p_order uuid,p_route uuid,p_key uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare v app_private.tuktuk_company_verified_acceptances%rowtype;
begin
 if not app_private.tuktuk_company_admin_inbox_operator(p_project) then raise exception 'COMPANY_INBOX_OPERATOR_REQUIRED' using errcode='42501';end if;
 select * into v from app_private.tuktuk_company_verified_acceptances where project_id=p_project and order_id=p_order;
 if not found or not exists(select 1 from app_private.tuktuk_company_route_proof_routes r where r.proof_id=v.proof_id and r.order_id=v.order_id and r.company_id=v.company_id and r.project_id=p_project and r.route_id=p_route) then raise exception 'COMPANY_INBOX_FORBIDDEN' using errcode='42501';end if;
 return app_private.tuktuk_company_dispatch_approve(v.company_id,v.order_id,v.plan_id,v.proof_id,v.quote_id,p_route,p_key);
end $$;
create function app_private.tuktuk_company_admin_inbox_roster(p_project uuid,p_approval uuid,p_prefix text default '')
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not app_private.tuktuk_company_admin_inbox_operator(p_project) then raise exception 'COMPANY_INBOX_OPERATOR_REQUIRED' using errcode='42501';end if;
 if exists(select 1 from app_private.tuktuk_company_dispatch_selections_v2 where project_id=p_project and approval_id=p_approval) then raise exception 'COMPANY_ROUTE_ALREADY_SELECTED' using errcode='22023';end if;
 return app_private.tuktuk_company_admin_verified_roster(p_project,p_approval,p_prefix,20);
end $$;
create function app_private.tuktuk_company_admin_inbox_propose(p_project uuid,p_order uuid,p_inputs jsonb,p_key uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if not app_private.tuktuk_company_admin_inbox_operator(p_project) then raise exception 'COMPANY_INBOX_OPERATOR_REQUIRED' using errcode='42501';end if;
 return app_private.tuktuk_company_propose_revision_v2(p_project,p_order,p_inputs,p_key);
end $$;
create function app_private.tuktuk_company_admin_inbox_select(p_project uuid,p_revision uuid,p_key uuid)
returns uuid language plpgsql security definer set search_path='' as $$
begin
 if not app_private.tuktuk_company_admin_inbox_operator(p_project) then raise exception 'COMPANY_INBOX_OPERATOR_REQUIRED' using errcode='42501';end if;
 return app_private.tuktuk_company_select_accepted_revision_v2(p_project,p_revision,p_key);
end $$;
create function public.admin_tuktuk_company_verified_requests(p_project uuid,p_limit integer default 25,p_before timestamptz default null,p_before_order uuid default null)
returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_admin_real_inbox($1,$2,$3,$4)$$;
create function public.admin_tuktuk_company_verified_request_routes(p_project uuid,p_order uuid)
returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_admin_real_inbox_routes($1,$2)$$;
create function public.admin_tuktuk_company_review_route(p_project uuid,p_order uuid,p_route uuid,p_key uuid)
returns uuid language sql security invoker set search_path='' as $$select app_private.tuktuk_company_admin_review_exact_route($1,$2,$3,$4)$$;
create function public.admin_tuktuk_company_review_roster(p_project uuid,p_approval uuid,p_prefix text default '')
returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_admin_inbox_roster($1,$2,$3)$$;
create function public.admin_tuktuk_company_propose_revision(p_project uuid,p_order uuid,p_inputs jsonb,p_key uuid)
returns jsonb language sql security invoker set search_path='' as $$select app_private.tuktuk_company_admin_inbox_propose($1,$2,$3,$4)$$;
create function public.admin_tuktuk_company_select_revision(p_project uuid,p_revision uuid,p_key uuid)
returns uuid language sql security invoker set search_path='' as $$select app_private.tuktuk_company_admin_inbox_select($1,$2,$3)$$;
revoke all on function app_private.tuktuk_company_admin_inbox_operator(uuid),app_private.tuktuk_company_admin_review_exact_route(uuid,uuid,uuid,uuid),app_private.tuktuk_company_admin_inbox_roster(uuid,uuid,text),app_private.tuktuk_company_admin_inbox_propose(uuid,uuid,jsonb,uuid),app_private.tuktuk_company_admin_inbox_select(uuid,uuid,uuid),public.admin_tuktuk_company_verified_requests(uuid,integer,timestamptz,uuid),public.admin_tuktuk_company_verified_request_routes(uuid,uuid),public.admin_tuktuk_company_review_route(uuid,uuid,uuid,uuid),public.admin_tuktuk_company_review_roster(uuid,uuid,text),public.admin_tuktuk_company_propose_revision(uuid,uuid,jsonb,uuid),public.admin_tuktuk_company_select_revision(uuid,uuid,uuid) from public,anon,authenticated,service_role;


-- exact candidate source tuktuk-company-private-offer-v2-candidate.sql
-- CANDIDATE ONLY: driver-specific company offers and response ledger, not native jobs.
-- No audience fanout, push, ordinary radar, payout, storage or callable grants.

create table app_private.tuktuk_company_private_offers_v2(
 id uuid primary key default gen_random_uuid(), project_id uuid not null, company_id uuid not null,
 revision_id uuid not null, route_id uuid not null, approval_id uuid not null unique references app_private.tuktuk_company_dispatch_approvals(id),
 driver_id uuid not null, vehicle_id text not null, issued_by uuid not null, request_key uuid not null,
 snapshot_digest bytea not null check(octet_length(snapshot_digest)=32),
 issued_at timestamptz not null, expires_at timestamptz not null check(expires_at>issued_at),
 unique(project_id,request_key), unique(revision_id,route_id),
 foreign key(revision_id,route_id) references app_private.tuktuk_company_dispatch_selections_v2(revision_id,route_id)
);
create index company_private_offer_driver_idx on app_private.tuktuk_company_private_offers_v2(driver_id,expires_at desc);
create table app_private.tuktuk_company_private_offer_events_v2(
 offer_id uuid primary key references app_private.tuktuk_company_private_offers_v2(id),
 actor uuid not null, request_key uuid not null, event text not null check(event in ('accepted_pending_native','declined','cancelled','expired')),
 happened_at timestamptz not null default clock_timestamp(),unique(actor,request_key)
);
alter table app_private.tuktuk_company_private_offers_v2 enable row level security;
alter table app_private.tuktuk_company_private_offer_events_v2 enable row level security;
revoke all on app_private.tuktuk_company_private_offers_v2,app_private.tuktuk_company_private_offer_events_v2 from public,anon,authenticated,service_role;
create trigger company_private_offer_immutable before update or delete on app_private.tuktuk_company_private_offers_v2 for each row execute function app_private.tuktuk_company_immutable_order_row();
create trigger company_private_offer_event_immutable before update or delete on app_private.tuktuk_company_private_offer_events_v2 for each row execute function app_private.tuktuk_company_immutable_order_row();
-- Same confirmed, non-reversed actual recharge and positive real funds rule as active labels.
create function app_private.tuktuk_company_paid_active_v2(p_project uuid,p_driver uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.driver_profiles d where d.project_id=p_project and d.user_id=p_driver and d.status='active' and d.suspended_at is null)
 and exists(select 1 from app_private.marketplace_wallet_source_balances(p_project,p_driver) b where b.real_available_balance>0)
 and exists(select 1 from public.topups t where t.project_id=p_project and t.user_id=p_driver and t.status='confirmed' and t.currency='CUP'
  and not exists(select 1 from public.marketplace_topup_reversals x where x.project_id=p_project and x.topup_id=t.id))
$$;
-- First-company pilot roster requires the actual paid + verified intersection, not promo credit.
create or replace function app_private.tuktuk_company_admin_verified_roster(p_project uuid,p_approval uuid,p_prefix text default '',p_limit integer default 20)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare a app_private.tuktuk_company_dispatch_approvals%rowtype; va app_private.tuktuk_company_verified_acceptances%rowtype;
 r app_private.tuktuk_company_route_proof_routes%rowtype; p public.tuktuk_company_route_plans%rowtype;
 e app_private.tuktuk_company_route_proofs%rowtype; b app_private.tuktuk_company_geocode_batches%rowtype;
 q text:=lower(btrim(coalesce(p_prefix,''))); result jsonb;
begin
 if not app_private.tuktuk_company_manager(p_project) then raise exception 'ROSTER_FORBIDDEN' using errcode='42501';end if;
 if p_limit is null or p_limit not between 1 and 20 or length(q)>80 or length(q)=1 then raise exception 'ROSTER_QUERY_INVALID' using errcode='22023';end if;
 select * into a from app_private.tuktuk_company_dispatch_approvals where id=p_approval and project_id=p_project;
 if not found or exists(select 1 from app_private.tuktuk_company_native_offers o where o.approval_id=a.id)
 or exists(select 1 from app_private.tuktuk_company_execution_links l where l.project_id=a.project_id and l.route_id=a.route_id)
 then raise exception 'ROSTER_APPROVAL_UNAVAILABLE' using errcode='42501';end if;
 select * into va from app_private.tuktuk_company_verified_acceptances where company_id=a.company_id and project_id=a.project_id and order_id=a.order_id and plan_id=a.plan_id and proof_id=a.proof_id and quote_id=a.quote_id;
 if not found then raise exception 'ROSTER_APPROVAL_UNAVAILABLE' using errcode='42501';end if;
 select * into e from app_private.tuktuk_company_route_proofs where id=a.proof_id and company_id=a.company_id and project_id=a.project_id and order_id=a.order_id and plan_id=a.plan_id and actor_user_id=va.actor_user_id and expires_at>statement_timestamp();
 if not found then raise exception 'ROSTER_PROOF_STALE' using errcode='22023';end if;
 select * into p from public.tuktuk_company_route_plans where id=a.plan_id and company_id=a.company_id and project_id=a.project_id and order_id=a.order_id and actor_user_id=va.actor_user_id and depart_at>statement_timestamp();
 if not found then raise exception 'ROSTER_PROOF_STALE' using errcode='22023';end if;
 select * into b from app_private.tuktuk_company_geocode_batches where id=e.batch_id and company_id=a.company_id and project_id=a.project_id and order_id=a.order_id and plan_id=p.id and actor_user_id=va.actor_user_id and expires_at>statement_timestamp();
 if not found or e.expires_at>b.expires_at or e.expires_at>p.depart_at or e.created_at>statement_timestamp()
 or va.proof_expires_at is distinct from e.expires_at
 or va.snapshot_digest is distinct from app_private.tuktuk_company_verified_snapshot(a.quote_id,a.proof_id)
 or not exists(select 1 from app_private.tuktuk_company_verified_quote_bindings x where x.quote_id=a.quote_id and x.company_id=a.company_id and x.project_id=a.project_id and x.order_id=a.order_id and x.plan_id=a.plan_id and x.proof_id=a.proof_id and x.batch_id=b.id and x.actor_user_id=va.actor_user_id and x.snapshot_digest=va.snapshot_digest and x.proof_expires_at=e.expires_at)
 or not exists(select 1 from app_private.tuktuk_company_quote_acceptances x where x.quote_id=a.quote_id and x.company_id=a.company_id and x.project_id=a.project_id and x.order_id=a.order_id and x.accepted_by=va.actor_user_id and x.request_key=va.request_key and x.accepted_at=va.accepted_at)
 or not exists(select 1 from public.tuktuk_company_accounts c join public.tuktuk_company_memberships m on m.company_id=c.id and m.project_id=c.project_id join auth.users u on u.id=m.user_id where c.id=a.company_id and c.project_id=a.project_id and c.active and m.user_id=va.actor_user_id and m.active and m.role='empresa' and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=statement_timestamp())
 then raise exception 'ROSTER_PROOF_INVALID' using errcode='42501';end if;
 select * into r from app_private.tuktuk_company_route_proof_routes where proof_id=a.proof_id and route_id=a.route_id and project_id=a.project_id and company_id=a.company_id and order_id=a.order_id and plan_id=p.id and batch_id=b.id;
 if not found or r.completion_at<=p.depart_at then raise exception 'ROSTER_PROOF_INVALID' using errcode='42501';end if;
 -- First bound the matching category/active/verified/approved pool, then run wallet/
 -- dimensional/window checks against at most 100 vehicles. Explicit incomplete marker.
 with pool as materialized (
 select d.user_id,v.id as vehicle_id,v.category_code,trim(pr.display_name) as display_name,
  v.cargo_capacity_kg,v.cargo_volume_m3,v.cargo_length_cm,v.cargo_width_cm,v.cargo_height_cm
 from public.driver_profiles d
 join auth.users u on u.id=d.user_id
 join public.profiles pr on pr.id=d.user_id
 join public.driver_vehicle_assignments dva on dva.project_id=d.project_id and dva.driver_user_id=d.user_id
 join public.vehicles v on v.project_id=dva.project_id and v.id=dva.vehicle_id and v.owner_user_id=d.user_id
 join public.vehicle_categories vc on vc.project_id=v.project_id and vc.code=v.category_code
 where d.project_id=a.project_id and d.status='active' and d.activated_at is not null and d.suspended_at is null
 and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=statement_timestamp()
 and dva.is_active and dva.accepting_jobs and dva.is_available and vc.active and v.category_code=r.category_code and v.marketplace_status='active' and v.deleted_at is null
 and length(btrim(pr.display_name))>0 and (q='' or left(lower(trim(pr.display_name)),length(q))=q)
 and exists(select 1 from public.vehicle_services vs where vs.project_id=v.project_id and vs.vehicle_id=v.id and vs.enabled and vs.service_code in ('cargo','courier'))
 and exists(select 1 from app_private.marketplace_impulsa_applications i where i.project_id=d.project_id and i.driver_user_id=d.user_id and i.status='approved')
 and v.cargo_capacity_kg between 0.001 and 1000000 and v.cargo_volume_m3 between 0.000000001 and 1000000
 and v.cargo_length_cm between 0.1 and 100000 and v.cargo_width_cm between 0.1 and 100000 and v.cargo_height_cm between 0.1 and 100000
 and r.load_weight_g<=floor(v.cargo_capacity_kg*1000) and r.load_volume_mm3<=floor(v.cargo_volume_m3*1000000000)
 order by trim(pr.display_name),d.user_id,v.id limit 101
 ), bounded as materialized (select * from pool order by display_name,user_id,vehicle_id limit 100),
 eligible as materialized (
 select x.user_id,x.vehicle_id,x.category_code,x.display_name from bounded x
 cross join lateral (select array_agg(z order by z) dims from unnest(array[floor(x.cargo_length_cm*10)::integer,floor(x.cargo_width_cm*10)::integer,floor(x.cargo_height_cm*10)::integer]) z) cargo
 where app_private.tuktuk_company_paid_active_v2(a.project_id,x.user_id)
 and coalesce(app_private.marketplace_driver_identity_verified_v1(a.project_id,x.user_id),false)
 and coalesce(app_private.marketplace_onboarding_requirements_complete(x.user_id,x.vehicle_id),false)
 and coalesce(app_private.marketplace_wallet_available_balance(a.project_id,x.user_id),0)>0 and coalesce(app_private.wallet_debt(a.project_id,x.user_id),1)=0
 and not exists(select 1 from app_private.tuktuk_company_route_proof_stops s join public.tuktuk_company_route_plan_parcels pp on pp.plan_id=a.plan_id and pp.parcel_id=s.parcel_id cross join lateral(select array_agg(z order by z) d from unnest(array[pp.length_mm,pp.width_mm,pp.height_mm]) z) package
 where s.proof_id=a.proof_id and s.route_id=a.route_id and (package.d[1]>cargo.dims[1] or package.d[2]>cargo.dims[2] or package.d[3]>cargo.dims[3]))
 and not exists(select 1 from public.job_assignments j where j.project_id=a.project_id and (j.driver_user_id=x.user_id or j.vehicle_id=x.vehicle_id) and j.completed_at is null and j.cancelled_at is null)
 and not exists(select 1 from app_private.marketplace_scheduled_assignments s where s.project_id=a.project_id and s.driver_id=x.user_id and s.status in ('pending','accepted') and s.cancelled_at is null
 and s.pickup_at<r.completion_at and s.pickup_at+make_interval(mins=>s.duration_minutes)>p.depart_at)
 and not exists(select 1 from app_private.marketplace_open_scheduled_offers s where s.project_id=a.project_id and (s.claimed_driver_id=x.user_id or s.claimed_vehicle_id=x.vehicle_id) and s.status in ('claiming','claimed') and s.cancelled_at is null
 and s.pickup_at<r.completion_at and s.pickup_at+make_interval(mins=>s.duration_minutes)>p.depart_at)
 order by x.display_name,x.user_id,x.vehicle_id limit (p_limit+1)
 )
 select jsonb_build_object('approval_id',a.id,'route_id',a.route_id,'snapshot_only',true,'checked_at',statement_timestamp(),'truncated',(select count(*)>100 from pool) or (select count(*)>p_limit from eligible),
 'candidates',(select coalesce(jsonb_agg(jsonb_build_object('driver_id',z.user_id,'display_name',z.display_name,'vehicle_id',z.vehicle_id,'category_code',z.category_code) order by z.display_name,z.user_id,z.vehicle_id),'[]'::jsonb) from (select * from eligible order by display_name,user_id,vehicle_id limit p_limit) z)) into result;
 return result;
end $$;
-- Must be called while the selected driver's existing native scheduling lock and row locks are held.
-- The same accepted commercial snapshot and live verified/paid/compatible native driver must still match.
create function app_private.tuktuk_company_offer_context_v2(p_project uuid,p_approval uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare s app_private.tuktuk_company_dispatch_selections_v2%rowtype;q app_private.tuktuk_company_quote_revisions_v2%rowtype;
 a app_private.tuktuk_company_quote_revision_acceptances_v2%rowtype;va app_private.tuktuk_company_verified_acceptances%rowtype;
 l app_private.tuktuk_company_quote_revision_lines_v2%rowtype;p public.tuktuk_company_route_plans%rowtype;
 r app_private.tuktuk_company_route_proof_routes%rowtype; end_at timestamptz;
begin
 select * into s from app_private.tuktuk_company_dispatch_selections_v2 where project_id=p_project and approval_id=p_approval;
 if not found then raise exception 'PRIVATE_OFFER_SELECTION_REQUIRED' using errcode='42501';end if;
 -- Coordinate with the existing private scheduled driver advisory lock; native acceptance must
 -- later take its own canonical additional job/wallet locks, not use this candidate as a reservation.
 perform pg_advisory_xact_lock(hashtextextended('scheduled-assignment:driver:'||s.driver_id::text,0));
 perform 1 from public.driver_profiles where project_id=p_project and user_id=s.driver_id for update;
 if not found then raise exception 'PRIVATE_OFFER_DRIVER_UNAVAILABLE' using errcode='42501';end if;
 perform 1 from public.vehicles where project_id=p_project and id=s.vehicle_id and owner_user_id=s.driver_id for update;
 if not found then raise exception 'PRIVATE_OFFER_DRIVER_UNAVAILABLE' using errcode='42501';end if;
 perform 1 from public.driver_vehicle_assignments where project_id=p_project and driver_user_id=s.driver_id and vehicle_id=s.vehicle_id for update;
 if not found then raise exception 'PRIVATE_OFFER_DRIVER_UNAVAILABLE' using errcode='42501';end if;
 select * into q from app_private.tuktuk_company_quote_revisions_v2 where id=s.revision_id and company_id=s.company_id and project_id=p_project;
 select * into a from app_private.tuktuk_company_quote_revision_acceptances_v2 where revision_id=s.revision_id and company_id=s.company_id;
 if not found or a.snapshot_digest is distinct from s.snapshot_digest or a.snapshot_digest is distinct from app_private.tuktuk_company_revision_digest_v2(s.revision_id)
 or exists(select 1 from app_private.tuktuk_company_quote_revisions_v2 where order_id=q.order_id and revision>q.revision) then raise exception 'PRIVATE_OFFER_STALE_QUOTE' using errcode='22023';end if;
 select * into l from app_private.tuktuk_company_quote_revision_lines_v2 where revision_id=s.revision_id and route_id=s.route_id and approval_id=s.approval_id;
 if not found or row(l.driver_id,l.vehicle_id,l.net_cup_cents,l.helper_cup_cents) is distinct from row(s.driver_id,s.vehicle_id,s.net_cup_cents,s.helper_cup_cents) then raise exception 'PRIVATE_OFFER_STALE_QUOTE' using errcode='22023';end if;
 select * into va from app_private.tuktuk_company_verified_acceptances where order_id=q.order_id and project_id=p_project and company_id=s.company_id and proof_id=q.proof_id and quote_id=q.v1_quote_id and actor_user_id=a.actor;
 if not found or not public.service_tuktuk_company_require_accepted_route_quote(va.actor_user_id,s.company_id,q.order_id,va.plan_id,q.proof_id,q.v1_quote_id) then raise exception 'PRIVATE_OFFER_PROOF_INVALID' using errcode='42501';end if;
 select * into strict p from public.tuktuk_company_route_plans where id=va.plan_id and order_id=q.order_id and company_id=s.company_id and project_id=p_project;
 select * into strict r from app_private.tuktuk_company_route_proof_routes where proof_id=q.proof_id and route_id=s.route_id and project_id=p_project and company_id=s.company_id;
 end_at:=least(va.proof_expires_at,p.depart_at);
 if end_at<=clock_timestamp() then raise exception 'PRIVATE_OFFER_PROOF_EXPIRED' using errcode='22023';end if;
 if not app_private.tuktuk_company_paid_active_v2(p_project,s.driver_id)
 or not app_private.tuktuk_company_driver_eligible(s.approval_id,s.driver_id,s.vehicle_id,true)
 or exists(select 1 from public.job_assignments j where j.project_id=p_project and (j.driver_user_id=s.driver_id or j.vehicle_id=s.vehicle_id) and j.completed_at is null and j.cancelled_at is null)
 or exists(select 1 from app_private.marketplace_scheduled_assignments z where z.driver_id=s.driver_id and z.status in ('pending','accepted') and z.cancelled_at is null and z.pickup_at<r.completion_at and z.pickup_at+make_interval(mins=>z.duration_minutes)>p.depart_at)
 or exists(select 1 from app_private.marketplace_open_scheduled_offers z where z.project_id=p_project and (z.claimed_driver_id=s.driver_id or z.claimed_vehicle_id=s.vehicle_id) and z.status in ('claiming','claimed') and z.cancelled_at is null and z.pickup_at<r.completion_at and z.pickup_at+make_interval(mins=>z.duration_minutes)>p.depart_at)
 or exists(select 1 from app_private.tuktuk_company_native_offers z where z.approval_id=s.approval_id)
 or exists(select 1 from app_private.tuktuk_company_execution_links z where z.route_id=s.route_id)
 then raise exception 'PRIVATE_OFFER_DRIVER_UNAVAILABLE' using errcode='42501';end if;
 return jsonb_build_object('expires_at',end_at,'departure_at',p.depart_at,'completion_at',r.completion_at,'net_cup_cents',s.net_cup_cents,'helper_cup_cents',s.helper_cup_cents);
end $$;
create function app_private.tuktuk_company_issue_private_offer_v2(p_project uuid,p_approval uuid,p_key uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare s app_private.tuktuk_company_dispatch_selections_v2%rowtype;offer app_private.tuktuk_company_private_offers_v2%rowtype;
 actor uuid:=app_private.tuktuk_company_actor();ctx jsonb;
begin
 if actor is null or p_key is null or not app_private.tuktuk_company_admin_inbox_operator(p_project) then raise exception 'PRIVATE_OFFER_FORBIDDEN' using errcode='42501';end if;
 perform pg_advisory_xact_lock(hashtextextended('company-private-offer:key:'||p_project::text||':'||p_key::text,0));
 select * into offer from app_private.tuktuk_company_private_offers_v2 where project_id=p_project and request_key=p_key;
 if found then
 if offer.approval_id<>p_approval or offer.issued_by<>actor then raise exception 'PRIVATE_OFFER_KEY_CONFLICT' using errcode='22023';end if;return offer.id;
 end if;
 select * into s from app_private.tuktuk_company_dispatch_selections_v2 where project_id=p_project and approval_id=p_approval for share;
 if not found then raise exception 'PRIVATE_OFFER_SELECTION_REQUIRED' using errcode='42501';end if;
 -- Proof and exact selection revalidation; no separate dispatch job generated here.
 ctx:=app_private.tuktuk_company_offer_context_v2(p_project,p_approval);
 if exists(select 1 from app_private.tuktuk_company_private_offers_v2 where approval_id=s.approval_id) then raise exception 'PRIVATE_OFFER_ALREADY_ISSUED' using errcode='22023';end if;
 insert into app_private.tuktuk_company_private_offers_v2(project_id,company_id,revision_id,route_id,approval_id,driver_id,vehicle_id,issued_by,request_key,snapshot_digest,issued_at,expires_at)
 values(p_project,s.company_id,s.revision_id,s.route_id,s.approval_id,s.driver_id,s.vehicle_id,actor,p_key,s.snapshot_digest,clock_timestamp(),(ctx->>'expires_at')::timestamptz) returning * into offer;
 return offer.id;
end $$;
-- No general group or other driver's offers visible. No addresses, phone, fee, FX or gross total.
create function app_private.tuktuk_company_my_private_offers_v2(p_limit integer default 25)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=app_private.tuktuk_company_actor();
begin
 if actor is null or p_limit is null or p_limit not between 1 and 50 then raise exception 'PRIVATE_OFFER_FORBIDDEN' using errcode='42501';end if;
 return (select coalesce(jsonb_agg(jsonb_build_object('offer_id',o.id,'route_id',o.route_id,'departure_at',p.depart_at,'expires_at',o.expires_at,
 'delivery_count',l.delivery_count,'net_cup_cents',s.net_cup_cents,'support_cup_cents',s.helper_cup_cents,'support_included',true,'currency','CUP',
 'state',coalesce(e.event,case when o.expires_at<=statement_timestamp() then 'expired' else 'pending' end),'native_assignment',false) order by o.issued_at desc),'[]'::jsonb)
 from (select * from app_private.tuktuk_company_private_offers_v2 x where x.driver_id=actor order by x.issued_at desc limit p_limit) o
 join app_private.tuktuk_company_dispatch_selections_v2 s on s.revision_id=o.revision_id and s.route_id=o.route_id and s.driver_id=actor and s.approval_id=o.approval_id and s.vehicle_id=o.vehicle_id and s.snapshot_digest=o.snapshot_digest
 join app_private.tuktuk_company_quote_revision_lines_v2 l on l.revision_id=s.revision_id and l.route_id=s.route_id
 join app_private.tuktuk_company_dispatch_approvals d on d.id=s.approval_id
 join public.tuktuk_company_route_plans p on p.id=d.plan_id and p.project_id=o.project_id and p.company_id=o.company_id
 left join app_private.tuktuk_company_private_offer_events_v2 e on e.offer_id=o.id);
end $$;
create function app_private.tuktuk_company_private_offer_response_v2(p_offer uuid,p_accept boolean,p_key uuid)
returns text language plpgsql security definer set search_path='' as $$
declare o app_private.tuktuk_company_private_offers_v2%rowtype;e app_private.tuktuk_company_private_offer_events_v2%rowtype;actor uuid:=app_private.tuktuk_company_actor(); event_name text;
begin
 if actor is null or p_key is null or p_accept is null then raise exception 'PRIVATE_OFFER_FORBIDDEN' using errcode='42501';end if;
 -- Serialize same exact driver authority as issuance before row lock; do not lock another driver's row.
 select * into o from app_private.tuktuk_company_private_offers_v2 where id=p_offer and driver_id=actor;
 if not found then raise exception 'PRIVATE_OFFER_FORBIDDEN' using errcode='42501';end if;
 perform pg_advisory_xact_lock(hashtextextended('scheduled-assignment:driver:'||actor::text,0));
 select * into strict o from app_private.tuktuk_company_private_offers_v2 where id=p_offer and driver_id=actor for update;
 select * into e from app_private.tuktuk_company_private_offer_events_v2 where offer_id=o.id;
 event_name:=case when p_accept then 'accepted_pending_native' else 'declined' end;
 if found then
 if e.actor=actor and e.request_key=p_key and e.event in (event_name,'expired') then return e.event;end if;
 raise exception 'PRIVATE_OFFER_ALREADY_DECIDED' using errcode='22023';end if;
 if o.expires_at<=clock_timestamp() then event_name:='expired';
 elsif p_accept then perform app_private.tuktuk_company_offer_context_v2(o.project_id,o.approval_id);end if;
 insert into app_private.tuktuk_company_private_offer_events_v2(offer_id,actor,request_key,event) values(o.id,actor,p_key,event_name);
 return event_name;
end $$;
create function app_private.tuktuk_company_cancel_private_offer_v2(p_project uuid,p_offer uuid,p_key uuid)
returns text language plpgsql security definer set search_path='' as $$
declare o app_private.tuktuk_company_private_offers_v2%rowtype;e app_private.tuktuk_company_private_offer_events_v2%rowtype;actor uuid:=app_private.tuktuk_company_actor();
begin
 if actor is null or p_key is null or not app_private.tuktuk_company_admin_inbox_operator(p_project) then raise exception 'PRIVATE_OFFER_FORBIDDEN' using errcode='42501';end if;
 select * into o from app_private.tuktuk_company_private_offers_v2 where id=p_offer and project_id=p_project;
 if not found then raise exception 'PRIVATE_OFFER_FORBIDDEN' using errcode='42501';end if;
 perform pg_advisory_xact_lock(hashtextextended('scheduled-assignment:driver:'||o.driver_id::text,0));
 select * into strict o from app_private.tuktuk_company_private_offers_v2 where id=p_offer and project_id=p_project for update;
 select * into e from app_private.tuktuk_company_private_offer_events_v2 where offer_id=o.id;
 if found then if e.actor=actor and e.request_key=p_key and e.event='cancelled' then return e.event;end if;raise exception 'PRIVATE_OFFER_ALREADY_DECIDED' using errcode='22023';end if;
 insert into app_private.tuktuk_company_private_offer_events_v2(offer_id,actor,request_key,event) values(o.id,actor,p_key,'cancelled');
 return 'cancelled';
end $$;
revoke all on function app_private.tuktuk_company_paid_active_v2(uuid,uuid),app_private.tuktuk_company_offer_context_v2(uuid,uuid),app_private.tuktuk_company_issue_private_offer_v2(uuid,uuid,uuid),app_private.tuktuk_company_my_private_offers_v2(integer),app_private.tuktuk_company_private_offer_response_v2(uuid,boolean,uuid),app_private.tuktuk_company_cancel_private_offer_v2(uuid,uuid,uuid) from public,anon,authenticated,service_role;


-- exact candidate source tuktuk-company-private-dispatch-api-candidate.sql
-- Candidate only. Driver-private direct offers, no exposed RPC grants or live enablement.

create table app_private.tuktuk_company_private_dispatch_policy_v2(project_id uuid primary key references public.projects(id),enabled boolean not null default false);
alter table app_private.tuktuk_company_private_dispatch_policy_v2 enable row level security;
revoke all on app_private.tuktuk_company_private_dispatch_policy_v2 from public,anon,authenticated,service_role;
create function app_private.tuktuk_company_private_dispatch_ready_v2()
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.projects p join app_private.tuktuk_company_private_dispatch_policy_v2 g on g.project_id=p.id and g.enabled
 where p.slug='tuktuk-control' and app_private.tuktuk_company_actor() is not null
 and app_private.tuktuk_company_paid_active_v2(p.id,app_private.tuktuk_company_actor())
 and coalesce(app_private.marketplace_driver_identity_verified_v1(p.id,app_private.tuktuk_company_actor()),false)
 and coalesce(app_private.wallet_debt(p.id,app_private.tuktuk_company_actor()),1)=0
 and exists(select 1 from app_private.marketplace_impulsa_applications i where i.project_id=p.id and i.driver_user_id=app_private.tuktuk_company_actor() and i.status='approved'))
$$;
create function app_private.tuktuk_company_private_dispatch_list_v2(p_limit integer default 25)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not app_private.tuktuk_company_private_dispatch_ready_v2() then raise exception 'PRIVATE_OFFER_FORBIDDEN' using errcode='42501';end if;
 return (select coalesce(jsonb_agg(x-'support_cup_cents' order by n), '[]'::jsonb) from jsonb_array_elements(app_private.tuktuk_company_my_private_offers_v2(p_limit)) with ordinality as a(x,n));
end $$;
create function app_private.tuktuk_company_private_dispatch_respond_v2(p_offer uuid,p_accept boolean,p_key uuid)
returns text language plpgsql security definer set search_path='' as $$
begin
 if not app_private.tuktuk_company_private_dispatch_ready_v2() then raise exception 'PRIVATE_OFFER_FORBIDDEN' using errcode='42501';end if;
 -- Core rechecks the exact selected actor, driver balance, route/vehicle, current quote and existing schedule lock.
 return app_private.tuktuk_company_private_offer_response_v2(p_offer,p_accept,p_key);
end $$;
create function app_private.tuktuk_company_private_dispatch_issue_v2(p_project uuid,p_approval uuid,p_key uuid)
returns uuid language plpgsql security definer set search_path='' as $$
begin
 if not exists(select 1 from app_private.tuktuk_company_private_dispatch_policy_v2 where project_id=p_project and enabled) or not app_private.tuktuk_company_admin_inbox_operator(p_project) then raise exception 'PRIVATE_OFFER_FORBIDDEN' using errcode='42501';end if;
 return app_private.tuktuk_company_issue_private_offer_v2(p_project,p_approval,p_key);
end $$;
create function public.driver_tuktuk_company_private_offers_ready_v2() returns boolean language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_private_dispatch_ready_v2()$$;
create function public.driver_list_tuktuk_company_private_offers_v2(p_limit integer default 25) returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_private_dispatch_list_v2($1)$$;
create function public.driver_respond_tuktuk_company_private_offer_v2(p_offer uuid,p_accept boolean,p_key uuid) returns text language sql security invoker set search_path='' as $$select app_private.tuktuk_company_private_dispatch_respond_v2($1,$2,$3)$$;
create function public.admin_issue_tuktuk_company_private_offer_v2(p_project uuid,p_approval uuid,p_key uuid) returns uuid language sql security invoker set search_path='' as $$select app_private.tuktuk_company_private_dispatch_issue_v2($1,$2,$3)$$;
revoke all on function app_private.tuktuk_company_private_dispatch_ready_v2(),app_private.tuktuk_company_private_dispatch_list_v2(integer),app_private.tuktuk_company_private_dispatch_respond_v2(uuid,boolean,uuid),app_private.tuktuk_company_private_dispatch_issue_v2(uuid,uuid,uuid),public.driver_tuktuk_company_private_offers_ready_v2(),public.driver_list_tuktuk_company_private_offers_v2(integer),public.driver_respond_tuktuk_company_private_offer_v2(uuid,boolean,uuid),public.admin_issue_tuktuk_company_private_offer_v2(uuid,uuid,uuid) from public,anon,authenticated,service_role;


-- exact candidate source tuktuk-company-shared-occupancy-candidate.sql
-- Candidate cross-lane occupancy interlock, never applied to production.
-- Does not create ordinary jobs, change wallet balances or use radar.
-- Feature must stay disabled until exact native staging regression and company
-- execution/receipt completion are implemented; no callable grants.

create table app_private.tuktuk_company_route_occupancies_v3(
 offer_id uuid primary key references app_private.tuktuk_company_private_offers_v2(id),
 project_id uuid not null,driver_id uuid not null,vehicle_id text not null,
 acquired_at timestamptz not null default clock_timestamp(),released_at timestamptz,
 check(released_at is null or released_at>=acquired_at)
);
create unique index tuktuk_company_active_driver_v3 on app_private.tuktuk_company_route_occupancies_v3(project_id,driver_id) where released_at is null;
create unique index tuktuk_company_active_vehicle_v3 on app_private.tuktuk_company_route_occupancies_v3(project_id,vehicle_id) where released_at is null;
alter table app_private.tuktuk_company_route_occupancies_v3 enable row level security;
revoke all on app_private.tuktuk_company_route_occupancies_v3 from public,anon,authenticated,service_role;
-- Same advisory keys and lock order for both native and company acceptance.
create function app_private.tuktuk_company_lock_shared_occupancy_v3(p_project uuid,p_driver uuid,p_vehicle text)
returns void language plpgsql security definer set search_path='' as $$
begin
 if p_project is null or p_driver is null or p_vehicle is null or length(p_vehicle)=0 then raise exception 'COMPANY_OCCUPANCY_INVALID' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended('tuktuk-company-active-driver:'||p_project::text||':'||p_driver::text,0));
 perform pg_advisory_xact_lock(hashtextextended('tuktuk-company-active-vehicle:'||p_project::text||':'||p_vehicle,0));
end $$;
create function app_private.tuktuk_company_native_active_assignment_interlock_v3()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 -- Ordinary finishing/cancellation is untouched. Existing/in-flight B2B custody
 -- remains protected when new offer policy is disabled; onboarding may not bypass it.
 if new.completed_at is not null or new.cancelled_at is not null then return new;end if;
 if not exists(select 1 from app_private.tuktuk_company_private_dispatch_policy_v2 where project_id=new.project_id and enabled)
 and not exists(select 1 from app_private.tuktuk_company_route_occupancies_v3 where project_id=new.project_id and released_at is null) then return new;end if;
 perform app_private.tuktuk_company_lock_shared_occupancy_v3(new.project_id,new.driver_user_id,new.vehicle_id);
 if exists(select 1 from app_private.tuktuk_company_route_occupancies_v3 o where o.project_id=new.project_id and o.released_at is null and (o.driver_id=new.driver_user_id or o.vehicle_id=new.vehicle_id)) then raise exception 'COMPANY_DRIVER_OR_VEHICLE_IN_SERVICE' using errcode='42501';end if;
 return new;
end $$;
-- Native occupancy trigger intentionally omitted until independent activation review.

create function app_private.tuktuk_company_acquire_active_occupancy_v3(p_offer uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare o app_private.tuktuk_company_private_offers_v2%rowtype;old app_private.tuktuk_company_route_occupancies_v3%rowtype;v_actor uuid:=app_private.tuktuk_company_actor();ctx jsonb;
begin
 if v_actor is null or not app_private.tuktuk_company_private_dispatch_ready_v2() then raise exception 'COMPANY_OCCUPANCY_FORBIDDEN' using errcode='42501';end if;
 select * into o from app_private.tuktuk_company_private_offers_v2 where id=p_offer and driver_id=v_actor;
 if not found or not exists(select 1 from app_private.tuktuk_company_private_offer_events_v2 e where e.offer_id=o.id and e.actor=v_actor and e.event='accepted_pending_native') then raise exception 'COMPANY_OCCUPANCY_FORBIDDEN' using errcode='42501';end if;
 -- First existing company/native schedule and physical vehicle locks; then
 -- the common driver/vehicle advisory locks, matching native insert order.
 ctx:=app_private.tuktuk_company_offer_context_v2(o.project_id,o.approval_id);
 perform app_private.tuktuk_company_lock_shared_occupancy_v3(o.project_id,o.driver_id,o.vehicle_id);
 select * into old from app_private.tuktuk_company_route_occupancies_v3 where offer_id=o.id;
 if found then
  if old.released_at is not null then raise exception 'COMPANY_OCCUPANCY_TERMINAL' using errcode='22023';end if;return o.id;
 end if;
 if exists(select 1 from public.job_assignments x where x.project_id=o.project_id and x.completed_at is null and x.cancelled_at is null and (x.driver_user_id=o.driver_id or x.vehicle_id=o.vehicle_id))
 or exists(select 1 from app_private.tuktuk_company_route_occupancies_v3 x where x.project_id=o.project_id and x.released_at is null and (x.driver_id=o.driver_id or x.vehicle_id=o.vehicle_id))
 then raise exception 'COMPANY_DRIVER_OR_VEHICLE_IN_SERVICE' using errcode='42501';end if;
 insert into app_private.tuktuk_company_route_occupancies_v3(offer_id,project_id,driver_id,vehicle_id) values(o.id,o.project_id,o.driver_id,o.vehicle_id);
 return o.id;
end $$;
revoke all on function app_private.tuktuk_company_lock_shared_occupancy_v3(uuid,uuid,text),app_private.tuktuk_company_native_active_assignment_interlock_v3(),app_private.tuktuk_company_acquire_active_occupancy_v3(uuid) from public,anon,authenticated,service_role;


-- exact candidate source tuktuk-company-direct-execution-candidate.sql
-- CANDIDATE: dedicated company assignment/execution, no ordinary job or wallet commission.
-- This is a separate, initially disabled lane and no new callable grants are included.

create table app_private.tuktuk_company_direct_execution_policy_v3(project_id uuid primary key references public.projects(id),enabled boolean not null default false);
alter table app_private.tuktuk_company_direct_execution_policy_v3 enable row level security;
revoke all on app_private.tuktuk_company_direct_execution_policy_v3 from public,anon,authenticated,service_role;
alter table app_private.tuktuk_company_execution_links alter column native_job_id drop not null,alter column native_assignment_id drop not null,
 add column private_offer_id uuid unique references app_private.tuktuk_company_private_offers_v2(id), add column private_net_cup_cents bigint check(private_net_cup_cents>0),
 add constraint company_execution_exact_origin check((private_offer_id is null and private_net_cup_cents is null and native_job_id is not null and native_assignment_id is not null) or (private_offer_id is not null and private_net_cup_cents is not null and native_job_id is null and native_assignment_id is null));
create table app_private.tuktuk_company_direct_events_v3(
 execution_id uuid not null references app_private.tuktuk_company_execution_links(id),event text not null check(event in ('started','completed')),
 actor uuid not null,request_key uuid not null,happened_at timestamptz not null default clock_timestamp(),primary key(execution_id,event),unique(actor,request_key)
);
create table app_private.tuktuk_company_direct_net_due_v3(
 execution_id uuid primary key references app_private.tuktuk_company_execution_links(id),project_id uuid not null,driver_id uuid not null,company_id uuid not null,net_cup_cents bigint not null check(net_cup_cents>0),created_at timestamptz not null default clock_timestamp()
);
alter table app_private.tuktuk_company_direct_events_v3 enable row level security;
alter table app_private.tuktuk_company_direct_net_due_v3 enable row level security;
revoke all on app_private.tuktuk_company_direct_events_v3,app_private.tuktuk_company_direct_net_due_v3 from public,anon,authenticated,service_role;
create trigger company_direct_event_immutable before update or delete on app_private.tuktuk_company_direct_events_v3 for each row execute function app_private.tuktuk_company_immutable_order_row();
create trigger company_direct_due_immutable before update or delete on app_private.tuktuk_company_direct_net_due_v3 for each row execute function app_private.tuktuk_company_immutable_order_row();
create or replace function app_private.tuktuk_company_require_execution(p_execution uuid,p_actor uuid,p_in_progress boolean)
returns app_private.tuktuk_company_execution_links language plpgsql security definer set search_path='' as $$
declare x app_private.tuktuk_company_execution_links%rowtype;
begin
 if p_actor is null or not exists(select 1 from auth.users u where u.id=p_actor and u.email_confirmed_at is not null
    and u.deleted_at is null and not u.is_anonymous and coalesce(u.banned_until,'-infinity'::timestamptz)<=now()) then
   raise exception 'DELIVERY_FORBIDDEN' using errcode='42501'; end if;
 -- Dedicated path: an exact accepted private offer is the assignment, never a generic job.
 select e.* into x from app_private.tuktuk_company_execution_links e
 join app_private.tuktuk_company_private_offers_v2 o on o.id=e.private_offer_id and o.route_id=e.route_id and o.project_id=e.project_id and o.company_id=e.company_id and o.driver_id=p_actor
 join app_private.tuktuk_company_dispatch_selections_v2 s on s.revision_id=o.revision_id and s.route_id=o.route_id and s.approval_id=o.approval_id and s.driver_id=o.driver_id and s.vehicle_id=o.vehicle_id
 join app_private.tuktuk_company_quote_revisions_v2 q on q.id=s.revision_id and q.order_id=e.order_id and q.proof_id=e.proof_id and q.v1_quote_id=e.quote_id
 join app_private.tuktuk_company_quote_revision_acceptances_v2 a on a.revision_id=q.id and a.snapshot_digest=s.snapshot_digest
 join public.tuktuk_company_accounts c on c.id=e.company_id and c.project_id=e.project_id and c.active
 join public.driver_profiles d on d.project_id=e.project_id and d.user_id=p_actor and d.status='active' and d.activated_at is not null and d.suspended_at is null
 where e.id=p_execution and e.native_job_id is null and e.native_assignment_id is null and e.private_net_cup_cents=s.net_cup_cents
 and app_private.marketplace_driver_identity_verified_v1(e.project_id,p_actor)
 and (not p_in_progress or (exists(select 1 from app_private.tuktuk_company_direct_events_v3 t where t.execution_id=e.id and t.event='started') and exists(select 1 from app_private.tuktuk_company_route_occupancies_v3 p where p.offer_id=o.id and p.released_at is null)))
 for update of e;
 if found then return x;end if;
 select e.* into x from app_private.tuktuk_company_execution_links e
 join public.tuktuk_company_accounts c on c.id=e.company_id and c.project_id=e.project_id and c.active
 join app_private.tuktuk_company_quote_acceptances z on z.order_id=e.order_id and z.company_id=e.company_id and z.project_id=e.project_id and z.quote_id=e.quote_id
 join app_private.tuktuk_company_verified_acceptances va on va.order_id=e.order_id and va.company_id=e.company_id and va.project_id=e.project_id and va.quote_id=e.quote_id and va.proof_id=e.proof_id
 join app_private.tuktuk_company_quote_route_lines l on l.quote_id=e.quote_id and l.route_id=e.route_id and l.order_id=e.order_id
 join public.jobs j on j.id=e.native_job_id and j.project_id=e.project_id
 join public.job_assignments a on a.id=e.native_assignment_id and a.project_id=e.project_id and a.job_id=j.id
 join public.driver_profiles d on d.project_id=e.project_id and d.user_id=a.driver_user_id and d.status='active' and d.suspended_at is null and d.activated_at is not null
 join app_private.marketplace_impulsa_applications imp on imp.project_id=e.project_id and imp.driver_user_id=d.user_id and imp.status='approved'
 join public.vehicles v on v.project_id=e.project_id and v.id=a.vehicle_id and v.deleted_at is null and v.marketplace_status='active'
 where e.id=p_execution and a.driver_user_id=p_actor and a.accepted_at<=now() and not j.is_test and j.test_deleted_at is null
 and j.currency='CUP' and j.final_price=l.driver_net_cup_cents::numeric/100
 and a.billing_mode='company_net_paid' and a.commission_amount_snapshot=0
 and ((p_in_progress and j.status='in_progress' and a.completed_at is null) or
      (not p_in_progress and j.status in ('in_progress','completed','settled')))
 for update of j,a;
 if not found then raise exception 'DELIVERY_FORBIDDEN' using errcode='42501'; end if;
 return x;
end $$;

create or replace function app_private.tuktuk_company_offer_context_v2(p_project uuid,p_approval uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare s app_private.tuktuk_company_dispatch_selections_v2%rowtype;q app_private.tuktuk_company_quote_revisions_v2%rowtype;
 a app_private.tuktuk_company_quote_revision_acceptances_v2%rowtype;va app_private.tuktuk_company_verified_acceptances%rowtype;
 l app_private.tuktuk_company_quote_revision_lines_v2%rowtype;p public.tuktuk_company_route_plans%rowtype;
 r app_private.tuktuk_company_route_proof_routes%rowtype; end_at timestamptz;
begin
 select * into s from app_private.tuktuk_company_dispatch_selections_v2 where project_id=p_project and approval_id=p_approval;
 if not found then raise exception 'PRIVATE_OFFER_SELECTION_REQUIRED' using errcode='42501';end if;
 -- Coordinate with the existing private scheduled driver advisory lock; native acceptance must
 -- later take its own canonical additional job/wallet locks, not use this candidate as a reservation.
 perform pg_advisory_xact_lock(hashtextextended('scheduled-assignment:driver:'||s.driver_id::text,0));
 perform 1 from public.driver_profiles where project_id=p_project and user_id=s.driver_id for update;
 if not found then raise exception 'PRIVATE_OFFER_DRIVER_UNAVAILABLE' using errcode='42501';end if;
 perform 1 from public.vehicles where project_id=p_project and id=s.vehicle_id and owner_user_id=s.driver_id for update;
 if not found then raise exception 'PRIVATE_OFFER_DRIVER_UNAVAILABLE' using errcode='42501';end if;
 perform 1 from public.driver_vehicle_assignments where project_id=p_project and driver_user_id=s.driver_id and vehicle_id=s.vehicle_id for update;
 if not found then raise exception 'PRIVATE_OFFER_DRIVER_UNAVAILABLE' using errcode='42501';end if;
 select * into q from app_private.tuktuk_company_quote_revisions_v2 where id=s.revision_id and company_id=s.company_id and project_id=p_project;
 select * into a from app_private.tuktuk_company_quote_revision_acceptances_v2 where revision_id=s.revision_id and company_id=s.company_id;
 if not found or a.snapshot_digest is distinct from s.snapshot_digest or a.snapshot_digest is distinct from app_private.tuktuk_company_revision_digest_v2(s.revision_id)
 or exists(select 1 from app_private.tuktuk_company_quote_revisions_v2 where order_id=q.order_id and revision>q.revision) then raise exception 'PRIVATE_OFFER_STALE_QUOTE' using errcode='22023';end if;
 select * into l from app_private.tuktuk_company_quote_revision_lines_v2 where revision_id=s.revision_id and route_id=s.route_id and approval_id=s.approval_id;
 if not found or row(l.driver_id,l.vehicle_id,l.net_cup_cents,l.helper_cup_cents) is distinct from row(s.driver_id,s.vehicle_id,s.net_cup_cents,s.helper_cup_cents) then raise exception 'PRIVATE_OFFER_STALE_QUOTE' using errcode='22023';end if;
 select * into va from app_private.tuktuk_company_verified_acceptances where order_id=q.order_id and project_id=p_project and company_id=s.company_id and proof_id=q.proof_id and quote_id=q.v1_quote_id and actor_user_id=a.actor;
 if not found or not public.service_tuktuk_company_require_accepted_route_quote(va.actor_user_id,s.company_id,q.order_id,va.plan_id,q.proof_id,q.v1_quote_id) then raise exception 'PRIVATE_OFFER_PROOF_INVALID' using errcode='42501';end if;
 select * into strict p from public.tuktuk_company_route_plans where id=va.plan_id and order_id=q.order_id and company_id=s.company_id and project_id=p_project;
 select * into strict r from app_private.tuktuk_company_route_proof_routes where proof_id=q.proof_id and route_id=s.route_id and project_id=p_project and company_id=s.company_id;
 end_at:=least(va.proof_expires_at,p.depart_at);
 if end_at<=clock_timestamp() then raise exception 'PRIVATE_OFFER_PROOF_EXPIRED' using errcode='22023';end if;
 if not app_private.tuktuk_company_paid_active_v2(p_project,s.driver_id)
 or not app_private.tuktuk_company_driver_eligible(s.approval_id,s.driver_id,s.vehicle_id,true)
 or exists(select 1 from public.job_assignments j where j.project_id=p_project and (j.driver_user_id=s.driver_id or j.vehicle_id=s.vehicle_id) and j.completed_at is null and j.cancelled_at is null)
 or exists(select 1 from app_private.marketplace_scheduled_assignments z where z.driver_id=s.driver_id and z.status in ('pending','accepted') and z.cancelled_at is null and z.pickup_at<r.completion_at and z.pickup_at+make_interval(mins=>z.duration_minutes)>p.depart_at)
 or exists(select 1 from app_private.marketplace_open_scheduled_offers z where z.project_id=p_project and (z.claimed_driver_id=s.driver_id or z.claimed_vehicle_id=s.vehicle_id) and z.status in ('claiming','claimed') and z.cancelled_at is null and z.pickup_at<r.completion_at and z.pickup_at+make_interval(mins=>z.duration_minutes)>p.depart_at)
 or exists(select 1 from app_private.tuktuk_company_native_offers z where z.approval_id=s.approval_id)
 or exists(select 1 from app_private.tuktuk_company_execution_links z where z.route_id=s.route_id and not exists(select 1 from app_private.tuktuk_company_private_offers_v2 x where x.id=z.private_offer_id and x.approval_id=s.approval_id and x.driver_id=s.driver_id and x.vehicle_id=s.vehicle_id))
 then raise exception 'PRIVATE_OFFER_DRIVER_UNAVAILABLE' using errcode='42501';end if;
 return jsonb_build_object('expires_at',end_at,'departure_at',p.depart_at,'completion_at',r.completion_at,'net_cup_cents',s.net_cup_cents,'helper_cup_cents',s.helper_cup_cents);
end $$;
create function app_private.tuktuk_company_bind_direct_assignment_v3(p_offer uuid,p_key uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare o app_private.tuktuk_company_private_offers_v2%rowtype;s app_private.tuktuk_company_dispatch_selections_v2%rowtype;
 a app_private.tuktuk_company_dispatch_approvals%rowtype;x app_private.tuktuk_company_execution_links%rowtype;v_actor uuid:=app_private.tuktuk_company_actor();ctx jsonb;
begin
 if v_actor is null or p_key is null then raise exception 'COMPANY_DIRECT_FORBIDDEN' using errcode='42501';end if;
 select * into o from app_private.tuktuk_company_private_offers_v2 where id=p_offer and driver_id=v_actor;
 if not found or not exists(select 1 from app_private.tuktuk_company_direct_execution_policy_v3 where project_id=o.project_id and enabled) then raise exception 'COMPANY_DIRECT_FORBIDDEN' using errcode='42501';end if;
 if app_private.tuktuk_company_private_offer_response_v2(p_offer,true,p_key)<>'accepted_pending_native' then raise exception 'COMPANY_DIRECT_FORBIDDEN' using errcode='42501';end if;
 select * into x from app_private.tuktuk_company_execution_links where private_offer_id=o.id;
 if found then return x.id;end if;
 ctx:=app_private.tuktuk_company_offer_context_v2(o.project_id,o.approval_id);
 select * into strict s from app_private.tuktuk_company_dispatch_selections_v2 where revision_id=o.revision_id and route_id=o.route_id and approval_id=o.approval_id and driver_id=v_actor;
 select * into strict a from app_private.tuktuk_company_dispatch_approvals where id=o.approval_id and project_id=o.project_id and route_id=o.route_id;
 insert into app_private.tuktuk_company_execution_links(company_id,project_id,order_id,route_id,quote_id,proof_id,private_offer_id,private_net_cup_cents)
 values(a.company_id,a.project_id,a.order_id,a.route_id,a.quote_id,a.proof_id,o.id,s.net_cup_cents) returning * into x;
 return x.id;
end $$;
create function app_private.tuktuk_company_direct_itinerary_v3(p_execution uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare x app_private.tuktuk_company_execution_links%rowtype;b jsonb;
begin
 x:=app_private.tuktuk_company_require_execution(p_execution,app_private.tuktuk_company_actor(),false);
 if x.private_offer_id is null or exists(select 1 from app_private.tuktuk_company_direct_events_v3 where execution_id=x.id and event='completed') then raise exception 'DELIVERY_FORBIDDEN' using errcode='42501';end if;
 select jsonb_agg(jsonb_build_object('parcel_id',s.parcel_id,'ordinal',s.ordinal,'recipient_name',p.recipient_name,'address',p.address,'phone',p.phone,'alternate_phone',p.alternate_phone,'reference',p.reference,'lat',g.lat,'lon',g.lon,'scheduled_at',s.service_start) order by s.ordinal) into b
 from app_private.tuktuk_company_route_proof_stops s join public.tuktuk_company_parcels p on p.id=s.parcel_id and p.order_id=x.order_id and p.company_id=x.company_id
 join app_private.tuktuk_company_geocode_parcels g on g.batch_id=s.batch_id and g.parcel_id=s.parcel_id where s.proof_id=x.proof_id and s.route_id=x.route_id;
 return jsonb_build_object('execution_id',x.id,'net_cup_cents',x.private_net_cup_cents,'stops',b,'pickup',(select jsonb_build_object('address',p.pickup_address,'lat',g.pickup_lat,'lon',g.pickup_lon) from app_private.tuktuk_company_route_proofs f join public.tuktuk_company_route_plans p on p.id=f.plan_id join app_private.tuktuk_company_geocode_batches g on g.id=f.batch_id where f.id=x.proof_id));
end $$;
create function app_private.tuktuk_company_start_direct_execution_v3(p_execution uuid,p_key uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare x app_private.tuktuk_company_execution_links%rowtype;e app_private.tuktuk_company_direct_events_v3%rowtype;v_actor uuid:=app_private.tuktuk_company_actor();
begin
 x:=app_private.tuktuk_company_require_execution(p_execution,v_actor,false);
 if x.private_offer_id is null or p_key is null then raise exception 'COMPANY_DIRECT_FORBIDDEN' using errcode='42501';end if;
 select * into e from app_private.tuktuk_company_direct_events_v3 where execution_id=x.id and event='started';
 if found then if e.actor<>v_actor or e.request_key<>p_key then raise exception 'COMPANY_DIRECT_CONFLICT' using errcode='22023';end if;return x.id;end if;
 if not exists(select 1 from app_private.tuktuk_company_direct_execution_policy_v3 where project_id=x.project_id and enabled) then raise exception 'COMPANY_DIRECT_FORBIDDEN' using errcode='42501';end if;
 if not exists(select 1 from app_private.tuktuk_company_route_proofs f join public.tuktuk_company_route_plans p on p.id=f.plan_id where f.id=x.proof_id and f.expires_at>clock_timestamp() and p.depart_at-interval '10 minutes'<=clock_timestamp() and p.depart_at>clock_timestamp()) then raise exception 'COMPANY_DIRECT_DEPARTURE_OR_PROOF_REQUIRED' using errcode='22023';end if;
 perform app_private.tuktuk_company_acquire_active_occupancy_v3(x.private_offer_id);
 insert into app_private.tuktuk_company_direct_events_v3(execution_id,event,actor,request_key) values(x.id,'started',v_actor,p_key);
 return x.id;
end $$;
create function app_private.tuktuk_company_finish_direct_execution_v3(p_execution uuid,p_key uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare x app_private.tuktuk_company_execution_links%rowtype;e app_private.tuktuk_company_direct_events_v3%rowtype;
 o app_private.tuktuk_company_private_offers_v2%rowtype;l app_private.tuktuk_company_quote_revision_lines_v2%rowtype;v_actor uuid:=app_private.tuktuk_company_actor();
begin
 x:=app_private.tuktuk_company_require_execution(p_execution,v_actor,false);
 if x.private_offer_id is null or p_key is null then raise exception 'COMPANY_DIRECT_FORBIDDEN' using errcode='42501';end if;
 select * into e from app_private.tuktuk_company_direct_events_v3 where execution_id=x.id and event='completed';
 if found then if e.actor<>v_actor or e.request_key<>p_key then raise exception 'COMPANY_DIRECT_CONFLICT' using errcode='22023';end if;return x.id;end if;
 x:=app_private.tuktuk_company_require_execution(p_execution,v_actor,true);
 select * into strict o from app_private.tuktuk_company_private_offers_v2 where id=x.private_offer_id and driver_id=v_actor;
 select * into strict l from app_private.tuktuk_company_quote_revision_lines_v2 where revision_id=o.revision_id and route_id=x.route_id and approval_id=o.approval_id;
 if x.private_net_cup_cents<>l.net_cup_cents or (select count(*) from app_private.tuktuk_company_route_proof_stops where proof_id=x.proof_id and route_id=x.route_id)<>l.delivery_count
 or exists(select 1 from app_private.tuktuk_company_route_proof_stops s where s.proof_id=x.proof_id and s.route_id=x.route_id and not exists(
  select 1 from app_private.tuktuk_company_delivery_receipts r where r.execution_id=x.id and r.parcel_id=s.parcel_id and r.actor_id=v_actor and length(btrim(r.recipient_name))>0
  and (select count(*) from app_private.tuktuk_company_delivery_assets z join storage.objects obj on obj.id=z.object_id and obj.bucket_id=z.storage_bucket and obj.name=z.storage_path and obj.metadata->>'mimetype'=z.mime_type and obj.metadata->>'size'=z.byte_size::text where z.intent_id=r.intent_id and z.kind in ('photo','signature'))=2))
 then raise exception 'COMPANY_DELIVERIES_REQUIRED' using errcode='22023';end if;
 perform app_private.tuktuk_company_lock_shared_occupancy_v3(o.project_id,o.driver_id,o.vehicle_id);
 update app_private.tuktuk_company_route_occupancies_v3 set released_at=clock_timestamp() where offer_id=o.id and released_at is null;
 if not found then raise exception 'COMPANY_OCCUPANCY_MISSING' using errcode='42501';end if;
 insert into app_private.tuktuk_company_direct_events_v3(execution_id,event,actor,request_key) values(x.id,'completed',v_actor,p_key);
 insert into app_private.tuktuk_company_direct_net_due_v3(execution_id,project_id,driver_id,company_id,net_cup_cents) values(x.id,x.project_id,v_actor,x.company_id,x.private_net_cup_cents);
 return x.id;
end $$;
revoke all on function app_private.tuktuk_company_bind_direct_assignment_v3(uuid,uuid),app_private.tuktuk_company_direct_itinerary_v3(uuid),app_private.tuktuk_company_start_direct_execution_v3(uuid,uuid),app_private.tuktuk_company_finish_direct_execution_v3(uuid,uuid) from public,anon,authenticated,service_role;


-- exact candidate source tuktuk-company-direct-execution-api-candidate.sql
-- Candidate direct company execution adapters. No public grants; only the exact verified actor.

create function app_private.tuktuk_company_direct_driver_visible_v3()
returns boolean language sql stable security definer set search_path='' as $$
 select app_private.tuktuk_company_private_dispatch_ready_v2()
 or exists(select 1 from app_private.tuktuk_company_execution_links x
 join app_private.tuktuk_company_private_offers_v2 o on o.id=x.private_offer_id and o.driver_id=app_private.tuktuk_company_actor()
 join public.driver_profiles d on d.project_id=x.project_id and d.user_id=o.driver_id and d.status='active' and d.suspended_at is null and d.activated_at is not null
 where not exists(select 1 from app_private.tuktuk_company_direct_events_v3 e where e.execution_id=x.id and e.event='completed'))
$$;
create or replace function public.driver_tuktuk_company_private_offers_ready_v2()
returns boolean language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_direct_driver_visible_v3()$$;
create function app_private.tuktuk_company_direct_offer_list_v3(p_limit integer default 25)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not app_private.tuktuk_company_direct_driver_visible_v3() then raise exception 'PRIVATE_OFFER_FORBIDDEN' using errcode='42501';end if;
 return (select coalesce(jsonb_agg((r-'support_cup_cents')||jsonb_build_object('company_assignment',x.id is not null,'execution_id',x.id,'state',case
 when x.id is not null and exists(select 1 from app_private.tuktuk_company_direct_events_v3 t where t.execution_id=x.id and t.event='completed') then 'completed_company'
 when x.id is not null and exists(select 1 from app_private.tuktuk_company_direct_events_v3 t where t.execution_id=x.id and t.event='started') then 'in_progress_company'
 when x.id is not null then 'assigned_company' else r->>'state' end) order by n),'[]'::jsonb)
 from jsonb_array_elements(app_private.tuktuk_company_my_private_offers_v2(p_limit)) with ordinality a(r,n)
 left join app_private.tuktuk_company_execution_links x on x.private_offer_id=(r->>'offer_id')::uuid);
end $$;
create or replace function public.driver_list_tuktuk_company_private_offers_v2(p_limit integer default 25)
returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_direct_offer_list_v3($1)$$;
create function app_private.tuktuk_company_direct_offer_response_v3(p_offer uuid,p_accept boolean,p_key uuid)
returns text language plpgsql security definer set search_path='' as $$
declare o app_private.tuktuk_company_private_offers_v2%rowtype;x app_private.tuktuk_company_execution_links%rowtype;v_result uuid;
begin
 if p_accept is null or not app_private.tuktuk_company_private_dispatch_ready_v2() then raise exception 'PRIVATE_OFFER_FORBIDDEN' using errcode='42501';end if;
 select * into o from app_private.tuktuk_company_private_offers_v2 where id=p_offer and driver_id=app_private.tuktuk_company_actor();
 if not found then raise exception 'PRIVATE_OFFER_FORBIDDEN' using errcode='42501';end if;
 if p_accept and exists(select 1 from app_private.tuktuk_company_direct_execution_policy_v3 where project_id=o.project_id and enabled) then
   v_result:=app_private.tuktuk_company_bind_direct_assignment_v3(p_offer,p_key);
   if v_result is null then raise exception 'PRIVATE_OFFER_FORBIDDEN' using errcode='42501';end if;
   return 'assigned_company';
 end if;
 return app_private.tuktuk_company_private_dispatch_respond_v2(p_offer,p_accept,p_key);
end $$;
create or replace function public.driver_respond_tuktuk_company_private_offer_v2(p_offer uuid,p_accept boolean,p_key uuid)
returns text language sql security invoker set search_path='' as $$select app_private.tuktuk_company_direct_offer_response_v3($1,$2,$3)$$;
create function app_private.tuktuk_company_direct_itinerary_with_status_v3(p_execution uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare raw jsonb;
begin
 raw:=app_private.tuktuk_company_direct_itinerary_v3(p_execution);
 return raw || jsonb_build_object('stops',(select coalesce(jsonb_agg(p||jsonb_build_object('delivered',exists(select 1 from app_private.tuktuk_company_delivery_receipts r where r.execution_id=p_execution and r.parcel_id=(p->>'parcel_id')::uuid)) order by n),'[]'::jsonb) from jsonb_array_elements(raw->'stops') with ordinality a(p,n)));
end $$;
create function public.driver_get_tuktuk_company_itinerary_v3(p_execution uuid) returns jsonb language sql security invoker set search_path='' as $$select app_private.tuktuk_company_direct_itinerary_with_status_v3($1)$$;
create function public.driver_start_tuktuk_company_execution_v3(p_execution uuid,p_key uuid) returns uuid language sql security invoker set search_path='' as $$select app_private.tuktuk_company_start_direct_execution_v3($1,$2)$$;
create function public.driver_finish_tuktuk_company_execution_v3(p_execution uuid,p_key uuid) returns uuid language sql security invoker set search_path='' as $$select app_private.tuktuk_company_finish_direct_execution_v3($1,$2)$$;
revoke all on function app_private.tuktuk_company_direct_driver_visible_v3(),app_private.tuktuk_company_direct_offer_list_v3(integer),app_private.tuktuk_company_direct_offer_response_v3(uuid,boolean,uuid),app_private.tuktuk_company_direct_itinerary_with_status_v3(uuid),public.driver_tuktuk_company_private_offers_ready_v2(),public.driver_list_tuktuk_company_private_offers_v2(integer),public.driver_respond_tuktuk_company_private_offer_v2(uuid,boolean,uuid),public.driver_get_tuktuk_company_itinerary_v3(uuid),public.driver_start_tuktuk_company_execution_v3(uuid,uuid),public.driver_finish_tuktuk_company_execution_v3(uuid,uuid) from public,anon,authenticated,service_role;


-- exact candidate source tuktuk-company-helper-confirmation-candidate.sql
-- Additional company helper confirmation. No identities or independent helper charges.
create table app_private.tuktuk_company_helper_confirmations_v3(
 offer_id uuid primary key references app_private.tuktuk_company_private_offers_v2(id),
 driver_id uuid not null,request_key uuid not null,confirmed_at timestamptz not null default clock_timestamp(),
 unique(driver_id,request_key)
);
alter table app_private.tuktuk_company_helper_confirmations_v3 enable row level security;
revoke all on app_private.tuktuk_company_helper_confirmations_v3 from public,anon,authenticated,service_role;
create trigger company_helper_confirmation_immutable before update or delete on app_private.tuktuk_company_helper_confirmations_v3 for each row execute function app_private.tuktuk_company_immutable_order_row();
create function app_private.tuktuk_company_offer_helper_required_v3(p_offer uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select coalesce((select q.helper_contract_cents>0 from app_private.tuktuk_company_private_offers_v2 o join app_private.tuktuk_company_quote_revisions_v2 q on q.id=o.revision_id where o.id=p_offer),true)
$$;
create or replace function app_private.tuktuk_company_bind_direct_assignment_v3(p_offer uuid,p_key uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare o app_private.tuktuk_company_private_offers_v2%rowtype;s app_private.tuktuk_company_dispatch_selections_v2%rowtype;
 a app_private.tuktuk_company_dispatch_approvals%rowtype;x app_private.tuktuk_company_execution_links%rowtype;v_actor uuid:=app_private.tuktuk_company_actor();ctx jsonb;
begin
 if v_actor is null or p_key is null then raise exception 'COMPANY_DIRECT_FORBIDDEN' using errcode='42501';end if;
 select * into o from app_private.tuktuk_company_private_offers_v2 where id=p_offer and driver_id=v_actor;
 if not found or not exists(select 1 from app_private.tuktuk_company_direct_execution_policy_v3 where project_id=o.project_id and enabled) then raise exception 'COMPANY_DIRECT_FORBIDDEN' using errcode='42501';end if;
 if app_private.tuktuk_company_offer_helper_required_v3(o.id) and not exists(select 1 from app_private.tuktuk_company_helper_confirmations_v3 h where h.offer_id=o.id and h.driver_id=v_actor and h.request_key=p_key) then raise exception 'COMPANY_HELPER_CONFIRMATION_REQUIRED' using errcode='42501';end if;
 if app_private.tuktuk_company_private_offer_response_v2(p_offer,true,p_key)<>'accepted_pending_native' then raise exception 'COMPANY_DIRECT_FORBIDDEN' using errcode='42501';end if;
 select * into x from app_private.tuktuk_company_execution_links where private_offer_id=o.id;
 if found then return x.id;end if;
 ctx:=app_private.tuktuk_company_offer_context_v2(o.project_id,o.approval_id);
 select * into strict s from app_private.tuktuk_company_dispatch_selections_v2 where revision_id=o.revision_id and route_id=o.route_id and approval_id=o.approval_id and driver_id=v_actor;
 select * into strict a from app_private.tuktuk_company_dispatch_approvals where id=o.approval_id and project_id=o.project_id and route_id=o.route_id;
 insert into app_private.tuktuk_company_execution_links(company_id,project_id,order_id,route_id,quote_id,proof_id,private_offer_id,private_net_cup_cents)
 values(a.company_id,a.project_id,a.order_id,a.route_id,a.quote_id,a.proof_id,o.id,s.net_cup_cents) returning * into x;
 return x.id;
end $$;

create function app_private.tuktuk_company_driver_response_with_helper_v3(p_offer uuid,p_accept boolean,p_helper_confirmed boolean,p_key uuid)
returns text language plpgsql security definer set search_path='' as $$
declare o app_private.tuktuk_company_private_offers_v2%rowtype;h app_private.tuktuk_company_helper_confirmations_v3%rowtype;v_actor uuid:=app_private.tuktuk_company_actor();
begin
 if v_actor is null or p_key is null or p_accept is null or not app_private.tuktuk_company_private_dispatch_ready_v2() then raise exception 'PRIVATE_OFFER_FORBIDDEN' using errcode='42501';end if;
 select * into o from app_private.tuktuk_company_private_offers_v2 where id=p_offer and driver_id=v_actor;
 if not found then raise exception 'PRIVATE_OFFER_FORBIDDEN' using errcode='42501';end if;
 perform pg_advisory_xact_lock(hashtextextended('scheduled-assignment:driver:'||v_actor::text,0));
 select * into strict o from app_private.tuktuk_company_private_offers_v2 where id=p_offer and driver_id=v_actor for update;
 if p_accept and app_private.tuktuk_company_offer_helper_required_v3(o.id) then
  if p_helper_confirmed is distinct from true then raise exception 'COMPANY_HELPER_CONFIRMATION_REQUIRED' using errcode='42501';end if;
  select * into h from app_private.tuktuk_company_helper_confirmations_v3 where offer_id=o.id;
  if found then
   if h.driver_id<>v_actor or h.request_key<>p_key then raise exception 'COMPANY_HELPER_CONFIRMATION_CONFLICT' using errcode='22023';end if;
  else insert into app_private.tuktuk_company_helper_confirmations_v3(offer_id,driver_id,request_key) values(o.id,v_actor,p_key);end if;
 end if;
 return app_private.tuktuk_company_direct_offer_response_v3(p_offer,p_accept,p_key);
end $$;
create function public.driver_respond_tuktuk_company_private_offer_v3(p_offer uuid,p_accept boolean,p_helper_confirmed boolean,p_key uuid)
returns text language sql security invoker set search_path='' as $$select app_private.tuktuk_company_driver_response_with_helper_v3($1,$2,$3,$4)$$;
create or replace function public.driver_respond_tuktuk_company_private_offer_v2(p_offer uuid,p_accept boolean,p_key uuid)
returns text language sql security invoker set search_path='' as $$select app_private.tuktuk_company_driver_response_with_helper_v3($1,$2,false,$3)$$;
create function app_private.tuktuk_company_direct_offer_list_with_helper_v3(p_limit integer default 25)
returns jsonb language sql stable security definer set search_path='' as $$
select coalesce(jsonb_agg(r||jsonb_build_object('helper_required',app_private.tuktuk_company_offer_helper_required_v3((r->>'offer_id')::uuid)) order by n),'[]'::jsonb)
from jsonb_array_elements(app_private.tuktuk_company_direct_offer_list_v3(p_limit)) with ordinality a(r,n)
$$;
create or replace function public.driver_list_tuktuk_company_private_offers_v2(p_limit integer default 25)
returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_direct_offer_list_with_helper_v3($1)$$;
create function app_private.tuktuk_company_start_direct_with_helper_v3(p_execution uuid,p_helper_present boolean,p_key uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare x app_private.tuktuk_company_execution_links%rowtype;v_actor uuid:=app_private.tuktuk_company_actor();
begin
 x:=app_private.tuktuk_company_require_execution(p_execution,v_actor,false);
 if x.private_offer_id is null or (app_private.tuktuk_company_offer_helper_required_v3(x.private_offer_id) and (p_helper_present is distinct from true or not exists(select 1 from app_private.tuktuk_company_helper_confirmations_v3 where offer_id=x.private_offer_id and driver_id=v_actor))) then raise exception 'COMPANY_HELPER_CONFIRMATION_REQUIRED' using errcode='42501';end if;
 return app_private.tuktuk_company_start_direct_execution_v3(p_execution,p_key);
end $$;
create function public.driver_start_tuktuk_company_execution_v4(p_execution uuid,p_helper_present boolean,p_key uuid)
returns uuid language sql security invoker set search_path='' as $$select app_private.tuktuk_company_start_direct_with_helper_v3($1,$2,$3)$$;
create or replace function public.driver_start_tuktuk_company_execution_v3(p_execution uuid,p_key uuid)
returns uuid language sql security invoker set search_path='' as $$select app_private.tuktuk_company_start_direct_with_helper_v3($1,false,$2)$$;
revoke all on function app_private.tuktuk_company_offer_helper_required_v3(uuid),app_private.tuktuk_company_driver_response_with_helper_v3(uuid,boolean,boolean,uuid),public.driver_respond_tuktuk_company_private_offer_v3(uuid,boolean,boolean,uuid),app_private.tuktuk_company_direct_offer_list_with_helper_v3(integer),app_private.tuktuk_company_start_direct_with_helper_v3(uuid,boolean,uuid),public.driver_start_tuktuk_company_execution_v4(uuid,boolean,uuid) from public,anon,authenticated,service_role;

-- Latest real admin route draft to exact company-owned order and route plan.
-- No provider call, quote, driver assignment, job or charge. No caller grant.

create table app_private.tuktuk_company_intake_v4_materializations(
 intake_id uuid primary key references app_private.tuktuk_company_intakes_v3(id),
 draft_id uuid not null unique references app_private.tuktuk_company_intake_route_drafts_v4(id),
 order_id uuid not null unique references public.tuktuk_company_orders(id),
 plan_id uuid not null unique references public.tuktuk_company_route_plans(id),
 actor uuid not null,request_key uuid not null,created_at timestamptz not null default clock_timestamp(),unique(actor,request_key)
);
alter table app_private.tuktuk_company_intake_v4_materializations enable row level security;
revoke all on app_private.tuktuk_company_intake_v4_materializations from public,anon,authenticated,service_role;
create trigger company_intake_v4_materialization_immutable before update or delete on app_private.tuktuk_company_intake_v4_materializations for each row execute function app_private.tuktuk_company_intake_immutable_v3();
create function app_private.tuktuk_company_prevent_materialized_draft_revision_v4() returns trigger language plpgsql security definer set search_path='' as $$
begin if exists(select 1 from app_private.tuktuk_company_intake_v4_materializations where intake_id=new.intake_id) then raise exception 'COMPANY_DRAFT_ALREADY_MATERIALIZED' using errcode='22023';end if;return new;end $$;
create trigger company_no_materialized_draft_revision_v4 before insert on app_private.tuktuk_company_intake_route_drafts_v4 for each row execute function app_private.tuktuk_company_prevent_materialized_draft_revision_v4();
create function app_private.tuktuk_company_materialize_latest_draft_v4(p_company uuid,p_intake uuid,p_draft uuid,p_key uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare i app_private.tuktuk_company_intakes_v3%rowtype;d app_private.tuktuk_company_intake_route_drafts_v4%rowtype;
 old app_private.tuktuk_company_intake_v4_materializations%rowtype;v_actor uuid:=app_private.tuktuk_company_actor();ctx jsonb;
 parcels jsonb;measurements jsonb;o uuid;rp uuid;
begin
 if v_actor is null or p_key is null then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 -- Same lock order as portal access; do not impersonate either actor.
 perform 1 from public.tuktuk_company_accounts where id=p_company and active for update;
 if not found then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 perform 1 from app_private.tuktuk_company_access_pilots where company_id=p_company and enabled for share;
 if not found then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 perform 1 from app_private.tuktuk_company_intake_policy_v3 where company_id=p_company and enabled for share;
 if not found then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 ctx:=app_private.tuktuk_company_access_pilot_context(p_company);
 if ctx is null then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 select * into i from app_private.tuktuk_company_intakes_v3 where id=p_intake and company_id=p_company and actor=v_actor and project_id=(ctx->>'project_id')::uuid for update;
 if not found then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 select * into old from app_private.tuktuk_company_intake_v4_materializations where intake_id=i.id;
 if found then if old.actor<>v_actor or old.request_key<>p_key or old.draft_id<>p_draft then raise exception 'INTAKE_MATERIALIZATION_CONFLICT' using errcode='22023';end if;return jsonb_build_object('order_id',old.order_id,'plan_id',old.plan_id);end if;
 select * into d from app_private.tuktuk_company_intake_route_drafts_v4 where intake_id=i.id order by revision desc limit 1;
 if not found or d.id<>p_draft or d.depart_at<=clock_timestamp()+interval '2 minutes' then raise exception 'INTAKE_LATEST_DRAFT_REQUIRED' using errcode='22023';end if;
 select jsonb_agg(jsonb_build_object('parcel_key',p.parcel_key,'recipient_name',p.recipient_name,'address',p.address,'phone',p.phone,'alternate_phone',p.alternate_phone,'reference',p.reference) order by p.parcel_key) into parcels from app_private.tuktuk_company_intake_parcels_v3 p where p.intake_id=i.id;
 o:=app_private.tuktuk_company_create_order(i.company_id,gen_random_uuid(),parcels,d.routes);
 select jsonb_agg(jsonb_build_object('parcel_id',op.id,'weight_g',l.weight_g,'length_mm',l.length_mm,'width_mm',l.width_mm,'height_mm',l.height_mm,
 'window_start',case when p.window_from is null then d.depart_at else (((d.depart_at at time zone 'America/Havana')::date+p.window_from) at time zone 'America/Havana') end,
 'window_end',case when p.window_until is null then d.depart_at+interval '24 hours' else (((d.depart_at at time zone 'America/Havana')::date+p.window_until) at time zone 'America/Havana') end) order by p.parcel_key) into measurements
 from app_private.tuktuk_company_intake_parcels_v3 p join app_private.tuktuk_company_intake_loads_v3 l on l.intake_id=i.id and l.parcel_key=p.parcel_key join public.tuktuk_company_parcels op on op.order_id=o and op.parcel_key=p.parcel_key where p.intake_id=i.id;
 rp:=app_private.tuktuk_company_submit_route_plan(i.company_id,o,gen_random_uuid(),d.pickup_address,d.depart_at,measurements);
 insert into app_private.tuktuk_company_intake_v4_materializations values(i.id,d.id,o,rp,v_actor,p_key,clock_timestamp());
 return jsonb_build_object('order_id',o,'plan_id',rp);
end $$;
create function public.tuktuk_company_materialize_latest_draft_v4(p_company uuid,p_intake uuid,p_draft uuid,p_key uuid)
returns jsonb language sql security invoker set search_path='' as $$select app_private.tuktuk_company_materialize_latest_draft_v4($1,$2,$3,$4)$$;
-- Company own list holds only state and latest route draft identifier for explicit acceptance of prepared plan.
create function app_private.tuktuk_company_portal_intake_progress_v4(p_company uuid,p_limit integer default 25)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 return (select coalesce(jsonb_agg(x||jsonb_build_object('draft_id',d.id,'route_count',case when d.id is null then null else jsonb_array_length(d.routes) end,'state',case when m.intake_id is not null then 'plan_confirmed' when d.id is not null then 'route_draft_ready' else x->>'state' end) order by n),'[]'::jsonb)
 from jsonb_array_elements(app_private.tuktuk_company_portal_intake_list_v3(p_company,p_limit)) with ordinality a(x,n)
 left join lateral(select id,routes from app_private.tuktuk_company_intake_route_drafts_v4 where intake_id=(x->>'id')::uuid order by revision desc limit 1)d on true
 left join app_private.tuktuk_company_intake_v4_materializations m on m.intake_id=(x->>'id')::uuid);
end $$;
create function public.tuktuk_company_portal_intake_progress_v4(p_company uuid,p_limit integer default 25)
returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_portal_intake_progress_v4($1,$2)$$;
revoke all on function app_private.tuktuk_company_prevent_materialized_draft_revision_v4(),app_private.tuktuk_company_materialize_latest_draft_v4(uuid,uuid,uuid,uuid),public.tuktuk_company_materialize_latest_draft_v4(uuid,uuid,uuid,uuid),app_private.tuktuk_company_portal_intake_progress_v4(uuid,integer),public.tuktuk_company_portal_intake_progress_v4(uuid,integer) from public,anon,authenticated,service_role;

do $$declare f record; t regclass;begin
 foreach t in array array['app_private.tuktuk_company_daily_helper_candidates','app_private.tuktuk_company_delivery_assets','app_private.tuktuk_company_delivery_intents','app_private.tuktuk_company_delivery_receipts','app_private.tuktuk_company_direct_events_v3','app_private.tuktuk_company_direct_execution_policy_v3','app_private.tuktuk_company_direct_net_due_v3','app_private.tuktuk_company_dispatch_approvals','app_private.tuktuk_company_dispatch_selections_v2','app_private.tuktuk_company_execution_links','app_private.tuktuk_company_geocode_batches','app_private.tuktuk_company_geocode_parcels','app_private.tuktuk_company_helper_confirmations_v3','app_private.tuktuk_company_intake_v4_materializations','app_private.tuktuk_company_native_offers','app_private.tuktuk_company_net_payable_candidates','app_private.tuktuk_company_order_quotes','app_private.tuktuk_company_order_requests','app_private.tuktuk_company_personal_selection_candidates','app_private.tuktuk_company_private_dispatch_policy_v2','app_private.tuktuk_company_private_offer_events_v2','app_private.tuktuk_company_private_offers_v2','app_private.tuktuk_company_quote_acceptances','app_private.tuktuk_company_quote_revision_acceptances_v2','app_private.tuktuk_company_quote_revision_lines_v2','app_private.tuktuk_company_quote_revisions_v2','app_private.tuktuk_company_quote_route_lines','app_private.tuktuk_company_route_occupancies_v3','app_private.tuktuk_company_route_plan_requests','app_private.tuktuk_company_route_proof_routes','app_private.tuktuk_company_route_proof_stops','app_private.tuktuk_company_route_proofs','app_private.tuktuk_company_verified_acceptances','app_private.tuktuk_company_verified_quote_bindings','public.tuktuk_company_orders','public.tuktuk_company_parcels','public.tuktuk_company_route_plan_parcels','public.tuktuk_company_route_plans','public.tuktuk_company_route_stops','public.tuktuk_company_routes']::regclass[] loop
 execute format('alter table %s enable row level security',t);execute format('revoke all on %s from public,anon,authenticated,service_role',t);
 end loop;
 for f in select p.oid::regprocedure sig from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname||'.'||p.proname=any(array['app_private.tuktuk_company_accept_quote','app_private.tuktuk_company_accept_revision_v2','app_private.tuktuk_company_accept_verified_quote','app_private.tuktuk_company_acquire_active_occupancy_v3','app_private.tuktuk_company_admin_inbox_operator','app_private.tuktuk_company_admin_inbox_propose','app_private.tuktuk_company_admin_inbox_roster','app_private.tuktuk_company_admin_inbox_select','app_private.tuktuk_company_admin_real_inbox','app_private.tuktuk_company_admin_real_inbox_routes','app_private.tuktuk_company_admin_review_exact_route','app_private.tuktuk_company_admin_verified_roster','app_private.tuktuk_company_assigned_itinerary','app_private.tuktuk_company_bind_direct_assignment_v3','app_private.tuktuk_company_bind_native_assignment','app_private.tuktuk_company_bind_native_offer','app_private.tuktuk_company_cancel_private_offer_v2','app_private.tuktuk_company_compute_route_order','app_private.tuktuk_company_confirm_delivery','app_private.tuktuk_company_create_order','app_private.tuktuk_company_daily_helper_expected','app_private.tuktuk_company_delivery_asset_path','app_private.tuktuk_company_direct_driver_visible_v3','app_private.tuktuk_company_direct_itinerary_v3','app_private.tuktuk_company_direct_itinerary_with_status_v3','app_private.tuktuk_company_direct_offer_list_v3','app_private.tuktuk_company_direct_offer_list_with_helper_v3','app_private.tuktuk_company_direct_offer_response_v3','app_private.tuktuk_company_dispatch_approve','app_private.tuktuk_company_driver_eligible','app_private.tuktuk_company_driver_offer_ticket','app_private.tuktuk_company_driver_response_with_helper_v3','app_private.tuktuk_company_finish_direct_execution_v3','app_private.tuktuk_company_immutable_order_row','app_private.tuktuk_company_issue_private_offer_v2','app_private.tuktuk_company_list_delivery_receipts','app_private.tuktuk_company_lock_shared_occupancy_v3','app_private.tuktuk_company_materialize_latest_draft_v4','app_private.tuktuk_company_my_private_offers_v2','app_private.tuktuk_company_native_active_assignment_interlock_v3','app_private.tuktuk_company_native_job_spec','app_private.tuktuk_company_offer_context_v2','app_private.tuktuk_company_offer_helper_required_v3','app_private.tuktuk_company_order_lock','app_private.tuktuk_company_order_quote_history','app_private.tuktuk_company_order_quote_json','app_private.tuktuk_company_order_rate','app_private.tuktuk_company_paid_active_v2','app_private.tuktuk_company_personal_selection_preview','app_private.tuktuk_company_portal_intake_progress_v4','app_private.tuktuk_company_prevent_materialized_draft_revision_v4','app_private.tuktuk_company_private_dispatch_issue_v2','app_private.tuktuk_company_private_dispatch_list_v2','app_private.tuktuk_company_private_dispatch_ready_v2','app_private.tuktuk_company_private_dispatch_respond_v2','app_private.tuktuk_company_private_offer_response_v2','app_private.tuktuk_company_propose_revision_v2','app_private.tuktuk_company_quote_order','app_private.tuktuk_company_quote_verified_order','app_private.tuktuk_company_record_net_due_candidate','app_private.tuktuk_company_record_personal_selection','app_private.tuktuk_company_reject_revision_after_selection_v2','app_private.tuktuk_company_reject_superseded_v1_selection','app_private.tuktuk_company_require_all_deliveries','app_private.tuktuk_company_require_execution','app_private.tuktuk_company_revision_digest_v2','app_private.tuktuk_company_revision_view_v2','app_private.tuktuk_company_route_actor_lock','app_private.tuktuk_company_route_input','app_private.tuktuk_company_route_proof_view','app_private.tuktuk_company_select_accepted_revision_v2','app_private.tuktuk_company_selected_ticket_v2','app_private.tuktuk_company_start_direct_execution_v3','app_private.tuktuk_company_start_direct_with_helper_v3','app_private.tuktuk_company_submit_route_plan','app_private.tuktuk_company_valid_geocode','app_private.tuktuk_company_verified_proof','app_private.tuktuk_company_verified_quote_history','app_private.tuktuk_company_verified_quote_result','app_private.tuktuk_company_verified_snapshot','public.admin_issue_tuktuk_company_private_offer_v2','public.admin_tuktuk_company_propose_revision','public.admin_tuktuk_company_review_roster','public.admin_tuktuk_company_review_route','public.admin_tuktuk_company_select_revision','public.admin_tuktuk_company_verified_request_routes','public.admin_tuktuk_company_verified_requests','public.admin_tuktuk_company_verified_roster','public.driver_finish_tuktuk_company_execution_v3','public.driver_get_tuktuk_company_itinerary_v3','public.driver_list_tuktuk_company_private_offers_v2','public.driver_respond_tuktuk_company_private_offer_v2','public.driver_respond_tuktuk_company_private_offer_v3','public.driver_start_tuktuk_company_execution_v3','public.driver_start_tuktuk_company_execution_v4','public.driver_tuktuk_company_private_offers_ready_v2','public.service_tuktuk_company_prepare_delivery','public.service_tuktuk_company_receipt_asset','public.service_tuktuk_company_record_geocodes','public.service_tuktuk_company_record_route_proof','public.service_tuktuk_company_require_accepted_route_quote','public.service_tuktuk_company_require_route_proof','public.service_tuktuk_company_route_bundle','public.service_tuktuk_company_verify_delivery_asset','public.tuktuk_company_accept_quote','public.tuktuk_company_accept_verified_quote','public.tuktuk_company_confirm_delivery','public.tuktuk_company_create_order','public.tuktuk_company_list_delivery_receipts','public.tuktuk_company_materialize_latest_draft_v4','public.tuktuk_company_order_quote_history','public.tuktuk_company_portal_intake_progress_v4','public.tuktuk_company_quote_order','public.tuktuk_company_quote_verified_order','public.tuktuk_company_route_input','public.tuktuk_company_route_proof_view','public.tuktuk_company_submit_route_plan','public.tuktuk_company_verified_quote_history']::text[]) loop
 execute format('revoke all on function %s from public,anon,authenticated,service_role',f.sig);
 end loop;
end $$;
commit;
