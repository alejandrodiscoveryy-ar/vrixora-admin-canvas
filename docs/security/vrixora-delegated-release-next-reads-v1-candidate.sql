-- Next release of existing CORE READS only. No native DDL, no actor, lease,
-- project membership, policy, business data, ride, recharge, or bank changes.
-- Run only after exact installed-core metadata guard injected by renderer.
begin;
set local lock_timeout='3s';
set local statement_timeout='15s';
do $guard$
begin
 if to_regprocedure('public.vrixora_delegated_operator_call_v1(uuid,text,uuid,jsonb,text)') is null
 or to_regprocedure('public.vrixora_delegated_transport_call_v1(uuid,text,uuid,jsonb,text)') is not null
 or to_regprocedure('public.vrixora_delegated_direct_call_v1(uuid,text,uuid,jsonb,text)') is not null
 or (select count(*) from app_private.vrixora_delegated_release_actions_v1)<>1
 or not exists(select 1 from app_private.vrixora_delegated_release_actions_v1 where action='company-profile')
 or exists(select 1 from app_private.vrixora_delegated_operator_grants_v1 where action<>'company-profile')
 or exists(select 1 from app_private.vrixora_delegated_operator_scope_v1)
 then raise exception 'DELEGATED_NEXT_READ_PRECONDITION_FAILED';end if;
end $guard$;
-- These actions remain unavailable to every actor until the owner separately
-- grants the exact action to a verified independent identity.
insert into app_private.vrixora_delegated_release_actions_v1(action,release_reference) values
 ('company-contract-history','reviewed existing core read v1'),
 ('company-journals','reviewed existing core read v1'),
 ('driver-summary','reviewed existing core read v1'),
 ('driver-wallet','reviewed existing core read v1');
commit;
