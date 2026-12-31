-- Private historical exercise only. No real dispatch, jobs, financial state,
-- notifications, tenant membership or proof mutations. Never commit customer rows.
begin;
create table app_private.tuktuk_company_owner_preview_stops_v1(
 project_id uuid not null references public.projects(id),
 owner_user_id uuid not null references auth.users(id),
 ordinal integer not null check(ordinal between 1 and 15),
 recipient text not null check(length(btrim(recipient)) between 1 and 120),
 phone text not null check(phone ~ '^\+53[0-9]{8}$'),
 alternate text check(alternate ~ '^\+53[0-9]{8}$'),
 address text not null check(length(btrim(address)) between 1 and 400),
 note text check(length(btrim(note)) between 1 and 400),
 products text[] not null check(cardinality(products)<=100 and array_position(products,null) is null),
 expires_at timestamptz not null,
 primary key(project_id,owner_user_id,ordinal)
);
alter table app_private.tuktuk_company_owner_preview_stops_v1 enable row level security;
revoke all on app_private.tuktuk_company_owner_preview_stops_v1 from public,anon,authenticated,service_role;
create function app_private.tuktuk_company_owner_preview_stop_v1(p_ordinal integer)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=app_private.tuktuk_company_actor(); result jsonb;
begin
 if actor is null or not public.driver_tuktuk_company_owner_preview_ready_v1() then raise exception 'PREVIEW_FORBIDDEN' using errcode='42501';end if;
 if p_ordinal is null or p_ordinal not between 1 and 15 then raise exception 'PREVIEW_STOP_INVALID' using errcode='22023';end if;
 select jsonb_build_object('ordinal',s.ordinal,'recipient',s.recipient,'phone',s.phone,'alternate',s.alternate,
 'address',s.address,'note',s.note,'products',to_jsonb(s.products)) into result
 from app_private.tuktuk_company_owner_preview_stops_v1 s
 join public.projects p on p.id=s.project_id and p.slug='tuktuk-control'
 join public.project_members m on m.project_id=s.project_id and m.user_id=s.owner_user_id and m.role='owner'
 where s.owner_user_id=actor and s.ordinal=p_ordinal and s.expires_at>now()
 and app_private.tuktuk_company_paid_active_v2(s.project_id,actor)
 and coalesce(app_private.marketplace_driver_identity_verified_v1(s.project_id,actor),false)
 and coalesce(app_private.wallet_debt(s.project_id,actor),1)=0
 and exists(select 1 from app_private.marketplace_driver_promo_profiles i where i.project_id=s.project_id and i.driver_user_id=actor and i.revoked_at is null);
 return result;
end $$;
create function public.driver_tuktuk_company_owner_preview_stop_v1(p_ordinal integer)
returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_owner_preview_stop_v1(p_ordinal)$$;
revoke all on function app_private.tuktuk_company_owner_preview_stop_v1(integer),public.driver_tuktuk_company_owner_preview_stop_v1(integer) from public,anon,authenticated,service_role;
grant execute on function app_private.tuktuk_company_owner_preview_stop_v1(integer),public.driver_tuktuk_company_owner_preview_stop_v1(integer) to authenticated;
commit;
