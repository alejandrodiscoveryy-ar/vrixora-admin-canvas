-- Control registry and native ACL only.
select (select count(*) from app_private.vrixora_delegated_release_actions_v1) as action_count,
 (select count(*) from app_private.vrixora_delegated_operator_grants_v1 where action like 'directory-%') as directory_grants,
 (select count(*) from app_private.vrixora_delegated_operator_scope_v1) as active_scopes,
 has_function_privilege('authenticated','public.vrixora_delegated_directory_call_v1(uuid,text,uuid,jsonb,text)','execute') and not has_function_privilege('anon','public.vrixora_delegated_directory_call_v1(uuid,text,uuid,jsonb,text)','execute') and not has_function_privilege('service_role','public.vrixora_delegated_directory_call_v1(uuid,text,uuid,jsonb,text)','execute') as exact_acl,
 (select md5(prosrc) from pg_proc where oid='app_private.marketplace_driver_identity_verified_v1(uuid,uuid)'::regprocedure)='d99231cd18480f656e7d89cfa9ce371e' as native_identity_guard_unchanged;
