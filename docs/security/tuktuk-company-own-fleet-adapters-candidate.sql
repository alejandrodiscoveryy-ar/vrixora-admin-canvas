-- SOURCE-ONLY candidate. Requires own-fleet foundation and intake/draft candidates.
-- No production apply, no API role grants, no activation or seed. Explicit future
-- release must review exposed schemas and grant only this narrow invoker surface
-- and corresponding guarded private functions; private tables stay inaccessible.
begin;
create function app_private.tuktuk_own_fleet_contexts_v1(p_project uuid)
returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(c.context order by c.context->>'name', c.context->>'org_id'),'[]'::jsonb)
 from (
  select app_private.tuktuk_own_fleet_context_v1(p_project,s.org_id) as context
  from app_private.tuktuk_own_fleet_staff_v1 s
  where s.project_id=p_project and s.user_id=app_private.tuktuk_company_actor() and s.status='active'
  order by s.org_id limit 100
 )c where c.context is not null
$$;
create function app_private.tuktuk_own_fleet_admin_detail_v1(p_project uuid,p_org uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare result jsonb;begin
 if not app_private.tuktuk_own_fleet_admin_v1(p_project) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 select jsonb_build_object('org_id',o.id,'staff_prepared',(select count(*) from app_private.tuktuk_own_fleet_staff_v1 s where s.org_id=o.id and s.project_id=p_project and s.status='prepared'),
 'vehicles',coalesce((select jsonb_agg(to_jsonb(v) order by v.vehicle_code) from
 (select id,vehicle_code,category,status,max_weight_g,cargo_length_mm,cargo_width_mm,cargo_height_mm from app_private.tuktuk_own_fleet_vehicles_v1 where org_id=p_org and project_id=p_project order by vehicle_code limit 200)v),'[]'::jsonb))
 into result from app_private.tuktuk_logistics_orgs_v1 o where o.id=p_org and o.project_id=p_project;
 if result is null then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;return result;
end $$;
-- Exact confirmed existing Google email only. Never creates accounts or enables staff.
create function app_private.tuktuk_own_fleet_prepare_staff_email_v1(p_project uuid,p_org uuid,p_email text,p_role text)
returns uuid language plpgsql security definer set search_path='' as $$
declare identity uuid;identities integer;begin
 if not app_private.tuktuk_own_fleet_admin_v1(p_project) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 if p_email is null or length(btrim(p_email)) not between 3 and 254 or btrim(p_email) !~ '^[^[:space:]@]+@[^[:space:]@]+$' then raise exception 'OWN_FLEET_STAFF_IDENTITY_INVALID' using errcode='22023';end if;
 select count(*),min(u.id::text)::uuid into identities,identity from auth.users u
 where lower(u.email)=lower(btrim(p_email)) and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false)
 and coalesce(u.banned_until,'-infinity'::timestamptz)<=now()
 and exists(select 1 from auth.identities i where i.user_id=u.id and i.provider='google');
 if identities<>1 then raise exception 'OWN_FLEET_STAFF_IDENTITY_INVALID' using errcode='22023';end if;
 return app_private.tuktuk_own_fleet_prepare_staff_v1(p_project,p_org,identity,p_role);
end $$;
revoke all on function app_private.tuktuk_own_fleet_contexts_v1(uuid),
 app_private.tuktuk_own_fleet_admin_detail_v1(uuid,uuid),
 app_private.tuktuk_own_fleet_prepare_staff_email_v1(uuid,uuid,text,text) from public,anon,authenticated,service_role;
create function public.tuktuk_fleet_admin_orgs_v1(p_project uuid,p_limit integer) returns jsonb
language sql stable security invoker set search_path='' as $$ select app_private.tuktuk_own_fleet_admin_orgs_v1(p_project,p_limit) $$;
revoke all on function public.tuktuk_fleet_admin_orgs_v1(uuid,integer) from public,anon,authenticated,service_role;
create function public.tuktuk_fleet_admin_detail_v1(p_project uuid,p_org uuid) returns jsonb
language sql stable security invoker set search_path='' as $$ select app_private.tuktuk_own_fleet_admin_detail_v1(p_project,p_org) $$;
revoke all on function public.tuktuk_fleet_admin_detail_v1(uuid,uuid) from public,anon,authenticated,service_role;
create function public.tuktuk_fleet_prepare_org_v1(p_project uuid,p_transport_company uuid,p_own_name text,p_key uuid) returns uuid
language sql volatile security invoker set search_path='' as $$ select app_private.tuktuk_logistics_prepare_org_v1(p_project,p_transport_company,p_own_name,p_key) $$;
revoke all on function public.tuktuk_fleet_prepare_org_v1(uuid,uuid,text,uuid) from public,anon,authenticated,service_role;
create function public.tuktuk_fleet_prepare_staff_v1(p_project uuid,p_org uuid,p_email text,p_role text) returns uuid
language sql volatile security invoker set search_path='' as $$ select app_private.tuktuk_own_fleet_prepare_staff_email_v1(p_project,p_org,p_email,p_role) $$;
revoke all on function public.tuktuk_fleet_prepare_staff_v1(uuid,uuid,text,text) from public,anon,authenticated,service_role;
create function public.tuktuk_fleet_prepare_vehicle_v1(p_project uuid,p_org uuid,p_code text,p_category text,p_weight_g bigint,p_length_mm integer,p_width_mm integer,p_height_mm integer) returns uuid
language sql volatile security invoker set search_path='' as $$ select app_private.tuktuk_own_fleet_prepare_vehicle_v1(p_project,p_org,p_code,p_category,p_weight_g,p_length_mm,p_width_mm,p_height_mm) $$;
revoke all on function public.tuktuk_fleet_prepare_vehicle_v1(uuid,uuid,text,text,bigint,integer,integer,integer) from public,anon,authenticated,service_role;
create function public.tuktuk_fleet_contexts_v1(p_project uuid) returns jsonb
language sql stable security invoker set search_path='' as $$ select app_private.tuktuk_own_fleet_contexts_v1(p_project) $$;
revoke all on function public.tuktuk_fleet_contexts_v1(uuid) from public,anon,authenticated,service_role;
create function public.tuktuk_fleet_context_v1(p_project uuid,p_org uuid) returns jsonb
language sql stable security invoker set search_path='' as $$ select app_private.tuktuk_own_fleet_context_v1(p_project,p_org) $$;
revoke all on function public.tuktuk_fleet_context_v1(uuid,uuid) from public,anon,authenticated,service_role;
create function public.tuktuk_fleet_roster_v1(p_project uuid,p_org uuid,p_limit integer) returns jsonb
language sql stable security invoker set search_path='' as $$ select app_private.tuktuk_own_fleet_roster_v1(p_project,p_org,p_limit) $$;
revoke all on function public.tuktuk_fleet_roster_v1(uuid,uuid,integer) from public,anon,authenticated,service_role;
create function public.tuktuk_fleet_list_batches_v1(p_project uuid,p_org uuid,p_limit integer) returns jsonb
language sql stable security invoker set search_path='' as $$ select app_private.tuktuk_own_fleet_list_batches_v1(p_project,p_org,p_limit) $$;
revoke all on function public.tuktuk_fleet_list_batches_v1(uuid,uuid,integer) from public,anon,authenticated,service_role;
create function public.tuktuk_fleet_batch_details_v1(p_project uuid,p_org uuid,p_batch uuid) returns jsonb
language sql stable security invoker set search_path='' as $$ select app_private.tuktuk_own_fleet_batch_details_v1(p_project,p_org,p_batch) $$;
revoke all on function public.tuktuk_fleet_batch_details_v1(uuid,uuid,uuid) from public,anon,authenticated,service_role;
create function public.tuktuk_fleet_latest_draft_v1(p_project uuid,p_org uuid,p_batch uuid) returns jsonb
language sql stable security invoker set search_path='' as $$ select app_private.tuktuk_own_fleet_latest_draft_v1(p_project,p_org,p_batch) $$;
revoke all on function public.tuktuk_fleet_latest_draft_v1(uuid,uuid,uuid) from public,anon,authenticated,service_role;
create function public.tuktuk_fleet_submit_batch_v1(p_project uuid,p_org uuid,p_key uuid,p_deliveries jsonb) returns uuid
language sql volatile security invoker set search_path='' as $$ select app_private.tuktuk_own_fleet_submit_batch_v1(p_project,p_org,p_key,p_deliveries) $$;
revoke all on function public.tuktuk_fleet_submit_batch_v1(uuid,uuid,uuid,jsonb) from public,anon,authenticated,service_role;
create function public.tuktuk_fleet_save_draft_v1(p_project uuid,p_org uuid,p_batch uuid,p_expected uuid,p_key uuid,p_pickup text,p_depart_local timestamp without time zone,p_routes jsonb) returns uuid
language sql volatile security invoker set search_path='' as $$ select app_private.tuktuk_own_fleet_save_draft_v1(p_project,p_org,p_batch,p_expected,p_key,p_pickup,p_depart_local,p_routes) $$;
revoke all on function public.tuktuk_fleet_save_draft_v1(uuid,uuid,uuid,uuid,uuid,text,timestamp without time zone,jsonb) from public,anon,authenticated,service_role;
create function app_private.tuktuk_own_fleet_transport_choices_v1(p_project uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare r jsonb;begin
 if not app_private.tuktuk_own_fleet_admin_v1(p_project) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 select coalesce(jsonb_agg(to_jsonb(c) order by c.name,c.id),'[]'::jsonb) into r
 from (select a.id,a.name from public.tuktuk_company_accounts a
 where a.project_id=p_project and not exists(select 1 from app_private.tuktuk_logistics_orgs_v1 o where o.project_id=p_project and o.transport_company_id=a.id)
 order by a.name,a.id limit 200)c;return r;
end $$;
revoke all on function app_private.tuktuk_own_fleet_transport_choices_v1(uuid) from public,anon,authenticated,service_role;
create function public.tuktuk_fleet_transport_choices_v1(p_project uuid) returns jsonb
language sql stable security invoker set search_path='' as $$ select app_private.tuktuk_own_fleet_transport_choices_v1(p_project) $$;
revoke all on function public.tuktuk_fleet_transport_choices_v1(uuid) from public,anon,authenticated,service_role;
commit;
