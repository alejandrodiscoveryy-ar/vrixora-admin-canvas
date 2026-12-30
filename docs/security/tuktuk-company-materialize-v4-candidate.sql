-- Latest real admin route draft to exact company-owned order and route plan.
-- No provider call, quote, driver assignment, job or charge. No caller grant.
begin;
create table app_private.tuktuk_company_intake_v4_materializations(
 intake_id uuid primary key references app_private.tuktuk_company_intakes_v3(id),
 draft_id uuid not null unique references app_private.tuktuk_company_intake_route_drafts_v4(id),
 order_id uuid not null unique references public.tuktuk_company_orders(id),
 plan_id uuid not null unique references public.tuktuk_company_route_plans(id),
 actor uuid not null,request_key uuid not null,created_at timestamptz not null default clock_timestamp(),unique(actor,request_key)
);
alter table app_private.tuktuk_company_intake_v4_materializations enable row level security;
revoke all on app_private.tuktuk_company_intake_v4_materializations from public,anon,authenticated,service_role;
create trigger company_intake_v4_materialization_immutable before update or delete on app_private.tuktuk_company_intake_v4_materializations for each row execute function app_private.tuktuk_company_intake_immutable_v3();
create function app_private.tuktuk_company_prevent_materialized_draft_revision_v4() returns trigger language plpgsql security definer set search_path='' as $$
begin if exists(select 1 from app_private.tuktuk_company_intake_v4_materializations where intake_id=new.intake_id) then raise exception 'COMPANY_DRAFT_ALREADY_MATERIALIZED' using errcode='22023';end if;return new;end $$;
create trigger company_no_materialized_draft_revision_v4 before insert on app_private.tuktuk_company_intake_route_drafts_v4 for each row execute function app_private.tuktuk_company_prevent_materialized_draft_revision_v4();
create function app_private.tuktuk_company_materialize_latest_draft_v4(p_company uuid,p_intake uuid,p_draft uuid,p_key uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare i app_private.tuktuk_company_intakes_v3%rowtype;d app_private.tuktuk_company_intake_route_drafts_v4%rowtype;
 old app_private.tuktuk_company_intake_v4_materializations%rowtype;v_actor uuid:=app_private.tuktuk_company_actor();ctx jsonb;
 parcels jsonb;measurements jsonb;o uuid;rp uuid;
begin
 if v_actor is null or p_key is null then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 -- Same lock order as portal access; do not impersonate either actor.
 perform 1 from public.tuktuk_company_accounts where id=p_company and active for update;
 if not found then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 perform 1 from app_private.tuktuk_company_access_pilots where company_id=p_company and enabled for share;
 if not found then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 perform 1 from app_private.tuktuk_company_intake_policy_v3 where company_id=p_company and enabled for share;
 if not found then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 ctx:=app_private.tuktuk_company_access_pilot_context(p_company);
 if ctx is null then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 select * into i from app_private.tuktuk_company_intakes_v3 where id=p_intake and company_id=p_company and actor=v_actor and project_id=(ctx->>'project_id')::uuid for update;
 if not found then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 select * into old from app_private.tuktuk_company_intake_v4_materializations where intake_id=i.id;
 if found then if old.actor<>v_actor or old.request_key<>p_key or old.draft_id<>p_draft then raise exception 'INTAKE_MATERIALIZATION_CONFLICT' using errcode='22023';end if;return jsonb_build_object('order_id',old.order_id,'plan_id',old.plan_id);end if;
 select * into d from app_private.tuktuk_company_intake_route_drafts_v4 where intake_id=i.id order by revision desc limit 1;
 if not found or d.id<>p_draft or d.depart_at<=clock_timestamp()+interval '2 minutes' then raise exception 'INTAKE_LATEST_DRAFT_REQUIRED' using errcode='22023';end if;
 select jsonb_agg(jsonb_build_object('parcel_key',p.parcel_key,'recipient_name',p.recipient_name,'address',p.address,'phone',p.phone,'alternate_phone',p.alternate_phone,'reference',p.reference) order by p.parcel_key) into parcels from app_private.tuktuk_company_intake_parcels_v3 p where p.intake_id=i.id;
 o:=app_private.tuktuk_company_create_order(i.company_id,gen_random_uuid(),parcels,d.routes);
 select jsonb_agg(jsonb_build_object('parcel_id',op.id,'weight_g',l.weight_g,'length_mm',l.length_mm,'width_mm',l.width_mm,'height_mm',l.height_mm,
 'window_start',case when p.window_from is null then d.depart_at else (((d.depart_at at time zone 'America/Havana')::date+p.window_from) at time zone 'America/Havana') end,
 'window_end',case when p.window_until is null then d.depart_at+interval '24 hours' else (((d.depart_at at time zone 'America/Havana')::date+p.window_until) at time zone 'America/Havana') end) order by p.parcel_key) into measurements
 from app_private.tuktuk_company_intake_parcels_v3 p join app_private.tuktuk_company_intake_loads_v3 l on l.intake_id=i.id and l.parcel_key=p.parcel_key join public.tuktuk_company_parcels op on op.order_id=o and op.parcel_key=p.parcel_key where p.intake_id=i.id;
 rp:=app_private.tuktuk_company_submit_route_plan(i.company_id,o,gen_random_uuid(),d.pickup_address,d.depart_at,measurements);
 insert into app_private.tuktuk_company_intake_v4_materializations values(i.id,d.id,o,rp,v_actor,p_key,clock_timestamp());
 return jsonb_build_object('order_id',o,'plan_id',rp);
end $$;
create function public.tuktuk_company_materialize_latest_draft_v4(p_company uuid,p_intake uuid,p_draft uuid,p_key uuid)
returns jsonb language sql security invoker set search_path='' as $$select app_private.tuktuk_company_materialize_latest_draft_v4($1,$2,$3,$4)$$;
-- Company own list holds only state and latest route draft identifier for explicit acceptance of prepared plan.
create function app_private.tuktuk_company_portal_intake_progress_v4(p_company uuid,p_limit integer default 25)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 return (select coalesce(jsonb_agg(x||jsonb_build_object('draft_id',d.id,'route_count',case when d.id is null then null else jsonb_array_length(d.routes) end,'state',case when m.intake_id is not null then 'plan_confirmed' when d.id is not null then 'route_draft_ready' else x->>'state' end) order by n),'[]'::jsonb)
 from jsonb_array_elements(app_private.tuktuk_company_portal_intake_list_v3(p_company,p_limit)) with ordinality a(x,n)
 left join lateral(select id,routes from app_private.tuktuk_company_intake_route_drafts_v4 where intake_id=(x->>'id')::uuid order by revision desc limit 1)d on true
 left join app_private.tuktuk_company_intake_v4_materializations m on m.intake_id=(x->>'id')::uuid);
end $$;
create function public.tuktuk_company_portal_intake_progress_v4(p_company uuid,p_limit integer default 25)
returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_portal_intake_progress_v4($1,$2)$$;
revoke all on function app_private.tuktuk_company_prevent_materialized_draft_revision_v4(),app_private.tuktuk_company_materialize_latest_draft_v4(uuid,uuid,uuid,uuid),public.tuktuk_company_materialize_latest_draft_v4(uuid,uuid,uuid,uuid),app_private.tuktuk_company_portal_intake_progress_v4(uuid,integer),public.tuktuk_company_portal_intake_progress_v4(uuid,integer) from public,anon,authenticated,service_role;
commit;
