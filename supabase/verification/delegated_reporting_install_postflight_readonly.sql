-- Registry and metadata only.
select (select count(*) from app_private.vrixora_delegated_release_actions_v1) as action_count,
 (select count(*) from app_private.vrixora_delegated_operator_grants_v1 where action like 'reporting-%' or action like 'company-intake-%' or action like 'company-tracking-%') as reporting_grants,
 (select count(*) from app_private.vrixora_delegated_operator_scope_v1) as active_scopes,
 has_function_privilege('authenticated','public.vrixora_delegated_reporting_call_v1(uuid,text,uuid,jsonb,text)','execute') and not has_function_privilege('anon','public.vrixora_delegated_reporting_call_v1(uuid,text,uuid,jsonb,text)','execute') and not has_function_privilege('service_role','public.vrixora_delegated_reporting_call_v1(uuid,text,uuid,jsonb,text)','execute') as exact_acl,
 (select md5(prosrc) from pg_proc where oid='app_private.tuktuk_company_tracking_position_core_v1(uuid,uuid,uuid,date)'::regprocedure)='f94a8e607da196f2aa9fa7c37ea2c3e5' as native_tracking_core_unchanged;
