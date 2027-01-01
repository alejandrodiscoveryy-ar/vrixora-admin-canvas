-- Control registry only. No company, wallet, customer or ride data.
select
 (select count(*) from app_private.vrixora_delegated_release_actions_v1) as action_count,
 not exists(select 1 from app_private.vrixora_delegated_release_actions_v1
   where action not in ('company-profile','company-contract-history','company-journals','driver-summary','driver-wallet')) as only_core_reads,
 (select count(*) from app_private.vrixora_delegated_operator_grants_v1 where action<>'company-profile') as new_grants,
 (select count(*) from app_private.vrixora_delegated_operator_scope_v1) as active_scopes,
 to_regprocedure('public.vrixora_delegated_transport_call_v1(uuid,text,uuid,jsonb,text)') is null
 and to_regprocedure('public.vrixora_delegated_direct_call_v1(uuid,text,uuid,jsonb,text)') is null as no_transport_write_gateways;
