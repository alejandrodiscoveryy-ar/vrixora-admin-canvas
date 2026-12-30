\set ON_ERROR_STOP on
\ir ../migrations/20261230134924_tuktuk_company_owner_driver_preview_read_only_v1.sql
begin;
do $$begin
 if has_function_privilege('anon','public.driver_tuktuk_company_owner_preview_ready_v1()','execute')
 or has_function_privilege('service_role','public.driver_tuktuk_company_owner_preview_ready_v1()','execute')
 or not has_function_privilege('authenticated','public.driver_tuktuk_company_owner_preview_ready_v1()','execute')
 or has_function_privilege('authenticated','public.driver_list_tuktuk_company_private_offers_v2(integer)','execute')
 then raise exception 'unexpected preview grants';end if;
end $$;
-- Existing synthetic driver with real paid balance and verified membership.
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000801',true);
do $$begin if public.driver_tuktuk_company_owner_preview_ready_v1() then raise exception 'paid driver without owner role admitted';end if;end $$;
insert into public.project_members(project_id,user_id,role) values('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000801','owner');
set local role authenticated;
do $$begin if not public.driver_tuktuk_company_owner_preview_ready_v1() then raise exception 'eligible owner denied';end if;end $$;
reset role;
update app_private.marketplace_driver_promo_profiles set revoked_at=now() where project_id='00000000-0000-0000-0000-000000000100' and driver_user_id='00000000-0000-0000-0000-000000000801';
do $$begin if public.driver_tuktuk_company_owner_preview_ready_v1() then raise exception 'verification revoked but preview admitted';end if;end $$;
update app_private.marketplace_driver_promo_profiles set revoked_at=null where project_id='00000000-0000-0000-0000-000000000100' and driver_user_id='00000000-0000-0000-0000-000000000801';
insert into app_private.fixture_company_real_holds values('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000801',1000);
do $$begin if public.driver_tuktuk_company_owner_preview_ready_v1() then raise exception 'held balance admitted';end if;end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',true);
do $$begin if public.driver_tuktuk_company_owner_preview_ready_v1() then raise exception 'non-driver owner admitted';end if;end $$;
rollback;
\echo PASS: verified paid owner only; anonymous/service roles and ordinary paid drivers denied. No real dispatch granted.
