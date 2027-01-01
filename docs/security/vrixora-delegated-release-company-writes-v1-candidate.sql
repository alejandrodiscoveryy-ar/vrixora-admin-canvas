-- Separate fixed release of the six already-installed CORE company writes.
-- No leases, policy changes, company edits, payment records or real data.
-- Requires the completed independent 12-read stage and exact renderer guard.
begin;
set local lock_timeout='3s';
set local statement_timeout='15s';
do $guard$
begin
 if to_regprocedure('public.vrixora_delegated_read_call_v1(uuid,text,uuid,jsonb)') is null
 or to_regprocedure('public.vrixora_delegated_transport_call_v1(uuid,text,uuid,jsonb,text)') is not null
 or to_regprocedure('public.vrixora_delegated_direct_call_v1(uuid,text,uuid,jsonb,text)') is not null
 or (select count(*) from app_private.vrixora_delegated_release_actions_v1)<>12
 or exists(select 1 from app_private.vrixora_delegated_release_actions_v1 where action not in
 ('company-profile','company-contract-history','company-journals','driver-summary','driver-wallet','driver-find','ride-list','ride-overview','ride-radar','ride-reference-ready','ride-reference','care-job-detail'))
 or exists(select 1 from app_private.vrixora_delegated_operator_grants_v1 where action not in
 ('company-profile','company-contract-history','company-journals','driver-summary','driver-wallet','driver-find','ride-list','ride-overview','ride-radar','ride-reference-ready','ride-reference','care-job-detail'))
 or exists(select 1 from app_private.vrixora_delegated_operator_scope_v1)
 then raise exception 'DELEGATED_COMPANY_WRITE_PRECONDITION_FAILED';end if;
end $guard$;
insert into app_private.vrixora_delegated_release_actions_v1(action,release_reference) values
 ('company-rename','reviewed company write v1'),
 ('company-contact','reviewed company write v1'),
 ('company-contract-terms','reviewed company write v1'),
 ('company-manual-terms','reviewed company write v1'),
 ('company-adjust-journal','reviewed company write v1'),
 ('company-record-journal','reviewed company write v1');
commit;
