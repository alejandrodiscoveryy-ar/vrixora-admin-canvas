-- CANDIDATE ONLY. Proof-bound commercial authorization layer; NOT a migration.
-- Load after access, onboarding, financial prototypes AND server route-proof candidate.
-- Earlier quote-only RPCs are non-operational fixture stages; this layer removes public/direct
-- authenticated access to them and exposes only proof-verified entry points.
begin;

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
commit;
