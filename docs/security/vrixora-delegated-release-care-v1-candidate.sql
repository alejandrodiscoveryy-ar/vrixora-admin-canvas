-- Reviewed Care immediate passenger scopes only. No pilot, lease, policy or data writes.
begin;
set local lock_timeout='3s';
set local statement_timeout='30s';
do $care_release$
begin
 if (select count(*) from app_private.vrixora_delegated_release_actions_v1)<>18
 or exists(select 1 from app_private.vrixora_delegated_release_actions_v1 where action not in
 ('company-profile','company-contract-history','company-journals','driver-summary','driver-wallet','driver-find','ride-list','ride-overview','ride-radar','ride-reference-ready','ride-reference','care-job-detail','company-rename','company-contact','company-contract-terms','company-manual-terms','company-adjust-journal','company-record-journal'))
 or exists(select 1 from app_private.vrixora_delegated_operator_grants_v1 where action like 'customer-%' or action like 'reservation-%' or (action like 'care-%' and action<>'care-job-detail'))
 or exists(select 1 from app_private.vrixora_delegated_operator_scope_v1)
 or exists(select 1 from app_private.vrixora_delegated_route_tickets_v1)
 or to_regprocedure('public.vrixora_delegated_transport_call_v1(uuid,text,uuid,jsonb,text)') is null
 or to_regprocedure('public.vrixora_delegated_direct_call_v1(uuid,text,uuid,jsonb,text)') is not null
 then raise exception 'DELEGATED_CARE_RELEASE_STAGE_INVALID';end if;
end $care_release$;
-- IMPORTANT: the Edge handler must be deployed and its exact source validated
-- before applying this release. No grants are created by this transaction.
insert into app_private.vrixora_delegated_release_actions_v1(action,release_reference) values
 ('customer-lookup','reviewed Care immediate v1'),
 ('customer-register','reviewed Care immediate v1'),
 ('care-ready','reviewed Care immediate v1'),
 ('care-manual-ready','reviewed Care immediate v1'),
 ('care-list','reviewed Care immediate v1'),
 ('care-prepare','reviewed Care immediate v1'),
 ('care-prepare-manual','reviewed Care immediate v1'),
 ('care-correct','reviewed Care immediate v1'),
 ('care-mark-sent','reviewed Care immediate v1'),
 ('care-confirm','reviewed Care immediate v1'),
 ('care-publish','reviewed Care immediate v1'),
 ('care-publish-manual','reviewed Care immediate v1'),
 ('care-proof-ticket','reviewed Care immediate v1');
-- Owner batch is restricted to explicit reviewed operational actions, never
-- grants pilot, wallet writes, permissions or future scopes automatically.
create function public.vrixora_owner_grant_reviewed_operations_v1(
 p_project uuid,p_actor uuid,p_actions text[],p_expires_at timestamptz
) returns jsonb language plpgsql security definer set search_path='' as $$
declare a uuid:=auth.uid();action text;
begin
 if a is null or not exists(select 1 from public.projects p where p.id=p_project and p.slug='tuktuk-control' and p.owner_id=a)
 or not exists(select 1 from auth.users u where u.id=a and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=clock_timestamp())
 then raise exception 'DELEGATED_OWNER_REQUIRED' using errcode='42501';end if;
 if p_actor is null or p_actor=a or p_actions is null or cardinality(p_actions) not between 1 and 31
 or cardinality(p_actions)<>(select count(distinct x) from unnest(p_actions) x)
 or exists(select 1 from unnest(p_actions) x where x is null or x not in
 ('company-profile','company-contract-history','company-journals','driver-summary','driver-wallet','driver-find','ride-list','ride-overview','ride-radar','ride-reference-ready','ride-reference','care-job-detail','company-rename','company-contact','company-contract-terms','company-manual-terms','company-adjust-journal','company-record-journal','customer-lookup','customer-register','care-ready','care-manual-ready','care-list','care-prepare','care-prepare-manual','care-correct','care-mark-sent','care-confirm','care-publish','care-publish-manual','care-proof-ticket')
 or not app_private.vrixora_delegated_release_allows_v1(x))
 then raise exception 'DELEGATED_BATCH_OPERATIONS_INVALID' using errcode='22023';end if;
 foreach action in array p_actions loop
  if not public.vrixora_owner_set_delegated_action_v1(p_project,p_actor,action,true,p_expires_at)
  then raise exception 'DELEGATED_BATCH_GRANT_FAILED';end if;
 end loop;
 return jsonb_build_object('actor_id',p_actor,'granted_actions',to_jsonb(p_actions),'expires_at',p_expires_at);
end $$;
revoke all on function public.vrixora_owner_grant_reviewed_operations_v1(uuid,uuid,text[],timestamptz) from public,anon,authenticated,service_role;
grant execute on function public.vrixora_owner_grant_reviewed_operations_v1(uuid,uuid,text[],timestamptz) to authenticated;
commit;
