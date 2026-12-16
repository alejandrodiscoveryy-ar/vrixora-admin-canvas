-- Retry transient log ingestion errors within the same window and report missing data.
-- Preserve signatures, options and grants. Abort atomically on any drift.
set local lock_timeout = '2s';
set local statement_timeout = '12s';
do $migration$
declare
  v_oid oid; v_definition text; v_acl aclitem[]; v_owner oid; v_config text[];
begin
  -- public.system_health_logs_due_v5
  select p.oid,pg_catalog.pg_get_functiondef(p.oid),p.proacl,p.proowner,p.proconfig
    into strict v_oid,v_definition,v_acl,v_owner,v_config
    from pg_catalog.pg_proc p join pg_catalog.pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname='system_health_logs_due_v5' and md5(p.prosrc)='28a280747cd8ef63cc726a6e33d645e3';
  v_definition := replace(v_definition,$old$where window_end=p_end and (status<>0 or not coalesce(p_has_token,false))$old$,$new$where window_end=p_end and (
  not coalesce(p_has_token,false)
  or (status<>0 and status not between 500 and 599)
  or sampled_at > now()-interval '9 minutes'
)$new$);
  execute v_definition;
  if not exists (select 1 from pg_catalog.pg_proc p where p.oid=v_oid and p.proacl is not distinct from v_acl
      and p.proowner=v_owner and p.proconfig is not distinct from v_config and p.prosecdef
      and md5(p.prosrc)='fe4a72878875ff4f26d27ef652b48d31') then
    raise exception 'Unexpected postcondition for system_health_logs_due_v5';
  end if;

  -- public.system_health_record_logs_v5
  select p.oid,pg_catalog.pg_get_functiondef(p.oid),p.proacl,p.proowner,p.proconfig
    into strict v_oid,v_definition,v_acl,v_owner,v_config
    from pg_catalog.pg_proc p join pg_catalog.pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname='system_health_record_logs_v5' and md5(p.prosrc)='111a3c71390010443176927656cb5a6e';
  v_definition := replace(v_definition,$old$where app_private.system_health_logs_v5.status=0 and excluded.status<>0;$old$,$new$where (app_private.system_health_logs_v5.status=0 and excluded.status<>0)
   or (app_private.system_health_logs_v5.status between 500 and 599
       and (excluded.status=200 or excluded.status between 500 and 599));$new$);
  execute v_definition;
  if not exists (select 1 from pg_catalog.pg_proc p where p.oid=v_oid and p.proacl is not distinct from v_acl
      and p.proowner=v_owner and p.proconfig is not distinct from v_config and p.prosecdef
      and md5(p.prosrc)='936385dd3b45e96dbb5393897e7b011b') then
    raise exception 'Unexpected postcondition for system_health_record_logs_v5';
  end if;

  -- public.admin_get_system_health_v5
  select p.oid,pg_catalog.pg_get_functiondef(p.oid),p.proacl,p.proowner,p.proconfig
    into strict v_oid,v_definition,v_acl,v_owner,v_config
    from pg_catalog.pg_proc p join pg_catalog.pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname='admin_get_system_health_v5' and md5(p.prosrc)='4b67d46b9261dba2ee3a7ce07179aca2';
  v_definition := replace(v_definition,$old$ return base||jsonb_build_object('logs',logs);$old$,$new$ -- Exclude the still-open ingestion window (5 minutes of log lag).
 return base||jsonb_build_object('logs',logs,'log_coverage_7d',(
   select jsonb_build_object(
     'expected',336,
     'valid',count(*) filter (where status=200 and metrics is not null),
     'missing',336-count(*) filter (where status=200 and metrics is not null)
   )
   from app_private.system_health_logs_v5
   where window_end > now()-interval '7 days 5 minutes'
     and window_end <= now()-interval '5 minutes'
 ));$new$);
  execute v_definition;
  if not exists (select 1 from pg_catalog.pg_proc p where p.oid=v_oid and p.proacl is not distinct from v_acl
      and p.proowner=v_owner and p.proconfig is not distinct from v_config and p.prosecdef
      and md5(p.prosrc)='13ba4ea6768d30203d4fd54f8d06bae8') then
    raise exception 'Unexpected postcondition for admin_get_system_health_v5';
  end if;
end;
$migration$;
