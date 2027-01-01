-- SOURCE-ONLY reporting extension; aggregates, no release or grants.
-- Never install until exact installed definitions and full isolated tests pass.
begin;
set local lock_timeout='3s';
set local statement_timeout='30s';
alter table app_private.vrixora_delegated_operator_grants_v1 drop constraint vrixora_delegated_operator_grants_v1_action_check;
alter table app_private.vrixora_delegated_operator_grants_v1 add constraint vrixora_delegated_operator_grants_v1_action_check check(action in ('company-profile','company-contract-history','company-journals','company-rename','company-contact','company-contract-terms','company-manual-terms','company-adjust-journal','company-record-journal','driver-summary','driver-wallet','driver-find','ride-list','ride-overview','ride-radar','ride-reference-ready','ride-reference','customer-lookup','customer-register','reservation-ready','reservation-drivers','reservation-list','reservation-create','reservation-proof-points','reservation-confirm','care-ready','care-manual-ready','care-list','care-prepare','care-prepare-manual','care-correct','care-mark-sent','care-confirm','care-publish','care-publish-manual','care-job-detail','care-proof-ticket','direct-ready','direct-drivers','direct-assign','support-cancel-customer','support-republish','support-finish','support-cancel-reservation','support-job-state','support-reservation-state','directory-customer-find','directory-customer-summary','directory-driver-contact-state','directory-driver-contact-update','directory-driver-verification','reporting-operational-pulse','reporting-system-health','reporting-business-audit','company-intake-list','company-intake-details','company-tracking-summary','company-tracking-position'));
create or replace function public.vrixora_owner_set_delegated_action_v1(
 p_project uuid,p_actor uuid,p_action text,p_enabled boolean,p_expires_at timestamptz
) returns boolean language plpgsql security definer set search_path='' as $$
declare a uuid:=auth.uid();
begin
 if a is null or a=p_actor or not exists(select 1 from public.projects p where p.id=p_project and p.owner_id=a and p.slug='tuktuk-control')
 or not exists(select 1 from auth.users u where u.id=a and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=clock_timestamp())
 then raise exception 'DELEGATED_OWNER_REQUIRED' using errcode='42501';end if;
 if p_enabled is null or p_action is null or p_action not in ('company-profile','company-contract-history','company-journals','company-rename','company-contact','company-contract-terms','company-manual-terms','company-adjust-journal','company-record-journal','driver-summary','driver-wallet','driver-find','ride-list','ride-overview','ride-radar','ride-reference-ready','ride-reference','customer-lookup','customer-register','reservation-ready','reservation-drivers','reservation-list','reservation-create','reservation-proof-points','reservation-confirm','care-ready','care-manual-ready','care-list','care-prepare','care-prepare-manual','care-correct','care-mark-sent','care-confirm','care-publish','care-publish-manual','care-job-detail','care-proof-ticket','direct-ready','direct-drivers','direct-assign','support-cancel-customer','support-republish','support-finish','support-cancel-reservation','support-job-state','support-reservation-state','directory-customer-find','directory-customer-summary','directory-driver-contact-state','directory-driver-contact-update','directory-driver-verification','reporting-operational-pulse','reporting-system-health','reporting-business-audit','company-intake-list','company-intake-details','company-tracking-summary','company-tracking-position')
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


-- Exact scoped read only. No settings/manage or payments/manage permission
-- is granted globally. Pulse flags authorize only aggregate sections.
do $reporting_guards$
declare r record; original text;
begin
 for r in select * from (values
 ('public.admin_get_operational_pulse_v1(uuid)'::regprocedure,
 'perform app_private.require_project_permission(target_project_id, ''marketplace.view'');'||chr(10)||'  can_analytics := app_private.has_project_permission(target_project_id, ''analytics.view'');'||chr(10)||'  can_customers := app_private.has_project_permission(target_project_id, ''customers.view'');'||chr(10)||'  can_payments := app_private.has_project_permission(target_project_id, ''payments.view'');'||chr(10)||'  can_manage_payments := can_payments and app_private.has_project_permission(target_project_id, ''payments.manage'');',
 'if app_private.vrixora_delegated_operator_scope_matches_v1(target_project_id,array[''reporting-operational-pulse'']) then can_analytics:=true;can_customers:=true;can_payments:=true;can_manage_payments:=true;else perform app_private.require_project_permission(target_project_id,''marketplace.view'');can_analytics:=app_private.has_project_permission(target_project_id,''analytics.view'');can_customers:=app_private.has_project_permission(target_project_id,''customers.view'');can_payments:=app_private.has_project_permission(target_project_id,''payments.view'');can_manage_payments:=can_payments and app_private.has_project_permission(target_project_id,''payments.manage'');end if;'),
 ('public.admin_get_system_health_v2(uuid)'::regprocedure,
 'perform app_private.require_project_permission(target_project_id,''settings.manage'');',
 'if not app_private.vrixora_delegated_operator_scope_matches_v1(target_project_id,array[''reporting-system-health'']) then perform app_private.require_project_permission(target_project_id,''settings.manage'');end if;'),
 ('public.admin_list_business_audit_events(uuid,timestamptz,timestamptz,integer)'::regprocedure,
 'perform app_private.require_project_permission('||chr(10)||'    target_project_id,'||chr(10)||'    ''audit.view'''||chr(10)||'  );',
 'if not app_private.vrixora_delegated_operator_scope_matches_v1(target_project_id,array[''reporting-business-audit'']) then perform app_private.require_project_permission(target_project_id,''audit.view'');end if;')
 ) x(signature,needle,replacement)
 loop
  original:=pg_get_functiondef(r.signature);
  if (length(original)-length(replace(original,r.needle,'')))/length(r.needle)<>1 then raise exception 'DELEGATED_REPORTING_GUARD_DRIFT:%',r.signature;end if;
  execute replace(original,r.needle,r.replacement);
 end loop;
end $reporting_guards$;
-- Existing company manager authorizes only the same transaction's exact
-- four company-read actions. Do not broaden members.manage or dispatch.
do $company_read_guard$
declare original text; needle text:='''company-adjust-journal'',''company-record-journal'']';
begin
 original:=pg_get_functiondef('app_private.tuktuk_company_manager(uuid)'::regprocedure);
 if (length(original)-length(replace(original,needle,'')))/length(needle)<>1 then raise exception 'DELEGATED_COMPANY_READ_GUARD_DRIFT';end if;
 execute replace(original,needle,'''company-adjust-journal'',''company-record-journal'',''company-intake-list'',''company-intake-details'',''company-tracking-summary'',''company-tracking-position'']');
end $company_read_guard$;

-- Explicit allowlist of numeric and timestamp resource metrics, never raw
-- provider payload, IP, user-agent, access logs or secret-bearing diagnostics.
create function app_private.vrixora_reporting_project_fields_v1(p_value jsonb,p_keys text[]) returns jsonb language sql immutable set search_path='' as $$
 select case when jsonb_typeof(p_value)='object' then coalesce((select jsonb_object_agg(e.key,e.value) from jsonb_each(p_value) e where e.key=any(p_keys) and jsonb_typeof(e.value) in ('string','number','boolean','null')),'{}'::jsonb) else null end
$$;
revoke all on function app_private.vrixora_reporting_project_fields_v1(jsonb,text[]) from public,anon,authenticated,service_role;
create function public.vrixora_delegated_reporting_call_v1(
 p_project uuid,p_action text,p_request uuid,p_args jsonb,p_authorization_ref text default null
) returns jsonb language plpgsql volatile security definer set search_path='' as $$
declare a uuid:=auth.uid();g app_private.vrixora_delegated_operator_grants_v1%rowtype;
 target uuid; required_keys text[]; result jsonb; source jsonb; lo timestamptz; hi timestamptz; company uuid; intake uuid; execution uuid; day date; tx xid8:=pg_current_xact_id();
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
 required_keys:=case p_action when 'reporting-operational-pulse' then array[]::text[] when 'reporting-system-health' then array[]::text[] when 'reporting-business-audit' then array['target_from','target_to','target_limit'] when 'company-intake-list' then array['target_company_id','target_limit'] when 'company-intake-details' then array['target_company_id','target_intake_id'] when 'company-tracking-summary' then array['target_company_id','target_day'] when 'company-tracking-position' then array['target_company_id','target_execution_id','target_day'] else null end;
 if required_keys is null or not(p_args ?& required_keys) or exists(select 1 from jsonb_object_keys(p_args) k where not k=any(required_keys))
 or p_authorization_ref is not null then raise exception 'DELEGATED_REPORTING_ARGUMENTS_INVALID' using errcode='22023';end if;
 if p_action='reporting-business-audit' then
  lo:=(p_args->>'target_from')::timestamptz;hi:=(p_args->>'target_to')::timestamptz;
  if lo is null or hi is null or hi<=lo or hi-lo>interval '14 days' or hi>clock_timestamp()+interval '5 minutes'
  or jsonb_typeof(p_args->'target_limit') is distinct from 'number' or (p_args->>'target_limit')::integer not between 1 and 100
  then raise exception 'DELEGATED_REPORTING_PERIOD_INVALID' using errcode='22023';end if;
 end if;
 if p_action like 'company-%' then
  company:=(p_args->>'target_company_id')::uuid;
  if company is null or not exists(select 1 from public.tuktuk_company_accounts c where c.project_id=p_project and c.id=company and c.active)
  then raise exception 'DELEGATED_COMPANY_READ_NOT_FOUND' using errcode='P0002';end if;
  if p_action='company-intake-list' and (jsonb_typeof(p_args->'target_limit') is distinct from 'number' or (p_args->>'target_limit')::integer not between 1 and 50)
  then raise exception 'DELEGATED_REPORTING_ARGUMENTS_INVALID' using errcode='22023';end if;
  if p_action='company-intake-details' then intake:=(p_args->>'target_intake_id')::uuid;
   if intake is null or not exists(select 1 from app_private.tuktuk_company_intakes_v3 x where x.project_id=p_project and x.company_id=company and x.id=intake) then raise exception 'DELEGATED_COMPANY_INTAKE_NOT_FOUND' using errcode='P0002';end if;
  end if;
  if p_action in ('company-tracking-summary','company-tracking-position') then
   day:=(p_args->>'target_day')::date;
   if day is null or day<>(clock_timestamp() at time zone 'America/Havana')::date then raise exception 'DELEGATED_COMPANY_TRACKING_TODAY_ONLY' using errcode='22023';end if;
   if p_action='company-tracking-position' then execution:=(p_args->>'target_execution_id')::uuid;if execution is null then raise exception 'DELEGATED_REPORTING_ARGUMENTS_INVALID' using errcode='22023';end if;end if;
  end if;
 end if;
 target:=coalesce(execution,intake,company,p_request);
 insert into app_private.vrixora_delegated_operator_audit_v1(project_id,actor_id,action,event,target_id,request_id)
 values(p_project,a,p_action,'execute',target,p_request);
 insert into app_private.vrixora_delegated_operator_scope_v1 values(pg_backend_pid(),tx,p_project,a,p_action,target);
 case p_action
 when 'reporting-operational-pulse' then result:=public.admin_get_operational_pulse_v1(p_project);
 when 'reporting-system-health' then
  source:=public.admin_get_system_health_v5(p_project);
  result:=jsonb_build_object('server_time',source->'server_time',
   'snapshot',app_private.vrixora_reporting_project_fields_v1(source->'snapshot',array['sampled_at','database_bytes','cron_history_bytes','client_connections','max_connections','active_queries','blocked_queries','active_cron','cron_completed_sample','cron_failed_sample','growth_24h_bytes','days_to_90_percent','cron_retention_status']),
   'provider',app_private.vrixora_reporting_project_fields_v1(source->'provider',array['sampled_at','http_status','duration_ms','metric_families','ram_pct','ram_total_mb','swap_pct','swap_in_pages_s','swap_out_pages_s','swap_total_mb','cpu_pct','cpu_iowait_pct','disk_busy_pct','load1','cpu_count','read_mbps','write_mbps','network_rx_mbps','network_tx_mbps']),
   'operations',app_private.vrixora_reporting_project_fields_v1(source->'operations',array['sampled_at','push_due_10m','push_processing_10m','push_failed_created_1h','push_sent_created_1h','published_jobs','published_no_trace_2m','jobs_in_incident','gps_stored','gps_recent_5m','topups_pending','topups_no_ledger_24h','impulsa_pending']),
   'log_coverage_7d',app_private.vrixora_reporting_project_fields_v1(source->'log_coverage_7d',array['expected','valid','missing']),
   'logs',app_private.vrixora_reporting_project_fields_v1(source->'logs',array['window_end','sampled_at','status'])||jsonb_build_object('metrics',app_private.vrixora_reporting_project_fields_v1(source->'logs'->'metrics',array['api_rows','status_rows','http429','http5xx','token_errors','auth_rows','refreshes','logouts'])),
   'incidents',(select coalesce(jsonb_agg(app_private.vrixora_reporting_project_fields_v1(x,array['code','severity','opened_at','last_seen_at','resolved_at'])),'[]'::jsonb) from jsonb_array_elements(coalesce(source->'incidents','[]'::jsonb)) x),
   'essential_cron',(select coalesce(jsonb_agg(app_private.vrixora_reporting_project_fields_v1(x,array['name','enabled','last_success','allowed_minutes'])),'[]'::jsonb) from jsonb_array_elements(coalesce(source->'snapshot'->'essential_cron','[]'::jsonb)) x));
 when 'company-intake-list' then
  source:=public.admin_tuktuk_company_intake_list_v3(p_project,(p_args->>'target_limit')::integer);
  select jsonb_build_object('recent_project_limit',(p_args->>'target_limit')::integer,'may_have_more',jsonb_array_length(source)=(p_args->>'target_limit')::integer,'intakes',coalesce(jsonb_agg(x),'[]'::jsonb)) into result from jsonb_array_elements(source) x where exists(select 1 from app_private.tuktuk_company_intakes_v3 i where i.project_id=p_project and i.company_id=company and i.id=(x->>'intake_id')::uuid);
 when 'company-intake-details' then result:=public.admin_tuktuk_company_intake_details_v3(p_project,intake);
 when 'company-tracking-summary' then
  source:=public.admin_tuktuk_company_tracking_v1(p_project,company,day);
  -- No precise coordinates for unselected vehicles or stops. Summary
  -- remains on demand; actual native selected position is a distinct scope.
  result:=jsonb_build_object('own_fleet_enabled',source->'own_fleet_enabled','truncated',source->'truncated','routes',(select coalesce(jsonb_agg(app_private.vrixora_reporting_project_fields_v1(x,array['id','company_id','company_name','mode','driver_name','route_ordinal','state','distance_m','duration_s','manual','vehicle_name','service_date'])||jsonb_build_object('stop_count',jsonb_array_length(x->'stops'),'delivered',(select count(*) from jsonb_array_elements(x->'stops') s where s->>'status'='delivered'),'pending',(select count(*) from jsonb_array_elements(x->'stops') s where s->>'status'='pending'))),'[]'::jsonb) from jsonb_array_elements(source->'routes') x where x->>'company_id'=company::text));
 when 'company-tracking-position' then
  source:=public.admin_tuktuk_company_tracking_position_v1(p_project,company,execution,day);
  if source is null or source='null'::jsonb then result:=null;
  elsif source->>'execution_id'<>execution::text or source->>'company_id'<>company::text then raise exception 'DELEGATED_COMPANY_TRACKING_SCOPE' using errcode='42501';
  else result:=jsonb_build_object('execution_id',source->'execution_id','company_id',source->'company_id','gps',app_private.vrixora_reporting_project_fields_v1(source->'gps',array['lat','lon','accuracy_m','captured_at']));end if;
 when 'reporting-business-audit' then select coalesce(jsonb_agg(jsonb_build_object('id',x.id,'actor_id',x.actor_id,'actor_name',x.actor_name,'actor_role',x.actor_role,'action',x.action,'action_label',x.action_label,'area',x.area,'importance',x.importance,'entity_type',x.entity_type,'entity_label',x.entity_label,'entity_id',x.entity_id,'created_at',x.created_at,'total_count',x.total_count) order by x.created_at desc,x.id desc),'[]'::jsonb) into result from public.admin_list_business_audit_events(p_project,lo,hi,(p_args->>'target_limit')::integer) x;
 else raise exception 'DELEGATED_ACTION_UNKNOWN' using errcode='42501';
 end case;
 delete from app_private.vrixora_delegated_operator_scope_v1 where backend_pid=pg_backend_pid() and transaction_id=tx;
 return result;
end $$;
revoke all on function public.vrixora_delegated_reporting_call_v1(uuid,text,uuid,jsonb,text) from public,anon,authenticated,service_role;
grant execute on function public.vrixora_delegated_reporting_call_v1(uuid,text,uuid,jsonb,text) to authenticated;
commit;
