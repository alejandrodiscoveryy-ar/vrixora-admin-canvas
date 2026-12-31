\set ON_ERROR_STOP on
\ir ../migrations/20261230134924_tuktuk_company_owner_driver_preview_read_only_v1.sql
\ir ../migrations/20261231011231_tuktuk_company_owner_preview_stops_private_v1.sql
begin;
do $$begin
 if has_function_privilege('anon','public.driver_tuktuk_company_owner_preview_ready_v1()','execute')
 or has_function_privilege('service_role','public.driver_tuktuk_company_owner_preview_ready_v1()','execute')
 or not has_function_privilege('authenticated','public.driver_tuktuk_company_owner_preview_ready_v1()','execute')
 or has_function_privilege('authenticated','public.driver_list_tuktuk_company_private_offers_v2(integer)','execute')
 then raise exception 'unexpected preview grants';end if;
end $$;
do $$declare r text;begin
 if not (select relrowsecurity from pg_class where oid='app_private.tuktuk_company_owner_preview_stops_v1'::regclass) then raise exception 'RLS missing';end if;
 foreach r in array array['anon','authenticated','service_role'] loop
  if has_table_privilege(r,'app_private.tuktuk_company_owner_preview_stops_v1','SELECT,INSERT,UPDATE,DELETE') then raise exception 'direct access permitted';end if;
 end loop;
 if has_function_privilege('anon','public.driver_tuktuk_company_owner_preview_stop_v1(integer)','EXECUTE') or has_function_privilege('service_role','public.driver_tuktuk_company_owner_preview_stop_v1(integer)','EXECUTE') then raise exception 'unexpected API grant';end if;
end $$;
insert into app_private.tuktuk_company_owner_preview_stops_v1(project_id,owner_user_id,ordinal,recipient,phone,alternate,address,note,products,expires_at) values
 ('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000801',13,'Synthetic A','+5350000000','+5370000000','Synthetic address','Synthetic note',array['1 × Synthetic item'],now()+interval '1 day'),
 ('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000801',14,'Expired','+5350000000',null,'Synthetic address',null,array[]::text[],now()-interval '1 day'),
 ('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000201',15,'Other actor','+5350000000',null,'Synthetic address',null,array[]::text[],now()+interval '1 day');
-- Existing synthetic driver with real paid balance and verified membership.
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000801',true);
do $$begin if public.driver_tuktuk_company_owner_preview_ready_v1() then raise exception 'paid driver without owner role admitted';end if;
 begin perform public.driver_tuktuk_company_owner_preview_stop_v1(13);raise exception 'non-owner saw data';exception when insufficient_privilege then null;end;end $$;
insert into public.project_members(project_id,user_id,role) values('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000801','owner');
set local role authenticated;
do $$begin if not public.driver_tuktuk_company_owner_preview_ready_v1() then raise exception 'eligible owner denied';end if;
 if public.driver_tuktuk_company_owner_preview_stop_v1(13)->>'recipient' is distinct from 'Synthetic A' or public.driver_tuktuk_company_owner_preview_stop_v1(13)->>'alternate' is distinct from '+5370000000' then raise exception 'exact stop unavailable';end if;
 if public.driver_tuktuk_company_owner_preview_stop_v1(14) is not null or public.driver_tuktuk_company_owner_preview_stop_v1(15) is not null then raise exception 'expiry or actor isolation';end if;
 begin perform public.driver_tuktuk_company_owner_preview_stop_v1(16);raise exception 'invalid ordinal';exception when invalid_parameter_value then null;end;
 end $$;
reset role;
update app_private.marketplace_driver_promo_profiles set revoked_at=now() where project_id='00000000-0000-0000-0000-000000000100' and driver_user_id='00000000-0000-0000-0000-000000000801';
do $$begin if public.driver_tuktuk_company_owner_preview_ready_v1() then raise exception 'verification revoked but preview admitted';end if;
 begin perform public.driver_tuktuk_company_owner_preview_stop_v1(13);raise exception 'revoked actor saw data';exception when insufficient_privilege then null;end;end $$;
update app_private.marketplace_driver_promo_profiles set revoked_at=null where project_id='00000000-0000-0000-0000-000000000100' and driver_user_id='00000000-0000-0000-0000-000000000801';
insert into app_private.fixture_company_real_holds values('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000801',1000);
do $$begin if public.driver_tuktuk_company_owner_preview_ready_v1() then raise exception 'held balance admitted';end if;end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',true);
do $$begin if public.driver_tuktuk_company_owner_preview_ready_v1() then raise exception 'non-driver owner admitted';end if;end $$;
rollback;
\echo PASS: verified paid owner only; anonymous/service roles and ordinary paid drivers denied. No real dispatch granted.
