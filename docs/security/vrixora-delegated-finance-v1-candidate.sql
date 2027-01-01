-- SOURCE-ONLY finance extension. No release, grants or financial data changes.
-- Never install until exact installed definitions and full isolated tests pass.
begin;
set local lock_timeout='3s';
set local statement_timeout='30s';
alter table app_private.vrixora_delegated_operator_grants_v1 drop constraint vrixora_delegated_operator_grants_v1_action_check;
alter table app_private.vrixora_delegated_operator_grants_v1 add constraint vrixora_delegated_operator_grants_v1_action_check check(action in ('company-profile','company-contract-history','company-journals','company-rename','company-contact','company-contract-terms','company-manual-terms','company-adjust-journal','company-record-journal','driver-summary','driver-wallet','driver-find','ride-list','ride-overview','ride-radar','ride-reference-ready','ride-reference','customer-lookup','customer-register','reservation-ready','reservation-drivers','reservation-list','reservation-create','reservation-proof-points','reservation-confirm','care-ready','care-manual-ready','care-list','care-prepare','care-prepare-manual','care-correct','care-mark-sent','care-confirm','care-publish','care-publish-manual','care-job-detail','care-proof-ticket','direct-ready','direct-drivers','direct-assign','support-cancel-customer','support-republish','support-finish','support-cancel-reservation','support-job-state','support-reservation-state','finance-topup-list','finance-topup-state','finance-confirm-verified-topup'));
create or replace function public.vrixora_owner_set_delegated_action_v1(
 p_project uuid,p_actor uuid,p_action text,p_enabled boolean,p_expires_at timestamptz
) returns boolean language plpgsql security definer set search_path='' as $$
declare a uuid:=auth.uid();
begin
 if a is null or a=p_actor or not exists(select 1 from public.projects p where p.id=p_project and p.owner_id=a and p.slug='tuktuk-control')
 or not exists(select 1 from auth.users u where u.id=a and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=clock_timestamp())
 then raise exception 'DELEGATED_OWNER_REQUIRED' using errcode='42501';end if;
 if p_enabled is null or p_action is null or p_action not in ('company-profile','company-contract-history','company-journals','company-rename','company-contact','company-contract-terms','company-manual-terms','company-adjust-journal','company-record-journal','driver-summary','driver-wallet','driver-find','ride-list','ride-overview','ride-radar','ride-reference-ready','ride-reference','customer-lookup','customer-register','reservation-ready','reservation-drivers','reservation-list','reservation-create','reservation-proof-points','reservation-confirm','care-ready','care-manual-ready','care-list','care-prepare','care-prepare-manual','care-correct','care-mark-sent','care-confirm','care-publish','care-publish-manual','care-job-detail','care-proof-ticket','direct-ready','direct-drivers','direct-assign','support-cancel-customer','support-republish','support-finish','support-cancel-reservation','support-job-state','support-reservation-state','finance-topup-list','finance-topup-state','finance-confirm-verified-topup')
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


-- A finance lease is not a bank-proof verification. The owner must have
-- separately verified the specific real bank transfer and instructed credit.
-- Do not install before the native global reference uniqueness protection.
do $finance_preflight$
begin
 if to_regprocedure('app_private.marketplace_assert_unique_topup_bank_reference_v1(uuid,uuid,text)') is null
 or to_regclass('app_private.marketplace_topup_received_reference_normalized_v1') is null
 then raise exception 'DELEGATED_FINANCE_REQUIRES_NATIVE_BANK_REFERENCE_GUARD';end if;
end $finance_preflight$;
do $finance_guards$
declare r record; original text;
begin
 for r in select * from (values
 ('public.admin_list_marketplace_topups(uuid,text,integer,timestamptz,uuid)'::regprocedure,
 'perform app_private.require_project_permission(target_project_id,''marketplace.view''); perform app_private.require_project_permission(target_project_id,''payments.view'');',
 'if not app_private.vrixora_delegated_operator_scope_matches_v1(target_project_id,array[''finance-topup-list'']) then perform app_private.require_project_permission(target_project_id,''marketplace.view'');perform app_private.require_project_permission(target_project_id,''payments.view'');end if;'),
 ('public.admin_confirm_marketplace_topup_with_reference(uuid,uuid,uuid,text)'::regprocedure,
 'actor := app_private.require_project_permission(target_project_id, ''payments.manage'');',
 'if app_private.vrixora_delegated_operator_scope_matches_v1(target_project_id,array[''finance-confirm-verified-topup'']) then actor:=auth.uid();else actor := app_private.require_project_permission(target_project_id, ''payments.manage'');end if;'),
 ('public.admin_confirm_marketplace_topup(uuid,uuid,uuid)'::regprocedure,
 'actor:=app_private.require_project_permission('||chr(10)||'    target_project_id,'||chr(10)||'    ''payments.manage'''||chr(10)||'  );',
 'if app_private.vrixora_delegated_operator_scope_matches_v1(target_project_id,array[''finance-confirm-verified-topup'']) then actor:=auth.uid();else actor:=app_private.require_project_permission(target_project_id,''payments.manage'');end if;')
 ) x(signature,needle,replacement)
 loop
  original:=pg_get_functiondef(r.signature);
  if (length(original)-length(replace(original,r.needle,'')))/length(r.needle)<>1 then raise exception 'DELEGATED_FINANCE_GUARD_DRIFT:%',r.signature;end if;
  execute replace(original,r.needle,r.replacement);
 end loop;
end $finance_guards$;
create function public.vrixora_delegated_finance_call_v1(
 p_project uuid,p_action text,p_request uuid,p_args jsonb,p_authorization_ref text default null
) returns jsonb language plpgsql volatile security definer set search_path='' as $$
declare a uuid:=auth.uid();g app_private.vrixora_delegated_operator_grants_v1%rowtype;
 target uuid; required_keys text[]; result jsonb; t public.topups%rowtype; evidence text; audit_ref text; bank_ref text; tx xid8:=pg_current_xact_id();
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
 when 'finance-topup-list' then array['target_limit','target_before_requested_at','target_before_topup_id']
 when 'finance-topup-state' then array['target_topup_id']
 when 'finance-confirm-verified-topup' then array['target_topup_id','target_user_id','target_amount_cup','target_bank_reference','target_evidence_reference','target_bank_verified_by_owner','target_idempotency_key']
 else null end;
 if required_keys is null or not(p_args ?& required_keys) or exists(select 1 from jsonb_object_keys(p_args) k where not k=any(required_keys))
 then raise exception 'DELEGATED_FINANCE_ARGUMENTS_INVALID' using errcode='22023';end if;
 target:=coalesce(p_args->>'target_topup_id',p_request::text)::uuid;
 if p_action='finance-topup-list' then
  if p_authorization_ref is not null or jsonb_typeof(p_args->'target_limit') is distinct from 'number' or (p_args->>'target_limit')::integer not between 1 and 50
  then raise exception 'DELEGATED_FINANCE_ARGUMENTS_INVALID' using errcode='22023';end if;
  insert into app_private.vrixora_delegated_operator_audit_v1(project_id,actor_id,action,event,target_id,request_id)
  values(p_project,a,p_action,'execute',target,p_request);
  insert into app_private.vrixora_delegated_operator_scope_v1 values(pg_backend_pid(),tx,p_project,a,p_action,target);
  select coalesce(jsonb_agg(jsonb_build_object('topup_id',x.topup_id,'user_id',x.user_id,'driver_display_name',x.driver_display_name,'amount',x.amount,'currency',x.currency,'status',x.status,'method',x.method,'requested_at',x.requested_at) order by x.requested_at desc,x.topup_id desc),'[]'::jsonb) into result
  from public.admin_list_marketplace_topups(p_project,'requested',(p_args->>'target_limit')::integer,(p_args->>'target_before_requested_at')::timestamptz,(p_args->>'target_before_topup_id')::uuid) x;
  delete from app_private.vrixora_delegated_operator_scope_v1 where backend_pid=pg_backend_pid() and transaction_id=tx;
  return result;
 end if;
 if p_args->>'target_topup_id' is null then raise exception 'DELEGATED_FINANCE_ARGUMENTS_INVALID' using errcode='22023';end if;
 if p_action='finance-topup-state' then
  if p_authorization_ref is not null then raise exception 'DELEGATED_UNEXPECTED_AUTHORIZATION_REFERENCE' using errcode='22023';end if;
  select jsonb_build_object('topup_id',x.id,'user_id',x.user_id,'driver_display_name',p.display_name,'amount',x.amount,'currency',x.currency,'status',x.status,'method',x.method,'ledger_id',x.ledger_transaction_id,'received_bank_reference',v.payment_reference) into result
  from public.topups x join public.profiles p on p.id=x.user_id left join app_private.marketplace_topup_received_references v on v.project_id=x.project_id and v.topup_id=x.id
  where x.project_id=p_project and x.id=target;
  if result is null then raise exception 'TOPUP_NOT_FOUND' using errcode='P0002';end if;
  insert into app_private.vrixora_delegated_operator_audit_v1(project_id,actor_id,action,event,target_id,request_id)
  values(p_project,a,p_action,'execute',target,p_request);
  return result;
 end if;
 -- Strict transfer only; no cash, manual wallet edit, refund, reconciliation
 -- or reference-free legacy credit. Owner action-time instruction is required.
 if p_action<>'finance-confirm-verified-topup' or p_args->'target_bank_verified_by_owner' is distinct from 'true'::jsonb
 or jsonb_typeof(p_args->'target_amount_cup') is distinct from 'number'
 or (p_args->>'target_amount_cup')::numeric<=0 or (p_args->>'target_amount_cup')::numeric<>round((p_args->>'target_amount_cup')::numeric,2)
 or p_args->>'target_user_id' is null or p_args->>'target_idempotency_key' is null
 then raise exception 'DELEGATED_FINANCE_BANK_ATTESTATION_REQUIRED' using errcode='22023';end if;
 bank_ref:=nullif(btrim(p_args->>'target_bank_reference'),'');evidence:=nullif(btrim(p_args->>'target_evidence_reference'),'');
 if bank_ref is null or bank_ref!~'^[A-Za-z0-9 -]{6,80}$' or length(regexp_replace(bank_ref,'[^A-Za-z0-9]','','g'))<6
 or evidence is null or length(evidence) not between 8 and 100 or evidence~'[[:cntrl:]]'
 or p_authorization_ref is null or length(btrim(p_authorization_ref)) not between 5 and 100 or p_authorization_ref~'[[:cntrl:]]'
 then raise exception 'DELEGATED_FINANCE_EVIDENCE_REQUIRED' using errcode='22023';end if;
 audit_ref:=btrim(p_authorization_ref)||' | evidencia bancaria verificada: '||evidence;
 if length(audit_ref)>240 then raise exception 'DELEGATED_FINANCE_EVIDENCE_INVALID' using errcode='22023';end if;
 select * into t from public.topups x where x.project_id=p_project and x.id=target for update;
 if not found or t.status<>'requested' or t.method<>'transfer' or t.currency<>'CUP' or t.user_id is distinct from (p_args->>'target_user_id')::uuid or t.amount is distinct from (p_args->>'target_amount_cup')::numeric
 then raise exception 'DELEGATED_FINANCE_TOPUP_CHANGED' using errcode='22023';end if;
 insert into app_private.vrixora_delegated_operator_audit_v1(project_id,actor_id,action,event,target_id,request_id,authorization_reference)
 values(p_project,a,p_action,'execute',target,p_request,audit_ref);
 insert into app_private.vrixora_delegated_operator_scope_v1 values(pg_backend_pid(),tx,p_project,a,p_action,target);
 select jsonb_build_object('topup_id',x.id,'user_id',x.user_id,'amount',x.amount,'currency',x.currency,'status',x.status,'ledger_id',x.ledger_transaction_id) into result
 from public.admin_confirm_marketplace_topup_with_reference(p_project,target,(p_args->>'target_idempotency_key')::uuid,bank_ref) x;
 delete from app_private.vrixora_delegated_operator_scope_v1 where backend_pid=pg_backend_pid() and transaction_id=tx;
 return result;
end $$;
revoke all on function public.vrixora_delegated_finance_call_v1(uuid,text,uuid,jsonb,text) from public,anon,authenticated,service_role;
grant execute on function public.vrixora_delegated_finance_call_v1(uuid,text,uuid,jsonb,text) to authenticated;
commit;
