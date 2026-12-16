-- Reserve distance ranking for fresh positions and limit unassigned parallel test work.
-- Preserve signatures, options and grants. Abort atomically on any drift.
set local lock_timeout = '2s';
set local statement_timeout = '12s';
do $migration$
declare
  v_oid oid; v_definition text; v_acl aclitem[]; v_owner oid; v_config text[];
begin
  -- app_private.marketplace_promo_base_candidate_state
  select p.oid,pg_catalog.pg_get_functiondef(p.oid),p.proacl,p.proowner,p.proconfig
    into strict v_oid,v_definition,v_acl,v_owner,v_config
    from pg_catalog.pg_proc p join pg_catalog.pg_namespace n on n.oid=p.pronamespace
    where n.nspname='app_private' and p.proname='marketplace_promo_base_candidate_state' and md5(p.prosrc)='5712577244654428dbee20d16ce23b9b';
  v_definition := replace(v_definition,$old$(l.captured_at >= now() - interval '300 seconds') as is_fresh,$old$,$new$(l.captured_at between now() - interval '300 seconds' and now() + interval '30 seconds'
              and l.received_at >= now() - interval '300 seconds') as is_fresh,$new$);
  v_definition := replace(v_definition,$old$    if v_driver_lat is not null and v_driver_lon is not null then$old$,$new$    -- Do not rank historical coverage as nearby in a real, expanding search.
    -- Unlocated candidates still participate in the configured final wave.
    if v_driver_lat is not null and v_driver_lon is not null
       and (coalesce(v_driver_gps_fresh,false) or v_job.is_test
            or not coalesce(v_settings.expansion_enabled,true)
            or not coalesce(v_settings.allow_outside_max_radius,false)) then$new$);
  execute v_definition;
  if not exists (select 1 from pg_catalog.pg_proc p where p.oid=v_oid and p.proacl is not distinct from v_acl
      and p.proowner=v_owner and p.proconfig is not distinct from v_config and p.prosecdef
      and md5(p.prosrc)='f6e07364fbac9aada92a548073ddb99c') then
    raise exception 'Unexpected postcondition for marketplace_promo_base_candidate_state';
  end if;

  -- app_private.dispatch_marketplace_offer_waves
  select p.oid,pg_catalog.pg_get_functiondef(p.oid),p.proacl,p.proowner,p.proconfig
    into strict v_oid,v_definition,v_acl,v_owner,v_config
    from pg_catalog.pg_proc p join pg_catalog.pg_namespace n on n.oid=p.pronamespace
    where n.nspname='app_private' and p.proname='dispatch_marketplace_offer_waves' and md5(p.prosrc)='c8e96de6df4a69a8953a996ac836ec24';
  v_definition := replace(v_definition,$old$        or settings.apply_to_test_jobs
      )
    order by
      coalesce(j.published_at, j.created_at),$old$,$new$        or (settings.apply_to_test_jobs and not (
          -- Only skip single-recipient parallel drills already queued for
          -- this publication. Push delivery retries remain in the outbox.
          coalesce(j.pricing_breakdown->>'test_parallel_cycle','false') = 'true'
          and j.test_driver_user_id is not null
          and not exists (
            select 1 from public.marketplace_test_job_recipients r
            where r.project_id=j.project_id and r.job_id=j.id
              and r.driver_user_id<>j.test_driver_user_id
          )
          -- The parallel creation RPC queues the notification atomically
          -- with this admin row. The outbox can be cleaned up separately.
          and exists (
            select 1 from public.marketplace_admin_test_jobs t
            where t.project_id=j.project_id and t.job_id=j.id
              and t.destination_mode='individual' and t.recipient_count=1
          )
          and exists (
            select 1 from public.marketplace_test_job_recipients r
            where r.project_id=j.project_id and r.job_id=j.id
              and r.driver_user_id=j.test_driver_user_id
          )
          and not exists (
            select 1 from public.job_events e
            where e.project_id=j.project_id and e.job_id=j.id and e.action='admin_republish'
          )
        ))
      )
    order by
      j.is_test, coalesce(j.published_at, j.created_at),$new$);
  execute v_definition;
  if not exists (select 1 from pg_catalog.pg_proc p where p.oid=v_oid and p.proacl is not distinct from v_acl
      and p.proowner=v_owner and p.proconfig is not distinct from v_config and p.prosecdef
      and md5(p.prosrc)='8ed80147a85db16ba4b219da8199fa54') then
    raise exception 'Unexpected postcondition for dispatch_marketplace_offer_waves';
  end if;

  -- public.admin_create_marketplace_parallel_test_v1
  select p.oid,pg_catalog.pg_get_functiondef(p.oid),p.proacl,p.proowner,p.proconfig
    into strict v_oid,v_definition,v_acl,v_owner,v_config
    from pg_catalog.pg_proc p join pg_catalog.pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname='admin_create_marketplace_parallel_test_v1' and md5(p.prosrc)='a58fdcf0f923eaac8fcb4556dec0bfbf';
  v_definition := replace(v_definition,$old$expires_at=now()+interval '3 hours',state_version=state_version+1$old$,$new$expires_at=now()+interval '15 minutes',state_version=state_version+1$new$);
  execute v_definition;
  if not exists (select 1 from pg_catalog.pg_proc p where p.oid=v_oid and p.proacl is not distinct from v_acl
      and p.proowner=v_owner and p.proconfig is not distinct from v_config and p.prosecdef
      and md5(p.prosrc)='3559ca562eb91d7672223b5cc1b12e12') then
    raise exception 'Unexpected postcondition for admin_create_marketplace_parallel_test_v1';
  end if;
end;
$migration$;
