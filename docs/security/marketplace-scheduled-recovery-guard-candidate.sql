-- Keep private scheduled rides out of the ordinary fleet recovery path.
begin;

do $guard$
declare
  v_def text;
  v_anchor constant text := ' select replacement_job_id into existing from app_private.marketplace_cancellation_retries';
  v_guard constant text := $body$
 -- Scheduled retries must be explicit, private operations, not live fleet publication.
 if exists(select 1 from app_private.marketplace_scheduled_commercial_links l
           where l.project_id=j.project_id and l.job_id=j.id) then
   raise exception 'MARKETPLACE_RECOVERY_NOT_AVAILABLE' using errcode='22023';
 end if;
$body$;
begin
  -- Deploy after the scheduled-to-canonical link migration; abort rather than open recovery unguarded.
  if to_regclass('app_private.marketplace_scheduled_commercial_links') is null then
    raise exception 'SCHEDULED_RECOVERY_GUARD_MISSING_LINK_TABLE';
  end if;
  select pg_get_functiondef('app_private.marketplace_recover_cancelled_job(uuid,uuid,uuid,text,uuid)'::regprocedure)
    into strict v_def;
  if strpos(v_def, v_guard) > 0 then
    return;
  end if;
  if (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 then
    raise exception 'SCHEDULED_RECOVERY_GUARD_UNRECOGNIZED_FUNCTION';
  end if;
  execute replace(v_def, v_anchor, v_guard || v_anchor);
end
$guard$;

commit;
