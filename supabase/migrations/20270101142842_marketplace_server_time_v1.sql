-- Read-only authoritative UTC for reservation forms; no customer/driver data.
-- Existing reservation-write RPCs continue to enforce time and permissions.
create function public.marketplace_server_time_v1()
returns timestamptz
language sql volatile security invoker
set search_path = ''
as $function$
  select pg_catalog.clock_timestamp();
$function$;
revoke all on function public.marketplace_server_time_v1() from public, anon, authenticated, service_role;
grant execute on function public.marketplace_server_time_v1() to authenticated;
comment on function public.marketplace_server_time_v1() is
  'Authoritative UTC instant for signed-in reservation forms; no business data or writes.';
