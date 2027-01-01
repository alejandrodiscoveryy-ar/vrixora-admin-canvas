-- Release six reviewed support scopes; no lease, policy or business write.
begin;
set local lock_timeout='3s';
set local statement_timeout='30s';
do $support_release$
begin
 if (select count(*) from app_private.vrixora_delegated_release_actions_v1)<>40
 or exists(select 1 from app_private.vrixora_delegated_release_actions_v1 where action like 'support-%')
 or exists(select 1 from app_private.vrixora_delegated_operator_grants_v1 where action like 'support-%')
 or exists(select 1 from app_private.vrixora_delegated_operator_scope_v1)
 or to_regprocedure('public.vrixora_delegated_support_call_v1(uuid,text,uuid,jsonb,text)') is null
 then raise exception 'DELEGATED_SUPPORT_RELEASE_STAGE_INVALID';end if;
end $support_release$;
insert into app_private.vrixora_delegated_release_actions_v1(action,release_reference) values
 ('support-job-state','reviewed support exact state v1'),
 ('support-reservation-state','reviewed support exact reservation v1'),
 ('support-cancel-customer','reviewed actual customer cancellation v1'),
 ('support-republish','reviewed actual customer reconfirmation v1'),
 ('support-finish','reviewed actual completion and settlement v1'),
 ('support-cancel-reservation','reviewed private future reservation cancellation v1');
commit;
