\set ON_ERROR_STOP on
\ir ../migrations/20261230001538_tuktuk_company_portal_intake_disabled_v3.sql
-- Only synthetic fixture created by company_intake_admin_only_fixture.sql.
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',false);
do $$begin
 if has_function_privilege('authenticated','public.tuktuk_company_portal_intake_submit_v3(uuid,uuid,jsonb)','execute') then raise exception 'grant active';end if;
 begin perform app_private.tuktuk_company_portal_intake_submit_v3(current_setting('intake.company')::uuid,gen_random_uuid(),current_setting('intake.deliveries')::jsonb);raise exception 'without access pilot';exception when insufficient_privilege then null;end;
end $$;
insert into app_private.tuktuk_company_access_pilots(company_id,project_id,manager_user_id,enabled) values(current_setting('intake.company')::uuid,'00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000240',true);
select app_private.tuktuk_company_portal_intake_submit_v3(current_setting('intake.company')::uuid,'00000000-0000-0000-0000-000000000303',current_setting('intake.deliveries')::jsonb)->>'id' new_intake \gset
select set_config('intake.new_id',:'new_intake',false);
do $$declare q jsonb;begin
 q:=app_private.tuktuk_company_portal_intake_submit_v3(current_setting('intake.company')::uuid,'00000000-0000-0000-0000-000000000303',current_setting('intake.deliveries')::jsonb);
 if q->>'id'<>current_setting('intake.new_id') or q->>'state'<>'pending_load_review' or q->>'deliveries'<>'1' then raise exception 'idempotent result mismatch';end if;
 q:=app_private.tuktuk_company_portal_intake_list_v3(current_setting('intake.company')::uuid,25);
 if jsonb_array_length(q)<>2 or q::text like '%Persona de prueba%' or q::text like '%phone%' then raise exception 'scope projection mismatch %',q;end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000241',false);
do $$begin
 begin perform app_private.tuktuk_company_portal_intake_list_v3(current_setting('intake.company')::uuid,25);raise exception 'cross company list';exception when insufficient_privilege then null;end;
 begin perform app_private.tuktuk_company_portal_intake_submit_v3(current_setting('intake.company')::uuid,gen_random_uuid(),current_setting('intake.deliveries')::jsonb);raise exception 'cross company submit';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',false);
update app_private.tuktuk_company_intake_policy_v3 set enabled=false;
do $$begin
 begin perform app_private.tuktuk_company_portal_intake_list_v3(current_setting('intake.company')::uuid,25);raise exception 'disabled list';exception when insufficient_privilege then null;end;
end $$;
\echo PASS: independent exact tenant and two feature flags, NULL optional data, idempotence and no external grants.
