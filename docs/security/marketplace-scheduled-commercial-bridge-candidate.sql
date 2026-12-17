-- Draft only. No live changes. A separately reviewed canonical adapter is mandatory.
begin;
create table app_private.marketplace_scheduled_commercial_policy (
 project_id uuid primary key references public.projects(id), enabled boolean not null default false
);
alter table app_private.marketplace_scheduled_commercial_policy enable row level security;
revoke all on app_private.marketplace_scheduled_commercial_policy from public,anon,authenticated;

create table app_private.marketplace_scheduled_commercial_links (
 assignment_id uuid primary key references app_private.marketplace_scheduled_assignments(id),
 project_id uuid not null, job_id uuid not null, driver_id uuid not null, vehicle_id text not null,
 route_proof_id uuid not null unique, idempotency_key uuid not null, created_at timestamptz not null default now(),
 unique (project_id,job_id), unique(project_id,idempotency_key),
 foreign key (project_id,job_id) references public.jobs(project_id,id)
);
alter table app_private.marketplace_scheduled_commercial_links enable row level security;
revoke all on app_private.marketplace_scheduled_commercial_links from public,anon,authenticated;

create function public.driver_confirm_marketplace_scheduled_commercial(
 p_assignment_id uuid, p_vehicle_id text, p_idempotency_key uuid
) returns jsonb language plpgsql security definer set search_path='' as $fn$
declare
 actor uuid:=auth.uid(); a app_private.marketplace_scheduled_assignments%rowtype;
 link app_private.marketplace_scheduled_commercial_links%rowtype; output_job uuid; proof_id uuid;
begin
 if actor is null then raise exception 'AUTH_REQUIRED' using errcode='42501'; end if;
 if p_vehicle_id is null or btrim(p_vehicle_id)='' or p_idempotency_key is null then
   raise exception 'SCHEDULED_COMMERCIAL_INPUT_REQUIRED' using errcode='22023';
 end if;
 select * into a from app_private.marketplace_scheduled_assignments
 where id=p_assignment_id and driver_id=actor;
 if not found then raise exception 'SCHEDULED_ASSIGNMENT_NOT_FOUND' using errcode='P0002'; end if;
 if not app_private.marketplace_scheduled_assignments_enabled(a.project_id)
    or not exists(select 1 from app_private.marketplace_scheduled_commercial_policy
                    where project_id=a.project_id and enabled)
    or to_regprocedure('app_private.marketplace_scheduled_canonical_accept_v1(uuid,text,uuid,uuid)') is null then
   raise exception 'SCHEDULED_COMMERCIAL_DISABLED' using errcode='42501';
 end if;
 perform pg_advisory_xact_lock(hashtextextended('scheduled-assignment:driver:'||actor::text,0));
 perform pg_advisory_xact_lock(hashtextextended('scheduled-assignment:customer:'||a.customer_id::text,0));
 perform pg_advisory_xact_lock(hashtextextended('scheduled-commercial:key:'||a.project_id::text||':'||p_idempotency_key::text,0));
 select * into a from app_private.marketplace_scheduled_assignments
 where id=p_assignment_id and driver_id=actor for update;
 select * into link from app_private.marketplace_scheduled_commercial_links where assignment_id=a.id;
 if found then
  if row(link.idempotency_key,link.vehicle_id) is distinct from
     row(p_idempotency_key,p_vehicle_id) then
   raise exception 'SCHEDULED_COMMERCIAL_REPLAY_MISMATCH' using errcode='22023';
  end if;
  return jsonb_build_object('job_id',link.job_id,'status','accepted','repeated',true);
 end if;
 if a.status<>'pending' or a.pickup_at<=clock_timestamp() then
  raise exception 'SCHEDULED_COMMERCIAL_NOT_PENDING' using errcode='22023';
 end if;
 select p.id into proof_id from app_private.marketplace_scheduled_route_proofs p
 where p.project_id=a.project_id and p.reservation_id=a.id
   and row(p.origin_lat,p.origin_lng,p.destination_lat,p.destination_lng)
       is not distinct from row(a.origin_lat,a.origin_lng,a.destination_lat,a.destination_lng);
 if proof_id is null then raise exception 'SCHEDULED_ROUTE_PROOF_REQUIRED' using errcode='42501'; end if;
 if not exists(select 1 from app_private.marketplace_scheduled_customer_confirmations c
    where c.project_id=a.project_id and c.reservation_id=a.id
      and c.price_cup=a.price_cup and c.pickup_at=a.pickup_at) then
   raise exception 'SCHEDULED_CUSTOMER_CONFIRMATION_REQUIRED' using errcode='42501';
 end if;
 if exists(select 1 from app_private.marketplace_scheduled_commercial_links
    where (project_id=a.project_id and idempotency_key=p_idempotency_key) or route_proof_id=proof_id) then
  raise exception 'SCHEDULED_COMMERCIAL_REPLAY_MISMATCH' using errcode='22023';
 end if;
 if not app_private.marketplace_scheduled_driver_eligible(a.project_id,actor,a.vehicle_code)
   or not exists(select 1 from public.driver_vehicle_assignments x
     join public.vehicles v on v.project_id=x.project_id and v.id=x.vehicle_id
     join public.vehicle_services s on s.project_id=v.project_id and s.vehicle_id=v.id
     where x.project_id=a.project_id and x.driver_user_id=actor and x.vehicle_id=p_vehicle_id
       and x.is_active and v.marketplace_status='active' and v.deleted_at is null and v.category_code=a.vehicle_code
       and s.service_code='passenger' and s.enabled)
 then raise exception 'SCHEDULED_ASSIGNMENT_DRIVER_INELIGIBLE' using errcode='22023'; end if;
 -- Adapter MUST consume customer-confirmed fixed fare/route proof bound to a.id;
 -- reserve commission via canonical code; never publish, enqueue, or seize availability.
 execute 'select app_private.marketplace_scheduled_canonical_accept_v1($1,$2,$3,$4)'
   into output_job using a.id,p_vehicle_id,proof_id,p_idempotency_key;
 if output_job is null or not exists (
   select 1 from public.jobs j
   join public.service_requests q on q.project_id=j.project_id and q.id=j.service_request_id
   join public.job_assignments ja on ja.project_id=j.project_id and ja.job_id=j.id
   where j.project_id=a.project_id and j.id=output_job and j.status='accepted' and not j.is_test
     and j.assigned_driver_user_id=actor and j.assigned_vehicle_id=p_vehicle_id
     and j.final_price=a.price_cup and j.currency='CUP'
     and q.customer_id=a.customer_id and q.scheduled_for=a.pickup_at
     and ja.driver_user_id=actor and ja.vehicle_id=p_vehicle_id
     and ja.acceptance_idempotency_key=p_idempotency_key
 ) then raise exception 'SCHEDULED_COMMERCIAL_ADAPTER_POSTCONDITION'; end if;
 -- The canonical core requires the adapter to prebind this relationship
 -- in the same transaction. Fail closed if an adapter returns a bare job.
 if not exists(select 1 from app_private.marketplace_scheduled_commercial_links l
     where l.assignment_id=a.id and l.project_id=a.project_id and l.job_id=output_job
       and l.driver_id=actor and l.vehicle_id=p_vehicle_id and l.route_proof_id=proof_id
       and l.idempotency_key=p_idempotency_key) then
   raise exception 'SCHEDULED_COMMERCIAL_LINK_POSTCONDITION';
 end if;
 update app_private.marketplace_scheduled_assignments
   set status='accepted',responded_at=clock_timestamp() where id=a.id;
 return jsonb_build_object('job_id',output_job,'status','accepted','repeated',false);
end
$fn$;
revoke all on function public.driver_confirm_marketplace_scheduled_commercial(uuid,text,uuid) from public,anon,authenticated;
grant execute on function public.driver_confirm_marketplace_scheduled_commercial(uuid,text,uuid) to authenticated;
commit;
