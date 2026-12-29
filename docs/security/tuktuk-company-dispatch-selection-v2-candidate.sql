-- CANDIDATE ONLY: v2 accepted revision → exact personal selection and private ticket.
-- No native job, native assignment, payout, notification, or callable grant.
begin;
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
commit;
