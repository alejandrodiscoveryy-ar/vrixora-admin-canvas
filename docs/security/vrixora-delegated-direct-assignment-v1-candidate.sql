-- OPTIONAL SOURCE-ONLY direct-assignment extension. Requires reviewed delegated
-- transport candidate and independently approved native #650 assignment migration.
-- Never install until exact installed definitions and full isolated tests pass.
begin;
set local lock_timeout='3s';
set local statement_timeout='30s';
alter table app_private.vrixora_delegated_operator_grants_v1 drop constraint vrixora_delegated_operator_grants_v1_action_check;
alter table app_private.vrixora_delegated_operator_grants_v1 add constraint vrixora_delegated_operator_grants_v1_action_check check(action in ('company-profile','company-contract-history','company-journals','company-rename','company-contact','company-contract-terms','company-manual-terms','company-adjust-journal','company-record-journal','driver-summary','driver-wallet','driver-find','ride-list','ride-overview','ride-radar','ride-reference-ready','ride-reference','customer-lookup','customer-register','reservation-ready','reservation-drivers','reservation-list','reservation-create','reservation-proof-points','reservation-confirm','care-ready','care-manual-ready','care-list','care-prepare','care-prepare-manual','care-correct','care-mark-sent','care-confirm','care-publish','care-publish-manual','care-job-detail','care-proof-ticket','direct-ready','direct-drivers','direct-assign'));
create or replace function public.vrixora_owner_set_delegated_action_v1(
 p_project uuid,p_actor uuid,p_action text,p_enabled boolean,p_expires_at timestamptz
) returns boolean language plpgsql security definer set search_path='' as $$
declare a uuid:=auth.uid();
begin
 if a is null or a=p_actor or not exists(select 1 from public.projects p where p.id=p_project and p.owner_id=a and p.slug='tuktuk-control')
 or not exists(select 1 from auth.users u where u.id=a and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=clock_timestamp())
 then raise exception 'DELEGATED_OWNER_REQUIRED' using errcode='42501';end if;
 if p_enabled is null or p_action is null or p_action not in ('company-profile','company-contract-history','company-journals','company-rename','company-contact','company-contract-terms','company-manual-terms','company-adjust-journal','company-record-journal','driver-summary','driver-wallet','driver-find','ride-list','ride-overview','ride-radar','ride-reference-ready','ride-reference','customer-lookup','customer-register','reservation-ready','reservation-drivers','reservation-list','reservation-create','reservation-proof-points','reservation-confirm','care-ready','care-manual-ready','care-list','care-prepare','care-prepare-manual','care-correct','care-mark-sent','care-confirm','care-publish','care-publish-manual','care-job-detail','care-proof-ticket','direct-ready','direct-drivers','direct-assign')
 then raise exception 'DELEGATED_ACTION_UNKNOWN' using errcode='22023';end if;
 if not p_enabled then
  update app_private.vrixora_delegated_operator_grants_v1 set revoked_at=clock_timestamp()
  where project_id=p_project and actor_id=p_actor and action=p_action and revoked_at is null;
  if found then insert into app_private.vrixora_delegated_operator_audit_v1(project_id,actor_id,action,event,target_id)
   values(p_project,a,p_action,'revoke',p_actor);end if;
  return false;
 end if;
 perform 1 from app_private.vrixora_delegated_release_actions_v1 where action=p_action for share;
 if not found then raise exception 'DELEGATED_ACTION_NOT_RELEASED' using errcode='42501';end if;
 if p_expires_at is null or p_expires_at<=clock_timestamp() or p_expires_at>clock_timestamp()+interval '30 days'
 or exists(select 1 from public.project_members m where m.user_id=p_actor)
 or exists(select 1 from public.projects p where p.owner_id=p_actor)
 or not exists(select 1 from auth.users u where u.id=p_actor and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=clock_timestamp())
 then raise exception 'DELEGATED_IDENTITY_OR_LEASE_INVALID' using errcode='42501';end if;
 insert into app_private.vrixora_delegated_operator_grants_v1(project_id,actor_id,action,expires_at,approved_by)
 values(p_project,p_actor,p_action,p_expires_at,a)
 on conflict(project_id,actor_id,action) do update set expires_at=excluded.expires_at,approved_by=a,approved_at=clock_timestamp(),revoked_at=null;
 insert into app_private.vrixora_delegated_operator_audit_v1(project_id,actor_id,action,event,target_id)
 values(p_project,a,p_action,'grant',p_actor);
 return true;
end $$;


-- Exact scoped native guards. No driver identity is spoofed and no general
-- marketplace.manage is granted. Keep the original operator/driver attested
-- native wallet transaction and notification logic.
do $patch$
declare r record; body text;
begin
 for r in select * from (values
 ('public.admin_marketplace_direct_assignment_ready_v1(uuid)'::regprocedure,
 'perform app_private.require_project_permission(target_project_id,''marketplace.manage'');',
 'if not app_private.vrixora_delegated_operator_scope_matches_v1(target_project_id,array[''direct-ready'',''direct-drivers'',''direct-assign'']) then perform app_private.require_project_permission(target_project_id,''marketplace.manage''); end if;'),
 ('app_private.accept_job_with_attested_actor_v1(uuid,text,uuid,boolean,uuid,uuid,numeric,text,text,boolean)'::regprocedure,
 'perform app_private.require_project_permission(target_admin_project_id,''marketplace.manage'');',
 'if not app_private.vrixora_delegated_operator_scope_matches_v1(target_admin_project_id,array[''direct-assign'']) then perform app_private.require_project_permission(target_admin_project_id,''marketplace.manage''); end if;')
 ) x(signature,needle,replacement)
 loop
  body:=pg_get_functiondef(r.signature);
  if (length(body)-length(replace(body,r.needle,'')))/length(r.needle)<>1 then raise exception 'DELEGATED_DIRECT_GUARD_DRIFT:%',r.signature;end if;
  execute replace(body,r.needle,r.replacement);
 end loop;
end $patch$;
create function public.vrixora_delegated_direct_call_v1(
 p_project uuid,p_action text,p_request uuid,p_args jsonb,p_authorization_ref text default null
) returns jsonb language plpgsql volatile security definer set search_path='' as $$
declare a uuid:=auth.uid();g app_private.vrixora_delegated_operator_grants_v1%rowtype;
 target uuid; required_keys text[]; result jsonb; tx xid8:=pg_current_xact_id();
begin
 if a is null or p_request is null or p_args is null or jsonb_typeof(p_args)<>'object' or pg_column_size(p_args)>8192
 or exists(select 1 from public.project_members m where m.user_id=a)
 or exists(select 1 from public.projects p where p.owner_id=a)
 or not exists(select 1 from auth.users u where u.id=a and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=clock_timestamp())
 then raise exception 'DELEGATED_IDENTITY_REQUIRED' using errcode='42501';end if;
 -- Lock the owner-controlled enable row against concurrent shutdown.
 perform 1 from app_private.vrixora_delegated_console_policy_v1 c join public.projects p on p.id=c.project_id and p.owner_id=c.approved_by
 where c.project_id=p_project and c.enabled and p.slug='tuktuk-control' for share of c;
 if not found then raise exception 'DELEGATED_CONSOLE_DISABLED' using errcode='42501';end if;
 perform 1 from app_private.vrixora_delegated_release_actions_v1 where action=p_action for share;
 if not found then raise exception 'DELEGATED_ACTION_NOT_RELEASED' using errcode='42501';end if;
 -- Lock grant against concurrent revoke/renew; subsequent calls cannot once revoked.
 select * into g from app_private.vrixora_delegated_operator_grants_v1
 where project_id=p_project and actor_id=a and action=p_action for share;
 if not found or g.revoked_at is not null or g.expires_at<=clock_timestamp()
 or not exists(select 1 from public.projects p where p.id=p_project and p.slug='tuktuk-control' and p.owner_id=g.approved_by)
 then raise exception 'DELEGATED_ACTION_DENIED' using errcode='42501';end if;
 -- Exact argument shape; dispatch is static and all ordinary domain constraints
 -- remain in canonical RPCs. No p_project/actor/permission/user override.

 required_keys:=case p_action when 'direct-ready' then array[]::text[] when 'direct-drivers' then array['target_job_id']
 when 'direct-assign' then array['target_job_id','target_driver_user_id','target_vehicle_id','target_expected_price','target_confirmation_channel','target_confirmation_evidence','target_driver_confirmed','target_idempotency_key'] else null end;
 if required_keys is null or not(p_args ?& required_keys) or exists(select 1 from jsonb_object_keys(p_args) k where not k=any(required_keys)) then raise exception 'DELEGATED_ARGUMENTS_INVALID' using errcode='22023';end if;
 if p_action='direct-assign' and (p_authorization_ref is null or length(btrim(p_authorization_ref)) not between 5 and 240 or p_authorization_ref~'[[:cntrl:]]') then raise exception 'DELEGATED_AUTHORIZATION_REFERENCE_REQUIRED' using errcode='22023';end if;
 if p_action<>'direct-assign' and p_authorization_ref is not null then raise exception 'DELEGATED_UNEXPECTED_AUTHORIZATION_REFERENCE' using errcode='22023';end if;
 target:=coalesce(p_args->>'target_job_id',p_request::text)::uuid;
 insert into app_private.vrixora_delegated_operator_audit_v1(project_id,actor_id,action,event,target_id,request_id,authorization_reference)
 values(p_project,a,p_action,'execute',target,p_request,p_authorization_ref);
 insert into app_private.vrixora_delegated_operator_scope_v1 values(pg_backend_pid(),tx,p_project,a,p_action,target);
 case p_action
 when 'direct-ready' then result:=to_jsonb(public.admin_marketplace_direct_assignment_ready_v1(p_project));
 when 'direct-drivers' then result:=public.admin_list_marketplace_direct_assignment_drivers_v1(p_project,target);
 when 'direct-assign' then result:=public.admin_assign_marketplace_job_attested_v1(p_project,target,(p_args->>'target_driver_user_id')::uuid,p_args->>'target_vehicle_id',(p_args->>'target_expected_price')::numeric,p_args->>'target_confirmation_channel',p_args->>'target_confirmation_evidence',(p_args->>'target_driver_confirmed')::boolean,(p_args->>'target_idempotency_key')::uuid);
 else raise exception 'DELEGATED_ACTION_UNKNOWN' using errcode='42501';
 end case;
 delete from app_private.vrixora_delegated_operator_scope_v1 where backend_pid=pg_backend_pid() and transaction_id=tx;
 return result;
end $$;
revoke all on function public.vrixora_delegated_direct_call_v1(uuid,text,uuid,jsonb,text) from public,anon,authenticated,service_role;
grant execute on function public.vrixora_delegated_direct_call_v1(uuid,text,uuid,jsonb,text) to authenticated;
commit;
