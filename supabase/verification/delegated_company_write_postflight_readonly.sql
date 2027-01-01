-- Control registry only; no business records.
select
 (select count(*) from app_private.vrixora_delegated_release_actions_v1) as action_count,
 not exists(select 1 from app_private.vrixora_delegated_release_actions_v1 where action not in
 ('company-profile','company-contract-history','company-journals','driver-summary','driver-wallet','driver-find','ride-list','ride-overview','ride-radar','ride-reference-ready','ride-reference','care-job-detail','company-rename','company-contact','company-contract-terms','company-manual-terms','company-adjust-journal','company-record-journal')) as exact_actions,
 (select count(*) from app_private.vrixora_delegated_operator_grants_v1 where action in
 ('company-rename','company-contact','company-contract-terms','company-manual-terms','company-adjust-journal','company-record-journal')) as write_grants,
 (select count(*) from app_private.vrixora_delegated_operator_scope_v1) as active_scopes,
 to_regprocedure('public.vrixora_delegated_transport_call_v1(uuid,text,uuid,jsonb,text)') is null
 and to_regprocedure('public.vrixora_delegated_direct_call_v1(uuid,text,uuid,jsonb,text)') is null as no_transports;
