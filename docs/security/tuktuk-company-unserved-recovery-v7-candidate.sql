-- Recovery candidate: whole unserved order only. No grant, no activation,
-- no payment or rewrite of accepted prices/selection/events. Original helper
-- allocations stay immutable; replacement allocations are append-only.
begin;
create table app_private.tuktuk_company_order_cancellations_v7 (
 order_id uuid primary key references public.tuktuk_company_orders(id),
 project_id uuid not null, company_id uuid not null, actor uuid not null,
 request_key uuid not null, reason text not null check(length(btrim(reason)) between 8 and 300),
 cancelled_at timestamptz not null default clock_timestamp(),
 unique(project_id,request_key)
);
create table app_private.tuktuk_company_helper_reallocations_v7(
 project_id uuid not null,driver_id uuid not null,service_day date not null,company_id uuid not null,
 first_approval_id uuid primary key references app_private.tuktuk_company_dispatch_approvals(id),
 helper_gross_cup_cents bigint not null check(helper_gross_cup_cents>=0),
 recorded_at timestamptz not null default clock_timestamp()
);
create index tuktuk_company_helper_reallocations_day_v7 on app_private.tuktuk_company_helper_reallocations_v7(project_id,driver_id,service_day);
alter table app_private.tuktuk_company_order_cancellations_v7 enable row level security;
alter table app_private.tuktuk_company_helper_reallocations_v7 enable row level security;
revoke all on app_private.tuktuk_company_order_cancellations_v7,app_private.tuktuk_company_helper_reallocations_v7 from public,anon,authenticated,service_role;
create trigger company_cancellation_v7_immutable before update or delete on app_private.tuktuk_company_order_cancellations_v7
 for each row execute function app_private.tuktuk_company_immutable_order_row();
create trigger company_helper_realloc_v7_immutable before update or delete on app_private.tuktuk_company_helper_reallocations_v7
 for each row execute function app_private.tuktuk_company_immutable_order_row();
create function app_private.tuktuk_company_order_cancelled_v7(p_order uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from app_private.tuktuk_company_order_cancellations_v7 where order_id=p_order)
$$;
create function app_private.tuktuk_company_effective_helper_v7(p_project uuid,p_driver uuid,p_day date)
returns setof app_private.tuktuk_company_daily_helper_candidates language plpgsql stable security definer set search_path='' as $$
declare n integer;
begin
 select count(*) into n from (
  select first_approval_id from app_private.tuktuk_company_daily_helper_candidates where project_id=p_project and driver_id=p_driver and service_day=p_day
  union all select first_approval_id from app_private.tuktuk_company_helper_reallocations_v7 where project_id=p_project and driver_id=p_driver and service_day=p_day
 ) s join app_private.tuktuk_company_dispatch_approvals a on a.id=s.first_approval_id
 where not app_private.tuktuk_company_order_cancelled_v7(a.order_id);
 if n>1 then raise exception 'HELPER_ACTIVE_ALLOCATION_CONFLICT' using errcode='22023';end if;
 return query
 select h.project_id,h.driver_id,h.service_day,h.company_id,h.first_approval_id,h.helper_gross_cup_cents,h.recorded_at
 from app_private.tuktuk_company_daily_helper_candidates h join app_private.tuktuk_company_dispatch_approvals a on a.id=h.first_approval_id
 where h.project_id=p_project and h.driver_id=p_driver and h.service_day=p_day and not app_private.tuktuk_company_order_cancelled_v7(a.order_id)
 union all
 select h.project_id,h.driver_id,h.service_day,h.company_id,h.first_approval_id,h.helper_gross_cup_cents,h.recorded_at
 from app_private.tuktuk_company_helper_reallocations_v7 h join app_private.tuktuk_company_dispatch_approvals a on a.id=h.first_approval_id
 where h.project_id=p_project and h.driver_id=p_driver and h.service_day=p_day and not app_private.tuktuk_company_order_cancelled_v7(a.order_id);
end $$;
create function app_private.tuktuk_company_record_effective_helper_v7(p_project uuid,p_driver uuid,p_day date,p_company uuid,p_approval uuid,p_helper bigint)
returns void language plpgsql security definer set search_path='' as $$
declare a app_private.tuktuk_company_dispatch_approvals%rowtype; h app_private.tuktuk_company_daily_helper_candidates%rowtype;
begin
 if p_project is null or p_driver is null or p_day is null or p_company is null or p_approval is null or p_helper is null or p_helper<0 then raise exception 'HELPER_INVALID' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended(p_project::text||':'||p_driver::text||':'||(p_day-date '2000-01-01')::text,0));
 select * into a from app_private.tuktuk_company_dispatch_approvals where id=p_approval and project_id=p_project and company_id=p_company;
 if not found or app_private.tuktuk_company_order_cancelled_v7(a.order_id)
 or not exists(select 1 from public.tuktuk_company_route_plans p where id=a.plan_id and order_id=a.order_id and (depart_at at time zone 'America/Havana')::date=p_day)
 then raise exception 'HELPER_APPROVAL_FORBIDDEN' using errcode='42501';end if;
 select * into h from app_private.tuktuk_company_effective_helper_v7(p_project,p_driver,p_day);
 if found then return; end if;
 if exists(select 1 from app_private.tuktuk_company_daily_helper_candidates where project_id=p_project and driver_id=p_driver and service_day=p_day) then
  insert into app_private.tuktuk_company_helper_reallocations_v7(project_id,driver_id,service_day,company_id,first_approval_id,helper_gross_cup_cents)
  values(p_project,p_driver,p_day,p_company,p_approval,p_helper);
 else
  insert into app_private.tuktuk_company_daily_helper_candidates(project_id,driver_id,service_day,company_id,first_approval_id,helper_gross_cup_cents)
  values(p_project,p_driver,p_day,p_company,p_approval,p_helper);
 end if;
end $$;
create function app_private.tuktuk_company_cancel_unserved_order_v7(p_project uuid,p_order uuid,p_reason text,p_key uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare a public.tuktuk_company_orders%rowtype; old app_private.tuktuk_company_order_cancellations_v7%rowtype; s record; o record; h app_private.tuktuk_company_daily_helper_candidates%rowtype; actor uuid:=app_private.tuktuk_company_actor();
begin
 if actor is null or p_key is null or p_reason is null or length(btrim(p_reason)) not between 8 and 300
 or not app_private.tuktuk_company_admin_inbox_operator(p_project) then raise exception 'RECOVERY_FORBIDDEN' using errcode='42501';end if;
 perform pg_advisory_xact_lock(hashtextextended('company-recovery:'||p_project::text||':'||p_key::text,0));
 select * into a from public.tuktuk_company_orders where id=p_order and project_id=p_project;
 if not found then raise exception 'RECOVERY_FORBIDDEN' using errcode='42501';end if;
 perform 1 from public.tuktuk_company_accounts where id=a.company_id and project_id=p_project and active for update;
 if not found then raise exception 'RECOVERY_FORBIDDEN' using errcode='42501';end if;
 perform 1 from public.tuktuk_company_orders where id=p_order and company_id=a.company_id and project_id=p_project for update;
 select * into old from app_private.tuktuk_company_order_cancellations_v7 where project_id=p_project and request_key=p_key;
 if found then
  if (old.order_id,old.actor,old.reason) is distinct from (p_order,actor,btrim(p_reason)) then raise exception 'RECOVERY_KEY_CONFLICT' using errcode='22023';end if;
  return p_order;
 end if;
 if app_private.tuktuk_company_order_cancelled_v7(p_order) then raise exception 'RECOVERY_ALREADY_CANCELLED' using errcode='22023';end if;
 -- Only the modern selected lane is eligible: legacy selections need manual incident review.
 if not exists(select 1 from app_private.tuktuk_company_dispatch_selections_v2 z join app_private.tuktuk_company_dispatch_approvals b on b.id=z.approval_id where b.order_id=p_order)
 or exists(select 1 from app_private.tuktuk_company_personal_selection_candidates z join app_private.tuktuk_company_dispatch_approvals b on b.id=z.approval_id where b.order_id=p_order)
 then raise exception 'RECOVERY_MODERN_SELECTION_REQUIRED' using errcode='22023';end if;
 -- Same order/account then day locks as v2 selection; then scheduled-driver
 -- locks shared with issue/response/acquire, in deterministic order.
 for s in select distinct z.driver_id,z.service_day from app_private.tuktuk_company_dispatch_selections_v2 z join app_private.tuktuk_company_dispatch_approvals b on b.id=z.approval_id where b.order_id=p_order order by z.driver_id,z.service_day loop
  perform pg_advisory_xact_lock(hashtextextended(p_project::text||':'||s.driver_id::text||':'||(s.service_day-date '2000-01-01')::text,0));
 end loop;
 for s in select distinct z.driver_id from app_private.tuktuk_company_dispatch_selections_v2 z join app_private.tuktuk_company_dispatch_approvals b on b.id=z.approval_id where b.order_id=p_order order by z.driver_id loop
  perform pg_advisory_xact_lock(hashtextextended('scheduled-assignment:driver:'||s.driver_id::text,0));
 end loop;
 if exists(select 1 from app_private.tuktuk_company_execution_links where order_id=p_order)
 or exists(select 1 from app_private.tuktuk_company_native_offers n join app_private.tuktuk_company_dispatch_approvals b on b.id=n.approval_id where b.order_id=p_order)
 or exists(select 1 from app_private.tuktuk_company_private_offers_v2 x join app_private.tuktuk_company_dispatch_approvals b on b.id=x.approval_id join app_private.tuktuk_company_private_offer_events_v2 e on e.offer_id=x.id where b.order_id=p_order and e.event='accepted_pending_native')
 or exists(select 1 from app_private.tuktuk_company_private_offers_v2 x join app_private.tuktuk_company_dispatch_approvals b on b.id=x.approval_id join app_private.tuktuk_company_route_occupancies_v3 k on k.offer_id=x.id where b.order_id=p_order)
 then raise exception 'RECOVERY_CUSTODY_REQUIRES_INCIDENT' using errcode='22023';end if;
 -- An active other route may depend on the first allocation carrying the
 -- single helper for this day. Never release that allocation underneath it.
 for s in select distinct z.driver_id,z.service_day from app_private.tuktuk_company_dispatch_selections_v2 z join app_private.tuktuk_company_dispatch_approvals b on b.id=z.approval_id where b.order_id=p_order loop
  select * into h from app_private.tuktuk_company_effective_helper_v7(p_project,s.driver_id,s.service_day);
  if found and exists(select 1 from app_private.tuktuk_company_dispatch_approvals b where b.id=h.first_approval_id and b.order_id=p_order) and
    (exists(select 1 from app_private.tuktuk_company_dispatch_selections_v2 z join app_private.tuktuk_company_dispatch_approvals b on b.id=z.approval_id
      where z.project_id=p_project and z.driver_id=s.driver_id and z.service_day=s.service_day and b.order_id<>p_order and not app_private.tuktuk_company_order_cancelled_v7(b.order_id))
     or exists(select 1 from app_private.tuktuk_company_personal_selection_candidates z join app_private.tuktuk_company_dispatch_approvals b on b.id=z.approval_id
      where z.project_id=p_project and z.driver_id=s.driver_id and z.service_day=s.service_day and b.order_id<>p_order and not app_private.tuktuk_company_order_cancelled_v7(b.order_id)))
  then raise exception 'RECOVERY_HELPER_DEPENDENCY_REVIEW' using errcode='22023'; end if;
 end loop;
 insert into app_private.tuktuk_company_order_cancellations_v7(order_id,project_id,company_id,actor,request_key,reason) values(p_order,p_project,a.company_id,actor,p_key,btrim(p_reason));
 -- Preserve previous decline/expiry/cancellation and every price/selection;
 -- terminally close still-open offers using a distinct event key per offer.
 for o in select x.id from app_private.tuktuk_company_private_offers_v2 x join app_private.tuktuk_company_dispatch_approvals b on b.id=x.approval_id where b.order_id=p_order and not exists(select 1 from app_private.tuktuk_company_private_offer_events_v2 e where e.offer_id=x.id) order by x.id loop
  insert into app_private.tuktuk_company_private_offer_events_v2(offer_id,actor,request_key,event) values(o.id,actor,gen_random_uuid(),'cancelled');
 end loop;
 return p_order;
end $$;
create function public.admin_tuktuk_company_cancel_unserved_order_v7(p_project uuid,p_order uuid,p_reason text,p_key uuid)
returns uuid language sql security definer set search_path='' as $$
 select app_private.tuktuk_company_cancel_unserved_order_v7(p_project,p_order,p_reason,p_key)
$$;
revoke all on function app_private.tuktuk_company_order_cancelled_v7(uuid),app_private.tuktuk_company_effective_helper_v7(uuid,uuid,date),app_private.tuktuk_company_record_effective_helper_v7(uuid,uuid,date,uuid,uuid,bigint),app_private.tuktuk_company_cancel_unserved_order_v7(uuid,uuid,text,uuid),public.admin_tuktuk_company_cancel_unserved_order_v7(uuid,uuid,text,uuid) from public,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION app_private.tuktuk_company_propose_revision_v2(p_project uuid, p_order uuid, p_inputs jsonb, p_key uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
 if app_private.tuktuk_company_order_cancelled_v7(p_order) then raise exception 'COMPANY_ORDER_CANCELLED' using errcode='22023';end if;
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
 select * into d from app_private.tuktuk_company_effective_helper_v7(p_project,driver,day);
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
end $function$;

CREATE OR REPLACE FUNCTION app_private.tuktuk_company_accept_revision_v2(p_company uuid, p_revision uuid, p_key uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare q app_private.tuktuk_company_quote_revisions_v2%rowtype;c public.tuktuk_company_accounts%rowtype;va app_private.tuktuk_company_verified_acceptances%rowtype;
 old app_private.tuktuk_company_quote_revision_acceptances_v2%rowtype;l app_private.tuktuk_company_quote_revision_lines_v2%rowtype;
 d app_private.tuktuk_company_daily_helper_candidates%rowtype;fx numeric;fx_at timestamptz;actor uuid:=app_private.tuktuk_company_actor();
begin
 if actor is null or p_key is null then raise exception 'REVISION_FORBIDDEN' using errcode='42501';end if;
 select * into c from public.tuktuk_company_accounts where id=p_company and active for update;
 if not found or not app_private.tuktuk_company_member(c.id,c.project_id) then raise exception 'REVISION_FORBIDDEN' using errcode='42501';end if;
 select * into q from app_private.tuktuk_company_quote_revisions_v2 where id=p_revision and company_id=c.id and project_id=c.project_id;
 if not found then raise exception 'REVISION_FORBIDDEN' using errcode='42501';end if;
 if app_private.tuktuk_company_order_cancelled_v7(q.order_id) then raise exception 'COMPANY_ORDER_CANCELLED' using errcode='22023';end if;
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
 select * into d from app_private.tuktuk_company_effective_helper_v7(q.project_id,l.driver_id,l.service_day);
 if l.helper_cup_cents<>app_private.tuktuk_company_daily_helper_expected(d.company_id,d.first_approval_id,d.helper_gross_cup_cents,c.id,l.approval_id,q.helper_contract_cents) then raise exception 'REVISION_HELPER_STALE' using errcode='22023';end if;
 end loop;
 insert into app_private.tuktuk_company_quote_revision_acceptances_v2(revision_id,company_id,actor,request_key,snapshot_digest) values(q.id,c.id,actor,p_key,app_private.tuktuk_company_revision_digest_v2(q.id));
 return app_private.tuktuk_company_revision_view_v2(q.id);
end $function$;

CREATE OR REPLACE FUNCTION app_private.tuktuk_company_select_accepted_revision_v2(p_project uuid, p_revision uuid, p_key uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
 if app_private.tuktuk_company_order_cancelled_v7(q.order_id) then raise exception 'COMPANY_ORDER_CANCELLED' using errcode='22023';end if;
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
      and not app_private.tuktuk_company_order_cancelled_v7(oldq.order_id)
      and oldp.depart_at<newr.completion_at and newp.depart_at<oldr.completion_at
  ) then raise exception 'V2_SELECTION_OVERLAP' using errcode='22023';end if;
  select * into d from app_private.tuktuk_company_effective_helper_v7(p_project,l.driver_id,l.service_day);
  if l.net_cup_cents<=0 or l.helper_cup_cents<>app_private.tuktuk_company_daily_helper_expected(d.company_id,d.first_approval_id,d.helper_gross_cup_cents,q.company_id,l.approval_id,q.helper_contract_cents) then raise exception 'V2_SELECTION_REQUOTE_REQUIRED' using errcode='22023';end if;
  perform app_private.tuktuk_company_record_effective_helper_v7(p_project,l.driver_id,l.service_day,q.company_id,l.approval_id,l.helper_cup_cents);
  insert into app_private.tuktuk_company_dispatch_selections_v2(revision_id,route_id,approval_id,project_id,company_id,driver_id,vehicle_id,service_day,snapshot_digest,selected_by,request_key,helper_cup_cents,net_cup_cents)
  values(q.id,l.route_id,l.approval_id,p_project,q.company_id,l.driver_id,l.vehicle_id,l.service_day,a.snapshot_digest,actor,p_key,l.helper_cup_cents,l.net_cup_cents);
 end loop;
 return q.id;
end $function$;

CREATE OR REPLACE FUNCTION app_private.tuktuk_company_personal_selection_preview(p_project uuid, p_approval uuid, p_driver uuid, p_vehicle text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare a app_private.tuktuk_company_dispatch_approvals%rowtype; q app_private.tuktuk_company_order_quotes%rowtype;
 l app_private.tuktuk_company_quote_route_lines%rowtype; d app_private.tuktuk_company_daily_helper_candidates%rowtype;
 day date; driver_name text; eligible jsonb; expected bigint;
begin
 if not app_private.tuktuk_company_manager(p_project) or p_driver is null or p_vehicle is null then raise exception 'SELECTION_FORBIDDEN' using errcode='42501';end if;
 select * into a from app_private.tuktuk_company_dispatch_approvals where id=p_approval and project_id=p_project;
 if not found then raise exception 'SELECTION_FORBIDDEN' using errcode='42501';end if;
 if app_private.tuktuk_company_order_cancelled_v7(a.order_id) then raise exception 'COMPANY_ORDER_CANCELLED' using errcode='22023';end if;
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
 select * into d from app_private.tuktuk_company_effective_helper_v7(p_project,p_driver,day);
 expected:=app_private.tuktuk_company_daily_helper_expected(d.company_id,d.first_approval_id,d.helper_gross_cup_cents,a.company_id,a.id,q.helper_cup_cents_per_route);
 -- Do NOT recompute per-route commissions independently: accepted quote carries
 -- cumulative cent allocation across all lines; a differing helper needs new accepted snapshot.
 return jsonb_build_object('approval_id',a.id,'route_id',a.route_id,'driver_id',p_driver,'vehicle_id',p_vehicle,'service_day',day,
 'accepted_helper_cup_cents',l.helper_gross_cup_cents,'expected_helper_cup_cents',expected,
 'requires_requote',l.helper_gross_cup_cents<>expected,'candidate_only',true);
end $function$;

CREATE OR REPLACE FUNCTION app_private.tuktuk_company_record_personal_selection(p_project uuid, p_approval uuid, p_driver uuid, p_vehicle text, p_key uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare a app_private.tuktuk_company_dispatch_approvals%rowtype; old app_private.tuktuk_company_personal_selection_candidates%rowtype;
 va app_private.tuktuk_company_verified_acceptances%rowtype; l app_private.tuktuk_company_quote_route_lines%rowtype;
 day date; data jsonb; allocation app_private.tuktuk_company_daily_helper_candidates%rowtype; contract_helper bigint; actor uuid:=app_private.tuktuk_company_actor();
begin
 if actor is null or not app_private.tuktuk_company_manager(p_project) or p_key is null or p_driver is null or p_vehicle is null then raise exception 'SELECTION_FORBIDDEN' using errcode='42501';end if;
 select * into a from app_private.tuktuk_company_dispatch_approvals where id=p_approval and project_id=p_project;
 if not found then raise exception 'SELECTION_FORBIDDEN' using errcode='42501';end if;
 perform 1 from public.tuktuk_company_accounts where id=a.company_id and project_id=p_project and active for update;
 if not found then raise exception 'SELECTION_FORBIDDEN' using errcode='42501';end if;
 perform 1 from public.tuktuk_company_orders where id=a.order_id and company_id=a.company_id and project_id=p_project for update;
 if app_private.tuktuk_company_order_cancelled_v7(a.order_id) then raise exception 'COMPANY_ORDER_CANCELLED' using errcode='22023';end if;
 select * into strict a from app_private.tuktuk_company_dispatch_approvals where id=p_approval and project_id=p_project for update;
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
 perform app_private.tuktuk_company_record_effective_helper_v7(p_project,p_driver,day,a.company_id,a.id,l.helper_gross_cup_cents);
 select * into allocation from app_private.tuktuk_company_effective_helper_v7(p_project,p_driver,day);
 select helper_cup_cents_per_route into strict contract_helper from app_private.tuktuk_company_order_quotes where id=a.quote_id;
 if allocation.project_id is null or l.helper_gross_cup_cents<>app_private.tuktuk_company_daily_helper_expected(allocation.company_id,allocation.first_approval_id,allocation.helper_gross_cup_cents,a.company_id,a.id,contract_helper) then raise exception 'SELECTION_FRESH_ACCEPTED_QUOTE_REQUIRED' using errcode='22023';end if;
 insert into app_private.tuktuk_company_personal_selection_candidates(approval_id,company_id,project_id,driver_id,vehicle_id,service_day,request_key,actor,accepted_quote_id,accepted_digest,helper_gross_cup_cents,driver_net_cup_cents)
 values(a.id,a.company_id,a.project_id,p_driver,p_vehicle,day,p_key,actor,a.quote_id,va.snapshot_digest,l.helper_gross_cup_cents,l.driver_net_cup_cents);
 return a.id;
end $function$;

CREATE OR REPLACE FUNCTION app_private.tuktuk_company_admin_verified_roster(p_project uuid, p_approval uuid, p_prefix text DEFAULT ''::text, p_limit integer DEFAULT 20)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare a app_private.tuktuk_company_dispatch_approvals%rowtype; va app_private.tuktuk_company_verified_acceptances%rowtype;
 r app_private.tuktuk_company_route_proof_routes%rowtype; p public.tuktuk_company_route_plans%rowtype;
 e app_private.tuktuk_company_route_proofs%rowtype; b app_private.tuktuk_company_geocode_batches%rowtype;
 q text:=lower(btrim(coalesce(p_prefix,''))); result jsonb;
begin
 if not app_private.tuktuk_company_manager(p_project) then raise exception 'ROSTER_FORBIDDEN' using errcode='42501';end if;
 if p_limit is null or p_limit not between 1 and 20 or length(q)>80 or length(q)=1 then raise exception 'ROSTER_QUERY_INVALID' using errcode='22023';end if;
 select * into a from app_private.tuktuk_company_dispatch_approvals where id=p_approval and project_id=p_project;
 if not found or app_private.tuktuk_company_order_cancelled_v7(a.order_id) or exists(select 1 from app_private.tuktuk_company_native_offers o where o.approval_id=a.id)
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
 and exists(select 1 from app_private.marketplace_driver_promo_profiles i where i.project_id=d.project_id and i.driver_user_id=d.user_id and i.revoked_at is null)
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
end $function$;

CREATE OR REPLACE FUNCTION app_private.tuktuk_company_offer_context_v2(p_project uuid, p_approval uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
 if exists(select 1 from app_private.tuktuk_company_dispatch_approvals ca where ca.id=s.approval_id and app_private.tuktuk_company_order_cancelled_v7(ca.order_id)) then raise exception 'COMPANY_ORDER_CANCELLED' using errcode='22023';end if;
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
end $function$;

CREATE OR REPLACE FUNCTION app_private.tuktuk_company_issue_private_offer_v2(p_project uuid, p_approval uuid, p_key uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare s app_private.tuktuk_company_dispatch_selections_v2%rowtype;offer app_private.tuktuk_company_private_offers_v2%rowtype;
 actor uuid:=app_private.tuktuk_company_actor();ctx jsonb;
begin
 if actor is null or p_key is null or not app_private.tuktuk_company_admin_inbox_operator(p_project) then raise exception 'PRIVATE_OFFER_FORBIDDEN' using errcode='42501';end if;
 perform pg_advisory_xact_lock(hashtextextended('company-private-offer:key:'||p_project::text||':'||p_key::text,0));
 select * into offer from app_private.tuktuk_company_private_offers_v2 where project_id=p_project and request_key=p_key;
 if found then
 if offer.approval_id<>p_approval or offer.issued_by<>actor then raise exception 'PRIVATE_OFFER_KEY_CONFLICT' using errcode='22023';end if;
 if exists(select 1 from app_private.tuktuk_company_dispatch_approvals ca where ca.id=offer.approval_id and app_private.tuktuk_company_order_cancelled_v7(ca.order_id)) then raise exception 'COMPANY_ORDER_CANCELLED' using errcode='22023';end if;
 return offer.id;
 end if;
 select * into s from app_private.tuktuk_company_dispatch_selections_v2 where project_id=p_project and approval_id=p_approval for share;
 if not found then raise exception 'PRIVATE_OFFER_SELECTION_REQUIRED' using errcode='42501';end if;
 -- Proof and exact selection revalidation; no separate dispatch job generated here.
 ctx:=app_private.tuktuk_company_offer_context_v2(p_project,p_approval);
 if exists(select 1 from app_private.tuktuk_company_private_offers_v2 where approval_id=s.approval_id) then raise exception 'PRIVATE_OFFER_ALREADY_ISSUED' using errcode='22023';end if;
 insert into app_private.tuktuk_company_private_offers_v2(project_id,company_id,revision_id,route_id,approval_id,driver_id,vehicle_id,issued_by,request_key,snapshot_digest,issued_at,expires_at)
 values(p_project,s.company_id,s.revision_id,s.route_id,s.approval_id,s.driver_id,s.vehicle_id,actor,p_key,s.snapshot_digest,clock_timestamp(),(ctx->>'expires_at')::timestamptz) returning * into offer;
 return offer.id;
end $function$;

CREATE OR REPLACE FUNCTION public.service_tuktuk_company_require_accepted_route_quote(p_actor uuid, p_company uuid, p_order uuid, p_plan uuid, p_proof uuid, p_quote uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare e app_private.tuktuk_company_route_proofs%rowtype; b app_private.tuktuk_company_verified_quote_bindings%rowtype;
 a app_private.tuktuk_company_verified_acceptances%rowtype; commercial app_private.tuktuk_company_quote_acceptances%rowtype;
begin
 e:=app_private.tuktuk_company_verified_proof(p_actor,p_company,p_order,p_plan,p_proof,true);
 if app_private.tuktuk_company_order_cancelled_v7(p_order) then raise exception 'COMPANY_ORDER_CANCELLED' using errcode='22023';end if;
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
end $function$;

CREATE OR REPLACE FUNCTION app_private.tuktuk_company_portal_quote_action_v5(p_company uuid, p_intake uuid, p_action text, p_target uuid, p_key uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare m app_private.tuktuk_company_intake_v4_materializations%rowtype;b app_private.tuktuk_company_verified_quote_bindings%rowtype;v jsonb;a uuid:=app_private.tuktuk_company_actor();ctx jsonb;
begin
 if a is null or p_key is null or p_target is null or p_action is null or p_action not in ('quote','accept_quote','accept_revision') then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 perform 1 from public.tuktuk_company_accounts where id=p_company and active for update;
 if not found then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 ctx:=app_private.tuktuk_company_access_pilot_context(p_company);
 if ctx is null or not exists(select 1 from app_private.tuktuk_company_intake_policy_v3 where company_id=p_company and enabled) then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 select m1.* into m from app_private.tuktuk_company_intake_v4_materializations m1 join app_private.tuktuk_company_intakes_v3 i on i.id=m1.intake_id and i.company_id=p_company and i.project_id=(ctx->>'project_id')::uuid
 where m1.intake_id=p_intake and m1.actor=a;
 if not found then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 if app_private.tuktuk_company_order_cancelled_v7(m.order_id) then raise exception 'COMPANY_ORDER_CANCELLED' using errcode='22023';end if;
 if p_action='quote' then
  if not exists(select 1 from app_private.tuktuk_company_route_proofs f where f.id=p_target and f.order_id=m.order_id and f.plan_id=m.plan_id and f.provider='openstreetmap') then raise exception 'INTAKE_PROOF_REQUIRED' using errcode='42501';end if;
  v:=app_private.tuktuk_company_quote_verified_order(p_company,m.order_id,m.plan_id,p_target,p_key);
 elsif p_action='accept_quote' then
  select * into b from app_private.tuktuk_company_verified_quote_bindings where quote_id=p_target and order_id=m.order_id and plan_id=m.plan_id and actor_user_id=a;
  if not found or exists(select 1 from app_private.tuktuk_company_verified_quote_bindings nb join app_private.tuktuk_company_order_quotes nq on nq.id=nb.quote_id join app_private.tuktuk_company_order_quotes oq on oq.id=b.quote_id where nb.order_id=m.order_id and nq.created_at>oq.created_at) then raise exception 'INTAKE_LATEST_QUOTE_REQUIRED' using errcode='22023';end if;
  v:=app_private.tuktuk_company_accept_verified_quote(p_company,m.order_id,m.plan_id,b.proof_id,b.quote_id,p_key);
 else
  if not exists(select 1 from app_private.tuktuk_company_quote_revisions_v2 where id=p_target and order_id=m.order_id and company_id=p_company) then raise exception 'INTAKE_REVISION_FORBIDDEN' using errcode='42501';end if;
  v:=app_private.tuktuk_company_accept_revision_v2(p_company,p_target,p_key);
 end if;
 return jsonb_build_object('accepted',v->>'accepted_at' is not null,'quote_id',v->'quote_id','revision_id',v->'revision_id','cup_cents',coalesce(v->'gross_cup_cents',v->'cup_cents'));
end $function$;

CREATE OR REPLACE FUNCTION app_private.tuktuk_company_portal_progress_v5(p_company uuid, p_limit integer DEFAULT 25)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 return (select coalesce(jsonb_agg(x||jsonb_build_object(
 'draft_id',d.id,'route_count',case when d.id is null then null else jsonb_array_length(d.routes) end,
 'order_id',m.order_id,'plan_id',m.plan_id,'proof_id',f.id,
 'quote_id',q.id,'quote_cup_cents',q.cup_cents,'quote_accepted',a.order_id is not null,
 'revision_id',rev.id,'revision_cup_cents',rev.gross_cup_cents,'revision_accepted',ra.revision_id is not null,
 'delivered_count',coalesce(del.n,0),'proof_current',coalesce(f.expires_at>clock_timestamp(),false) and not app_private.tuktuk_company_order_cancelled_v7(m.order_id),'state',case
 when app_private.tuktuk_company_order_cancelled_v7(m.order_id) then 'cancelled'
 when m.order_id is not null and del.n=(x->>'deliveries')::integer and ex.closed=jsonb_array_length(d.routes) then 'completed'
 when coalesce(ex.started,0)>0 then 'in_service'
 when coalesce(ex.assigned,0)>0 then 'assigned'
 when ra.revision_id is not null then 'revision_accepted'
 when rev.id is not null then 'revision_ready'
 when a.order_id is not null then 'quote_accepted'
 when q.id is not null and f.expires_at>clock_timestamp() then 'quote_ready'
 when m.intake_id is not null then 'plan_confirmed'
 when d.id is not null then 'route_draft_ready' else x->>'state' end) order by l.n),'[]'::jsonb)
 from jsonb_array_elements(app_private.tuktuk_company_portal_intake_list_v3(p_company,p_limit)) with ordinality l(x,n)
 left join lateral(select id,routes from app_private.tuktuk_company_intake_route_drafts_v4 where intake_id=(x->>'id')::uuid order by revision desc limit 1)d on true
 left join app_private.tuktuk_company_intake_v4_materializations m on m.intake_id=(x->>'id')::uuid and m.actor=app_private.tuktuk_company_actor()
 left join lateral(select b.quote_id,b.proof_id from app_private.tuktuk_company_verified_quote_bindings b
  join app_private.tuktuk_company_order_quotes q on q.id=b.quote_id
  where b.order_id=m.order_id and b.plan_id=m.plan_id and b.actor_user_id=m.actor
  order by q.created_at desc limit 1)b on true
 left join app_private.tuktuk_company_verified_acceptances a on a.order_id=m.order_id and a.actor_user_id=m.actor
 left join app_private.tuktuk_company_order_quotes q on q.id=coalesce(a.quote_id,b.quote_id)
 left join app_private.tuktuk_company_route_proofs f on f.id=coalesce(a.proof_id,b.proof_id)
 left join lateral(select z.* from app_private.tuktuk_company_quote_revisions_v2 z where z.order_id=m.order_id order by revision desc limit 1)rev on true
 left join app_private.tuktuk_company_quote_revision_acceptances_v2 ra on ra.revision_id=rev.id and ra.actor=m.actor
 left join lateral(select count(*)::integer assigned,count(*) filter(where exists(select 1 from app_private.tuktuk_company_direct_events_v3 e where e.execution_id=z.id and e.event='started'))::integer started,count(*) filter(where exists(select 1 from app_private.tuktuk_company_direct_events_v3 e where e.execution_id=z.id and e.event='completed'))::integer closed from app_private.tuktuk_company_execution_links z where z.order_id=m.order_id and z.private_offer_id is not null)ex on true
 left join lateral(select count(*)::integer n from app_private.tuktuk_company_delivery_receipts r join app_private.tuktuk_company_execution_links z on z.id=r.execution_id where z.order_id=m.order_id)del on true);
end $function$;

CREATE OR REPLACE FUNCTION public.admin_tuktuk_company_dispatch_routes_v5(p_project uuid, p_order uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare base jsonb;
begin
 base:=app_private.tuktuk_company_admin_real_inbox_routes(p_project,p_order);
 return base||jsonb_build_object('order_cancelled',app_private.tuktuk_company_order_cancelled_v7(p_order),'routes',(select coalesce(jsonb_agg(r||jsonb_build_object('selected_driver_name',p.display_name,'offer_id',o.id,'offer_status',case
 when app_private.tuktuk_company_order_cancelled_v7(p_order) then 'cancelled'
 when x.id is not null and exists(select 1 from app_private.tuktuk_company_direct_events_v3 e where e.execution_id=x.id and e.event='completed') then 'completed'
 when x.id is not null and exists(select 1 from app_private.tuktuk_company_direct_events_v3 e where e.execution_id=x.id and e.event='started') then 'in_service'
 when x.id is not null then 'assigned'
 when e.event is not null then e.event
 when o.id is null then null
 when o.expires_at<=clock_timestamp() then 'expired'
 else 'pending' end) order by a.n),'[]'::jsonb)
 from jsonb_array_elements(base->'routes') with ordinality a(r,n)
 left join public.profiles p on p.id=(r->>'selected_driver_id')::uuid
 left join app_private.tuktuk_company_private_offers_v2 o on o.approval_id=(r->>'approval_id')::uuid and o.project_id=p_project
 left join app_private.tuktuk_company_private_offer_events_v2 e on e.offer_id=o.id
 left join app_private.tuktuk_company_execution_links x on x.private_offer_id=o.id));
end $function$;

CREATE OR REPLACE FUNCTION app_private.tuktuk_company_admin_real_inbox(p_project uuid, p_limit integer DEFAULT 25, p_before timestamp with time zone DEFAULT NULL::timestamp with time zone, p_before_order uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
    when app_private.tuktuk_company_order_cancelled_v7(page.order_id) then 'cancelled'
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
end $function$;
CREATE OR REPLACE FUNCTION app_private.tuktuk_company_dispatch_approve(p_company uuid, p_order uuid, p_plan uuid, p_proof uuid, p_quote uuid, p_route uuid, p_key uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare va app_private.tuktuk_company_verified_acceptances%rowtype; a app_private.tuktuk_company_dispatch_approvals%rowtype; actor uuid:=auth.uid();
begin
 if actor is null or p_key is null then raise exception 'DISPATCH_APPROVAL_REQUIRED' using errcode='42501';end if;
 select * into va from app_private.tuktuk_company_verified_acceptances where company_id=p_company and order_id=p_order and plan_id=p_plan and proof_id=p_proof and quote_id=p_quote;
 if not found or not app_private.tuktuk_company_manager(va.project_id) then raise exception 'DISPATCH_APPROVAL_REQUIRED' using errcode='42501';end if;
 -- Serialize within immutable company order, including competing route approval.
 perform 1 from public.tuktuk_company_accounts where id=p_company and project_id=va.project_id and active for update;
 if not found then raise exception 'DISPATCH_APPROVAL_REQUIRED' using errcode='42501';end if;
 perform 1 from public.tuktuk_company_orders where id=p_order and company_id=p_company for update;
 if app_private.tuktuk_company_order_cancelled_v7(p_order) then raise exception 'COMPANY_ORDER_CANCELLED' using errcode='22023';end if;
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
end $function$;

commit;
