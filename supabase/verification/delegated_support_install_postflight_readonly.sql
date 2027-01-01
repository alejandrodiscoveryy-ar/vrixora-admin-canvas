-- Control registry and native metadata only.
select (select count(*) from app_private.vrixora_delegated_release_actions_v1) as action_count,
 (select count(*) from app_private.vrixora_delegated_operator_grants_v1 where action like 'support-%') as support_grants,
 (select count(*) from app_private.vrixora_delegated_operator_scope_v1) as active_scopes,
 has_function_privilege('authenticated','public.vrixora_delegated_support_call_v1(uuid,text,uuid,jsonb,text)','execute') and not has_function_privilege('anon','public.vrixora_delegated_support_call_v1(uuid,text,uuid,jsonb,text)','execute') and not has_function_privilege('service_role','public.vrixora_delegated_support_call_v1(uuid,text,uuid,jsonb,text)','execute') as exact_acl,
 (select md5(prosrc) from pg_proc where oid='app_private.finish_marketplace_job_core(uuid,text,uuid,uuid,text,uuid)'::regprocedure)='a547c63d5dccddd6eb7639fe186553e7' as native_settlement_unchanged,
 (select md5(prosrc) from pg_proc where oid='app_private.marketplace_scheduled_pilot_write()'::regprocedure)='0a3535e2d5ae06c77d7bc50c15c88c17' as pilot_trigger_unchanged;
