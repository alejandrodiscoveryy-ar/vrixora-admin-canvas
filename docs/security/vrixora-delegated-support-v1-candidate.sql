-- SOURCE-ONLY support extension. No release, grants or production data changes.
-- Never install until exact installed definitions and full isolated tests pass.
begin;
set local lock_timeout='3s';
set local statement_timeout='30s';
alter table app_private.vrixora_delegated_operator_grants_v1 drop constraint vrixora_delegated_operator_grants_v1_action_check;
alter table app_private.vrixora_delegated_operator_grants_v1 add constraint vrixora_delegated_operator_grants_v1_action_check check(action in ('company-profile','company-contract-history','company-journals','company-rename','company-contact','company-contract-terms','company-manual-terms','company-adjust-journal','company-record-journal','driver-summary','driver-wallet','driver-find','ride-list','ride-overview','ride-radar','ride-reference-ready','ride-reference','customer-lookup','customer-register','reservation-ready','reservation-drivers','reservation-list','reservation-create','reservation-proof-points','reservation-confirm','care-ready','care-manual-ready','care-list','care-prepare','care-prepare-manual','care-correct','care-mark-sent','care-confirm','care-publish','care-publish-manual','care-job-detail','care-proof-ticket','direct-ready','direct-drivers','direct-assign','support-cancel-customer','support-republish','support-finish','support-cancel-reservation','support-job-state','support-reservation-state'));
create or replace function public.vrixora_owner_set_delegated_action_v1(
 p_project uuid,p_actor uuid,p_action text,p_enabled boolean,p_expires_at timestamptz
) returns boolean language plpgsql security definer set search_path='' as $$
declare a uuid:=auth.uid();
begin
 if a is null or a=p_actor or not exists(select 1 from public.projects p where p.id=p_project and p.owner_id=a and p.slug='tuktuk-control')
 or not exists(select 1 from auth.users u where u.id=a and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=clock_timestamp())
 then raise exception 'DELEGATED_OWNER_REQUIRED' using errcode='42501';end if;
 if p_enabled is null or p_action is null or p_action not in ('company-profile','company-contract-history','company-journals','company-rename','company-contact','company-contract-terms','company-manual-terms','company-adjust-journal','company-record-journal','driver-summary','driver-wallet','driver-find','ride-list','ride-overview','ride-radar','ride-reference-ready','ride-reference','customer-lookup','customer-register','reservation-ready','reservation-drivers','reservation-list','reservation-create','reservation-proof-points','reservation-confirm','care-ready','care-manual-ready','care-list','care-prepare','care-prepare-manual','care-correct','care-mark-sent','care-confirm','care-publish','care-publish-manual','care-job-detail','care-proof-ticket','direct-ready','direct-drivers','direct-assign','support-cancel-customer','support-republish','support-finish','support-cancel-reservation','support-job-state','support-reservation-state')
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


-- Preserve native guards, limited to explicit, transaction-bound actions.
do $support_guards$
declare r record; original text;
begin
 for r in select * from (values
 ('public.admin_cancel_assisted_marketplace_job(uuid,uuid,text,text,uuid)'::regprocedure,
 'v_actor:=app_private.require_project_permission(target_project_id,''marketplace.manage'');'||chr(10)||'  perform app_private.require_project_permission(target_project_id,''customers.view'');',
 'if app_private.vrixora_delegated_operator_scope_matches_v1(target_project_id,array[''support-cancel-customer'']) then v_actor:=auth.uid(); else v_actor:=app_private.require_project_permission(target_project_id,''marketplace.manage''); perform app_private.require_project_permission(target_project_id,''customers.view''); end if;'),
 ('public.admin_republish_marketplace_job(uuid,uuid,uuid)'::regprocedure,
 'actor:=app_private.require_project_permission(target_project_id,''marketplace.manage'');',
 'if app_private.vrixora_delegated_operator_scope_matches_v1(target_project_id,array[''support-republish'']) then actor:=auth.uid(); else actor:=app_private.require_project_permission(target_project_id,''marketplace.manage'');end if;'),
 ('public.admin_finish_marketplace_job(uuid,text,uuid)'::regprocedure,
 'actor:=app_private.require_project_permission(pid,''marketplace.manage'');'||chr(10)||'  perform app_private.require_project_permission(pid,''payments.manage'');',
 'if app_private.vrixora_delegated_operator_scope_matches_v1(pid,array[''support-finish'']) then actor:=auth.uid(); else actor:=app_private.require_project_permission(pid,''marketplace.manage'');perform app_private.require_project_permission(pid,''payments.manage'');end if;'),
 ('app_private.marketplace_scheduled_admin_actor(uuid)'::regprocedure,
 '''reservation-ready'',''reservation-drivers'',''reservation-list'',''reservation-create'',''reservation-proof-points'',''reservation-confirm''',
 '''reservation-ready'',''reservation-drivers'',''reservation-list'',''reservation-create'',''reservation-proof-points'',''reservation-confirm'',''support-cancel-reservation''')
 ) x(signature,needle,replacement)
 loop
  original:=pg_get_functiondef(r.signature);
  if (length(original)-length(replace(original,r.needle,'')))/length(r.needle)<>1 then raise exception 'DELEGATED_SUPPORT_GUARD_DRIFT:%',r.signature;end if;
  execute replace(original,r.needle,r.replacement);
 end loop;
end $support_guards$;
create function public.vrixora_delegated_support_call_v1(
 p_project uuid,p_action text,p_request uuid,p_args jsonb,p_authorization_ref text default null
) returns jsonb language plpgsql volatile security definer set search_path='' as $$
declare a uuid:=auth.uid();g app_private.vrixora_delegated_operator_grants_v1%rowtype;
 target uuid; required_keys text[]; result jsonb; j public.jobs%rowtype; reserved app_private.marketplace_scheduled_assignments%rowtype; reason text; evidence text; audit_ref text; tx xid8:=pg_current_xact_id();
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
 -- Every support write requires exact recent state and separate actual
 -- attestation; no generic cancel/finish, no invented customer consent.
 required_keys:=case p_action
 when 'support-job-state' then array['target_job_id']
 when 'support-reservation-state' then array['target_reservation_id']
 when 'support-cancel-customer' then array['target_job_id','target_expected_status','target_expected_version','target_expected_price','target_reason','target_evidence','target_attested','target_idempotency_key']
 when 'support-republish' then array['target_job_id','target_expected_status','target_expected_version','target_expected_price','target_reason','target_evidence','target_attested','target_idempotency_key']
 when 'support-finish' then array['target_job_id','target_expected_status','target_expected_version','target_expected_price','target_driver_id','target_reason','target_evidence','target_attested','target_idempotency_key']
 when 'support-cancel-reservation' then array['target_reservation_id','target_expected_status','target_expected_price','target_expected_pickup_at','target_driver_id','target_reason','target_evidence','target_attested']
 else null end;
 if required_keys is null or not (p_args ?& required_keys) or exists(select 1 from jsonb_object_keys(p_args) k where not k=any(required_keys)) then raise exception 'DELEGATED_SUPPORT_ARGUMENTS_INVALID' using errcode='22023';end if;
 if p_action in ('support-job-state','support-reservation-state') then
  if p_authorization_ref is not null then raise exception 'DELEGATED_UNEXPECTED_AUTHORIZATION_REFERENCE' using errcode='22023';end if;
  target:=coalesce(p_args->>'target_job_id',p_args->>'target_reservation_id')::uuid;
  if target is null then raise exception 'DELEGATED_SUPPORT_ARGUMENTS_INVALID' using errcode='22023';end if;
  if p_action='support-job-state' then
   select jsonb_build_object('job_id',x.id,'status',x.status,'state_version',x.state_version,'price_cup',x.final_price,'driver_id',x.assigned_driver_user_id,'origin',r.origin_text,'destination',r.destination_text,'assisted',exists(select 1 from public.marketplace_admin_care_jobs c where c.project_id=p_project and c.job_id=x.id)) into result
   from public.jobs x join public.service_requests r on r.project_id=x.project_id and r.id=x.service_request_id
   where x.project_id=p_project and x.id=target and not x.is_test and x.test_deleted_at is null and x.service_code='passenger';
  else
   -- A reservation lookup is not a route-proof opportunity; independent
   -- pilot actor permission remains required, with no blanket access.
   if not app_private.marketplace_scheduled_pilot_member(p_project,a,'admin') then raise exception 'SCHEDULED_PILOT_NOT_AUTHORIZED' using errcode='42501';end if;
   select jsonb_build_object('reservation_id',x.id,'status',x.status,'price_cup',x.price_cup,'pickup_at',x.pickup_at,'driver_id',x.driver_id) into result
   from app_private.marketplace_scheduled_assignments x where x.project_id=p_project and x.id=target;
  end if;
  if result is null then raise exception 'DELEGATED_SUPPORT_NOT_FOUND' using errcode='P0002';end if;
  insert into app_private.vrixora_delegated_operator_audit_v1(project_id,actor_id,action,event,target_id,request_id)
  values(p_project,a,p_action,'execute',target,p_request);
  return result;
 end if;
 if p_args->'target_attested' is distinct from 'true'::jsonb then raise exception 'DELEGATED_SUPPORT_ATTESTATION_REQUIRED' using errcode='22023';end if;
 reason:=nullif(btrim(p_args->>'target_reason'),'');evidence:=nullif(btrim(p_args->>'target_evidence'),'');
 if reason is null or length(reason) not between 8 and 300 or reason~'[[:cntrl:]]' or evidence is null or length(evidence) not between 8 and 120 or evidence~'[[:cntrl:]]'
 or p_authorization_ref is null or length(btrim(p_authorization_ref)) not between 5 and 100 or p_authorization_ref~'[[:cntrl:]]' then raise exception 'DELEGATED_SUPPORT_EVIDENCE_REQUIRED' using errcode='22023';end if;
 audit_ref:=btrim(p_authorization_ref)||' | motivo: '||reason||' | evidencia: '||evidence;
 if length(audit_ref)>240 then raise exception 'DELEGATED_SUPPORT_EVIDENCE_INVALID' using errcode='22023';end if;
 target:=coalesce(p_args->>'target_job_id',p_args->>'target_reservation_id')::uuid;
 if target is null or jsonb_typeof(p_args->'target_expected_price') is distinct from 'number' then raise exception 'DELEGATED_SUPPORT_ARGUMENTS_INVALID' using errcode='22023';end if;
 if p_action='support-cancel-reservation' then
  select * into reserved from app_private.marketplace_scheduled_assignments x where x.project_id=p_project and x.id=target for update;
  if not found or reserved.status is distinct from p_args->>'target_expected_status' or reserved.status not in ('pending','accepted')
  or reserved.price_cup is distinct from (p_args->>'target_expected_price')::numeric
  or reserved.pickup_at is distinct from (p_args->>'target_expected_pickup_at')::timestamptz
  or reserved.driver_id is distinct from (p_args->>'target_driver_id')::uuid or reserved.pickup_at<=clock_timestamp()
  then raise exception 'DELEGATED_SUPPORT_RESERVATION_CHANGED' using errcode='22023';end if;
 else
  if jsonb_typeof(p_args->'target_expected_version') is distinct from 'number' or p_args->>'target_idempotency_key' is null
  then raise exception 'DELEGATED_SUPPORT_ARGUMENTS_INVALID' using errcode='22023';end if;
  select * into j from public.jobs x where x.project_id=p_project and x.id=target for update;
  if not found or j.is_test or j.test_deleted_at is not null or j.service_code<>'passenger'
  or j.status is distinct from p_args->>'target_expected_status'
  or j.state_version is distinct from (p_args->>'target_expected_version')::bigint
  or j.final_price is distinct from (p_args->>'target_expected_price')::numeric
  then raise exception 'DELEGATED_SUPPORT_JOB_CHANGED' using errcode='22023';end if;
  if p_action='support-finish' and (j.status<>'in_progress' or j.assigned_driver_user_id is distinct from (p_args->>'target_driver_id')::uuid or j.assigned_driver_user_id is null)
  then raise exception 'DELEGATED_SUPPORT_FINISH_REQUIRES_COMPLETED_SERVICE' using errcode='22023';end if;
  if p_action='support-republish' and (j.status not in ('published','expired') or j.assigned_driver_user_id is not null or j.assigned_vehicle_id is not null)
  then raise exception 'DELEGATED_SUPPORT_REPUBLISH_NOT_ALLOWED' using errcode='22023';end if;
  if p_action='support-cancel-customer' and j.status not in ('published','accepted','en_route','pickup')
  then raise exception 'DELEGATED_SUPPORT_CANCEL_NOT_ALLOWED' using errcode='22023';end if;
 end if;
 insert into app_private.vrixora_delegated_operator_audit_v1(project_id,actor_id,action,event,target_id,request_id,authorization_reference)
 values(p_project,a,p_action,'execute',target,p_request,audit_ref);
 insert into app_private.vrixora_delegated_operator_scope_v1 values(pg_backend_pid(),tx,p_project,a,p_action,target);
 case p_action
 when 'support-cancel-customer' then result:=public.admin_cancel_assisted_marketplace_job(p_project,target,j.status,reason,(p_args->>'target_idempotency_key')::uuid);
 when 'support-republish' then result:=public.admin_republish_marketplace_job(p_project,target,(p_args->>'target_idempotency_key')::uuid);
 when 'support-finish' then select jsonb_build_object('job_id',x.id,'status',x.status,'final_price',x.final_price,'driver_user_id',x.assigned_driver_user_id) into result from public.admin_finish_marketplace_job(target,reason,(p_args->>'target_idempotency_key')::uuid) x;
 when 'support-cancel-reservation' then result:=public.admin_cancel_marketplace_scheduled_assignment(p_project,target);
 else raise exception 'DELEGATED_ACTION_UNKNOWN' using errcode='42501';
 end case;
 delete from app_private.vrixora_delegated_operator_scope_v1 where backend_pid=pg_backend_pid() and transaction_id=tx;
 return result;
end $$;
revoke all on function public.vrixora_delegated_support_call_v1(uuid,text,uuid,jsonb,text) from public,anon,authenticated,service_role;
grant execute on function public.vrixora_delegated_support_call_v1(uuid,text,uuid,jsonb,text) to authenticated;
commit;
