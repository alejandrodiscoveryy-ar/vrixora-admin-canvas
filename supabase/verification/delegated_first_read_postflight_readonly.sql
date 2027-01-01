-- Stage 1/2 candidate control tables only; no operational/domain records.
-- Core installed => action_count=0. First profile release => count=1 and
-- profile_only=true. Before owner approval: policy_live=false, grants=0.
select
 (select count(*) from app_private.vrixora_delegated_release_actions_v1) as action_count,
 not exists(select 1 from app_private.vrixora_delegated_release_actions_v1 where action<>'company-profile') as profile_only,
 exists(select 1 from app_private.vrixora_delegated_console_policy_v1 where enabled) as policy_live,
 (select count(*) from app_private.vrixora_delegated_operator_grants_v1) as grants,
 (select count(*) from app_private.vrixora_delegated_operator_scope_v1) as active_scopes,
 not has_table_privilege('authenticated','app_private.vrixora_delegated_release_actions_v1','insert')
 and not has_table_privilege('authenticated','app_private.vrixora_delegated_release_actions_v1','update')
 and not has_table_privilege('authenticated','app_private.vrixora_delegated_release_actions_v1','delete')
 and not has_function_privilege('anon','public.vrixora_delegated_operator_call_v1(uuid,text,uuid,jsonb,text)','execute')
 and to_regprocedure('public.vrixora_delegated_transport_call_v1(uuid,text,uuid,jsonb,text)') is null
 and to_regprocedure('public.vrixora_delegated_direct_call_v1(uuid,text,uuid,jsonb,text)') is null as only_core_candidate;
