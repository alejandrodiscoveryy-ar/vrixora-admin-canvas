-- CANDIDATE ONLY: review/roster/proposal/selection APIs for native admin inbox.
-- Internal SECURITY DEFINER with verified auth and both company & operations permissions.
-- No callable grant until full staging/activation review. No native jobs or notifications.
begin;
create function app_private.tuktuk_company_admin_inbox_operator(p_project uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select app_private.tuktuk_company_manager(p_project) and coalesce(app_private.has_project_permission(p_project,'marketplace.manage'),false)
$$;
create function app_private.tuktuk_company_admin_review_exact_route(p_project uuid,p_order uuid,p_route uuid,p_key uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare v app_private.tuktuk_company_verified_acceptances%rowtype;
begin
 if not app_private.tuktuk_company_admin_inbox_operator(p_project) then raise exception 'COMPANY_INBOX_OPERATOR_REQUIRED' using errcode='42501';end if;
 select * into v from app_private.tuktuk_company_verified_acceptances where project_id=p_project and order_id=p_order;
 if not found or not exists(select 1 from app_private.tuktuk_company_route_proof_routes r where r.proof_id=v.proof_id and r.order_id=v.order_id and r.company_id=v.company_id and r.project_id=p_project and r.route_id=p_route) then raise exception 'COMPANY_INBOX_FORBIDDEN' using errcode='42501';end if;
 return app_private.tuktuk_company_dispatch_approve(v.company_id,v.order_id,v.plan_id,v.proof_id,v.quote_id,p_route,p_key);
end $$;
create function app_private.tuktuk_company_admin_inbox_roster(p_project uuid,p_approval uuid,p_prefix text default '')
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not app_private.tuktuk_company_admin_inbox_operator(p_project) then raise exception 'COMPANY_INBOX_OPERATOR_REQUIRED' using errcode='42501';end if;
 if exists(select 1 from app_private.tuktuk_company_dispatch_selections_v2 where project_id=p_project and approval_id=p_approval) then raise exception 'COMPANY_ROUTE_ALREADY_SELECTED' using errcode='22023';end if;
 return app_private.tuktuk_company_admin_verified_roster(p_project,p_approval,p_prefix,20);
end $$;
create function app_private.tuktuk_company_admin_inbox_propose(p_project uuid,p_order uuid,p_inputs jsonb,p_key uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if not app_private.tuktuk_company_admin_inbox_operator(p_project) then raise exception 'COMPANY_INBOX_OPERATOR_REQUIRED' using errcode='42501';end if;
 return app_private.tuktuk_company_propose_revision_v2(p_project,p_order,p_inputs,p_key);
end $$;
create function app_private.tuktuk_company_admin_inbox_select(p_project uuid,p_revision uuid,p_key uuid)
returns uuid language plpgsql security definer set search_path='' as $$
begin
 if not app_private.tuktuk_company_admin_inbox_operator(p_project) then raise exception 'COMPANY_INBOX_OPERATOR_REQUIRED' using errcode='42501';end if;
 return app_private.tuktuk_company_select_accepted_revision_v2(p_project,p_revision,p_key);
end $$;
create function public.admin_tuktuk_company_verified_requests(p_project uuid,p_limit integer default 25,p_before timestamptz default null,p_before_order uuid default null)
returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_admin_real_inbox($1,$2,$3,$4)$$;
create function public.admin_tuktuk_company_verified_request_routes(p_project uuid,p_order uuid)
returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_admin_real_inbox_routes($1,$2)$$;
create function public.admin_tuktuk_company_review_route(p_project uuid,p_order uuid,p_route uuid,p_key uuid)
returns uuid language sql security invoker set search_path='' as $$select app_private.tuktuk_company_admin_review_exact_route($1,$2,$3,$4)$$;
create function public.admin_tuktuk_company_review_roster(p_project uuid,p_approval uuid,p_prefix text default '')
returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_admin_inbox_roster($1,$2,$3)$$;
create function public.admin_tuktuk_company_propose_revision(p_project uuid,p_order uuid,p_inputs jsonb,p_key uuid)
returns jsonb language sql security invoker set search_path='' as $$select app_private.tuktuk_company_admin_inbox_propose($1,$2,$3,$4)$$;
create function public.admin_tuktuk_company_select_revision(p_project uuid,p_revision uuid,p_key uuid)
returns uuid language sql security invoker set search_path='' as $$select app_private.tuktuk_company_admin_inbox_select($1,$2,$3)$$;
revoke all on function app_private.tuktuk_company_admin_inbox_operator(uuid),app_private.tuktuk_company_admin_review_exact_route(uuid,uuid,uuid,uuid),app_private.tuktuk_company_admin_inbox_roster(uuid,uuid,text),app_private.tuktuk_company_admin_inbox_propose(uuid,uuid,jsonb,uuid),app_private.tuktuk_company_admin_inbox_select(uuid,uuid,uuid),public.admin_tuktuk_company_verified_requests(uuid,integer,timestamptz,uuid),public.admin_tuktuk_company_verified_request_routes(uuid,uuid),public.admin_tuktuk_company_review_route(uuid,uuid,uuid,uuid),public.admin_tuktuk_company_review_roster(uuid,uuid,text),public.admin_tuktuk_company_propose_revision(uuid,uuid,jsonb,uuid),public.admin_tuktuk_company_select_revision(uuid,uuid,uuid) from public,anon,authenticated,service_role;
commit;
