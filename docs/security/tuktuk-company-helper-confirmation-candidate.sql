begin;
-- Additional company helper confirmation. No identities or independent helper charges.
create table app_private.tuktuk_company_helper_confirmations_v3(
 offer_id uuid primary key references app_private.tuktuk_company_private_offers_v2(id),
 driver_id uuid not null,request_key uuid not null,confirmed_at timestamptz not null default clock_timestamp(),
 unique(driver_id,request_key)
);
alter table app_private.tuktuk_company_helper_confirmations_v3 enable row level security;
revoke all on app_private.tuktuk_company_helper_confirmations_v3 from public,anon,authenticated,service_role;
create trigger company_helper_confirmation_immutable before update or delete on app_private.tuktuk_company_helper_confirmations_v3 for each row execute function app_private.tuktuk_company_immutable_order_row();
create function app_private.tuktuk_company_offer_helper_required_v3(p_offer uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select coalesce((select q.helper_contract_cents>0 from app_private.tuktuk_company_private_offers_v2 o join app_private.tuktuk_company_quote_revisions_v2 q on q.id=o.revision_id where o.id=p_offer),true)
$$;
create or replace function app_private.tuktuk_company_bind_direct_assignment_v3(p_offer uuid,p_key uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare o app_private.tuktuk_company_private_offers_v2%rowtype;s app_private.tuktuk_company_dispatch_selections_v2%rowtype;
 a app_private.tuktuk_company_dispatch_approvals%rowtype;x app_private.tuktuk_company_execution_links%rowtype;v_actor uuid:=app_private.tuktuk_company_actor();ctx jsonb;
begin
 if v_actor is null or p_key is null then raise exception 'COMPANY_DIRECT_FORBIDDEN' using errcode='42501';end if;
 select * into o from app_private.tuktuk_company_private_offers_v2 where id=p_offer and driver_id=v_actor;
 if not found or not exists(select 1 from app_private.tuktuk_company_direct_execution_policy_v3 where project_id=o.project_id and enabled) then raise exception 'COMPANY_DIRECT_FORBIDDEN' using errcode='42501';end if;
 if app_private.tuktuk_company_offer_helper_required_v3(o.id) and not exists(select 1 from app_private.tuktuk_company_helper_confirmations_v3 h where h.offer_id=o.id and h.driver_id=v_actor and h.request_key=p_key) then raise exception 'COMPANY_HELPER_CONFIRMATION_REQUIRED' using errcode='42501';end if;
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

create function app_private.tuktuk_company_driver_response_with_helper_v3(p_offer uuid,p_accept boolean,p_helper_confirmed boolean,p_key uuid)
returns text language plpgsql security definer set search_path='' as $$
declare o app_private.tuktuk_company_private_offers_v2%rowtype;h app_private.tuktuk_company_helper_confirmations_v3%rowtype;v_actor uuid:=app_private.tuktuk_company_actor();
begin
 if v_actor is null or p_key is null or p_accept is null or not app_private.tuktuk_company_private_dispatch_ready_v2() then raise exception 'PRIVATE_OFFER_FORBIDDEN' using errcode='42501';end if;
 select * into o from app_private.tuktuk_company_private_offers_v2 where id=p_offer and driver_id=v_actor;
 if not found then raise exception 'PRIVATE_OFFER_FORBIDDEN' using errcode='42501';end if;
 perform pg_advisory_xact_lock(hashtextextended('scheduled-assignment:driver:'||v_actor::text,0));
 select * into strict o from app_private.tuktuk_company_private_offers_v2 where id=p_offer and driver_id=v_actor for update;
 if p_accept and app_private.tuktuk_company_offer_helper_required_v3(o.id) then
  if p_helper_confirmed is distinct from true then raise exception 'COMPANY_HELPER_CONFIRMATION_REQUIRED' using errcode='42501';end if;
  select * into h from app_private.tuktuk_company_helper_confirmations_v3 where offer_id=o.id;
  if found then
   if h.driver_id<>v_actor or h.request_key<>p_key then raise exception 'COMPANY_HELPER_CONFIRMATION_CONFLICT' using errcode='22023';end if;
  else insert into app_private.tuktuk_company_helper_confirmations_v3(offer_id,driver_id,request_key) values(o.id,v_actor,p_key);end if;
 end if;
 return app_private.tuktuk_company_direct_offer_response_v3(p_offer,p_accept,p_key);
end $$;
create function public.driver_respond_tuktuk_company_private_offer_v3(p_offer uuid,p_accept boolean,p_helper_confirmed boolean,p_key uuid)
returns text language sql security invoker set search_path='' as $$select app_private.tuktuk_company_driver_response_with_helper_v3($1,$2,$3,$4)$$;
create or replace function public.driver_respond_tuktuk_company_private_offer_v2(p_offer uuid,p_accept boolean,p_key uuid)
returns text language sql security invoker set search_path='' as $$select app_private.tuktuk_company_driver_response_with_helper_v3($1,$2,false,$3)$$;
create function app_private.tuktuk_company_direct_offer_list_with_helper_v3(p_limit integer default 25)
returns jsonb language sql stable security definer set search_path='' as $$
select coalesce(jsonb_agg(r||jsonb_build_object('helper_required',app_private.tuktuk_company_offer_helper_required_v3((r->>'offer_id')::uuid)) order by n),'[]'::jsonb)
from jsonb_array_elements(app_private.tuktuk_company_direct_offer_list_v3(p_limit)) with ordinality a(r,n)
$$;
create or replace function public.driver_list_tuktuk_company_private_offers_v2(p_limit integer default 25)
returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_direct_offer_list_with_helper_v3($1)$$;
create function app_private.tuktuk_company_start_direct_with_helper_v3(p_execution uuid,p_helper_present boolean,p_key uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare x app_private.tuktuk_company_execution_links%rowtype;v_actor uuid:=app_private.tuktuk_company_actor();
begin
 x:=app_private.tuktuk_company_require_execution(p_execution,v_actor,false);
 if x.private_offer_id is null or (app_private.tuktuk_company_offer_helper_required_v3(x.private_offer_id) and (p_helper_present is distinct from true or not exists(select 1 from app_private.tuktuk_company_helper_confirmations_v3 where offer_id=x.private_offer_id and driver_id=v_actor))) then raise exception 'COMPANY_HELPER_CONFIRMATION_REQUIRED' using errcode='42501';end if;
 return app_private.tuktuk_company_start_direct_execution_v3(p_execution,p_key);
end $$;
create function public.driver_start_tuktuk_company_execution_v4(p_execution uuid,p_helper_present boolean,p_key uuid)
returns uuid language sql security invoker set search_path='' as $$select app_private.tuktuk_company_start_direct_with_helper_v3($1,$2,$3)$$;
create or replace function public.driver_start_tuktuk_company_execution_v3(p_execution uuid,p_key uuid)
returns uuid language sql security invoker set search_path='' as $$select app_private.tuktuk_company_start_direct_with_helper_v3($1,false,$2)$$;
revoke all on function app_private.tuktuk_company_offer_helper_required_v3(uuid),app_private.tuktuk_company_driver_response_with_helper_v3(uuid,boolean,boolean,uuid),public.driver_respond_tuktuk_company_private_offer_v3(uuid,boolean,boolean,uuid),app_private.tuktuk_company_direct_offer_list_with_helper_v3(integer),app_private.tuktuk_company_start_direct_with_helper_v3(uuid,boolean,uuid),public.driver_start_tuktuk_company_execution_v4(uuid,boolean,uuid) from public,anon,authenticated,service_role;

commit;
