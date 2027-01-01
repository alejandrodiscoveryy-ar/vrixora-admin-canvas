-- Independent operational reads only. Never installs transport proof, publish,
-- reservation, assignment or financial mutation endpoints. Requires core and
-- the four next core reads released. Existing leases/policy untouched.
begin;
set local lock_timeout='3s';
set local statement_timeout='30s';
do $preflight$
begin
 if to_regprocedure('public.vrixora_delegated_transport_call_v1(uuid,text,uuid,jsonb,text)') is not null
 or to_regprocedure('public.vrixora_delegated_direct_call_v1(uuid,text,uuid,jsonb,text)') is not null
 or to_regprocedure('public.vrixora_delegated_read_call_v1(uuid,text,uuid,jsonb)') is not null
 or (select count(*) from app_private.vrixora_delegated_release_actions_v1)<>5
 or exists(select 1 from app_private.vrixora_delegated_release_actions_v1 where action not in (
 'company-profile','company-contract-history','company-journals','driver-summary','driver-wallet'))
 or exists(select 1 from app_private.vrixora_delegated_operator_grants_v1 where action not in (
 'company-profile','company-contract-history','company-journals','driver-summary','driver-wallet'))
 or exists(select 1 from app_private.vrixora_delegated_operator_scope_v1)
 then raise exception 'DELEGATED_OPERATIONAL_READ_PRECONDITION_FAILED';end if;
end $preflight$;
alter table app_private.vrixora_delegated_operator_grants_v1 drop constraint vrixora_delegated_operator_grants_v1_action_check;
alter table app_private.vrixora_delegated_operator_grants_v1 add constraint vrixora_delegated_operator_grants_v1_action_check check(action in (
 'company-profile','company-contract-history','company-journals','company-rename','company-contact','company-contract-terms','company-manual-terms','company-adjust-journal','company-record-journal','driver-summary','driver-wallet',
 'driver-find','ride-list','ride-overview','ride-radar','ride-reference-ready','ride-reference','care-job-detail'));
-- Add exact new actions to the already reviewed owner grant function; preserve
-- all identity, release registry, lease, revocation and audit checks.
do $grant_guard$
declare old text; needle text:='''company-adjust-journal'',''company-record-journal'',''driver-summary'',''driver-wallet'')';
begin
 old:=pg_get_functiondef('public.vrixora_owner_set_delegated_action_v1(uuid,uuid,text,boolean,timestamptz)'::regprocedure);
 if (length(old)-length(replace(old,needle,'')))/length(needle)<>1 then raise exception 'DELEGATED_OWNER_GRANT_DRIFT';end if;
 execute replace(old,needle,'''company-adjust-journal'',''company-record-journal'',''driver-summary'',''driver-wallet'',''driver-find'',''ride-list'',''ride-overview'',''ride-radar'',''ride-reference-ready'',''ride-reference'',''care-job-detail'')');
end $grant_guard$;
-- Canonical source bodies, ACLs and all ordinary authorization paths preserved.
-- Only a transaction-local scope from this explicit read gateway can pass.
do $native_guard$
declare r record; old text;
begin
 for r in select * from (values
 ('public.admin_list_marketplace_drivers(uuid,integer,timestamptz,uuid)'::regprocedure,
  'perform app_private.require_project_permission(target_project_id, ''marketplace.view'');',
  'if not app_private.vrixora_delegated_operator_scope_matches_v1(target_project_id,array[''driver-find'']) then perform app_private.require_project_permission(target_project_id, ''marketplace.view''); end if;'),
 ('public.admin_list_marketplace_jobs(uuid,text,text,integer,timestamptz,uuid)'::regprocedure,
  'perform app_private.require_project_permission(target_project_id,''marketplace.view'');',
  'if not app_private.vrixora_delegated_operator_scope_matches_v1(target_project_id,array[''ride-list'']) then perform app_private.require_project_permission(target_project_id,''marketplace.view''); end if;'),
 ('public.admin_get_marketplace_overview(uuid)'::regprocedure,
  'perform app_private.require_project_permission(target_project_id,''marketplace.view'');',
  'if not app_private.vrixora_delegated_operator_scope_matches_v1(target_project_id,array[''ride-overview'']) then perform app_private.require_project_permission(target_project_id,''marketplace.view''); end if;'),
 ('public.admin_get_marketplace_job_radar_analysis(uuid,uuid)'::regprocedure,
  'perform app_private.require_project_permission(target_project_id,''marketplace.view'');',
  'if not app_private.vrixora_delegated_operator_scope_matches_v1(target_project_id,array[''ride-radar'']) then perform app_private.require_project_permission(target_project_id,''marketplace.view''); end if;'),
 ('public.admin_marketplace_dispatch_references_ready(uuid)'::regprocedure,
  'perform app_private.require_marketplace_care_manual_admin(target_project_id);',
  'if not app_private.vrixora_delegated_operator_scope_matches_v1(target_project_id,array[''ride-reference-ready'',''ride-reference'']) then perform app_private.require_marketplace_care_manual_admin(target_project_id); end if;'),
 ('public.admin_lookup_marketplace_dispatch_reference(uuid,text)'::regprocedure,
  'perform app_private.require_marketplace_care_manual_admin(target_project_id);',
  'if not app_private.vrixora_delegated_operator_scope_matches_v1(target_project_id,array[''ride-reference'']) then perform app_private.require_marketplace_care_manual_admin(target_project_id); end if;'),
 ('public.admin_get_marketplace_job_detail(uuid,uuid)'::regprocedure,
  'perform app_private.require_project_permission(target_project_id, ''marketplace.view''); can_customers:=app_private.has_project_permission(target_project_id,''customers.view'');',
  'if app_private.vrixora_delegated_operator_scope_matches_v1(target_project_id,array[''care-job-detail'']) then can_customers:=true; else perform app_private.require_project_permission(target_project_id, ''marketplace.view''); can_customers:=app_private.has_project_permission(target_project_id,''customers.view''); end if;')
 ) x(signature,needle,replacement)
 loop
  old:=pg_get_functiondef(r.signature);
  if (length(old)-length(replace(old,r.needle,'')))/length(r.needle)<>1 then raise exception 'DELEGATED_READ_GATEWAY_DRIFT:%',r.signature;end if;
  execute replace(old,r.needle,r.replacement);
 end loop;
end $native_guard$;

create function public.vrixora_delegated_read_call_v1(
 p_project uuid,p_action text,p_request uuid,p_args jsonb
) returns jsonb language plpgsql volatile security definer set search_path='' as $$
declare a uuid:=auth.uid();g app_private.vrixora_delegated_operator_grants_v1%rowtype;
 required_keys text[]; target uuid; result jsonb; tx xid8:=pg_current_xact_id();
 query_text text; digits text; phone_mode boolean; item record; cursor_time timestamptz;cursor_id uuid;
 page_count integer; scanned integer:=0; hits jsonb:='[]'::jsonb; all_scanned boolean:=false;
 status_filter text; take integer;
begin
 if a is null or p_request is null or p_args is null or jsonb_typeof(p_args)<>'object' or pg_column_size(p_args)>2048
 or exists(select 1 from public.project_members m where m.user_id=a)
 or exists(select 1 from public.projects p where p.owner_id=a)
 or not exists(select 1 from auth.users u where u.id=a and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=clock_timestamp())
 then raise exception 'DELEGATED_IDENTITY_REQUIRED' using errcode='42501';end if;
 perform 1 from app_private.vrixora_delegated_console_policy_v1 c join public.projects p on p.id=c.project_id and p.owner_id=c.approved_by
 where c.project_id=p_project and c.enabled and p.slug='tuktuk-control' for share of c;
 if not found then raise exception 'DELEGATED_CONSOLE_DISABLED' using errcode='42501';end if;
 perform 1 from app_private.vrixora_delegated_release_actions_v1 where action=p_action for share;
 if not found then raise exception 'DELEGATED_ACTION_NOT_RELEASED' using errcode='42501';end if;
 select * into g from app_private.vrixora_delegated_operator_grants_v1
 where project_id=p_project and actor_id=a and action=p_action for share;
 if not found or g.revoked_at is not null or g.expires_at<=clock_timestamp()
 or not exists(select 1 from public.projects p where p.id=p_project and p.slug='tuktuk-control' and p.owner_id=g.approved_by)
 then raise exception 'DELEGATED_ACTION_DENIED' using errcode='42501';end if;
 required_keys:=case p_action when 'driver-find' then array['target_query']
 when 'ride-list' then array['target_status','target_limit']
 when 'ride-overview' then array[]::text[]
 when 'ride-radar' then array['target_job_id']
 when 'care-job-detail' then array['target_job_id']
 when 'ride-reference-ready' then array[]::text[]
 when 'ride-reference' then array['target_reference'] else null end;
 if required_keys is null or not(p_args ?& required_keys) or exists(select 1 from jsonb_object_keys(p_args) k where not k=any(required_keys))
 then raise exception 'DELEGATED_ARGUMENTS_INVALID' using errcode='22023';end if;
 target:=coalesce((p_args->>'target_job_id')::uuid,p_request);
 if p_action in ('ride-radar','care-job-detail') and (p_args->>'target_job_id' is null or not exists(
 select 1 from public.jobs j where j.project_id=p_project and j.id=target and not j.is_test and j.test_deleted_at is null))
 then raise exception 'DELEGATED_REAL_JOB_REQUIRED' using errcode='42501';end if;
 insert into app_private.vrixora_delegated_operator_audit_v1(project_id,actor_id,action,event,target_id,request_id)
 values(p_project,a,p_action,'execute',target,p_request);
 insert into app_private.vrixora_delegated_operator_scope_v1 values(pg_backend_pid(),tx,p_project,a,p_action,target);
 case p_action
 when 'driver-find' then
  query_text:=p_args->>'target_query';
  if query_text is null or query_text<>btrim(query_text) or length(query_text) not between 3 and 80 or query_text~'[[:cntrl:]]'
  then raise exception 'DELEGATED_DRIVER_QUERY_INVALID' using errcode='22023';end if;
  phone_mode:=query_text~'^[+0-9 ()-]+$';digits:=regexp_replace(query_text,'[^0-9]','','g');
  if phone_mode and length(digits) not between 8 and 15 then raise exception 'DELEGATED_DRIVER_QUERY_INVALID' using errcode='22023';end if;
  -- Bounded, complete pagination of canonical directory (max 800 entries).
  -- No returned phone, wallet, suspension reason or private vehicle details.
  for i in 1..4 loop
   page_count:=0;
   for item in select * from public.admin_list_marketplace_drivers(p_project,200,cursor_time,cursor_id) loop
    page_count:=page_count+1;scanned:=scanned+1;cursor_time:=item.created_at;cursor_id:=item.user_id;
    if (phone_mode and regexp_replace(coalesce(item.phone,''),'[^0-9]','','g') in (digits,case when length(digits)=8 and left(digits,1)='5' then '53'||digits else digits end))
    or (not phone_mode and position(lower(query_text) in lower(coalesce(item.display_name,'')))>0)
    then
     if jsonb_array_length(hits)<20 then hits:=hits||jsonb_build_array(jsonb_build_object('driver_user_id',item.user_id,'display_name',item.display_name,'status',item.status,'vehicle_category',item.vehicle_category_code,'vehicle_name',item.vehicle_name));
     else result:=jsonb_build_object('items',hits,'scanned',scanned,'complete',false,'truncated',true);exit;end if;
    end if;
   end loop;
   exit when result is not null;
   if page_count<200 then all_scanned:=true;exit;end if;
  end loop;
  if result is null then result:=jsonb_build_object('items',hits,'scanned',scanned,'complete',all_scanned,'truncated',not all_scanned);end if;
 when 'ride-list' then
  status_filter:=p_args->>'target_status';
  if status_filter is not null and status_filter not in ('published','accepted','en_route','pickup','in_progress','completed','settled','expired','cancelled_by_customer','cancelled_by_driver','cancelled','incident','requested')
  or jsonb_typeof(p_args->'target_limit') is distinct from 'number' then raise exception 'DELEGATED_RIDE_FILTER_INVALID' using errcode='22023';end if;
  take:=(p_args->>'target_limit')::integer;
  if take not between 1 and 50 then raise exception 'DELEGATED_RIDE_FILTER_INVALID' using errcode='22023';end if;
  -- Recent real passenger rides only. Strip phone, billing, incident notes.
  for item in select * from public.admin_list_marketplace_jobs(p_project,status_filter,'passenger',100,null,null) loop
   scanned:=scanned+1;
   if not item.is_test and jsonb_array_length(hits)<take then hits:=hits||jsonb_build_array(jsonb_build_object('job_id',item.job_id,'status',item.status,'origin',item.origin_text,'destination',item.destination_text,'pickup_at',item.scheduled_for,'price',item.final_price,'currency',item.currency,'driver_user_id',item.driver_user_id,'driver_name',item.driver_display_name,'vehicle_name',item.vehicle_name,'created_at',item.created_at));end if;
  end loop;
  result:=jsonb_build_object('items',hits,'scanned',scanned,'recent_only',true,'limit',take);
 when 'ride-overview' then select to_jsonb(v) into result from public.admin_get_marketplace_overview(p_project) v;
 when 'ride-radar' then result:=public.admin_get_marketplace_job_radar_analysis(p_project,target);
 when 'care-job-detail' then result:=public.admin_get_marketplace_job_detail(p_project,target);
 when 'ride-reference-ready' then result:=to_jsonb(public.admin_marketplace_dispatch_references_ready(p_project));
 when 'ride-reference' then
  query_text:=p_args->>'target_reference';
  if query_text is null or query_text!~'^TUK-[2-9A-HJ-NP-Z]{5}$' then raise exception 'DELEGATED_REFERENCE_INVALID' using errcode='22023';end if;
  if not public.admin_marketplace_dispatch_references_ready(p_project) then raise exception 'REFERENCE_LOOKUP_NOT_READY' using errcode='42501';end if;
  result:=public.admin_lookup_marketplace_dispatch_reference(p_project,query_text);
  if result->>'job_id' is not null and not exists(select 1 from public.jobs j where j.project_id=p_project and j.id=(result->>'job_id')::uuid and not j.is_test and j.test_deleted_at is null) then result:=null;end if;
  if result->>'entity_id' is not null then update app_private.vrixora_delegated_operator_audit_v1 set target_id=(result->>'entity_id')::uuid where project_id=p_project and actor_id=a and request_id=p_request;end if;
 else raise exception 'DELEGATED_ACTION_UNKNOWN' using errcode='42501';
 end case;
 delete from app_private.vrixora_delegated_operator_scope_v1 where backend_pid=pg_backend_pid() and transaction_id=tx;
 return result;
end $$;
revoke all on function public.vrixora_delegated_read_call_v1(uuid,text,uuid,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.vrixora_delegated_read_call_v1(uuid,text,uuid,jsonb) to authenticated;
-- Owner-only batch of EXPLICIT released READ scopes. One transaction means
-- every canonical lease/audit succeeds or none does. No default action list,
-- no writes, no role/membership/security grants, no implicit activation.
create function public.vrixora_owner_grant_released_reads_v1(
 p_project uuid,p_actor uuid,p_actions text[],p_expires_at timestamptz
) returns jsonb language plpgsql security definer set search_path='' as $$
declare a uuid:=auth.uid();action text;
begin
 if a is null or not exists(select 1 from public.projects p where p.id=p_project and p.slug='tuktuk-control' and p.owner_id=a)
 or not exists(select 1 from auth.users u where u.id=a and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=clock_timestamp())
 then raise exception 'DELEGATED_OWNER_REQUIRED' using errcode='42501';end if;
 if p_actor is null or p_actor=a or p_actions is null or cardinality(p_actions) not between 1 and 12
 or cardinality(p_actions)<>(select count(distinct x) from unnest(p_actions) x)
 or exists(select 1 from unnest(p_actions) x where x is null or x not in (
 'company-profile','company-contract-history','company-journals','driver-summary','driver-wallet',
 'driver-find','ride-list','ride-overview','ride-radar','ride-reference-ready','ride-reference','care-job-detail')
 or not app_private.vrixora_delegated_release_allows_v1(x))
 then raise exception 'DELEGATED_BATCH_READ_ACTIONS_INVALID' using errcode='22023';end if;
 foreach action in array p_actions loop
  if not public.vrixora_owner_set_delegated_action_v1(p_project,p_actor,action,true,p_expires_at)
  then raise exception 'DELEGATED_BATCH_GRANT_FAILED';end if;
 end loop;
 return jsonb_build_object('actor_id',p_actor,'granted_actions',to_jsonb(p_actions),'expires_at',p_expires_at);
end $$;
revoke all on function public.vrixora_owner_grant_released_reads_v1(uuid,uuid,text[],timestamptz) from public,anon,authenticated,service_role;
grant execute on function public.vrixora_owner_grant_released_reads_v1(uuid,uuid,text[],timestamptz) to authenticated;
-- Release only these audited reads. No lease or policy update.
insert into app_private.vrixora_delegated_release_actions_v1(action,release_reference) values
 ('driver-find','reviewed operational read v1'),('ride-list','reviewed operational read v1'),
 ('ride-overview','reviewed operational read v1'),('ride-radar','reviewed operational read v1'),
 ('ride-reference-ready','reviewed operational read v1'),('ride-reference','reviewed operational read v1'),
 ('care-job-detail','reviewed operational read v1');
commit;
