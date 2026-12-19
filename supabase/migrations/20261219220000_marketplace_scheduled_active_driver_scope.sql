-- Direct scheduled rides: eligibility is open, delivery remains assigned-driver only.
begin;
set local lock_timeout='3s';
do $guard$
begin
 if strpos(pg_get_functiondef('app_private.marketplace_scheduled_pilot_driver_live(uuid,uuid)'::regprocedure),
           'marketplace_scheduled_pilot_member(p_project,p_actor,''driver'')')=0
 or strpos(pg_get_functiondef('public.driver_marketplace_scheduled_assignments_ready()'::regprocedure),
           'marketplace_scheduled_pilot_accounts')=0 then
   raise exception 'SCHEDULED_DRIVER_SCOPE_BASELINE_DRIFT';
 end if;
end
$guard$;

create table app_private.marketplace_scheduled_driver_scope (
 project_id uuid primary key references public.projects(id) on delete restrict,
 all_eligible boolean not null default false
);
alter table app_private.marketplace_scheduled_driver_scope enable row level security;
revoke all on app_private.marketplace_scheduled_driver_scope from public,anon,authenticated,service_role;

create or replace function app_private.marketplace_scheduled_pilot_driver_live(p_project uuid,p_actor uuid)
returns boolean language sql stable security invoker set search_path='' as $fn$
 select app_private.marketplace_scheduled_pilot_live(p_project)
 and exists(select 1 from public.projects p where p.id=p_project and p.slug='tuktuk-control')
 and exists(select 1 from public.driver_profiles d where d.project_id=p_project and d.user_id=p_actor
   and d.status='active' and d.activated_at is not null and d.suspended_at is null)
 and (app_private.marketplace_scheduled_pilot_member(p_project,p_actor,'driver')
   or exists(select 1 from app_private.marketplace_scheduled_driver_scope s
             where s.project_id=p_project and s.all_eligible)
 and exists(
   select 1 from public.driver_vehicle_assignments a
   join public.vehicles v on v.project_id=a.project_id and v.id=a.vehicle_id
   where a.project_id=p_project and a.driver_user_id=p_actor and a.is_active
     and app_private.marketplace_scheduled_driver_eligible(p_project,p_actor,v.category_code)
 ))
$fn$;

create or replace function public.driver_marketplace_scheduled_assignments_ready()
returns boolean language sql stable security definer set search_path='' as $fn$
 select exists(
   select 1 from public.driver_profiles a
   where a.user_id=auth.uid()
     and app_private.marketplace_scheduled_pilot_driver_live(a.project_id,a.user_id)
 )
$fn$;
commit;
