-- Restore only the column reads used by the authenticated server-side push worker.
-- The 2026-12-27 Confort guard added a composite FK join that was not covered
-- by the existing service_role column grants. No public/client permissions,
-- full-table reads, writes, RLS changes, or notification replays.
grant select (pricing_vehicle_category_code, service_request_id, service_code)
  on public.jobs to service_role;
grant select (project_id, id, service_code, vehicle_category_code)
  on public.service_requests to service_role;

-- Fail the migration if a required column remains unreadable or a client
-- unexpectedly has access to any of the restored columns.
do $$
declare
  v record;
begin
  for v in select * from (values
    ('public.jobs','pricing_vehicle_category_code'),
    ('public.jobs','service_request_id'),
    ('public.jobs','service_code'),
    ('public.service_requests','project_id'),
    ('public.service_requests','id'),
    ('public.service_requests','service_code'),
    ('public.service_requests','vehicle_category_code')
  ) as required_columns(relation_name,column_name)
  loop
    if not has_column_privilege('service_role',v.relation_name,v.column_name,'SELECT') then
      raise exception 'Push worker lacks required column permission: %.%',v.relation_name,v.column_name;
    end if;
    if has_column_privilege('anon',v.relation_name,v.column_name,'SELECT')
      or has_column_privilege('authenticated',v.relation_name,v.column_name,'SELECT') then
      raise exception 'Unexpected client column permission: %.%',v.relation_name,v.column_name;
    end if;
  end loop;
end $$;
