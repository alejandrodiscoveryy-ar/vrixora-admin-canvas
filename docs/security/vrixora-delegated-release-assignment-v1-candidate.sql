-- Private scheduled + existing direct assignment only; no pilot change.
begin;
set local lock_timeout='3s';
set local statement_timeout='30s';
do $assignment_release$
begin
 if (select count(*) from app_private.vrixora_delegated_release_actions_v1)<>31
 or exists(select 1 from app_private.vrixora_delegated_release_actions_v1 where action like 'reservation-%' or action like 'direct-%')
 or exists(select 1 from app_private.vrixora_delegated_operator_grants_v1 where action like 'reservation-%' or action like 'direct-%')
 or exists(select 1 from app_private.vrixora_delegated_operator_scope_v1)
 or to_regprocedure('public.vrixora_delegated_direct_call_v1(uuid,text,uuid,jsonb,text)') is null
 then raise exception 'DELEGATED_ASSIGNMENT_RELEASE_STAGE_INVALID';end if;
end $assignment_release$;
insert into app_private.vrixora_delegated_release_actions_v1(action,release_reference) values
 ('reservation-ready','reviewed private scheduled pilot v1'),
 ('reservation-drivers','reviewed private scheduled pilot v1'),
 ('reservation-list','reviewed private scheduled pilot v1'),
 ('reservation-create','reviewed private scheduled pilot v1'),
 ('reservation-proof-points','reviewed private scheduled pilot v1'),
 ('reservation-confirm','reviewed private scheduled pilot v1'),
 ('direct-ready','reviewed attested direct assignment v1'),
 ('direct-drivers','reviewed attested direct assignment v1'),
 ('direct-assign','reviewed attested direct assignment v1');
-- Owner batch stays explicitly typed; no wallet writes, roles, pilot or
-- unrestricted actions. Preserve legacy owner/read grant endpoint.
do $batch_extension$
declare original text; needle text:='''care-publish-manual'',''care-proof-ticket'')';
begin
 original:=pg_get_functiondef('public.vrixora_owner_grant_reviewed_operations_v1(uuid,uuid,text[],timestamptz)'::regprocedure);
 if (length(original)-length(replace(original,needle,'')))/length(needle)<>1
 or (length(original)-length(replace(original,'cardinality(p_actions) not between 1 and 31','')))/length('cardinality(p_actions) not between 1 and 31')<>1
 then raise exception 'DELEGATED_ASSIGNMENT_BATCH_DRIFT';end if;
 execute replace(replace(original,'cardinality(p_actions) not between 1 and 31','cardinality(p_actions) not between 1 and 40'),needle,
 '''care-publish-manual'',''care-proof-ticket'',''reservation-ready'',''reservation-drivers'',''reservation-list'',''reservation-create'',''reservation-proof-points'',''reservation-confirm'',''direct-ready'',''direct-drivers'',''direct-assign'')');
end $batch_extension$;
commit;
