-- Synthetic prerequisite relations for a disposable PostgreSQL/PGlite database only.
-- This fixture is not a production migration. It intentionally models only the
-- columns and foreign keys used by the scheduled assignment migration.
create role anon;
create role authenticated;
create role service_role;
create schema auth;
create schema app_private;
grant usage on schema auth,app_private to authenticated;
create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
$$;
create table public.projects(id uuid primary key,slug text unique not null);
create table public.profiles(id uuid primary key,display_name text not null,phone text);
create table public.customers(project_id uuid references public.projects(id),id uuid,display_name text,whatsapp_phone text,primary key(project_id,id));
create table public.marketplace_admin_test_customers(project_id uuid,customer_id uuid);
create table public.driver_profiles(project_id uuid references public.projects(id),user_id uuid references public.profiles(id),status text,activated_at timestamptz,suspended_at timestamptz,primary key(project_id,user_id));
create table public.vehicle_categories(project_id uuid,code text,active boolean,primary key(project_id,code));
create table public.vehicles(project_id uuid,id text,category_code text,marketplace_status text,deleted_at timestamptz,primary key(project_id,id));
create table public.driver_vehicle_assignments(project_id uuid,driver_user_id uuid,vehicle_id text,is_active boolean,is_available boolean,accepting_jobs boolean);
create table public.vehicle_services(project_id uuid,vehicle_id text,service_code text,enabled boolean);
create table public.jobs(id uuid);
create table public.marketplace_notification_outbox(id uuid);
create table public.marketplace_driver_wallets(id uuid,balance numeric);
create table app_private.fixture_permissions(project_id uuid,user_id uuid,permission_code text);
create function app_private.require_project_permission(target_project_id uuid,target_permission text) returns uuid language plpgsql stable set search_path='' as $$
begin
  if not exists(select 1 from app_private.fixture_permissions p
      where p.project_id=target_project_id and p.user_id=auth.uid() and p.permission_code=target_permission) then
    raise exception 'PERMISSION_DENIED:%',target_permission using errcode='42501';
  end if;
  return auth.uid();
end
$$;
