-- CANDIDATE ONLY. Depends on #560 and #546. Personal selection/daily allowance
-- intent only; no native job, reservation, payment, wallet, notification or grants.
begin;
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
commit;
