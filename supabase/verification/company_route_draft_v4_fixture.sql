\set ON_ERROR_STOP on
\ir ../migrations/20261230002524_tuktuk_company_intake_route_draft_admin_v4.sql
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',false);
set role authenticated;
do $$begin
 begin perform public.admin_tuktuk_company_route_draft_v4('00000000-0000-0000-0000-000000000100',current_setting('intake.id')::uuid);raise exception 'company sees internal route drafts';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
select set_config('draft.depart',to_char((clock_timestamp()+interval '2 hours') at time zone 'America/Havana','YYYY-MM-DD"T"HH24:MI'),false);
do $$begin
 begin perform public.admin_tuktuk_company_save_route_draft_v4('00000000-0000-0000-0000-000000000100',current_setting('intake.id')::uuid,null,gen_random_uuid(),'Almacén de prueba',current_setting('draft.depart'),'[{"vehicle_type":"triciclo","parcel_keys":["A","A"]}]');raise exception 'duplicate parcel';exception when invalid_parameter_value then null;end;
end $$;
select public.admin_tuktuk_company_save_route_draft_v4('00000000-0000-0000-0000-000000000100',current_setting('intake.id')::uuid,null,'00000000-0000-0000-0000-000000000311','Almacén de prueba',current_setting('draft.depart'),'[{"vehicle_type":"triciclo","parcel_keys":["A"]}]')->>'id' draft_id \gset
select set_config('draft.id',:'draft_id',false);
do $$declare q jsonb;begin
 q:=public.admin_tuktuk_company_save_route_draft_v4('00000000-0000-0000-0000-000000000100',current_setting('intake.id')::uuid,null,'00000000-0000-0000-0000-000000000311','Almacén de prueba',current_setting('draft.depart'),'[{"vehicle_type":"triciclo","parcel_keys":["A"]}]');
 if q->>'id'<>current_setting('draft.id') or q->>'revision'<>'1' then raise exception 'draft retry';end if;
 begin perform public.admin_tuktuk_company_save_route_draft_v4('00000000-0000-0000-0000-000000000100',current_setting('intake.id')::uuid,null,gen_random_uuid(),'Almacén de prueba',current_setting('draft.depart'),'[{"vehicle_type":"moto","parcel_keys":["A"]}]');raise exception 'stale draft accepted';exception when invalid_parameter_value then null;end;
 q:=public.admin_tuktuk_company_save_route_draft_v4('00000000-0000-0000-0000-000000000100',current_setting('intake.id')::uuid,current_setting('draft.id')::uuid,gen_random_uuid(),'Almacén corregido',current_setting('draft.depart'),'[{"vehicle_type":"moto","parcel_keys":["A"]}]');
 if q->>'revision'<>'2' then raise exception 'draft revision';end if;
 q:=public.admin_tuktuk_company_route_draft_v4('00000000-0000-0000-0000-000000000100',current_setting('intake.id')::uuid);
 if q->>'revision'<>'2' or q->>'state'<>'draft_unverified' or q->>'pickup'<>'Almacén corregido' or q->'routes'->0->>'vehicle_type'<>'moto' then raise exception 'draft readback %',q;end if;
end $$;
reset role;
do $$begin if (select count(*) from app_private.tuktuk_company_intake_route_drafts_v4)<>2 or has_function_privilege('anon','public.admin_tuktuk_company_route_draft_v4(uuid,uuid)','execute') or has_table_privilege('authenticated','app_private.tuktuk_company_intake_route_drafts_v4','select') or to_regclass('public.jobs') is not null then raise exception 'unexpected activation';end if;end $$;
\echo PASS: private route draft revisions, exact package coverage, no publication or native records.
