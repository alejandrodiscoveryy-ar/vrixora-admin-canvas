-- Control registry and permission metadata only; no business records.
select
 (select count(*) from app_private.vrixora_delegated_release_actions_v1) as action_count,
 (select count(*) from app_private.vrixora_delegated_operator_grants_v1 where action like 'reservation-%' or action like 'customer-%' or (action like 'care-%' and action<>'care-job-detail')) as transport_grants,
 (select count(*) from app_private.vrixora_delegated_operator_scope_v1) as active_scopes,
 (select count(*) from app_private.vrixora_delegated_route_tickets_v1) as route_tickets,
 has_function_privilege('authenticated','public.vrixora_delegated_transport_call_v1(uuid,text,uuid,jsonb,text)','execute')
 and not has_function_privilege('anon','public.vrixora_delegated_transport_call_v1(uuid,text,uuid,jsonb,text)','execute')
 and not has_function_privilege('service_role','public.vrixora_delegated_transport_call_v1(uuid,text,uuid,jsonb,text)','execute')
 and has_function_privilege('service_role','public.service_record_vrixora_delegated_scheduled_route_v1(uuid,uuid,uuid,uuid,numeric,numeric,numeric,numeric,integer,integer)','execute')
 and not has_function_privilege('authenticated','public.service_record_vrixora_delegated_scheduled_route_v1(uuid,uuid,uuid,uuid,numeric,numeric,numeric,numeric,integer,integer)','execute')
 and not has_function_privilege('anon','public.service_record_vrixora_delegated_scheduled_route_v1(uuid,uuid,uuid,uuid,numeric,numeric,numeric,numeric,integer,integer)','execute') as exact_gateway_acl,
 (select md5(prosrc) from pg_proc where oid='public.service_record_marketplace_scheduled_route(uuid,uuid,uuid,numeric,numeric,numeric,numeric,integer,integer)'::regprocedure)='22addb0a61af64e8016eda9e005f792c' as legacy_route_unchanged,
 (select md5(prosrc) from pg_proc where oid='public.admin_get_marketplace_job_detail(uuid,uuid)'::regprocedure)='a74a58f3788df411183ef6e0c2fff412' as existing_read_unchanged,
 to_regprocedure('public.vrixora_delegated_direct_call_v1(uuid,text,uuid,jsonb,text)') is null as no_direct;
