-- Candidate only. Driver-private direct offers, no exposed RPC grants or live enablement.
begin;
create table app_private.tuktuk_company_private_dispatch_policy_v2(project_id uuid primary key references public.projects(id),enabled boolean not null default false);
alter table app_private.tuktuk_company_private_dispatch_policy_v2 enable row level security;
revoke all on app_private.tuktuk_company_private_dispatch_policy_v2 from public,anon,authenticated,service_role;
create function app_private.tuktuk_company_private_dispatch_ready_v2()
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.projects p join app_private.tuktuk_company_private_dispatch_policy_v2 g on g.project_id=p.id and g.enabled
 where p.slug='tuktuk-control' and app_private.tuktuk_company_actor() is not null
 and app_private.tuktuk_company_paid_active_v2(p.id,app_private.tuktuk_company_actor())
 and coalesce(app_private.marketplace_driver_identity_verified_v1(p.id,app_private.tuktuk_company_actor()),false)
 and coalesce(app_private.wallet_debt(p.id,app_private.tuktuk_company_actor()),1)=0
 and exists(select 1 from app_private.marketplace_impulsa_applications i where i.project_id=p.id and i.driver_user_id=app_private.tuktuk_company_actor() and i.status='approved'))
$$;
create function app_private.tuktuk_company_private_dispatch_list_v2(p_limit integer default 25)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not app_private.tuktuk_company_private_dispatch_ready_v2() then raise exception 'PRIVATE_OFFER_FORBIDDEN' using errcode='42501';end if;
 return (select coalesce(jsonb_agg(x-'support_cup_cents' order by n), '[]'::jsonb) from jsonb_array_elements(app_private.tuktuk_company_my_private_offers_v2(p_limit)) with ordinality as a(x,n));
end $$;
create function app_private.tuktuk_company_private_dispatch_respond_v2(p_offer uuid,p_accept boolean,p_key uuid)
returns text language plpgsql security definer set search_path='' as $$
begin
 if not app_private.tuktuk_company_private_dispatch_ready_v2() then raise exception 'PRIVATE_OFFER_FORBIDDEN' using errcode='42501';end if;
 -- Core rechecks the exact selected actor, driver balance, route/vehicle, current quote and existing schedule lock.
 return app_private.tuktuk_company_private_offer_response_v2(p_offer,p_accept,p_key);
end $$;
create function app_private.tuktuk_company_private_dispatch_issue_v2(p_project uuid,p_approval uuid,p_key uuid)
returns uuid language plpgsql security definer set search_path='' as $$
begin
 if not exists(select 1 from app_private.tuktuk_company_private_dispatch_policy_v2 where project_id=p_project and enabled) or not app_private.tuktuk_company_admin_inbox_operator(p_project) then raise exception 'PRIVATE_OFFER_FORBIDDEN' using errcode='42501';end if;
 return app_private.tuktuk_company_issue_private_offer_v2(p_project,p_approval,p_key);
end $$;
create function public.driver_tuktuk_company_private_offers_ready_v2() returns boolean language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_private_dispatch_ready_v2()$$;
create function public.driver_list_tuktuk_company_private_offers_v2(p_limit integer default 25) returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_private_dispatch_list_v2($1)$$;
create function public.driver_respond_tuktuk_company_private_offer_v2(p_offer uuid,p_accept boolean,p_key uuid) returns text language sql security invoker set search_path='' as $$select app_private.tuktuk_company_private_dispatch_respond_v2($1,$2,$3)$$;
create function public.admin_issue_tuktuk_company_private_offer_v2(p_project uuid,p_approval uuid,p_key uuid) returns uuid language sql security invoker set search_path='' as $$select app_private.tuktuk_company_private_dispatch_issue_v2($1,$2,$3)$$;
revoke all on function app_private.tuktuk_company_private_dispatch_ready_v2(),app_private.tuktuk_company_private_dispatch_list_v2(integer),app_private.tuktuk_company_private_dispatch_respond_v2(uuid,boolean,uuid),app_private.tuktuk_company_private_dispatch_issue_v2(uuid,uuid,uuid),public.driver_tuktuk_company_private_offers_ready_v2(),public.driver_list_tuktuk_company_private_offers_v2(integer),public.driver_respond_tuktuk_company_private_offer_v2(uuid,boolean,uuid),public.admin_issue_tuktuk_company_private_offer_v2(uuid,uuid,uuid) from public,anon,authenticated,service_role;
commit;
