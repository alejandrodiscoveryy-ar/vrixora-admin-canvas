begin;
-- Optional, project-wide aggregate log samples. No raw messages, URLs, tokens or user identifiers.
create table app_private.system_health_logs_v5 (
 window_end timestamptz primary key,
 sampled_at timestamptz not null default clock_timestamp(),
 status integer not null check(status between 0 and 599),
 metrics jsonb
);
alter table app_private.system_health_logs_v5 enable row level security;
revoke all on app_private.system_health_logs_v5 from public,anon,authenticated;
create or replace function public.system_health_record_logs_v5(p_end timestamptz,p_status integer,p_metrics jsonb)
returns boolean language plpgsql security definer set search_path='' as $$
declare k text; v numeric;
begin
 if p_end is null or p_end>now() or p_end<now()-interval '2 hours'
 or extract(epoch from p_end)::numeric % 1800<>0 or p_status is null or p_status not between 0 and 599 then
  return false;
 end if;
 if p_status=200 then
  if jsonb_typeof(p_metrics) is distinct from 'object' then return false; end if;
  foreach k in array array['api_rows','status_rows','http429','http5xx','token_errors','auth_rows','refreshes','logouts'] loop
   if jsonb_typeof(p_metrics->k) is distinct from 'number' then return false; end if;
   v:=(p_metrics->>k)::numeric;
   if v<0 or v>100000000 or v<>trunc(v) then return false; end if;
  end loop;
  if (p_metrics->>'status_rows')::numeric>(p_metrics->>'api_rows')::numeric
     or (p_metrics->>'http429')::numeric+(p_metrics->>'http5xx')::numeric>(p_metrics->>'status_rows')::numeric
     or (p_metrics->>'token_errors')::numeric>(p_metrics->>'status_rows')::numeric
     or (p_metrics->>'refreshes')::numeric+(p_metrics->>'logouts')::numeric>(p_metrics->>'auth_rows')::numeric then return false; end if;
  -- Rebuild allowlist, never store extraneous fields.
  select jsonb_object_agg(key,value) into p_metrics from jsonb_each(p_metrics)
  where key in ('api_rows','status_rows','http429','http5xx','token_errors','auth_rows','refreshes','logouts');
 else p_metrics:=null;
 end if;
 insert into app_private.system_health_logs_v5(window_end,status,metrics) values(p_end,p_status,p_metrics)
 on conflict(window_end) do nothing;
 delete from app_private.system_health_logs_v5 where window_end<now()-interval '7 days';
 return true;
end $$;
revoke all on function public.system_health_record_logs_v5(timestamptz,integer,jsonb) from public,anon,authenticated;
grant execute on function public.system_health_record_logs_v5(timestamptz,integer,jsonb) to service_role;

create or replace function public.admin_get_system_health_v5(target_project_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare base jsonb; logs jsonb;
begin
 base:=public.admin_get_system_health_v4(target_project_id);
 select jsonb_build_object('window_end',window_end,'sampled_at',sampled_at,'status',status,'metrics',metrics) into logs
 from app_private.system_health_logs_v5 order by window_end desc limit 1;
 return base||jsonb_build_object('logs',logs);
end $$;
revoke all on function public.admin_get_system_health_v5(uuid) from public,anon,authenticated;
grant execute on function public.admin_get_system_health_v5(uuid) to authenticated;
commit;
