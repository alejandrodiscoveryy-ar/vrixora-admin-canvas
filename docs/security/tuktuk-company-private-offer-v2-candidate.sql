-- CANDIDATE ONLY: driver-specific company offers and response ledger, not native jobs.
-- No audience fanout, push, ordinary radar, payout, storage or callable grants.
begin;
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
 and coalesce((select sum(w.real_delta) from public.wallet_transactions w where w.project_id=p_project and w.user_id=p_driver and w.currency='CUP'),0)>0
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
commit;
