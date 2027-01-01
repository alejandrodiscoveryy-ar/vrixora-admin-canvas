-- Metadata/control registry only; no operational records.
select (select count(*) from app_private.vrixora_delegated_release_actions_v1) as action_count,
 (select count(*) from app_private.vrixora_delegated_operator_grants_v1 where action like 'direct-%' or action like 'reservation-%') as new_grants,
 (select count(*) from app_private.vrixora_delegated_operator_scope_v1) as active_scopes,
 (select count(*) from app_private.vrixora_delegated_route_tickets_v1) as route_tickets,
 has_function_privilege('authenticated','public.vrixora_owner_grant_reviewed_operations_v1(uuid,uuid,text[],timestamptz)','execute')
 and not has_function_privilege('anon','public.vrixora_owner_grant_reviewed_operations_v1(uuid,uuid,text[],timestamptz)','execute')
 and not has_function_privilege('service_role','public.vrixora_owner_grant_reviewed_operations_v1(uuid,uuid,text[],timestamptz)','execute') as exact_batch_acl,
 (select md5(prosrc) from pg_proc where oid='app_private.guard_marketplace_direct_assignment_notice_v1()'::regprocedure)='fa6598d047a6060c3e4e574710b7076f' as notice_guard_unchanged,
 (select md5(prosrc) from pg_proc where oid='app_private.marketplace_scheduled_pilot_write()'::regprocedure)='0a3535e2d5ae06c77d7bc50c15c88c17' as pilot_guard_unchanged;
