-- Run only after explicitly approved stage 0. No application rows queried.
select
 to_regprocedure('public.vrixora_delegated_actor_setup_v1(uuid)') is not null
 and to_regprocedure('public.vrixora_owner_check_delegated_actor_setup_v1(uuid,uuid)') is not null
 and not has_function_privilege('anon','public.vrixora_delegated_actor_setup_v1(uuid)','execute')
 and not has_function_privilege('anon','public.vrixora_owner_check_delegated_actor_setup_v1(uuid,uuid)','execute')
 and has_function_privilege('authenticated','public.vrixora_delegated_actor_setup_v1(uuid)','execute')
 and has_function_privilege('authenticated','public.vrixora_owner_check_delegated_actor_setup_v1(uuid,uuid)','execute') as setup_only_rpc_acl,
 to_regprocedure('public.vrixora_delegated_operator_call_v1(uuid,text,uuid,jsonb,text)') is null
 and to_regprocedure('public.vrixora_owner_set_delegated_console_v1(uuid,boolean)') is null
 and to_regclass('app_private.vrixora_delegated_release_actions_v1') is null as no_operational_gateway,
 not exists(select 1 from pg_trigger where tgrelid=to_regclass('auth.users') and not tgisinternal) as no_automatic_domain_trigger;
