\set ON_ERROR_STOP on
reset role;
\ir ../../docs/security/tuktuk-company-contact-admin-candidate.sql
\ir ../../docs/security/tuktuk-company-review-inbox-candidate.sql
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
select public.tuktuk_company_set_access_pilot_enabled(current_setting('pilot.print_id')::uuid,true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000901',false);
select public.tuktuk_company_access_pilot_claim(current_setting('pilot.print_id')::uuid,current_setting('pilot.print_invite')::uuid);
do $$begin
 begin perform public.tuktuk_company_review_submit(current_setting('pilot.print_id')::uuid,'00000000-0000-0000-0000-000000000001',5,'triciclo',array[3,2]);raise exception 'disabled review submitted';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_company_review_enable(current_setting('pilot.print_id')::uuid,true);raise exception 'self enable';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_company_review_admin_list('00000000-0000-0000-0000-000000000100');raise exception 'company admin list';exception when insufficient_privilege then null;end;
 if has_table_privilege('authenticated','app_private.tuktuk_company_review_requests','SELECT') or has_function_privilege('anon','public.tuktuk_company_review_submit(uuid,uuid,integer,text,integer[])','EXECUTE') then raise exception 'review grants exposed';end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
select public.tuktuk_company_review_enable(current_setting('pilot.print_id')::uuid,true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000901',false);
select public.tuktuk_company_review_submit(current_setting('pilot.print_id')::uuid,'00000000-0000-0000-0000-000000000001',5,'triciclo',array[3,2])->>'id' as req \gset
select set_config('pilot.review_id',:'req',false);
do $$declare x jsonb;begin
 x:=public.tuktuk_company_review_submit(current_setting('pilot.print_id')::uuid,'00000000-0000-0000-0000-000000000001',5,'triciclo',array[3,2]);
 if x->>'id'<>current_setting('pilot.review_id') or x->>'state'<>'pending' or x-array['id','company_id','delivery_count','vehicle','route_counts','state','reason','created_at','decided_at']::text[]<>'{}'::jsonb then raise exception 'bad idempotency/projection';end if;
 begin perform public.tuktuk_company_review_submit(current_setting('pilot.print_id')::uuid,'00000000-0000-0000-0000-000000000001',5,'triciclo',array[5]);raise exception 'changed request reused';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_company_review_submit(current_setting('pilot.print_id')::uuid,gen_random_uuid(),5,'triciclo',array[3,3]);raise exception 'wrong counts';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_company_review_submit(current_setting('pilot.print_id')::uuid,gen_random_uuid(),11,'moto',array[11]);raise exception 'oversize route';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_company_review_submit(current_setting('pilot.cb')::uuid,gen_random_uuid(),1,'moto',array[1]);raise exception 'cross tenant submit';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_company_review_decide('00000000-0000-0000-0000-000000000100',current_setting('pilot.review_id')::uuid,'reviewed',null);raise exception 'company decided';exception when insufficient_privilege then null;end;
 if jsonb_array_length(public.tuktuk_company_review_list(current_setting('pilot.print_id')::uuid))<>1 then raise exception 'wrong own list';end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000902',false);
do $$begin
 begin perform public.tuktuk_company_review_list(current_setting('pilot.print_id')::uuid);raise exception 'other actor read';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
do $$declare x jsonb;begin
 x:=public.tuktuk_company_review_admin_list('00000000-0000-0000-0000-000000000100');
 if jsonb_array_length(x)<>1 or x->0->>'company_name'<>'Print Market' then raise exception 'admin list unavailable';end if;
 begin perform public.tuktuk_company_review_decide('00000000-0000-0000-0000-000000000100',current_setting('pilot.review_id')::uuid,'returned',null);raise exception 'missing reason';exception when invalid_parameter_value then null;end;
end $$;
select public.tuktuk_company_review_decide('00000000-0000-0000-0000-000000000100',current_setting('pilot.review_id')::uuid,'returned','capacidad');
select public.tuktuk_company_review_decide('00000000-0000-0000-0000-000000000100',current_setting('pilot.review_id')::uuid,'returned','capacidad');
do $$begin
 begin perform public.tuktuk_company_review_decide('00000000-0000-0000-0000-000000000100',current_setting('pilot.review_id')::uuid,'reviewed',null);raise exception 'decision overwritten';exception when invalid_parameter_value then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000901',false);
do $$declare x jsonb;begin
 x:=public.tuktuk_company_review_list(current_setting('pilot.print_id')::uuid);
 if x->0->>'state'<>'returned' or x->0->>'reason'<>'capacidad' then raise exception 'return not visible';end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);

-- Contact fields are admin-only, versioned, idempotent; no real personal data.
select public.tuktuk_company_contact_save(current_setting('pilot.print_id')::uuid,'contact@example.test','+10000000000');
do $$declare x jsonb;begin
 x:=public.tuktuk_company_contact_save(current_setting('pilot.print_id')::uuid,'CONTACT@example.test','+10000000000');
 if x->>'version'<>'1' then raise exception 'duplicate contact version';end if;
 x:=public.tuktuk_company_contact_save(current_setting('pilot.print_id')::uuid,'new@example.test','+10000000001');
 if x->>'version'<>'2' or x->>'email'<>'new@example.test' then raise exception 'contact version not updated';end if;
 begin perform public.tuktuk_company_contact_save(current_setting('pilot.print_id')::uuid,'bad','000');raise exception 'invalid contact saved';exception when invalid_parameter_value then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000901',false);
do $$begin
 begin perform public.tuktuk_company_contact_get(current_setting('pilot.print_id')::uuid);raise exception 'contact visible to customer';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_company_contact_save(current_setting('pilot.print_id')::uuid,'fake@example.test','+10000000000');raise exception 'customer edited contact';exception when insufficient_privilege then null;end;
end $$;
select public.tuktuk_company_review_submit(current_setting('pilot.print_id')::uuid,'00000000-0000-0000-0000-000000000002',4,'triciclo',array[2,2])->>'id' as req2 \gset
select set_config('pilot.review_id2',:'req2',false);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
do $$begin
 begin perform public.tuktuk_company_review_route_intent('00000000-0000-0000-0000-000000000100',current_setting('pilot.review_id2')::uuid,1,1);raise exception 'assigned before review';exception when invalid_parameter_value then null;end;
end $$;
select public.tuktuk_company_review_decide('00000000-0000-0000-0000-000000000100',current_setting('pilot.review_id2')::uuid,'reviewed',null);
select public.tuktuk_company_review_route_intent('00000000-0000-0000-0000-000000000100',current_setting('pilot.review_id2')::uuid,1,1);
select public.tuktuk_company_review_route_intent('00000000-0000-0000-0000-000000000100',current_setting('pilot.review_id2')::uuid,1,1);
do $$begin
 begin perform public.tuktuk_company_review_route_intent('00000000-0000-0000-0000-000000000100',current_setting('pilot.review_id2')::uuid,2,1);raise exception 'duplicate driver slot';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_company_review_route_intent('00000000-0000-0000-0000-000000000100',current_setting('pilot.review_id2')::uuid,3,2);raise exception 'invalid ordinal';exception when invalid_parameter_value then null;end;
end $$;
select public.tuktuk_company_review_route_intent('00000000-0000-0000-0000-000000000100',current_setting('pilot.review_id2')::uuid,2,2);
do $$declare j jsonb;begin
 j:=public.tuktuk_company_review_admin_list('00000000-0000-0000-0000-000000000100');
 if not exists(select 1 from jsonb_array_elements(j) v where v->>'id'=current_setting('pilot.review_id2') and jsonb_array_length(v->'pilot_assignments')=2) then raise exception 'admin assignments not visible';end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000901',false);
do $$declare j jsonb;begin
 j:=public.tuktuk_company_review_list(current_setting('pilot.print_id')::uuid);
 if exists(select 1 from jsonb_array_elements(j) v where v ? 'pilot_assignments') then raise exception 'customer assignments exposed';end if;
 begin perform public.tuktuk_company_review_route_intent('00000000-0000-0000-0000-000000000100',current_setting('pilot.review_id2')::uuid,1,3);raise exception 'customer assigned';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);

select public.tuktuk_company_review_enable(current_setting('pilot.print_id')::uuid,false);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000901',false);
do $$begin
 begin perform public.tuktuk_company_review_list(current_setting('pilot.print_id')::uuid);raise exception 'disabled review read';exception when insufficient_privilege then null;end;
end $$;
reset role;
do $$begin
 if to_regclass('public.jobs') is not null or to_regclass('public.tuktuk_company_orders') is not null then raise exception 'operational objects created';end if;
 if exists(select 1 from information_schema.columns where table_schema='app_private' and table_name='tuktuk_company_review_requests' and column_name ~ '(phone|address|contact|amount|price|driver)') then raise exception 'private or financial fields created';end if;
end $$;
\echo PASS: review default disabled, tenant scope, preserved summary, idempotency, decision once, no real jobs, prices, or contact data.
