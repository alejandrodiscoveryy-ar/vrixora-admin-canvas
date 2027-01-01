-- SOURCE-ONLY CANDIDATE. Not an executable production migration. No identities,
-- project membership roles, credentials, default grants or policy activation.
-- Review against installed definitions, and test full canonical stack before
-- converting this to a migration. auth.uid() is never set by these functions.
begin;
set local lock_timeout='3s';
set local statement_timeout='30s';
-- Release registry is distinct from owner leases; it is never writable from
-- the client/owner RPC. No actions are released merely by installing code.
create table app_private.vrixora_delegated_release_actions_v1 (
 action text primary key,
 released_at timestamptz not null default clock_timestamp(),
 release_reference text not null check(length(btrim(release_reference)) between 8 and 240)
);
alter table app_private.vrixora_delegated_release_actions_v1 enable row level security;
revoke all on app_private.vrixora_delegated_release_actions_v1 from public,anon,authenticated,service_role;
create function app_private.vrixora_delegated_release_allows_v1(p_action text) returns boolean
language sql stable security definer set search_path='' as $$
 select exists(select 1 from app_private.vrixora_delegated_release_actions_v1 r where r.action=p_action)
$$;
revoke all on function app_private.vrixora_delegated_release_allows_v1(text) from public,anon,authenticated,service_role;
create table app_private.vrixora_delegated_console_policy_v1 (
 project_id uuid primary key references public.projects(id),
 enabled boolean not null default false,
 approved_by uuid not null references auth.users(id),
 changed_at timestamptz not null default clock_timestamp()
);
alter table app_private.vrixora_delegated_console_policy_v1 enable row level security;
revoke all on app_private.vrixora_delegated_console_policy_v1 from public,anon,authenticated,service_role;
create table app_private.vrixora_delegated_operator_grants_v1 (
 project_id uuid not null references public.projects(id),
 actor_id uuid not null references auth.users(id),
 action text not null check(action in (
  'company-profile','company-contract-history','company-journals','company-rename',
  'company-contact','company-contract-terms','company-manual-terms',
  'company-adjust-journal','company-record-journal','driver-summary','driver-wallet')),
 expires_at timestamptz not null,
 approved_by uuid not null references auth.users(id),
 approved_at timestamptz not null default clock_timestamp(),
 revoked_at timestamptz,
 primary key(project_id,actor_id,action)
);
create table app_private.vrixora_delegated_operator_audit_v1 (
 id bigint generated always as identity primary key,
 project_id uuid not null references public.projects(id),
 actor_id uuid not null,
 action text not null,
 event text not null check(event in ('grant','revoke','execute','enable','disable')),
 target_id uuid,
 request_id uuid,
 authorization_reference text check(authorization_reference is null or length(btrim(authorization_reference)) between 5 and 240),
 happened_at timestamptz not null default clock_timestamp(),
 unique(project_id,actor_id,request_id)
);
-- A private scope is created solely by the static gateway and deleted before it
-- returns. The entire call is transactional; failure rolls back both scope and
-- write. No GUC, role, JWT, membership, arbitrary query, or global permission.
create table app_private.vrixora_delegated_operator_scope_v1 (
 backend_pid integer not null,
 transaction_id xid8 not null,
 project_id uuid not null,
 actor_id uuid not null,
 action text not null,
 target_id uuid not null,
 primary key(backend_pid,transaction_id)
);
alter table app_private.vrixora_delegated_operator_grants_v1 enable row level security;
alter table app_private.vrixora_delegated_operator_audit_v1 enable row level security;
alter table app_private.vrixora_delegated_operator_scope_v1 enable row level security;
revoke all on app_private.vrixora_delegated_operator_grants_v1,app_private.vrixora_delegated_operator_audit_v1,app_private.vrixora_delegated_operator_scope_v1 from public,anon,authenticated,service_role;

create function app_private.vrixora_delegated_operator_scope_matches_v1(p_project uuid,p_actions text[]) returns boolean
language sql stable security definer set search_path='' as $$
 select exists(select 1 from app_private.vrixora_delegated_operator_scope_v1 s
 where s.backend_pid=pg_backend_pid() and s.transaction_id=pg_current_xact_id()
 and s.project_id=p_project and s.actor_id=auth.uid() and s.action=any(p_actions)
 and app_private.vrixora_delegated_release_allows_v1(s.action))
$$;
revoke all on function app_private.vrixora_delegated_operator_scope_matches_v1(uuid,text[]) from public,anon,authenticated,service_role;

-- Preserve existing owner/admin path; only scoped COMPANY canonical operations
-- can use the additional private path. The gateway deliberately excludes all
-- invite/role/access/manager/permissions/security procedures. Scope is never
-- set in a user-callable helper or any application session.
create or replace function app_private.tuktuk_company_manager(p_project uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select app_private.tuktuk_company_actor() is not null
 and exists(select 1 from public.projects p where p.id=p_project and p.slug='tuktuk-control')
 and (coalesce(app_private.has_project_permission(p_project,'members.manage'),false)
 or app_private.vrixora_delegated_operator_scope_matches_v1(p_project,array[
 'company-profile','company-contract-history','company-journals','company-rename','company-contact',
 'company-contract-terms','company-manual-terms','company-adjust-journal','company-record-journal']))
$$;

-- Extend the only three explicitly selected read guards, never the generic
-- has_project_permission() or require_project_permission() implementation.
-- The original full installed definitions must be independently compared
-- against reviewed source before promotion. Unique exact source anchors fail
-- closed on drift; no unreviewed function name or SQL input enters this block.
do $guard$
declare r record; old text; patched text;
begin
 for r in select * from (values
 ('public.admin_get_marketplace_driver_360(uuid,uuid)'::regprocedure,
  'perform app_private.require_project_permission('||chr(10)||'    target_project_id,'||chr(10)||'    ''marketplace.view'''||chr(10)||'  );',
  'if not app_private.vrixora_delegated_operator_scope_matches_v1(target_project_id,array[''driver-summary'',''driver-wallet'']) then perform app_private.require_project_permission(target_project_id,''marketplace.view''); end if;'),
 ('public.admin_get_marketplace_driver_record(uuid,uuid,integer,timestamptz,uuid)'::regprocedure,
  'perform app_private.require_project_permission(target_project_id, ''marketplace.view'');',
  'if not app_private.vrixora_delegated_operator_scope_matches_v1(target_project_id,array[''driver-summary'']) then perform app_private.require_project_permission(target_project_id, ''marketplace.view''); end if;'),
 ('public.admin_get_marketplace_driver_financial_360(uuid,uuid)'::regprocedure,
  'perform app_private.require_project_permission('||chr(10)||'    target_project_id,'||chr(10)||'    ''payments.manage'''||chr(10)||'  );',
  'if not app_private.vrixora_delegated_operator_scope_matches_v1(target_project_id,array[''driver-wallet'']) then perform app_private.require_project_permission(target_project_id,''payments.manage''); end if;')
 ) x(signature,needle,replacement)
 loop
  old:=pg_get_functiondef(r.signature);
  if (length(old)-length(replace(old,r.needle,'')))/length(r.needle)<>1 then raise exception 'DELEGATED_READ_GUARD_DRIFT'; end if;
  patched:=replace(old,r.needle,r.replacement);
  execute patched;
 end loop;
end $guard$;

-- The owner alone may approve an EXISTING independent, verified Auth actor.
-- This does not create, invite, impersonate, grant membership, or expose keys.
-- All actions are opted in individually; maximum 30-day lease, renewable.
create function public.vrixora_owner_set_delegated_action_v1(
 p_project uuid,p_actor uuid,p_action text,p_enabled boolean,p_expires_at timestamptz
) returns boolean language plpgsql security definer set search_path='' as $$
declare a uuid:=auth.uid();
begin
 if a is null or a=p_actor or not exists(select 1 from public.projects p where p.id=p_project and p.owner_id=a and p.slug='tuktuk-control')
 or not exists(select 1 from auth.users u where u.id=a and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=clock_timestamp())
 then raise exception 'DELEGATED_OWNER_REQUIRED' using errcode='42501';end if;
 if p_enabled is null or p_action is null or p_action not in (
 'company-profile','company-contract-history','company-journals','company-rename','company-contact',
 'company-contract-terms','company-manual-terms','company-adjust-journal','company-record-journal','driver-summary','driver-wallet')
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
revoke all on function public.vrixora_owner_set_delegated_action_v1(uuid,uuid,text,boolean,timestamptz) from public,anon,authenticated,service_role;
grant execute on function public.vrixora_owner_set_delegated_action_v1(uuid,uuid,text,boolean,timestamptz) to authenticated;

-- Whole-console emergency stop, default disabled even after source installation.
-- Only the current formal project owner may prepare keys or enable operation.
create function public.vrixora_owner_set_delegated_console_v1(p_project uuid,p_enabled boolean)
returns boolean language plpgsql security definer set search_path='' as $$
declare a uuid:=auth.uid();
begin
 if a is null or p_enabled is null or not exists(select 1 from public.projects p where p.id=p_project and p.owner_id=a and p.slug='tuktuk-control')
 or not exists(select 1 from auth.users u where u.id=a and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=clock_timestamp())
 then raise exception 'DELEGATED_OWNER_REQUIRED' using errcode='42501';end if;
 if p_enabled and not exists(select 1 from app_private.vrixora_delegated_release_actions_v1) then raise exception 'DELEGATED_NO_ACTIONS_RELEASED' using errcode='42501';end if;
 insert into app_private.vrixora_delegated_console_policy_v1 values(p_project,p_enabled,a,clock_timestamp())
 on conflict(project_id) do update set enabled=excluded.enabled,approved_by=a,changed_at=clock_timestamp();
 insert into app_private.vrixora_delegated_operator_audit_v1(project_id,actor_id,action,event)
 values(p_project,a,'console',case when p_enabled then 'enable' else 'disable' end);
 return p_enabled;
end $$;
create function public.vrixora_owner_delegated_console_status_v1(p_project uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare a uuid:=auth.uid();
begin
 if a is null or not exists(select 1 from public.projects p where p.id=p_project and p.owner_id=a and p.slug='tuktuk-control')
 or not exists(select 1 from auth.users u where u.id=a and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=clock_timestamp())
 then raise exception 'DELEGATED_OWNER_REQUIRED' using errcode='42501';end if;
 return jsonb_build_object('server_time',clock_timestamp(),'enabled',coalesce((select enabled and approved_by=a from app_private.vrixora_delegated_console_policy_v1 where project_id=p_project),false),
 'released_actions',coalesce((select jsonb_agg(action order by action) from app_private.vrixora_delegated_release_actions_v1),'[]'::jsonb),
 'grants',coalesce((select jsonb_agg(jsonb_build_object('actor_id',actor_id,'action',action,'expires_at',expires_at,'revoked_at',revoked_at,'approved_by',approved_by) order by actor_id,action)
 from app_private.vrixora_delegated_operator_grants_v1 where project_id=p_project),'[]'::jsonb),
 'recent_audit',coalesce((select jsonb_agg(to_jsonb(q) order by q.id desc) from (select id,actor_id,action,event,target_id,request_id,authorization_reference,happened_at from app_private.vrixora_delegated_operator_audit_v1 where project_id=p_project order by id desc limit 50) q),'[]'::jsonb));
end $$;
create function public.vrixora_delegated_console_status_v1(p_project uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare a uuid:=auth.uid();active boolean;
begin
 if a is null or exists(select 1 from public.project_members where user_id=a) or exists(select 1 from public.projects where owner_id=a)
 or not exists(select 1 from auth.users u where u.id=a and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=clock_timestamp())
 then return jsonb_build_object('enabled',false,'actions','[]'::jsonb);end if;
 select exists(select 1 from app_private.vrixora_delegated_console_policy_v1 c join public.projects p on p.id=c.project_id and p.owner_id=c.approved_by where c.project_id=p_project and c.enabled and p.slug='tuktuk-control') into active;
 return jsonb_build_object('enabled',active,'actions',case when active then coalesce((select jsonb_agg(g.action order by g.action) from app_private.vrixora_delegated_operator_grants_v1 g join public.projects p on p.id=g.project_id and p.owner_id=g.approved_by where g.project_id=p_project and g.actor_id=a and g.revoked_at is null and g.expires_at>clock_timestamp() and app_private.vrixora_delegated_release_allows_v1(g.action)),'[]'::jsonb) else '[]'::jsonb end);
end $$;
revoke all on function public.vrixora_owner_set_delegated_console_v1(uuid,boolean),public.vrixora_owner_delegated_console_status_v1(uuid),public.vrixora_delegated_console_status_v1(uuid) from public,anon,authenticated,service_role;
grant execute on function public.vrixora_owner_set_delegated_console_v1(uuid,boolean),public.vrixora_owner_delegated_console_status_v1(uuid),public.vrixora_delegated_console_status_v1(uuid) to authenticated;

create function public.vrixora_delegated_operator_call_v1(
 p_project uuid,p_action text,p_request uuid,p_args jsonb,p_authorization_ref text default null
) returns jsonb language plpgsql volatile security definer set search_path='' as $$
declare a uuid:=auth.uid();g app_private.vrixora_delegated_operator_grants_v1%rowtype;
 target uuid; required_keys text[]; result jsonb; activity jsonb; tx xid8:=pg_current_xact_id();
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
 required_keys:=case p_action
 when 'company-profile' then array['p_company']
 when 'company-contract-history' then array['p_company']
 when 'company-journals' then array['p_company']
 when 'company-rename' then array['p_company','p_expected','p_name']
 when 'company-contact' then array['p_company','p_expected','p_email','p_phone']
 when 'company-contract-terms' then array['p_company','p_expected','p_gross','p_commission','p_helper']
 when 'company-manual-terms' then array['p_company','p_expected','p_key','p_driver','p_agency','p_helper','p_reason']
 when 'company-adjust-journal' then array['p_company','p_day','p_key','p_expected','p_assigned','p_reason']
 when 'company-record-journal' then array['p_company','p_day','p_key','p_expected','p_delivered','p_not_performed','p_closed','p_agency','p_driver','p_helper','p_note']
 when 'driver-summary' then array['target_driver_user_id']
 when 'driver-wallet' then array['target_driver_user_id']
 else null end;
 if required_keys is null or not (p_args ?& required_keys) or exists(select 1 from jsonb_object_keys(p_args) k where not k=any(required_keys))
 then raise exception 'DELEGATED_ARGUMENTS_INVALID' using errcode='22023';end if;
 if p_action in ('company-rename','company-contact','company-contract-terms','company-manual-terms','company-adjust-journal','company-record-journal')
 and (p_authorization_ref is null or length(btrim(p_authorization_ref)) not between 5 and 240 or p_authorization_ref~'[[:cntrl:]]')
 then raise exception 'DELEGATED_AUTHORIZATION_REFERENCE_REQUIRED' using errcode='22023';end if;
 if p_action not in ('company-rename','company-contact','company-contract-terms','company-manual-terms','company-adjust-journal','company-record-journal') and p_authorization_ref is not null
 then raise exception 'DELEGATED_UNEXPECTED_AUTHORIZATION_REFERENCE' using errcode='22023';end if;
 target:=coalesce(p_args->>'p_company',p_args->>'target_driver_user_id')::uuid;
 if target is null then raise exception 'DELEGATED_TARGET_REQUIRED' using errcode='22023';end if;
 if p_action like 'company-%' and not exists(select 1 from public.tuktuk_company_accounts c where c.id=target and c.project_id=p_project and c.active)
 then raise exception 'DELEGATED_TARGET_INVALID' using errcode='42501';end if;
 -- Insert before canonical call (unique request prevents replay). On failure the
 -- receipt is rolled back; ambiguous HTTP response requires reconciliation.
 insert into app_private.vrixora_delegated_operator_audit_v1(project_id,actor_id,action,event,target_id,request_id,authorization_reference)
 values(p_project,a,p_action,'execute',target,p_request,p_authorization_ref);
 insert into app_private.vrixora_delegated_operator_scope_v1 values(pg_backend_pid(),tx,p_project,a,p_action,target);
 case p_action
 when 'company-profile' then
  result:=public.admin_tuktuk_company_profile_v2(p_project,target);
  -- The operator needs agreement/access state, not the manager login identity.
  if jsonb_typeof(result->'access')='object' then
   result:=jsonb_set(result,'{access}',(result->'access')-'manager_email',false);
  end if;
 when 'company-contract-history' then result:=public.tuktuk_company_contract_history(target);
 when 'company-journals' then result:=public.tuktuk_company_manual_days_v1(p_project,target);
 when 'company-rename' then result:=public.admin_tuktuk_company_profile_rename_v2(p_project,target,(p_args->>'p_expected')::integer,p_args->>'p_name');
 when 'company-contact' then result:=public.admin_tuktuk_company_profile_contact_v2(p_project,target,(p_args->>'p_expected')::integer,p_args->>'p_email',p_args->>'p_phone');
 when 'company-contract-terms' then result:=public.admin_tuktuk_company_contract_terms_v2(p_project,target,(p_args->>'p_expected')::integer,(p_args->>'p_gross')::integer,(p_args->>'p_commission')::integer,(p_args->>'p_helper')::bigint);
 when 'company-manual-terms' then result:=public.admin_tuktuk_company_manual_terms_v2(p_project,target,(p_args->>'p_expected')::integer,(p_args->>'p_key')::uuid,(p_args->>'p_driver')::integer,(p_args->>'p_agency')::integer,(p_args->>'p_helper')::integer,p_args->>'p_reason');
 when 'company-adjust-journal' then result:=to_jsonb(public.tuktuk_company_manual_adjust_assignment_v1(p_project,target,(p_args->>'p_day')::uuid,(p_args->>'p_key')::uuid,(p_args->>'p_expected')::integer,(p_args->>'p_assigned')::integer,p_args->>'p_reason'));
 when 'company-record-journal' then result:=to_jsonb(public.tuktuk_company_manual_record_v1(p_project,target,(p_args->>'p_day')::uuid,(p_args->>'p_key')::uuid,(p_args->>'p_expected')::integer,(p_args->>'p_delivered')::integer,(p_args->>'p_not_performed')::integer,(p_args->>'p_closed')::boolean,(p_args->>'p_agency')::bigint,(p_args->>'p_driver')::bigint,(p_args->>'p_helper')::bigint,p_args->>'p_note'));
 when 'driver-summary' then
  result:=public.admin_get_marketplace_driver_360(p_project,target);
  activity:=public.admin_get_marketplace_driver_record(p_project,target,1,null,null)->'summary';
  -- Preserve the existing SDK projection contract but no raw profile/vehicle fields.
  result:=jsonb_build_object('driver',jsonb_build_object('user_id',result#>'{driver,user_id}','project_id',result#>'{driver,project_id}','status',result#>'{driver,status}'),
    'account',jsonb_build_object('id',result#>'{account,id}','display_name',result#>'{account,display_name}'),
    'jobs_summary',activity,'ratings',jsonb_build_object('count',activity->'rating_count','average',activity->'rating_average'),'incidents',activity->'incidents');
 when 'driver-wallet' then
  result:=jsonb_build_object('wallet',public.admin_get_marketplace_driver_financial_360(p_project,target)->'wallet');
 else raise exception 'DELEGATED_ACTION_UNKNOWN' using errcode='42501';
 end case;
 delete from app_private.vrixora_delegated_operator_scope_v1 where backend_pid=pg_backend_pid() and transaction_id=tx;
 return result;
end $$;
revoke all on function public.vrixora_delegated_operator_call_v1(uuid,text,uuid,jsonb,text) from public,anon,authenticated,service_role;
grant execute on function public.vrixora_delegated_operator_call_v1(uuid,text,uuid,jsonb,text) to authenticated;
commit;
