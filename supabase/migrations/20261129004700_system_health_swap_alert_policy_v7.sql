begin;
-- Same samples and collector cadence; no additional scheduled requests.
create or replace function app_private.health_swap_level_v7(status integer,m jsonb,warning numeric,critical numeric)
returns integer language sql immutable set search_path='' as $$
select case
 when status is distinct from 200 or (m->>'swap_pct') is null then null
 when (m->>'swap_pct')::numeric>=critical then 2
 when (m->>'swap_pct')::numeric<warning then 0
 when (m->>'ram_pct')::numeric>=80 or (m->>'cpu_iowait_pct')::numeric>=15 then 1
 when (m->>'ram_pct')::numeric<80 and (m->>'cpu_iowait_pct')::numeric<15 then 0
 else null end
$$;
revoke all on function app_private.health_swap_level_v7(integer,jsonb,numeric,numeric) from public,anon,authenticated;
create or replace function app_private.health_provider_alert_v3(p_code text,p_value numeric,p_warning numeric,p_critical numeric,p_detail text,p_at timestamptz,p_previous numeric)
returns void language plpgsql security definer set search_path='' as $$
declare sev text; current_level integer; previous_level integer; current_sample record; previous_sample record;
begin
 if p_value is null then return; end if;
 if p_code='provider_swap' then
  -- Occupancy alone remains visible in the resource tile, not an actionable incident.
  select http_status,metrics into current_sample from app_private.system_health_provider_v3 where completed_at=p_at order by requested_at desc limit 1;
  select http_status,metrics into previous_sample from app_private.system_health_provider_v3 where completed_at<p_at and completed_at>=p_at-interval '25 minutes' order by requested_at desc limit 1;
  current_level:=app_private.health_swap_level_v7(current_sample.http_status,current_sample.metrics,p_warning,p_critical);
  previous_level:=app_private.health_swap_level_v7(previous_sample.http_status,previous_sample.metrics,p_warning,p_critical);
  if p_value>=p_critical then sev:='critical';
  elsif current_level=1 and previous_level>=1 then sev:='warning';
  elsif current_level=0 and previous_level=0 then
   update app_private.system_health_incidents_v2 set resolved_at=p_at where code=p_code and resolved_at is null;
   return;
  else return;
  end if;
 elsif p_value>=p_warning then
  sev:=case when p_value>=p_critical then 'critical' else 'warning' end;
 end if;
 if sev is not null then
  insert into app_private.system_health_incidents_v2 as i(code,severity,opened_at,last_seen_at,detail)
   values(p_code,sev,p_at,p_at,p_detail)
   on conflict(code) where resolved_at is null do update set severity=excluded.severity,last_seen_at=excluded.last_seen_at,detail=excluded.detail,
   acknowledged_at=case when i.severity='warning' and excluded.severity='critical' then null else i.acknowledged_at end,
   acknowledged_by=case when i.severity='warning' and excluded.severity='critical' then null else i.acknowledged_by end;
 elsif p_code<>'provider_swap' and p_previous is not null and p_previous<p_warning then
  update app_private.system_health_incidents_v2 set resolved_at=p_at where code=p_code and resolved_at is null;
 end if;
end $$;
revoke all on function app_private.health_provider_alert_v3(text,numeric,numeric,numeric,text,timestamptz,numeric) from public,anon,authenticated;
-- Regression assertions, no synthetic production incident writes.
do $$
begin
 if app_private.health_swap_level_v7(200,'{"swap_pct":52.6,"ram_pct":70.6,"cpu_iowait_pct":2.5}',50,85) is distinct from 0
 or app_private.health_swap_level_v7(200,'{"swap_pct":60,"ram_pct":82,"cpu_iowait_pct":2}',50,85) is distinct from 1
 or app_private.health_swap_level_v7(200,'{"swap_pct":60,"ram_pct":70,"cpu_iowait_pct":16}',50,85) is distinct from 1
 or app_private.health_swap_level_v7(200,'{"swap_pct":85}',50,85) is distinct from 2
 or app_private.health_swap_level_v7(200,'{"swap_pct":60,"ram_pct":70}',50,85) is not null
 or app_private.health_swap_level_v7(503,'{"swap_pct":90}',50,85) is not null
 then raise exception 'Swap policy regression'; end if;
end $$;
commit;
