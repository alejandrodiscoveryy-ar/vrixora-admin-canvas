-- Candidate direct company execution adapters. No public grants; only the exact verified actor.
begin;
create function app_private.tuktuk_company_direct_driver_visible_v3()
returns boolean language sql stable security definer set search_path='' as $$
 select app_private.tuktuk_company_private_dispatch_ready_v2()
 or exists(select 1 from app_private.tuktuk_company_execution_links x
 join app_private.tuktuk_company_private_offers_v2 o on o.id=x.private_offer_id and o.driver_id=app_private.tuktuk_company_actor()
 join public.driver_profiles d on d.project_id=x.project_id and d.user_id=o.driver_id and d.status='active' and d.suspended_at is null and d.activated_at is not null
 where not exists(select 1 from app_private.tuktuk_company_direct_events_v3 e where e.execution_id=x.id and e.event='completed'))
$$;
create or replace function public.driver_tuktuk_company_private_offers_ready_v2()
returns boolean language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_direct_driver_visible_v3()$$;
create function app_private.tuktuk_company_direct_offer_list_v3(p_limit integer default 25)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not app_private.tuktuk_company_direct_driver_visible_v3() then raise exception 'PRIVATE_OFFER_FORBIDDEN' using errcode='42501';end if;
 return (select coalesce(jsonb_agg((r-'support_cup_cents')||jsonb_build_object('company_assignment',x.id is not null,'execution_id',x.id,'state',case
 when x.id is not null and exists(select 1 from app_private.tuktuk_company_direct_events_v3 t where t.execution_id=x.id and t.event='completed') then 'completed_company'
 when x.id is not null and exists(select 1 from app_private.tuktuk_company_direct_events_v3 t where t.execution_id=x.id and t.event='started') then 'in_progress_company'
 when x.id is not null then 'assigned_company' else r->>'state' end) order by n),'[]'::jsonb)
 from jsonb_array_elements(app_private.tuktuk_company_my_private_offers_v2(p_limit)) with ordinality a(r,n)
 left join app_private.tuktuk_company_execution_links x on x.private_offer_id=(r->>'offer_id')::uuid);
end $$;
create or replace function public.driver_list_tuktuk_company_private_offers_v2(p_limit integer default 25)
returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_direct_offer_list_v3($1)$$;
create function app_private.tuktuk_company_direct_offer_response_v3(p_offer uuid,p_accept boolean,p_key uuid)
returns text language plpgsql security definer set search_path='' as $$
declare o app_private.tuktuk_company_private_offers_v2%rowtype;x app_private.tuktuk_company_execution_links%rowtype;v_result uuid;
begin
 if p_accept is null or not app_private.tuktuk_company_private_dispatch_ready_v2() then raise exception 'PRIVATE_OFFER_FORBIDDEN' using errcode='42501';end if;
 select * into o from app_private.tuktuk_company_private_offers_v2 where id=p_offer and driver_id=app_private.tuktuk_company_actor();
 if not found then raise exception 'PRIVATE_OFFER_FORBIDDEN' using errcode='42501';end if;
 if p_accept and exists(select 1 from app_private.tuktuk_company_direct_execution_policy_v3 where project_id=o.project_id and enabled) then
   v_result:=app_private.tuktuk_company_bind_direct_assignment_v3(p_offer,p_key);
   if v_result is null then raise exception 'PRIVATE_OFFER_FORBIDDEN' using errcode='42501';end if;
   return 'assigned_company';
 end if;
 return app_private.tuktuk_company_private_dispatch_respond_v2(p_offer,p_accept,p_key);
end $$;
create or replace function public.driver_respond_tuktuk_company_private_offer_v2(p_offer uuid,p_accept boolean,p_key uuid)
returns text language sql security invoker set search_path='' as $$select app_private.tuktuk_company_direct_offer_response_v3($1,$2,$3)$$;
create function app_private.tuktuk_company_direct_itinerary_with_status_v3(p_execution uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare raw jsonb;
begin
 raw:=app_private.tuktuk_company_direct_itinerary_v3(p_execution);
 return raw || jsonb_build_object('stops',(select coalesce(jsonb_agg(p||jsonb_build_object('delivered',exists(select 1 from app_private.tuktuk_company_delivery_receipts r where r.execution_id=p_execution and r.parcel_id=(p->>'parcel_id')::uuid)) order by n),'[]'::jsonb) from jsonb_array_elements(raw->'stops') with ordinality a(p,n)));
end $$;
create function public.driver_get_tuktuk_company_itinerary_v3(p_execution uuid) returns jsonb language sql security invoker set search_path='' as $$select app_private.tuktuk_company_direct_itinerary_with_status_v3($1)$$;
create function public.driver_start_tuktuk_company_execution_v3(p_execution uuid,p_key uuid) returns uuid language sql security invoker set search_path='' as $$select app_private.tuktuk_company_start_direct_execution_v3($1,$2)$$;
create function public.driver_finish_tuktuk_company_execution_v3(p_execution uuid,p_key uuid) returns uuid language sql security invoker set search_path='' as $$select app_private.tuktuk_company_finish_direct_execution_v3($1,$2)$$;
revoke all on function app_private.tuktuk_company_direct_driver_visible_v3(),app_private.tuktuk_company_direct_offer_list_v3(integer),app_private.tuktuk_company_direct_offer_response_v3(uuid,boolean,uuid),app_private.tuktuk_company_direct_itinerary_with_status_v3(uuid),public.driver_tuktuk_company_private_offers_ready_v2(),public.driver_list_tuktuk_company_private_offers_v2(integer),public.driver_respond_tuktuk_company_private_offer_v2(uuid,boolean,uuid),public.driver_get_tuktuk_company_itinerary_v3(uuid),public.driver_start_tuktuk_company_execution_v3(uuid,uuid),public.driver_finish_tuktuk_company_execution_v3(uuid,uuid) from public,anon,authenticated,service_role;
commit;
