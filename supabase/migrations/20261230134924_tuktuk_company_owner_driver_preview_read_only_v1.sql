-- Owner-only read-only gate for the private Conductor WebApp preview.
-- It does not enable, issue, accept or start any actual company order.
begin;
create function public.driver_tuktuk_company_owner_preview_ready_v1()
returns boolean language sql stable security definer set search_path='' as $$
 select exists(
  select 1 from public.projects p join public.project_members m on m.project_id=p.id
  where p.slug='tuktuk-control' and m.role='owner'
   and m.user_id=app_private.tuktuk_company_actor()
   and app_private.tuktuk_company_paid_active_v2(p.id,m.user_id)
   and coalesce(app_private.marketplace_driver_identity_verified_v1(p.id,m.user_id),false)
   and coalesce(app_private.wallet_debt(p.id,m.user_id),1)=0
   and exists(select 1 from app_private.marketplace_driver_promo_profiles i where i.project_id=p.id and i.driver_user_id=m.user_id and i.revoked_at is null)
 );
$$;
revoke all on function public.driver_tuktuk_company_owner_preview_ready_v1() from public,anon,authenticated,service_role;
grant execute on function public.driver_tuktuk_company_owner_preview_ready_v1() to authenticated;
commit;
