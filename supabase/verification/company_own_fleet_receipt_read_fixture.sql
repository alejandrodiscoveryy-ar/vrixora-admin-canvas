\set ON_ERROR_STOP on
\ir company_own_fleet_receipt_fixture.sql
\ir ../../docs/security/tuktuk-company-own-fleet-receipt-read-candidate.sql
do $$declare r text;f record;begin
 for f in select p.oid from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname in ('app_private','public') and p.proname in ('tuktuk_own_fleet_media_reader_allowed_v1','tuktuk_own_fleet_media_read_current_v1','service_tuktuk_fleet_media_read_current_v1') loop
 foreach r in array array['anon','authenticated','service_role'] loop if has_function_privilege(r,f.oid,'EXECUTE') then raise exception 'read function grant';end if;end loop;end loop;
end $$;
grant execute on function public.service_tuktuk_fleet_media_read_current_v1(uuid,uuid,integer,text),app_private.tuktuk_own_fleet_media_read_current_v1(uuid,uuid,integer,text) to service_role;
set role service_role;
do $$declare e uuid:=current_setting('fixture.exec_day')::uuid;driver uuid:='00000000-0000-0000-0000-000000000206';manager uuid:='00000000-0000-0000-0000-000000000202';dispatcher uuid:='00000000-0000-0000-0000-000000000203';a jsonb;b jsonb;actor uuid;begin
 a:=public.service_tuktuk_fleet_media_read_current_v1(driver,e,13,'summary');
 if a->>'receiver_name'<>'Ficticio' or a?'path' or a?'sha256' or a->>'signature'<>'true' or a->>'photo'<>'true' then raise exception 'summary projection';end if;
 if public.service_tuktuk_fleet_media_read_current_v1(manager,e,13,'summary') is distinct from a or public.service_tuktuk_fleet_media_read_current_v1(dispatcher,e,13,'summary') is distinct from a then raise exception 'authorized own planner';end if;
 b:=public.service_tuktuk_fleet_media_read_current_v1(manager,e,13,'photo');
 if b->>'object_id'<>'00000000-0000-0000-0000-000000000922' or b->>'sha256'<>repeat('2',64) or b->>'byte_size'<>'456' then raise exception 'exact asset';end if;
 foreach actor in array array['00000000-0000-0000-0000-000000000204'::uuid,'00000000-0000-0000-0000-000000000205'::uuid,'00000000-0000-0000-0000-000000000201'::uuid] loop
  begin perform public.service_tuktuk_fleet_media_read_current_v1(actor,e,13,'photo');raise exception 'wrong actor';exception when insufficient_privilege then null;end;
 end loop;
 begin perform public.service_tuktuk_fleet_media_read_current_v1(manager,e,12,'photo');raise exception 'corrected proof appeared current';exception when insufficient_privilege then null;end;
 begin perform public.service_tuktuk_fleet_media_read_current_v1(manager,e,14,'summary');raise exception 'not performed proof';exception when insufficient_privilege then null;end;
end $$;
reset role;
begin;
update app_private.tuktuk_own_fleet_entitlements_v1 set enabled=false,enabled_at=null,enabled_by=null where org_id=current_setting('fixture.a')::uuid;
set local role service_role;
do $$begin
 begin perform public.service_tuktuk_fleet_media_read_current_v1('00000000-0000-0000-0000-000000000202',current_setting('fixture.exec_day')::uuid,13,'signature');raise exception 'disabled tenant';exception when insufficient_privilege then null;end;
end $$;
rollback;
set role authenticated;
do $$begin
 begin perform public.service_tuktuk_fleet_media_read_current_v1('00000000-0000-0000-0000-000000000206',current_setting('fixture.exec_day')::uuid,13,'photo');raise exception 'direct authenticated service read';exception when insufficient_privilege then null;end;
end $$;
reset role;
\echo PASS private read on closed day; exact own driver/planner, corrected and foreign proofs denied; disabled tenant denied.
