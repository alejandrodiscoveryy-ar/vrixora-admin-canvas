-- Control registry and ACL only. No operational records.
select
 (select count(*) from app_private.vrixora_delegated_release_actions_v1) as action_count,
 not exists(select 1 from app_private.vrixora_delegated_release_actions_v1 where action not in
 ('company-profile','company-contract-history','company-journals','driver-summary','driver-wallet','driver-find','ride-list','ride-overview','ride-radar','ride-reference-ready','ride-reference','care-job-detail')) as only_reads,
 (select count(*) from app_private.vrixora_delegated_operator_grants_v1 where action not in
 ('company-profile','company-contract-history','company-journals','driver-summary','driver-wallet')) as new_grants,
 (select count(*) from app_private.vrixora_delegated_operator_scope_v1) as active_scopes,
 has_function_privilege('authenticated','public.vrixora_delegated_read_call_v1(uuid,text,uuid,jsonb)','execute')
 and has_function_privilege('authenticated','public.vrixora_owner_grant_released_reads_v1(uuid,uuid,text[],timestamptz)','execute')
 and not has_function_privilege('anon','public.vrixora_delegated_read_call_v1(uuid,text,uuid,jsonb)','execute')
 and not has_function_privilege('anon','public.vrixora_owner_grant_released_reads_v1(uuid,uuid,text[],timestamptz)','execute')
 and not has_function_privilege('service_role','public.vrixora_delegated_read_call_v1(uuid,text,uuid,jsonb)','execute')
 and not has_function_privilege('service_role','public.vrixora_owner_grant_released_reads_v1(uuid,uuid,text[],timestamptz)','execute') as exact_read_batch_acl,
 to_regprocedure('public.vrixora_delegated_transport_call_v1(uuid,text,uuid,jsonb,text)') is null
 and to_regprocedure('public.vrixora_delegated_direct_call_v1(uuid,text,uuid,jsonb,text)') is null as no_transports;
