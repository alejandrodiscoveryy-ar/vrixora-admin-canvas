\set ON_ERROR_STOP on
\ir company_profile_terms_fixture.sql
\ir ../../docs/security/tuktuk-company-manual-cancel-v1-candidate.sql
\ir ../../docs/security/tuktuk-company-manual-assignment-adjustment-v1-candidate.sql
select set_config('assignment.old_key',(select request_key::text from app_private.tuktuk_company_manual_journals_v1 where id=current_setting('profile.new_day')::uuid),false);
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
do $$declare p uuid:='00000000-0000-0000-0000-000000000100';c uuid:=current_setting('profile.manual')::uuid;j uuid:=current_setting('profile.new_day')::uuid;k uuid:=gen_random_uuid();x jsonb;v integer;
begin
 v:=public.tuktuk_company_manual_adjust_assignment_v1(p,c,j,k,0,8,'Cantidad real confirmada fixture');
 if v<>1 or public.tuktuk_company_manual_adjust_assignment_v1(p,c,j,k,0,8,'Cantidad real confirmada fixture')<>1 then raise exception 'adjustment replay';end if;
 x:=(select z from jsonb_array_elements(public.tuktuk_company_manual_days_v1(p,c)) z where z->>'id'=j::text);
 if x->>'assigned'<>'8' or x->>'assigned_original'<>'10' or x->>'assignment_confirmed'<>'true' or x->>'closed'<>'false' or x->'delivered'<>'null'::jsonb or x->'agency_received_usd_cents'<>'null'::jsonb or x->'driver_paid_usd_cents'<>'null'::jsonb or x->'helper_paid_cup_cents'<>'null'::jsonb then raise exception 'assignment altered other fields %',x;end if;
 if public.tuktuk_company_manual_add_day_v1(p,c,current_setting('assignment.old_key')::uuid,timezone('America/Havana',now())::date-1,'00000000-0000-0000-0000-000000000202',10)<>j then raise exception 'original add replay failed';end if;
 begin perform public.tuktuk_company_manual_adjust_assignment_v1(p,c,j,k,0,9,'Cantidad real confirmada fixture');raise exception 'changed key accepted';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_company_manual_adjust_assignment_v1(p,c,j,gen_random_uuid(),0,9,'Versión vieja fixture');raise exception 'stale accepted';exception when invalid_parameter_value then null;end;
 v:=public.tuktuk_company_manual_record_v1(p,c,j,gen_random_uuid(),1,7,1,false,null,null,null,'Avance fixture');
 begin perform public.tuktuk_company_manual_adjust_assignment_v1(p,c,j,gen_random_uuid(),v,7,'Inferior a avance fixture');raise exception 'below recorded counts';exception when invalid_parameter_value then null;end;
 v:=public.tuktuk_company_manual_record_v1(p,c,j,gen_random_uuid(),v,7,1,true,null,null,null,'Cierre fixture');
 begin perform public.tuktuk_company_manual_adjust_assignment_v1(p,c,j,gen_random_uuid(),v,9,'Cerrada fixture');raise exception 'closed adjustment';exception when invalid_parameter_value then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000202',false);
do $$begin
 begin perform public.tuktuk_company_manual_adjust_assignment_v1('00000000-0000-0000-0000-000000000100',current_setting('profile.manual')::uuid,current_setting('profile.new_day')::uuid,gen_random_uuid(),0,8,'Intento ajeno fixture');raise exception 'driver write';exception when insufficient_privilege then null;end;
 if has_table_privilege('authenticated','app_private.tuktuk_company_manual_assignment_adjustments_v1','SELECT') or has_function_privilege('anon','public.tuktuk_company_manual_adjust_assignment_v1(uuid,uuid,uuid,uuid,integer,integer,text)','EXECUTE') then raise exception 'unsafe grant';end if;
end $$;
reset role;
do $$begin
 if not exists(select 1 from app_private.tuktuk_company_manual_assignment_adjustments_v1 where journal_id=current_setting('profile.new_day')::uuid and prior_assigned=10 and assigned=8 and revision=1 and actor='00000000-0000-0000-0000-000000000201') then raise exception 'audit missing';end if;
 if (select count(*) from app_private.tuktuk_company_manual_assignment_adjustments_v1)<>1 then raise exception 'duplicate audit';end if;
end $$;
\echo PASS assigned 10 to 8, immutable original, CAS, progress and payments preserved.
