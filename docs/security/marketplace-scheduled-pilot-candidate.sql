-- Reviewable scheduled private production-pilot candidate; no seeded access.
begin;
create table app_private.marketplace_scheduled_pilot_accounts (
  project_id uuid not null references public.projects(id) on delete restrict,
  user_id uuid not null references public.profiles(id) on delete restrict,
  access_role text not null check(access_role in ('admin','driver')),
  enabled boolean not null default false,
  primary key(project_id,user_id,access_role)
);
alter table app_private.marketplace_scheduled_pilot_accounts enable row level security;
revoke all on app_private.marketplace_scheduled_pilot_accounts from public,anon,authenticated;

create function app_private.marketplace_scheduled_pilot_member(p_project uuid,p_actor uuid,p_role text)
returns boolean language sql stable security invoker set search_path='' as $fn$
 select exists(select 1 from app_private.marketplace_scheduled_pilot_accounts x
 join public.projects p on p.id=x.project_id and p.slug='tuktuk-control'
 where x.project_id=p_project and x.user_id=p_actor and x.access_role=p_role and x.enabled)
$fn$;
create function app_private.marketplace_scheduled_pilot_live(p_project uuid)
returns boolean language sql stable security invoker set search_path='' as $fn$
 select app_private.marketplace_scheduled_assignments_enabled(p_project)
 and exists(select 1 from app_private.marketplace_scheduled_commercial_policy c
      where c.project_id=p_project and c.enabled)
 and to_regprocedure('app_private.marketplace_scheduled_canonical_accept_v1(uuid,text,uuid,uuid)') is not null
$fn$;
create function app_private.marketplace_scheduled_pilot_driver_live(p_project uuid,p_actor uuid)
returns boolean language sql stable security invoker set search_path='' as $fn$
 select app_private.marketplace_scheduled_pilot_live(p_project)
 and app_private.marketplace_scheduled_pilot_member(p_project,p_actor,'driver')
 and exists(select 1 from public.driver_profiles a where a.project_id=p_project and a.user_id=p_actor
    and a.status='active' and a.activated_at is not null and a.suspended_at is null)
$fn$;

alter function app_private.marketplace_scheduled_admin_actor(uuid)
  rename to marketplace_scheduled_unscoped_admin_actor;
create function app_private.marketplace_scheduled_admin_actor(p_project_id uuid)
returns uuid language plpgsql stable security invoker set search_path='' as $fn$
declare v_actor uuid;
begin
 v_actor:=app_private.marketplace_scheduled_unscoped_admin_actor(p_project_id);
 if not app_private.marketplace_scheduled_pilot_member(p_project_id,v_actor,'admin') then
   raise exception 'SCHEDULED_PILOT_NOT_AUTHORIZED' using errcode='42501';
 end if;
 return v_actor;
end
$fn$;
create or replace function public.admin_marketplace_scheduled_assignments_ready(p_project_id uuid)
returns boolean language plpgsql stable security definer set search_path='' as $fn$
begin
 perform app_private.marketplace_scheduled_admin_actor(p_project_id);
 return app_private.marketplace_scheduled_pilot_live(p_project_id);
exception when insufficient_privilege then return false;
end
$fn$;
create function public.driver_marketplace_scheduled_assignments_ready()
returns boolean language sql stable security definer set search_path='' as $fn$
 select exists(select 1 from app_private.marketplace_scheduled_pilot_accounts a
 where a.user_id=auth.uid() and a.access_role='driver'
 and app_private.marketplace_scheduled_pilot_driver_live(a.project_id,a.user_id))
$fn$;
revoke all on function public.driver_marketplace_scheduled_assignments_ready() from public,anon,authenticated;
grant execute on function public.driver_marketplace_scheduled_assignments_ready() to authenticated;

-- Enforce scope on DB writes, not only in clients, and preserve cancellations after stop.
create function app_private.marketplace_scheduled_pilot_write()
returns trigger language plpgsql security definer set search_path='' as $fn$
begin
 if tg_op='INSERT' then
   if not app_private.marketplace_scheduled_pilot_driver_live(new.project_id,new.driver_id)
      or not app_private.marketplace_scheduled_pilot_member(new.project_id,new.actor_user_id,'admin')
   then raise exception 'SCHEDULED_PILOT_NOT_AUTHORIZED' using errcode='42501'; end if;
 elsif old.status is distinct from new.status and new.status in ('accepted','rejected') then
   if not app_private.marketplace_scheduled_pilot_driver_live(new.project_id,new.driver_id)
     then raise exception 'SCHEDULED_PILOT_NOT_AUTHORIZED' using errcode='42501'; end if;
   if new.status='accepted' and not exists(
     select 1 from app_private.marketplace_scheduled_commercial_links x
     where x.project_id=new.project_id and x.assignment_id=new.id and x.driver_id=new.driver_id
   ) then raise exception 'SCHEDULED_USE_COMMERCIAL_ACCEPTANCE' using errcode='42501'; end if;
 end if;
 return new;
end
$fn$;
create trigger marketplace_scheduled_pilot_write
 before insert or update of status on app_private.marketplace_scheduled_assignments
 for each row execute function app_private.marketplace_scheduled_pilot_write();

-- Filter picker as well; DB INSERT trigger remains the enforcement point.
alter function public.admin_list_marketplace_scheduled_drivers(uuid,text) set schema app_private;
revoke all on function app_private.admin_list_marketplace_scheduled_drivers(uuid,text) from public,anon,authenticated,service_role;
create function public.admin_list_marketplace_scheduled_drivers(p_project_id uuid,p_vehicle_code text)
returns jsonb language sql stable security definer set search_path='' as $fn$
 select case when public.admin_marketplace_scheduled_assignments_ready(p_project_id) then coalesce(
   (select jsonb_agg(j.item order by j.seq)
    from jsonb_array_elements(app_private.admin_list_marketplace_scheduled_drivers(p_project_id,p_vehicle_code))
      with ordinality j(item,seq)
    where app_private.marketplace_scheduled_pilot_driver_live(p_project_id,(j.item->>'id')::uuid)),'[]'::jsonb)
 else '[]'::jsonb end
$fn$;
revoke all on function public.admin_list_marketplace_scheduled_drivers(uuid,text) from public,anon,authenticated;
grant execute on function public.admin_list_marketplace_scheduled_drivers(uuid,text) to authenticated;

alter function public.driver_list_marketplace_scheduled_assignments() rename to marketplace_scheduled_driver_list_unscoped;
alter function public.marketplace_scheduled_driver_list_unscoped() set schema app_private;
revoke all on function app_private.marketplace_scheduled_driver_list_unscoped() from public,anon,authenticated,service_role;
create function public.driver_list_marketplace_scheduled_assignments()
returns jsonb language sql stable security definer set search_path='' as $fn$
 select coalesce(jsonb_agg(x.item order by x.seq),'[]'::jsonb)
 from jsonb_array_elements(app_private.marketplace_scheduled_driver_list_unscoped()) with ordinality x(item,seq)
 join app_private.marketplace_scheduled_assignments a on a.id=(x.item->>'id')::uuid and a.driver_id=auth.uid()
 where app_private.marketplace_scheduled_pilot_driver_live(a.project_id,a.driver_id)
$fn$;
revoke all on function public.driver_list_marketplace_scheduled_assignments() from public,anon,authenticated;
grant execute on function public.driver_list_marketplace_scheduled_assignments() to authenticated;

alter function public.marketplace_scheduled_push_current(uuid,bigint,uuid) set schema app_private;
revoke all on function app_private.marketplace_scheduled_push_current(uuid,bigint,uuid) from public,anon,authenticated,service_role;
create function public.marketplace_scheduled_push_current(p_project_id uuid,p_notification_id bigint,p_claim_id uuid)
returns boolean language sql stable security definer set search_path='' as $fn$
 select coalesce(
   (select app_private.marketplace_scheduled_pilot_driver_live(o.project_id,o.user_id)
        and app_private.marketplace_scheduled_push_current(p_project_id,p_notification_id,p_claim_id)
    from public.notification_outbox o where o.project_id=p_project_id and o.id=p_notification_id), false)
$fn$;
revoke all on function public.marketplace_scheduled_push_current(uuid,bigint,uuid) from public,anon,authenticated;
grant execute on function public.marketplace_scheduled_push_current(uuid,bigint,uuid) to service_role;

revoke all on function app_private.marketplace_scheduled_pilot_member(uuid,uuid,text),
 app_private.marketplace_scheduled_pilot_live(uuid),
 app_private.marketplace_scheduled_pilot_driver_live(uuid,uuid),
 app_private.marketplace_scheduled_admin_actor(uuid),
 app_private.marketplace_scheduled_pilot_write() from public,anon,authenticated,service_role;
commit;
