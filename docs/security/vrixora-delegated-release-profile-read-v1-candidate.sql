-- Stage 2: first read-only domain scope. Not a migration; reviewed promotion only.
-- Must run AFTER bootstrap and core candidate, both UI/setup and server policy
-- remain off; no lease, account, grant, ride or business mutation here.
begin;
set local lock_timeout='3s';
set local statement_timeout='15s';
do $guard$
begin
 if to_regprocedure('public.vrixora_delegated_actor_setup_v1(uuid)') is null
 or to_regprocedure('public.vrixora_owner_check_delegated_actor_setup_v1(uuid,uuid)') is null
 or to_regprocedure('public.vrixora_delegated_operator_call_v1(uuid,text,uuid,jsonb,text)') is null
 or to_regprocedure('public.vrixora_delegated_transport_call_v1(uuid,text,uuid,jsonb,text)') is not null
 or to_regprocedure('public.vrixora_delegated_direct_call_v1(uuid,text,uuid,jsonb,text)') is not null
 or exists(select 1 from app_private.vrixora_delegated_console_policy_v1 where enabled)
 or exists(select 1 from app_private.vrixora_delegated_operator_grants_v1)
 or exists(select 1 from app_private.vrixora_delegated_release_actions_v1)
 or exists(select 1 from app_private.vrixora_delegated_operator_scope_v1)
 then raise exception 'DELEGATED_FIRST_READ_PRECONDITION_FAILED';end if;
end $guard$;
insert into app_private.vrixora_delegated_release_actions_v1(action,release_reference)
values('company-profile','reviewed first profile read v1');
commit;
