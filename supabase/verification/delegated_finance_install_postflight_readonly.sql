-- Control registry/ACL only; no financial records.
select (select count(*) from app_private.vrixora_delegated_release_actions_v1) as action_count,
 (select count(*) from app_private.vrixora_delegated_operator_grants_v1 where action like 'finance-%') as finance_grants,
 (select count(*) from app_private.vrixora_delegated_operator_scope_v1) as active_scopes,
 has_function_privilege('authenticated','public.vrixora_delegated_finance_call_v1(uuid,text,uuid,jsonb,text)','execute') and not has_function_privilege('anon','public.vrixora_delegated_finance_call_v1(uuid,text,uuid,jsonb,text)','execute') and not has_function_privilege('service_role','public.vrixora_delegated_finance_call_v1(uuid,text,uuid,jsonb,text)','execute') as exact_acl,
 to_regclass('app_private.marketplace_topup_received_reference_normalized_v1') is not null as unique_reference_index,
 to_regprocedure('app_private.marketplace_assert_unique_topup_bank_reference_v1(uuid,uuid,text)') is not null as unique_reference_guard;
