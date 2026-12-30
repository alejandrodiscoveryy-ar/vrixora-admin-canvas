-- Disabled candidate: match authoritative active verification and actual paid balance across all entrypoints.
-- This does not grant execution, authorize dispatch, mutate ledger or enable any tenant.
begin;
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

CREATE OR REPLACE FUNCTION app_private.tuktuk_company_driver_eligible(p_approval uuid, p_driver uuid, p_vehicle text, p_accepting boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare a app_private.tuktuk_company_dispatch_approvals%rowtype; r app_private.tuktuk_company_route_proof_routes%rowtype; v public.vehicles%rowtype; dims integer[];
begin
 select * into a from app_private.tuktuk_company_dispatch_approvals where id=p_approval;
 if not found or p_driver is null then return false;end if;
 if not exists(select 1 from auth.users u where u.id=p_driver and u.email_confirmed_at is not null and u.deleted_at is null and not u.is_anonymous and coalesce(u.banned_until,'-infinity'::timestamptz)<=now())
 or not exists(select 1 from public.driver_profiles d where d.project_id=a.project_id and d.user_id=p_driver and d.status='active' and d.activated_at is not null and d.suspended_at is null)
 or not exists(select 1 from app_private.marketplace_driver_promo_profiles i where i.project_id=a.project_id and i.driver_user_id=p_driver and i.revoked_at is null)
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
end $function$;

CREATE OR REPLACE FUNCTION app_private.tuktuk_company_paid_active_v2(p_project uuid, p_driver uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select exists(select 1 from public.driver_profiles d where d.project_id=p_project and d.user_id=p_driver and d.status='active' and d.suspended_at is null)
 and exists(select 1 from app_private.marketplace_wallet_source_balances(p_project,p_driver) b where b.real_available_balance>0)
 and coalesce(app_private.marketplace_wallet_transfer_paid_available(p_project,p_driver),0)>0
 and (exists(select 1 from public.topups t where t.project_id=p_project and t.user_id=p_driver and t.status='confirmed' and t.currency='CUP'
  and not exists(select 1 from public.marketplace_topup_reversals x where x.project_id=p_project and x.topup_id=t.id))
 or exists(select 1 from app_private.marketplace_wallet_transfers t
  join public.wallet_transactions debit on debit.id=t.debit_id and debit.project_id=t.project_id and debit.user_id=t.source_id and debit.currency='CUP' and debit.source_type='account_transfer' and debit.source_id=t.id::text and debit.transaction_type='account_transfer_out' and debit.real_delta=-t.amount
  join public.wallet_transactions credit on credit.id=t.credit_id and credit.project_id=t.project_id and credit.user_id=t.destination_id and credit.currency='CUP' and credit.source_type='account_transfer' and credit.source_id=t.id::text and credit.transaction_type='account_transfer_in' and credit.real_delta=t.amount
  where t.project_id=p_project and t.destination_id=p_driver and t.amount>0))
$function$;

CREATE OR REPLACE FUNCTION app_private.tuktuk_company_private_dispatch_ready_v2()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select exists(select 1 from public.projects p join app_private.tuktuk_company_private_dispatch_policy_v2 g on g.project_id=p.id and g.enabled
 where p.slug='tuktuk-control' and app_private.tuktuk_company_actor() is not null
 and app_private.tuktuk_company_paid_active_v2(p.id,app_private.tuktuk_company_actor())
 and coalesce(app_private.marketplace_driver_identity_verified_v1(p.id,app_private.tuktuk_company_actor()),false)
 and coalesce(app_private.wallet_debt(p.id,app_private.tuktuk_company_actor()),1)=0
 and exists(select 1 from app_private.marketplace_driver_promo_profiles i where i.project_id=p.id and i.driver_user_id=app_private.tuktuk_company_actor() and i.revoked_at is null))
$function$;

CREATE OR REPLACE FUNCTION app_private.tuktuk_company_require_execution(p_execution uuid, p_actor uuid, p_in_progress boolean)
 RETURNS app_private.tuktuk_company_execution_links
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
 join app_private.marketplace_driver_promo_profiles imp on imp.project_id=e.project_id and imp.driver_user_id=d.user_id and imp.revoked_at is null
 join public.vehicles v on v.project_id=e.project_id and v.id=a.vehicle_id and v.deleted_at is null and v.marketplace_status='active'
 where e.id=p_execution and a.driver_user_id=p_actor and a.accepted_at<=now() and not j.is_test and j.test_deleted_at is null
 and j.currency='CUP' and j.final_price=l.driver_net_cup_cents::numeric/100
 and a.billing_mode='company_net_paid' and a.commission_amount_snapshot=0
 and ((p_in_progress and j.status='in_progress' and a.completed_at is null) or
      (not p_in_progress and j.status in ('in_progress','completed','settled')))
 for update of j,a;
 if not found then raise exception 'DELIVERY_FORBIDDEN' using errcode='42501'; end if;
 return x;
end $function$;

CREATE OR REPLACE FUNCTION public.service_tuktuk_company_osm_capacity_refs_v4(p_actor uuid, p_company uuid, p_order uuid, p_plan uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare o public.tuktuk_company_orders%rowtype;
begin
 perform app_private.tuktuk_company_osm_input_v4(p_actor,p_company,p_order,p_plan);
 o:=app_private.tuktuk_company_route_actor_lock(p_actor,p_company,p_order);
 return (select coalesce(jsonb_agg(jsonb_build_object('route_id',r.id,'capacity_reference_vehicle_id',v.id) order by r.ordinal),'[]'::jsonb)
 from public.tuktuk_company_routes r
 left join lateral (
  select x.id from public.vehicles x
  join public.driver_vehicle_assignments a on a.project_id=x.project_id and a.vehicle_id=x.id and a.is_active and a.accepting_jobs
  join public.driver_profiles d on d.project_id=a.project_id and d.user_id=a.driver_user_id and d.status='active' and d.activated_at is not null and d.suspended_at is null
  join auth.users u on u.id=d.user_id and u.email_confirmed_at is not null and u.deleted_at is null and not u.is_anonymous and coalesce(u.banned_until,'-infinity'::timestamptz)<=now()
  where x.project_id=o.project_id and x.marketplace_status='active' and x.deleted_at is null
  and x.category_code=case r.vehicle_type when 'moto' then 'motorcycle' when 'triciclo' then 'tricycle' when 'furgoneta' then 'van' when 'camion' then 'truck' end
  and x.cargo_capacity_kg between .001 and 1000000 and x.cargo_volume_m3 between .000000001 and 1000000
  and x.cargo_length_cm between .1 and 100000 and x.cargo_width_cm between .1 and 100000 and x.cargo_height_cm between .1 and 100000
  and exists(select 1 from public.vehicle_services vs where vs.project_id=x.project_id and vs.vehicle_id=x.id and vs.enabled and vs.service_code in ('cargo','courier'))
  and exists(select 1 from app_private.marketplace_driver_promo_profiles i where i.project_id=d.project_id and i.driver_user_id=d.user_id and i.revoked_at is null)
  and app_private.marketplace_driver_identity_verified_v1(d.project_id,d.user_id)
  and app_private.marketplace_onboarding_requirements_complete(d.user_id,x.id)
  and app_private.tuktuk_company_paid_active_v2(d.project_id,d.user_id)
  and coalesce(app_private.wallet_debt(d.project_id,d.user_id),1)=0
  and (select sum(p.weight_g) from public.tuktuk_company_route_plan_parcels p join public.tuktuk_company_route_stops s on s.parcel_id=p.parcel_id and s.route_id=r.id where p.plan_id=p_plan)<=floor(x.cargo_capacity_kg*1000)
  and (select sum(p.length_mm::bigint*p.width_mm*p.height_mm) from public.tuktuk_company_route_plan_parcels p join public.tuktuk_company_route_stops s on s.parcel_id=p.parcel_id and s.route_id=r.id where p.plan_id=p_plan)<=floor(x.cargo_volume_m3*1000000000)
  and not exists(select 1 from public.tuktuk_company_route_plan_parcels p join public.tuktuk_company_route_stops s on s.parcel_id=p.parcel_id and s.route_id=r.id
    cross join lateral (select array_agg(z order by z) dims from unnest(array[p.length_mm,p.width_mm,p.height_mm]) z) pd
    cross join lateral (select array_agg(z order by z) dims from unnest(array[floor(x.cargo_length_cm*10)::integer,floor(x.cargo_width_cm*10)::integer,floor(x.cargo_height_cm*10)::integer]) z) vd
    where p.plan_id=p_plan and (pd.dims[1]>vd.dims[1] or pd.dims[2]>vd.dims[2] or pd.dims[3]>vd.dims[3]))
  order by x.cargo_capacity_kg,x.id limit 1
 ) v on true where r.order_id=o.id);
end $function$;
commit;
