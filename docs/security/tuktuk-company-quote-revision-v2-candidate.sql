-- CANDIDATE ONLY: immutable quote revision v2; requires #561/#560/#546.
-- No operational mode, assignments, payment, actual allocation or granted endpoint.
begin;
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
commit;
