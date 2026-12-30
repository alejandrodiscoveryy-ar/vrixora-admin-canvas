-- CANDIDATE: dedicated company assignment/execution, no ordinary job or wallet commission.
-- This is a separate, initially disabled lane and no new callable grants are included.
begin;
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
commit;
