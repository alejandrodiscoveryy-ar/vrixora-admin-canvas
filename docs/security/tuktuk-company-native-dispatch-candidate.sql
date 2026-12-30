-- REVIEW ONLY. NOT a migration. Requires entire verified quote and evidence candidate chain.
-- No native jobs, grants, vehicle assignments, wallet reservations, wallet debits, payouts or outbox writes.
-- All functions are internal owner-only. Native integration MUST be atomic, and has no callable entry point here.
begin;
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
commit;
