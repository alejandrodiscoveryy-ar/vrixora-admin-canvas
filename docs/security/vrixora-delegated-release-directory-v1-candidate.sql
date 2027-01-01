-- Release five reviewed directory scopes; no lease or business changes.
begin;
set local lock_timeout='3s';
set local statement_timeout='30s';
do $directory_release$
begin
 if (select count(*) from app_private.vrixora_delegated_release_actions_v1)<>46
 or exists(select 1 from app_private.vrixora_delegated_release_actions_v1 where action like 'directory-%')
 or exists(select 1 from app_private.vrixora_delegated_operator_grants_v1 where action like 'directory-%')
 or exists(select 1 from app_private.vrixora_delegated_operator_scope_v1)
 or to_regprocedure('public.vrixora_delegated_directory_call_v1(uuid,text,uuid,jsonb,text)') is null
 then raise exception 'DELEGATED_DIRECTORY_RELEASE_STAGE_INVALID';end if;
end $directory_release$;
insert into app_private.vrixora_delegated_release_actions_v1(action,release_reference) values
 ('directory-customer-find','reviewed customer search v1'),
 ('directory-customer-summary','reviewed customer summary v1'),
 ('directory-driver-contact-state','reviewed driver contact state v1'),
 ('directory-driver-contact-update','reviewed driver contact correction v1'),
 ('directory-driver-verification','reviewed driver verification state v1');
commit;
