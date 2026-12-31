-- SOURCE ONLY: neutral tenant discovery, no automatic grant, activation or seed.
-- Requires the existing access-pilot migration; reuses its exact scope/claim.
begin;
create function app_private.tuktuk_company_access_pilot_companies_v2()
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=app_private.tuktuk_company_actor(); result jsonb;
begin
 if actor is null then return '[]'::jsonb;end if;
 select coalesce(jsonb_agg(x.context order by x.context->>'name',x.context->>'id'),'[]'::jsonb) into result
 from (
  select app_private.tuktuk_company_access_pilot_context(a.company_id) as context
  from app_private.tuktuk_company_access_pilots a
  where a.manager_user_id=actor and a.enabled
 ) x where x.context is not null;
 -- Fail closed rather than silently truncate a customer's membership set.
 if jsonb_array_length(result)>100 then raise exception 'PILOT_ACCESS_LIMIT' using errcode='22023';end if;
 return result;
end $$;
create function public.tuktuk_company_access_pilot_companies_v2()
returns jsonb language sql stable security invoker set search_path='' as $$
 select app_private.tuktuk_company_access_pilot_companies_v2()
$$;

-- A neutral invitation link contains only the one-time token. Resolve its
-- company server-side, but delegate all eligibility, locks, audit and replay
-- protection to the previously tested claim. No membership can be minted
-- by installation, or by a different actor/disabled pilot.
create function app_private.tuktuk_company_access_pilot_claim_v2(p_invitation uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare actor uuid:=app_private.tuktuk_company_actor(); company uuid;
begin
 if actor is null or p_invitation is null then raise exception 'PILOT_ACCESS_FORBIDDEN' using errcode='42501';end if;
 select i.company_id into company
 from app_private.tuktuk_company_invitations i
 join app_private.tuktuk_company_access_pilots a on a.company_id=i.company_id
 where i.id=p_invitation and a.manager_user_id=actor and a.enabled;
 if company is null then raise exception 'PILOT_ACCESS_FORBIDDEN' using errcode='42501';end if;
 return app_private.tuktuk_company_access_pilot_claim(company,p_invitation);
end $$;
create function public.tuktuk_company_access_pilot_claim_v2(p_invitation uuid)
returns uuid language sql security invoker set search_path='' as $$
 select app_private.tuktuk_company_access_pilot_claim_v2($1)
$$;
revoke all on function app_private.tuktuk_company_access_pilot_companies_v2(),public.tuktuk_company_access_pilot_companies_v2(),
 app_private.tuktuk_company_access_pilot_claim_v2(uuid),public.tuktuk_company_access_pilot_claim_v2(uuid)
 from public,anon,authenticated,service_role;
commit;
