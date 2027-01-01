-- Metadata/control registry only; no business records.
select (select count(*) from app_private.vrixora_delegated_release_actions_v1) as action_count,
 (select count(*) from app_private.vrixora_delegated_operator_grants_v1 where action like 'direct-%' or action like 'reservation-%') as new_grants,
 (select count(*) from app_private.vrixora_delegated_operator_scope_v1) as scopes,
 has_function_privilege('authenticated','public.vrixora_delegated_direct_call_v1(uuid,text,uuid,jsonb,text)','execute')
 and not has_function_privilege('anon','public.vrixora_delegated_direct_call_v1(uuid,text,uuid,jsonb,text)','execute')
 and not has_function_privilege('service_role','public.vrixora_delegated_direct_call_v1(uuid,text,uuid,jsonb,text)','execute') as exact_acl,
 (select md5(prosrc) from pg_proc where oid='app_private.guard_marketplace_direct_assignment_notice_v1()'::regprocedure)='fa6598d047a6060c3e4e574710b7076f' as notice_trigger_unchanged;
