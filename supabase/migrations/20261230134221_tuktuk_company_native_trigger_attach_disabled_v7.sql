-- Attach the already installed v3 trigger without changing any native function.
-- Do not enable any Empresas policy. Refuse to install if active custody exists.
begin;
set local lock_timeout='2s';
set local statement_timeout='10s';
lock table public.job_assignments in share row exclusive mode;
do $guard$
begin
 if exists(select 1 from app_private.tuktuk_company_private_dispatch_policy_v2 where enabled)
 or exists(select 1 from app_private.tuktuk_company_route_occupancies_v3 where released_at is null) then
   raise exception 'COMPANY_INTERLOCK_REQUIRES_DISABLED_EMPTY_CUSTODY';
 end if;
 if exists(select 1 from pg_trigger where tgrelid='public.job_assignments'::regclass and tgname='company_native_active_assignment_interlock_v3') then
   raise exception 'COMPANY_INTERLOCK_ALREADY_PRESENT';
 end if;
 if (select count(*) from pg_attribute where attrelid='public.job_assignments'::regclass and not attisdropped and
  ((attname in ('project_id','driver_user_id') and atttypid='uuid'::regtype and attnotnull)
   or (attname='vehicle_id' and atttypid='text'::regtype and attnotnull)
   or (attname in ('completed_at','cancelled_at') and atttypid='timestamptz'::regtype and not attnotnull)))<>5
 then raise exception 'COMPANY_INTERLOCK_NATIVE_SHAPE_CHANGED'; end if;
 if has_function_privilege('anon','app_private.tuktuk_company_native_active_assignment_interlock_v3()','execute')
 or has_function_privilege('authenticated','app_private.tuktuk_company_native_active_assignment_interlock_v3()','execute')
 or has_function_privilege('service_role','app_private.tuktuk_company_native_active_assignment_interlock_v3()','execute')
 then raise exception 'COMPANY_INTERLOCK_UNEXPECTED_EXECUTE_GRANT'; end if;
end $guard$;
create trigger company_native_active_assignment_interlock_v3 before insert or update of project_id,driver_user_id,vehicle_id,completed_at,cancelled_at on public.job_assignments for each row execute function app_private.tuktuk_company_native_active_assignment_interlock_v3();
commit;
