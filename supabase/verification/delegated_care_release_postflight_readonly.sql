-- Control-plane metadata only, no business records.
select
 (select count(*) from app_private.vrixora_delegated_release_actions_v1) as action_count,
 (select count(*) from app_private.vrixora_delegated_operator_grants_v1 where action like 'customer-%' or (action like 'care-%' and action<>'care-job-detail')) as care_grants,
 not exists(select 1 from app_private.vrixora_delegated_release_actions_v1 where action like 'reservation-%' or action like 'direct-%') as no_reservation_direct_release,
 (select count(*) from app_private.vrixora_delegated_operator_scope_v1) as active_scopes,
 (select count(*) from app_private.vrixora_delegated_route_tickets_v1) as route_tickets,
 has_function_privilege('authenticated','public.vrixora_owner_grant_reviewed_operations_v1(uuid,uuid,text[],timestamptz)','execute')
 and not has_function_privilege('anon','public.vrixora_owner_grant_reviewed_operations_v1(uuid,uuid,text[],timestamptz)','execute')
 and not has_function_privilege('service_role','public.vrixora_owner_grant_reviewed_operations_v1(uuid,uuid,text[],timestamptz)','execute') as exact_batch_acl;
