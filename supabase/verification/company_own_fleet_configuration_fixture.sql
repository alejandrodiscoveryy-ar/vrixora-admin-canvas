\set ON_ERROR_STOP on
\ir company_own_fleet_install_lots_fixture.sql
\ir ../../docs/security/tuktuk-company-own-fleet-configuration-v1-candidate.sql
do $$begin
 if has_table_privilege('authenticated','app_private.tuktuk_own_fleet_configuration_events_v1','select,insert,update,delete') or has_function_privilege('anon','public.tuktuk_fleet_config_read_v1(uuid,uuid)','execute') or has_function_privilege('authenticated','public.tuktuk_fleet_config_change_v1(uuid,uuid,uuid,text,uuid,integer,text,text,text,uuid,boolean)','execute') then raise exception 'configuration ACL';end if;
end $$;
-- Exact candidate release is exercised only in this disposable fixture.
\ir ../../docs/security/tuktuk-company-own-fleet-configuration-owner-release-candidate.sql
do $$declare n int;begin
 select count(*) into n from pg_proc f join pg_namespace ns on ns.oid=f.pronamespace where ns.nspname in ('public','app_private') and (f.proname like 'tuktuk_fleet_%' or f.proname like 'tuktuk_own_fleet_%' or f.proname like 'tuktuk_logistics_%' or f.proname like 'service_tuktuk_fleet_%') and has_function_privilege('authenticated',f.oid,'execute');
 if n<>14 then raise exception 'owner release grants %',n;end if;
 if exists(select 1 from pg_proc f join pg_namespace ns on ns.oid=f.pronamespace where ns.nspname in ('public','app_private') and (f.proname like 'tuktuk_fleet_%' or f.proname like 'tuktuk_own_fleet_%' or f.proname like 'tuktuk_logistics_%' or f.proname like 'service_tuktuk_fleet_%') and (has_function_privilege('anon',f.oid,'execute') or has_function_privilege('service_role',f.oid,'execute'))) then raise exception 'owner release role widen';end if;
 if has_table_privilege('authenticated','app_private.tuktuk_own_fleet_configuration_events_v1','select,insert,update,delete') then raise exception 'owner release audit table grant';end if;
end $$;
insert into auth.users(id,email,email_confirmed_at) values(public.fixture_id(998),'manager-a@example.test',now()),(public.fixture_id(997),'driver-a@example.test',now()),(public.fixture_id(996),'other@example.test',now()),(public.fixture_id(995),'not-owner@example.test',now());
insert into auth.identities values(public.fixture_id(998),'google'),(public.fixture_id(997),'google'),(public.fixture_id(996),'password'),(public.fixture_id(995),'google');
insert into public.project_members values(public.fixture_id(100),public.fixture_id(995),'admin');
create or replace function app_private.has_project_permission(uuid,text) returns boolean language sql stable as $$select exists(select 1 from public.project_members where project_id=$1 and user_id=auth.uid() and role in ('owner','admin'))$$;
set role authenticated;
select set_config('fixture.actor',public.fixture_id(999)::text,false);
do $$declare p uuid:=public.fixture_id(100);c uuid:=public.fixture_id(200);c2 uuid:=public.fixture_id(201);o uuid;v uuid;k uuid:=gen_random_uuid();x jsonb;r jsonb;begin
 x:=public.tuktuk_fleet_config_read_v1(p,c);if x->'org_id'<>'null'::jsonb then raise exception 'unprepared exposed';end if;
 o:=public.tuktuk_fleet_prepare_org_v1(p,c,null,gen_random_uuid());perform set_config('fixture.config_org',o::text,false);
 if public.tuktuk_fleet_config_read_v1(p,c2)->'org_id'<>'null'::jsonb then raise exception 'tenant linked automatically';end if;
 perform public.tuktuk_fleet_prepare_staff_v1(p,o,'manager-a@example.test','manager');perform public.tuktuk_fleet_prepare_staff_v1(p,o,'driver-a@example.test','driver');
 begin perform public.tuktuk_fleet_prepare_staff_v1(p,o,'other@example.test','driver');raise exception 'non google accepted';exception when invalid_parameter_value then null;end;
 v:=public.tuktuk_fleet_prepare_vehicle_v1(p,o,'SYNTHETIC','triciclo',null,null,null,null);perform set_config('fixture.config_vehicle',v::text,false);
 begin perform public.tuktuk_fleet_config_change_v1(p,c,o,'entitlement',o,0,'disabled','enabled','fixture enabled',gen_random_uuid(),true);raise exception 'entitlement without manager';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_fleet_config_change_v1(p,c2,o,'staff',public.fixture_id(998),0,'prepared','active','fixture foreign',gen_random_uuid(),true);raise exception 'wrong tenant';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_fleet_config_change_v1(p,c,o,'staff',public.fixture_id(998),0,'prepared','active','no approval',gen_random_uuid(),false);raise exception 'confirmation bypass';exception when insufficient_privilege then null;end;
 r:=public.tuktuk_fleet_config_change_v1(p,c,o,'staff',public.fixture_id(998),0,'prepared','active','fixture confirmed',k,true);
 if r->>'revision'<>'1' or r is distinct from public.tuktuk_fleet_config_change_v1(p,c,o,'staff',public.fixture_id(998),0,'prepared','active','fixture confirmed',k,true) then raise exception 'idempotency';end if;
 begin perform public.tuktuk_fleet_config_change_v1(p,c,o,'staff',public.fixture_id(998),0,'prepared','active','altered request',k,true);raise exception 'changed retry accepted';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_fleet_config_change_v1(p,c,o,'staff',public.fixture_id(998),0,'prepared','active','stale request',gen_random_uuid(),true);raise exception 'stale version accepted';exception when serialization_failure then null;end;
 perform public.tuktuk_fleet_config_change_v1(p,c,o,'entitlement',o,0,'disabled','enabled','fixture confirmed',gen_random_uuid(),true);
 begin perform public.tuktuk_fleet_config_change_v1(p,c,o,'vehicle',v,0,'prepared','active','fixture unverified',gen_random_uuid(),true);raise exception 'physical not required';exception when invalid_parameter_value then null;end;
 perform public.tuktuk_fleet_prepare_physical_identity_v1(p,o,v,gen_random_uuid(),'TEST1234',null,true);
 perform public.tuktuk_fleet_config_change_v1(p,c,o,'vehicle',v,0,'prepared','active','fixture confirmed',gen_random_uuid(),true);
 perform public.tuktuk_fleet_config_change_v1(p,c,o,'staff',public.fixture_id(997),0,'prepared','active','fixture confirmed',gen_random_uuid(),true);
 x:=public.tuktuk_fleet_config_read_v1(p,c);if x->'entitlement'->>'state'<>'enabled' or jsonb_array_length(x->'audit')<>4 or x->'vehicles'->0->>'state'<>'active' then raise exception 'config readback';end if;
end $$;
select set_config('fixture.actor',public.fixture_id(998)::text,false);
do $$declare p uuid:=public.fixture_id(100);o uuid:=current_setting('fixture.config_org')::uuid;c uuid:=public.fixture_id(200);begin
 begin perform public.tuktuk_fleet_config_read_v1(p,c);raise exception 'manager owner data leak';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_fleet_config_change_v1(p,c,o,'entitlement',o,1,'enabled','disabled','manager bypass',gen_random_uuid(),true);raise exception 'manager mutation';exception when insufficient_privilege then null;end;
end $$;
select set_config('fixture.actor',public.fixture_id(995)::text,false);
do $$declare p uuid:=public.fixture_id(100);o uuid:=current_setting('fixture.config_org')::uuid;c uuid:=public.fixture_id(200);v uuid:=current_setting('fixture.config_vehicle')::uuid;begin
 begin perform public.tuktuk_fleet_config_read_v1(p,c);raise exception 'nonowner admin read';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_fleet_config_change_v1(p,c,o,'vehicle',v,1,'active','retired','nonowner bypass',gen_random_uuid(),true);raise exception 'nonowner admin mutation';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_fleet_prepare_org_v1(p,public.fixture_id(201),null,gen_random_uuid());raise exception 'nonowner prepare org';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_fleet_prepare_staff_v1(p,o,'other@example.test','driver');raise exception 'nonowner prepare staff';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_fleet_prepare_vehicle_v1(p,o,'FOREIGN','triciclo',null,null,null,null);raise exception 'nonowner prepare vehicle';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_fleet_physical_lookup_v1(p,o,v,'TEST1234');raise exception 'nonowner lookup';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_fleet_prepare_physical_identity_v1(p,o,v,gen_random_uuid(),'UNKNOWN',null,true);raise exception 'nonowner physical prepare';exception when insufficient_privilege then null;end;
end $$;
reset role;
set role anon;
do $$begin
 begin perform public.tuktuk_fleet_config_read_v1(public.fixture_id(100),public.fixture_id(200));raise exception 'anonymous execution';exception when insufficient_privilege then null;end;
end $$;
reset role;
set role authenticated;
select set_config('fixture.actor',public.fixture_id(999)::text,false);
do $$declare p uuid:=public.fixture_id(100);o uuid:=current_setting('fixture.config_org')::uuid;c uuid:=public.fixture_id(200);v uuid:=current_setting('fixture.config_vehicle')::uuid;begin
 perform public.tuktuk_fleet_config_change_v1(p,c,o,'staff',public.fixture_id(997),1,'active','revoked','fixture revoked',gen_random_uuid(),true);
 perform public.tuktuk_fleet_config_change_v1(p,c,o,'vehicle',v,1,'active','retired','fixture retired',gen_random_uuid(),true);
 perform public.tuktuk_fleet_config_change_v1(p,c,o,'entitlement',o,1,'enabled','disabled','fixture disabled',gen_random_uuid(),true);
 begin perform public.tuktuk_fleet_config_change_v1(p,c,o,'staff',public.fixture_id(997),2,'revoked','active','fixture revive',gen_random_uuid(),true);raise exception 'revoked revived';exception when invalid_parameter_value then null;end;
end $$;
reset role;
do $$begin
 if (select count(*) from app_private.tuktuk_own_fleet_configuration_events_v1)<>7 or exists(select 1 from app_private.tuktuk_own_fleet_execution_policy_v1) or exists(select 1 from app_private.tuktuk_own_fleet_tracking_latest_v2) then raise exception 'execution activated or audit wrong';end if;
 begin update app_private.tuktuk_own_fleet_configuration_events_v1 set reason='tampered';raise exception 'audit mutable';exception when sqlstate '55000' then null;end;
end $$;
\echo PASS owner-only exact-company setup/transition CAS, identity/physical checks, audit, revoke, no execution or GPS activation.
