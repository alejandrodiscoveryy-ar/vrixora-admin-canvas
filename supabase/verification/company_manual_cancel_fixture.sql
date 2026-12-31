\set ON_ERROR_STOP on
\ir company_manual_register_fixture.sql
\ir ../../docs/security/tuktuk-company-manual-cancel-v1-candidate.sql
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
do $$declare p uuid:='00000000-0000-0000-0000-000000000100';a uuid:='00000000-0000-0000-0000-000000000202';c uuid;d uuid;k uuid;v integer;x jsonb;normal uuid;normal_day uuid;started uuid;started_day uuid;paid uuid;paid_day uuid;
begin
 c:=public.tuktuk_company_manual_create_v1(p,'Cancelación fixture',200,50,300000);
 d:=public.tuktuk_company_manual_add_day_v1(p,c,gen_random_uuid(),timezone('America/Havana',now())::date,a,10);
 x:=public.tuktuk_company_manual_days_v1(p,c)->0;
 if x->>'can_cancel'<>'true' or x->>'cancelled'<>'false' then raise exception 'open incorrectly classified';end if;
 k:=gen_random_uuid();v:=public.tuktuk_company_manual_cancel_v1(p,c,d,k,0,'Servicio cancelado fixture');
 if v<>1 or public.tuktuk_company_manual_cancel_v1(p,c,d,k,0,'Servicio cancelado fixture')<>1 then raise exception 'cancellation duplicate';end if;
 x:=public.tuktuk_company_manual_days_v1(p,c)->0;
 if x->>'cancelled'<>'true' or x->>'closed'<>'true' or x->>'delivered'<>'0' or x->>'not_performed'<>'10'
 or x->'agency_received_usd_cents'<>'null' or x->'driver_paid_usd_cents'<>'null' or x->'helper_paid_cup_cents'<>'null' or x->>'can_correct_cancellation'<>'true' then raise exception 'incorrect cancelled state %',x;end if;
 begin perform public.tuktuk_company_manual_record_v1(p,c,d,gen_random_uuid(),1,0,10,true,0,0,1000,'Fake payment');raise exception 'cancelled payment edit allowed';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_company_manual_cancel_v1(p,c,d,k,0,'Otro motivo fixture');raise exception 'conflicting key accepted';exception when invalid_parameter_value then null;end;
 k:=gen_random_uuid();v:=public.tuktuk_company_manual_correct_cancellation_v1(p,c,d,k,1,4,'Cancelación registrada por error');
 if v<>2 or public.tuktuk_company_manual_correct_cancellation_v1(p,c,d,k,1,4,'Cancelación registrada por error')<>2 then raise exception 'correction duplicate';end if;
 x:=public.tuktuk_company_manual_days_v1(p,c)->0;
 if x->>'cancelled'<>'false' or x->>'closed'<>'true' or x->>'delivered'<>'4' or x->>'not_performed'<>'6' then raise exception 'correction reopened or overwrote %',x;end if;
 normal:=public.tuktuk_company_manual_create_v1(p,'Cierre cero fixture',200,50,300000);
 normal_day:=public.tuktuk_company_manual_add_day_v1(p,normal,gen_random_uuid(),timezone('America/Havana',now())::date,a,10);
 perform public.tuktuk_company_manual_record_v1(p,normal,normal_day,gen_random_uuid(),0,0,10,true,null,null,null,'Cierre sin entregas');
 x:=public.tuktuk_company_manual_days_v1(p,normal)->0;
 if x->>'closed'<>'true' or x->>'cancelled'<>'false' then raise exception 'normal zero close treated as cancellation';end if;
 begin perform public.tuktuk_company_manual_cancel_v1(p,normal,normal_day,gen_random_uuid(),1,'No puede cancelarse cerrado');raise exception 'closed cancelled';exception when invalid_parameter_value then null;end;
 started:=public.tuktuk_company_manual_create_v1(p,'Inicio fixture',200,50,300000);
 started_day:=public.tuktuk_company_manual_add_day_v1(p,started,gen_random_uuid(),timezone('America/Havana',now())::date,a,10);
 perform public.tuktuk_company_manual_record_v1(p,started,started_day,gen_random_uuid(),0,1,0,false,null,null,null,'Una entrega');
 begin perform public.tuktuk_company_manual_cancel_v1(p,started,started_day,gen_random_uuid(),1,'No debe cancelar parcial');raise exception 'partial cancelled';exception when invalid_parameter_value then null;end;
 paid:=public.tuktuk_company_manual_create_v1(p,'Pago fixture',200,50,300000);
 paid_day:=public.tuktuk_company_manual_add_day_v1(p,paid,gen_random_uuid(),timezone('America/Havana',now())::date,a,10);
 perform public.tuktuk_company_manual_record_v1(p,paid,paid_day,gen_random_uuid(),0,0,0,false,null,null,300000,'Ayudante abonado fixture');
 begin perform public.tuktuk_company_manual_cancel_v1(p,paid,paid_day,gen_random_uuid(),1,'Conciliar primero pago previo');raise exception 'positive payment cancelled';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_company_manual_cancel_v1(p,normal,paid_day,gen_random_uuid(),1,'Wrong company fixture');raise exception 'cross-company mutation';exception when insufficient_privilege then null;end;
 perform set_config('cancel.company',c::text,false);perform set_config('cancel.day',d::text,false);
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000202',false);
do $$begin
 begin perform public.tuktuk_company_manual_cancel_v1('00000000-0000-0000-0000-000000000100',current_setting('cancel.company')::uuid,current_setting('cancel.day')::uuid,gen_random_uuid(),2,'No autorizado');raise exception 'non manager cancellation';exception when insufficient_privilege then null;end;
 if has_table_privilege('authenticated','app_private.tuktuk_company_manual_cancellations_v1','SELECT') or has_function_privilege('anon','public.tuktuk_company_manual_cancel_v1(uuid,uuid,uuid,uuid,integer,text)','execute') then raise exception 'unauthorized grant';end if;
end $$;
reset role;
do $$begin
 if (select count(*) from app_private.tuktuk_company_manual_cancellations_v1)<>1 or (select count(*) from app_private.tuktuk_company_manual_cancellation_corrections_v1)<>1 or (select count(*) from app_private.tuktuk_company_manual_journal_revisions_v1 where journal_id=current_setting('cancel.day')::uuid)<>2 then raise exception 'audit history changed';end if;
end $$;
\echo PASS explicit cancellation, ordinary zero close, correction, no automatic payments, tenant auth
