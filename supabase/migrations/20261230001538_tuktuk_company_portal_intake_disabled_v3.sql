-- Candidate company portal intake, extends exact already-deployed 20261230000556.
-- No production access grants. Separate per-company intake and access flags must both be enabled later.
begin;
create function app_private.tuktuk_company_portal_intake_list_v3(p_company uuid,p_limit integer default 25)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare ctx jsonb;
begin
 ctx:=app_private.tuktuk_company_access_pilot_context(p_company);
 if ctx is null or not exists(select 1 from app_private.tuktuk_company_intake_policy_v3 where company_id=p_company and enabled) then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 if p_limit is null or p_limit not between 1 and 50 then raise exception 'INTAKE_LIMIT' using errcode='22023';end if;
 return (select coalesce(jsonb_agg(jsonb_build_object('id',i.id,'company_id',i.company_id,'created_at',i.created_at,'deliveries',stats.n,'state',case when r.intake_id is null then 'pending_load_review' else 'measurements_reviewed' end) order by i.created_at desc,i.id desc),'[]'::jsonb)
 from (select * from app_private.tuktuk_company_intakes_v3 where company_id=p_company and project_id=(ctx->>'project_id')::uuid order by created_at desc,id desc limit p_limit) i
 cross join lateral(select count(*) n from app_private.tuktuk_company_intake_parcels_v3 where intake_id=i.id)stats
 left join app_private.tuktuk_company_intake_reviews_v3 r on r.intake_id=i.id);
end $$;
create function app_private.tuktuk_company_portal_intake_submit_v3(p_company uuid,p_key uuid,p_deliveries jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare i uuid;ctx jsonb;
begin
 perform 1 from public.tuktuk_company_accounts where id=p_company and active for update;
 if not found then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 perform 1 from app_private.tuktuk_company_access_pilots where company_id=p_company and enabled for share;
 if not found then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 perform 1 from app_private.tuktuk_company_intake_policy_v3 where company_id=p_company and enabled for share;
 if not found then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 ctx:=app_private.tuktuk_company_access_pilot_context(p_company);
 if ctx is null then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 i:=app_private.tuktuk_company_submit_intake_v3(p_company,p_key,p_deliveries);
 return (select jsonb_build_object('id',t.id,'company_id',t.company_id,'created_at',t.created_at,'deliveries',(select count(*) from app_private.tuktuk_company_intake_parcels_v3 where intake_id=i),'state',case when exists(select 1 from app_private.tuktuk_company_intake_reviews_v3 where intake_id=i) then 'measurements_reviewed' else 'pending_load_review' end) from app_private.tuktuk_company_intakes_v3 t where t.id=i and t.company_id=p_company);
end $$;
create function public.tuktuk_company_portal_intake_list_v3(p_company uuid,p_limit integer default 25)
returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_portal_intake_list_v3($1,$2)$$;
create function public.tuktuk_company_portal_intake_submit_v3(p_company uuid,p_key uuid,p_deliveries jsonb)
returns jsonb language sql security invoker set search_path='' as $$select app_private.tuktuk_company_portal_intake_submit_v3($1,$2,$3)$$;
revoke all on function app_private.tuktuk_company_portal_intake_list_v3(uuid,integer),app_private.tuktuk_company_portal_intake_submit_v3(uuid,uuid,jsonb),public.tuktuk_company_portal_intake_list_v3(uuid,integer),public.tuktuk_company_portal_intake_submit_v3(uuid,uuid,jsonb) from public,anon,authenticated,service_role;
commit;
