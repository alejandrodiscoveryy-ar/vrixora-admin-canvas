-- Company-facing own intake lifecycle, only sanitized amounts/status and exact actor/pilot.
-- All new APIs denied until full integration/rollback and native interlock validation.
begin;
create function app_private.tuktuk_company_portal_progress_v5(p_company uuid,p_limit integer default 25)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 return (select coalesce(jsonb_agg(x||jsonb_build_object(
 'draft_id',d.id,'route_count',case when d.id is null then null else jsonb_array_length(d.routes) end,
 'order_id',m.order_id,'plan_id',m.plan_id,'proof_id',f.id,
 'quote_id',q.id,'quote_cup_cents',q.cup_cents,'quote_accepted',a.order_id is not null,
 'revision_id',rev.id,'revision_cup_cents',rev.gross_cup_cents,'revision_accepted',ra.revision_id is not null,
 'delivered_count',coalesce(del.n,0),'proof_current',coalesce(f.expires_at>clock_timestamp(),false),'state',case
 when m.order_id is not null and del.n=(x->>'deliveries')::integer and ex.closed=jsonb_array_length(d.routes) then 'completed'
 when coalesce(ex.started,0)>0 then 'in_service'
 when coalesce(ex.assigned,0)>0 then 'assigned'
 when ra.revision_id is not null then 'revision_accepted'
 when rev.id is not null then 'revision_ready'
 when a.order_id is not null then 'quote_accepted'
 when q.id is not null and f.expires_at>clock_timestamp() then 'quote_ready'
 when m.intake_id is not null then 'plan_confirmed'
 when d.id is not null then 'route_draft_ready' else x->>'state' end) order by l.n),'[]'::jsonb)
 from jsonb_array_elements(app_private.tuktuk_company_portal_intake_list_v3(p_company,p_limit)) with ordinality l(x,n)
 left join lateral(select id,routes from app_private.tuktuk_company_intake_route_drafts_v4 where intake_id=(x->>'id')::uuid order by revision desc limit 1)d on true
 left join app_private.tuktuk_company_intake_v4_materializations m on m.intake_id=(x->>'id')::uuid and m.actor=app_private.tuktuk_company_actor()
 left join lateral(select b.quote_id,b.proof_id from app_private.tuktuk_company_verified_quote_bindings b
  join app_private.tuktuk_company_order_quotes q on q.id=b.quote_id
  where b.order_id=m.order_id and b.plan_id=m.plan_id and b.actor_user_id=m.actor
  order by q.created_at desc limit 1)b on true
 left join app_private.tuktuk_company_verified_acceptances a on a.order_id=m.order_id and a.actor_user_id=m.actor
 left join app_private.tuktuk_company_order_quotes q on q.id=coalesce(a.quote_id,b.quote_id)
 left join app_private.tuktuk_company_route_proofs f on f.id=coalesce(a.proof_id,b.proof_id)
 left join lateral(select z.* from app_private.tuktuk_company_quote_revisions_v2 z where z.order_id=m.order_id order by revision desc limit 1)rev on true
 left join app_private.tuktuk_company_quote_revision_acceptances_v2 ra on ra.revision_id=rev.id and ra.actor=m.actor
 left join lateral(select count(*)::integer assigned,count(*) filter(where exists(select 1 from app_private.tuktuk_company_direct_events_v3 e where e.execution_id=z.id and e.event='started'))::integer started,count(*) filter(where exists(select 1 from app_private.tuktuk_company_direct_events_v3 e where e.execution_id=z.id and e.event='completed'))::integer closed from app_private.tuktuk_company_execution_links z where z.order_id=m.order_id and z.private_offer_id is not null)ex on true
 left join lateral(select count(*)::integer n from app_private.tuktuk_company_delivery_receipts r join app_private.tuktuk_company_execution_links z on z.id=r.execution_id where z.order_id=m.order_id)del on true);
end $$;
create function public.tuktuk_company_portal_progress_v5(p_company uuid,p_limit integer default 25)
returns jsonb language sql security invoker set search_path='' as $$select app_private.tuktuk_company_portal_progress_v5($1,$2)$$;
create function app_private.tuktuk_company_portal_quote_action_v5(p_company uuid,p_intake uuid,p_action text,p_target uuid,p_key uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare m app_private.tuktuk_company_intake_v4_materializations%rowtype;b app_private.tuktuk_company_verified_quote_bindings%rowtype;v jsonb;a uuid:=app_private.tuktuk_company_actor();ctx jsonb;
begin
 if a is null or p_key is null or p_target is null or p_action is null or p_action not in ('quote','accept_quote','accept_revision') then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 perform 1 from public.tuktuk_company_accounts where id=p_company and active for update;
 if not found then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 ctx:=app_private.tuktuk_company_access_pilot_context(p_company);
 if ctx is null or not exists(select 1 from app_private.tuktuk_company_intake_policy_v3 where company_id=p_company and enabled) then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 select m1.* into m from app_private.tuktuk_company_intake_v4_materializations m1 join app_private.tuktuk_company_intakes_v3 i on i.id=m1.intake_id and i.company_id=p_company and i.project_id=(ctx->>'project_id')::uuid
 where m1.intake_id=p_intake and m1.actor=a;
 if not found then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 if p_action='quote' then
  if not exists(select 1 from app_private.tuktuk_company_route_proofs f where f.id=p_target and f.order_id=m.order_id and f.plan_id=m.plan_id and f.provider='openstreetmap') then raise exception 'INTAKE_PROOF_REQUIRED' using errcode='42501';end if;
  v:=app_private.tuktuk_company_quote_verified_order(p_company,m.order_id,m.plan_id,p_target,p_key);
 elsif p_action='accept_quote' then
  select * into b from app_private.tuktuk_company_verified_quote_bindings where quote_id=p_target and order_id=m.order_id and plan_id=m.plan_id and actor_user_id=a;
  if not found or exists(select 1 from app_private.tuktuk_company_verified_quote_bindings nb join app_private.tuktuk_company_order_quotes nq on nq.id=nb.quote_id join app_private.tuktuk_company_order_quotes oq on oq.id=b.quote_id where nb.order_id=m.order_id and nq.created_at>oq.created_at) then raise exception 'INTAKE_LATEST_QUOTE_REQUIRED' using errcode='22023';end if;
  v:=app_private.tuktuk_company_accept_verified_quote(p_company,m.order_id,m.plan_id,b.proof_id,b.quote_id,p_key);
 else
  if not exists(select 1 from app_private.tuktuk_company_quote_revisions_v2 where id=p_target and order_id=m.order_id and company_id=p_company) then raise exception 'INTAKE_REVISION_FORBIDDEN' using errcode='42501';end if;
  v:=app_private.tuktuk_company_accept_revision_v2(p_company,p_target,p_key);
 end if;
 return jsonb_build_object('accepted',v->>'accepted_at' is not null,'quote_id',v->'quote_id','revision_id',v->'revision_id','cup_cents',coalesce(v->'gross_cup_cents',v->'cup_cents'));
end $$;
create function public.tuktuk_company_portal_quote_action_v5(p_company uuid,p_intake uuid,p_action text,p_target uuid,p_key uuid)
returns jsonb language sql security invoker set search_path='' as $$select app_private.tuktuk_company_portal_quote_action_v5($1,$2,$3,$4,$5)$$;
revoke all on function app_private.tuktuk_company_portal_progress_v5(uuid,integer),public.tuktuk_company_portal_progress_v5(uuid,integer),app_private.tuktuk_company_portal_quote_action_v5(uuid,uuid,text,uuid,uuid),public.tuktuk_company_portal_quote_action_v5(uuid,uuid,text,uuid,uuid) from public,anon,authenticated,service_role;

create function public.admin_tuktuk_company_osm_reviews_v5(p_project uuid,p_intake uuid,p_draft uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not app_private.tuktuk_company_manager(p_project) or not exists(select 1 from app_private.tuktuk_company_intakes_v3 i join app_private.tuktuk_company_intake_route_drafts_v4 d on d.intake_id=i.id where i.project_id=p_project and i.id=p_intake and d.id=p_draft) then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 return (select coalesce(jsonb_agg(jsonb_build_object('id',x.id,'parcel_key',x.parcel_key,'lat',x.lat,'lon',x.lon,'note',x.note) order by x.parcel_key),'[]'::jsonb) from (select distinct on(parcel_key) id,parcel_key,lat,lon,note from app_private.tuktuk_company_osm_point_reviews_v4 where draft_id=p_draft order by parcel_key,revision desc)x);
end $$;
create function public.admin_tuktuk_company_dispatch_routes_v5(p_project uuid,p_order uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare base jsonb;
begin
 base:=app_private.tuktuk_company_admin_real_inbox_routes(p_project,p_order);
 return base||jsonb_build_object('routes',(select coalesce(jsonb_agg(r||jsonb_build_object('selected_driver_name',p.display_name,'offer_id',o.id,'offer_status',case
 when x.id is not null and exists(select 1 from app_private.tuktuk_company_direct_events_v3 e where e.execution_id=x.id and e.event='completed') then 'completed'
 when x.id is not null and exists(select 1 from app_private.tuktuk_company_direct_events_v3 e where e.execution_id=x.id and e.event='started') then 'in_service'
 when x.id is not null then 'assigned'
 when e.event is not null then e.event
 when o.id is null then null
 when o.expires_at<=clock_timestamp() then 'expired'
 else 'pending' end) order by a.n),'[]'::jsonb)
 from jsonb_array_elements(base->'routes') with ordinality a(r,n)
 left join public.profiles p on p.id=(r->>'selected_driver_id')::uuid
 left join app_private.tuktuk_company_private_offers_v2 o on o.approval_id=(r->>'approval_id')::uuid and o.project_id=p_project
 left join app_private.tuktuk_company_private_offer_events_v2 e on e.offer_id=o.id
 left join app_private.tuktuk_company_execution_links x on x.private_offer_id=o.id));
end $$;
revoke all on function public.admin_tuktuk_company_osm_reviews_v5(uuid,uuid,uuid),public.admin_tuktuk_company_dispatch_routes_v5(uuid,uuid) from public,anon,authenticated,service_role;


create function public.tuktuk_company_portal_receipts_v5(p_company uuid,p_intake uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare m app_private.tuktuk_company_intake_v4_materializations%rowtype; a uuid:=app_private.tuktuk_company_actor(); ctx jsonb;
begin
 ctx:=app_private.tuktuk_company_access_pilot_context(p_company);
 if a is null or ctx is null or not exists(select 1 from app_private.tuktuk_company_intake_policy_v3 where company_id=p_company and enabled) then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 select m1.* into m from app_private.tuktuk_company_intake_v4_materializations m1 join app_private.tuktuk_company_intakes_v3 i on i.id=m1.intake_id and i.company_id=p_company and i.project_id=(ctx->>'project_id')::uuid where m1.intake_id=p_intake and m1.actor=a;
 if not found then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 return app_private.tuktuk_company_list_delivery_receipts(p_company,m.order_id);
end $$;
create function public.service_tuktuk_company_receipt_asset_v5(p_actor uuid,p_receipt uuid,p_kind text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not exists(select 1 from app_private.tuktuk_company_delivery_receipts r
 join app_private.tuktuk_company_execution_links x on x.id=r.execution_id
 join app_private.tuktuk_company_intake_v4_materializations m on m.order_id=x.order_id and m.actor=p_actor
 join app_private.tuktuk_company_access_pilots p on p.company_id=x.company_id and p.enabled
 join app_private.tuktuk_company_intake_policy_v3 i on i.company_id=x.company_id and i.enabled where r.id=p_receipt) then raise exception 'DELIVERY_FORBIDDEN' using errcode='42501';end if;
 return public.service_tuktuk_company_receipt_asset(p_actor,p_receipt,p_kind);
end $$;
revoke all on function public.tuktuk_company_portal_receipts_v5(uuid,uuid),public.service_tuktuk_company_receipt_asset_v5(uuid,uuid,text) from public,anon,authenticated,service_role;

commit;
