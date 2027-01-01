-- SOURCE-ONLY directory and verified contact correction extension.
-- Never install until exact installed definitions and full isolated tests pass.
begin;
set local lock_timeout='3s';
set local statement_timeout='30s';
alter table app_private.vrixora_delegated_operator_grants_v1 drop constraint vrixora_delegated_operator_grants_v1_action_check;
alter table app_private.vrixora_delegated_operator_grants_v1 add constraint vrixora_delegated_operator_grants_v1_action_check check(action in ('company-profile','company-contract-history','company-journals','company-rename','company-contact','company-contract-terms','company-manual-terms','company-adjust-journal','company-record-journal','driver-summary','driver-wallet','driver-find','ride-list','ride-overview','ride-radar','ride-reference-ready','ride-reference','customer-lookup','customer-register','reservation-ready','reservation-drivers','reservation-list','reservation-create','reservation-proof-points','reservation-confirm','care-ready','care-manual-ready','care-list','care-prepare','care-prepare-manual','care-correct','care-mark-sent','care-confirm','care-publish','care-publish-manual','care-job-detail','care-proof-ticket','direct-ready','direct-drivers','direct-assign','support-cancel-customer','support-republish','support-finish','support-cancel-reservation','support-job-state','support-reservation-state','directory-customer-find','directory-customer-summary','directory-driver-contact-state','directory-driver-contact-update','directory-driver-verification'));
create or replace function public.vrixora_owner_set_delegated_action_v1(
 p_project uuid,p_actor uuid,p_action text,p_enabled boolean,p_expires_at timestamptz
) returns boolean language plpgsql security definer set search_path='' as $$
declare a uuid:=auth.uid();
begin
 if a is null or a=p_actor or not exists(select 1 from public.projects p where p.id=p_project and p.owner_id=a and p.slug='tuktuk-control')
 or not exists(select 1 from auth.users u where u.id=a and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=clock_timestamp())
 then raise exception 'DELEGATED_OWNER_REQUIRED' using errcode='42501';end if;
 if p_enabled is null or p_action is null or p_action not in ('company-profile','company-contract-history','company-journals','company-rename','company-contact','company-contract-terms','company-manual-terms','company-adjust-journal','company-record-journal','driver-summary','driver-wallet','driver-find','ride-list','ride-overview','ride-radar','ride-reference-ready','ride-reference','customer-lookup','customer-register','reservation-ready','reservation-drivers','reservation-list','reservation-create','reservation-proof-points','reservation-confirm','care-ready','care-manual-ready','care-list','care-prepare','care-prepare-manual','care-correct','care-mark-sent','care-confirm','care-publish','care-publish-manual','care-job-detail','care-proof-ticket','direct-ready','direct-drivers','direct-assign','support-cancel-customer','support-republish','support-finish','support-cancel-reservation','support-job-state','support-reservation-state','directory-customer-find','directory-customer-summary','directory-driver-contact-state','directory-driver-contact-update','directory-driver-verification')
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


-- Preserve native scope/legacy authorization and canonical profile update.
do $directory_guards$
declare r record; original text;
begin
 for r in select * from (values
 ('public.admin_get_marketplace_customer_360(uuid,uuid)'::regprocedure,
 'perform app_private.require_project_permission(target_project_id, ''marketplace.view'');'||chr(10)||'  perform app_private.require_project_permission(target_project_id, ''customers.view'');',
 'if not app_private.vrixora_delegated_operator_scope_matches_v1(target_project_id,array[''directory-customer-summary'']) then perform app_private.require_project_permission(target_project_id,''marketplace.view'');perform app_private.require_project_permission(target_project_id,''customers.view'');end if;'),
 ('public.admin_list_marketplace_customers_v2(uuid,text,text,integer,timestamptz,bigint,uuid)'::regprocedure,
 'perform app_private.require_project_permission('||chr(10)||'    target_project_id,'||chr(10)||'    ''marketplace.view'''||chr(10)||'  );'||chr(10)||chr(10)||'  perform app_private.require_project_permission('||chr(10)||'    target_project_id,'||chr(10)||'    ''customers.view'''||chr(10)||'  );',
 'if not app_private.vrixora_delegated_operator_scope_matches_v1(target_project_id,array[''directory-customer-find'']) then perform app_private.require_project_permission(target_project_id,''marketplace.view'');perform app_private.require_project_permission(target_project_id,''customers.view'');end if;'),
 ('public.admin_update_marketplace_driver_contact_v1(uuid,uuid,text,text,text)'::regprocedure,
 'perform app_private.require_project_permission(target_project_id,''marketplace.manage'');',
 'if not app_private.vrixora_delegated_operator_scope_matches_v1(target_project_id,array[''directory-driver-contact-update'']) then perform app_private.require_project_permission(target_project_id,''marketplace.manage'');end if;'),
 ('public.admin_get_marketplace_driver_verifications_v1(uuid,uuid[])'::regprocedure,
 'perform app_private.require_project_permission(target_project_id,''marketplace.view'');',
 'if not app_private.vrixora_delegated_operator_scope_matches_v1(target_project_id,array[''directory-driver-verification'']) then perform app_private.require_project_permission(target_project_id,''marketplace.view'');end if;')
 ) x(signature,needle,replacement)
 loop
  original:=pg_get_functiondef(r.signature);
  if (length(original)-length(replace(original,r.needle,'')))/length(r.needle)<>1 then raise exception 'DELEGATED_DIRECTORY_GUARD_DRIFT:%',r.signature;end if;
  execute replace(original,r.needle,r.replacement);
 end loop;
end $directory_guards$;
create function public.vrixora_delegated_directory_call_v1(
 p_project uuid,p_action text,p_request uuid,p_args jsonb,p_authorization_ref text default null
) returns jsonb language plpgsql volatile security definer set search_path='' as $$
declare a uuid:=auth.uid();g app_private.vrixora_delegated_operator_grants_v1%rowtype;
 target uuid; required_keys text[]; result jsonb; current_profile public.profiles%rowtype; why text; tx xid8:=pg_current_xact_id();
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
 required_keys:=case p_action
 when 'directory-customer-find' then array['target_query','target_limit','target_before_created_at','target_before_customer_id']
 when 'directory-customer-summary' then array['target_customer_id']
 when 'directory-driver-contact-state' then array['target_driver_id']
 when 'directory-driver-contact-update' then array['target_driver_id','target_expected_name','target_expected_phone','target_new_name','target_new_phone','target_reason','target_identity_confirmed']
 when 'directory-driver-verification' then array['target_driver_id'] else null end;
 if required_keys is null or not(p_args ?& required_keys) or exists(select 1 from jsonb_object_keys(p_args) k where not k=any(required_keys))
 then raise exception 'DELEGATED_DIRECTORY_ARGUMENTS_INVALID' using errcode='22023';end if;
 if p_action='directory-driver-contact-update' then
  why:=nullif(btrim(p_args->>'target_reason'),'');
  if p_args->'target_identity_confirmed' is distinct from 'true'::jsonb or why is null or length(why) not between 5 and 300 or why~'[[:cntrl:]]'
  or p_authorization_ref is null or length(btrim(p_authorization_ref)) not between 5 and 240 or p_authorization_ref~'[[:cntrl:]]'
  then raise exception 'DELEGATED_DIRECTORY_IDENTITY_EVIDENCE_REQUIRED' using errcode='22023';end if;
 elsif p_authorization_ref is not null then raise exception 'DELEGATED_UNEXPECTED_AUTHORIZATION_REFERENCE' using errcode='22023';end if;
 target:=coalesce(p_args->>'target_customer_id',p_args->>'target_driver_id',p_request::text)::uuid;
 if p_action='directory-customer-find' then
  if p_args->>'target_query' is null or length(btrim(p_args->>'target_query')) not between 3 and 80 or p_args->>'target_query'~'[[:cntrl:]]'
  or jsonb_typeof(p_args->'target_limit') is distinct from 'number' or (p_args->>'target_limit')::integer not between 1 and 50
  then raise exception 'DELEGATED_DIRECTORY_ARGUMENTS_INVALID' using errcode='22023';end if;
 elsif p_action='directory-customer-summary' then
  if p_args->>'target_customer_id' is null or exists(select 1 from public.marketplace_admin_test_customers c where c.project_id=p_project and c.customer_id=target)
  then raise exception 'DELEGATED_DIRECTORY_CUSTOMER_NOT_ELIGIBLE' using errcode='22023';end if;
 else
  if p_args->>'target_driver_id' is null or not exists(select 1 from public.driver_profiles d where d.project_id=p_project and d.user_id=target)
  then raise exception 'DRIVER_NOT_FOUND' using errcode='P0002';end if;
 end if;
 if p_action='directory-driver-contact-update' then
  -- Native profiles are global: do not perform a cross-tenant edit.
  if exists(select 1 from public.driver_profiles d where d.user_id=target and d.project_id<>p_project)
  or exists(select 1 from public.project_members m where m.user_id=target and m.project_id<>p_project)
  or exists(select 1 from public.projects p where p.owner_id=target)
  then raise exception 'DELEGATED_DIRECTORY_CROSS_PROJECT_PROFILE' using errcode='42501';end if;
  select * into current_profile from public.profiles p where p.id=target for update;
  if not found or current_profile.display_name is distinct from p_args->>'target_expected_name' or current_profile.phone is distinct from p_args->>'target_expected_phone'
  then raise exception 'DELEGATED_DIRECTORY_CONTACT_CHANGED' using errcode='22023';end if;
 end if;
 insert into app_private.vrixora_delegated_operator_audit_v1(project_id,actor_id,action,event,target_id,request_id,authorization_reference)
 values(p_project,a,p_action,'execute',target,p_request,p_authorization_ref);
 insert into app_private.vrixora_delegated_operator_scope_v1 values(pg_backend_pid(),tx,p_project,a,p_action,target);
 case p_action
 when 'directory-customer-find' then select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc,x.customer_id desc),'[]'::jsonb) into result
 from public.admin_list_marketplace_customers_v2(p_project,p_args->>'target_query','recent',(p_args->>'target_limit')::integer,(p_args->>'target_before_created_at')::timestamptz,null,(p_args->>'target_before_customer_id')::uuid) x;
 when 'directory-customer-summary' then result:=public.admin_get_marketplace_customer_360(p_project,target);
 if result is null then raise exception 'CUSTOMER_NOT_FOUND' using errcode='P0002';end if;
 result:=jsonb_set(result,'{customer}',(result->'customer')-'email');
 when 'directory-driver-contact-state' then select jsonb_build_object('driver_id',d.user_id,'display_name',p.display_name,'phone',p.phone,'status',d.status,'cross_project',exists(select 1 from public.driver_profiles x where x.user_id=d.user_id and x.project_id<>p_project) or exists(select 1 from public.project_members m where m.user_id=d.user_id and m.project_id<>p_project) or exists(select 1 from public.projects pr where pr.owner_id=d.user_id)) into result from public.driver_profiles d join public.profiles p on p.id=d.user_id where d.project_id=p_project and d.user_id=target;
 when 'directory-driver-contact-update' then result:=public.admin_update_marketplace_driver_contact_v1(p_project,target,p_args->>'target_new_name',p_args->>'target_new_phone',why);
 when 'directory-driver-verification' then select to_jsonb(x) into result from public.admin_get_marketplace_driver_verifications_v1(p_project,array[target]) x;
 else raise exception 'DELEGATED_ACTION_UNKNOWN' using errcode='42501';
 end case;
 delete from app_private.vrixora_delegated_operator_scope_v1 where backend_pid=pg_backend_pid() and transaction_id=tx;
 return result;
end $$;
revoke all on function public.vrixora_delegated_directory_call_v1(uuid,text,uuid,jsonb,text) from public,anon,authenticated,service_role;
grant execute on function public.vrixora_delegated_directory_call_v1(uuid,text,uuid,jsonb,text) to authenticated;
commit;
