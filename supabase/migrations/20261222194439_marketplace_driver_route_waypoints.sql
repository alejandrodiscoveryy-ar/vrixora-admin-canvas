-- Preserve the existing driver-owned list and its grants. Exact stop
-- addresses are exposed only to a verified assigned driver, never offers.
create or replace function public.list_my_marketplace_jobs_with_details(
 target_scope text, target_limit integer default 50,
 target_before_created_at timestamptz default null,target_before_job_id uuid default null
) returns setof jsonb
language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null then raise exception 'AUTHENTICATION_REQUIRED' using errcode='42501'; end if;
 return query select to_jsonb(a) || jsonb_build_object(
   'customer_notes',nullif(btrim(concat_ws(E'\n',nullif(btrim(r.notes),''),
      (select string_agg('Parada ' || ord || ': ' || (stop->>'label'),E'\n' order by ord)
       from jsonb_array_elements(case when jsonb_typeof(r.details->'route_waypoints')='array'
         then r.details->'route_waypoints' else '[]'::jsonb end) with ordinality as w(stop,ord)
       where ord<=20 and jsonb_typeof(stop->'label')='string'
         and char_length(stop->>'label') between 1 and 240))), ''),
   'route_waypoints',case when jsonb_typeof(r.details->'route_waypoints')='array'
      then r.details->'route_waypoints' else '[]'::jsonb end,
   'load_help',case when r.details->'load_help'='true'::jsonb then true else false end,
   'unload_help',case when r.details->'unload_help'='true'::jsonb then true else false end,
   'urgent',case when r.details->'urgent'='true'::jsonb then true else false end,
   'stop_count',case when r.details->>'stop_count' ~ '^[0-9]{1,3}$' then (r.details->>'stop_count')::integer end
 )
 from public.list_my_marketplace_jobs_with_payment(
   target_scope,target_limit,target_before_created_at,target_before_job_id
 ) a
 join public.jobs j on j.id=a.job_id
 join public.service_requests r on r.id=j.service_request_id and r.project_id=j.project_id
 -- Defense in depth: only the assigned driver's own historical/active rows.
 where exists(select 1 from public.job_assignments x where x.project_id=j.project_id
   and x.job_id=j.id and x.driver_user_id=auth.uid())
 order by a.created_at desc,a.job_id desc;
end $$;
revoke all on function public.list_my_marketplace_jobs_with_details(text,integer,timestamptz,uuid) from public,anon,authenticated;
grant execute on function public.list_my_marketplace_jobs_with_details(text,integer,timestamptz,uuid) to authenticated;

-- The new gateway enables multi-point quotes only after this migration.
-- No data access: the marker is readable exclusively by the Edge service.
create or replace function public.marketplace_route_waypoints_ready()
returns boolean language sql stable security invoker set search_path='' as $$ select true $$;
revoke all on function public.marketplace_route_waypoints_ready() from public,anon,authenticated;
grant execute on function public.marketplace_route_waypoints_ready() to service_role;
