\set ON_ERROR_STOP on
-- Disposable PostgreSQL only. Minimal shapes mirror audited production metadata.
create role anon nologin;
create role authenticated nologin;
create schema auth;
create schema app_private;
grant usage on schema auth,public,app_private to authenticated;
grant usage on schema auth,public to anon;
create table auth.users(id uuid primary key,email text,email_confirmed_at timestamptz,deleted_at timestamptz,banned_until timestamptz,is_anonymous boolean default false);
create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
create table public.projects(id uuid primary key,slug text not null);
create table public.project_members(project_id uuid references public.projects, user_id uuid references auth.users,role text,primary key(project_id,user_id));
create function app_private.has_project_permission(target_project_id uuid,target_permission text) returns boolean language sql stable security definer set search_path='' as $$select exists(select 1 from public.project_members where project_id=target_project_id and user_id=auth.uid() and role='owner' and target_permission='members.manage')$$;
create table public.project_exchange_settings(project_id uuid primary key references public.projects,base_currency text,charge_currency text,auto_currency text,auto_sync_enabled boolean,rate_mode text,rate_source text,last_auto_sync_status text,current_rate numeric,rate_updated_at timestamptz);
create role service_role nologin;
\ir ../migrations/20261229224243_tuktuk_company_access_only_disabled_pilot.sql
\ir ../migrations/20261229231604_tuktuk_company_contact_admin_only_v1.sql
do $$begin
 if exists(select 1 from public.tuktuk_company_accounts) or exists(select 1 from public.tuktuk_company_memberships) or exists(select 1 from app_private.tuktuk_company_invitations) or exists(select 1 from app_private.tuktuk_company_access_pilots) or exists(select 1 from app_private.tuktuk_company_contact_versions) then raise exception 'Unexpected seed data';end if;
 if not (select relrowsecurity from pg_class where oid='app_private.tuktuk_company_contact_versions'::regclass) or has_table_privilege('authenticated','app_private.tuktuk_company_contact_versions','SELECT') or has_table_privilege('anon','app_private.tuktuk_company_contact_versions','SELECT') or has_function_privilege('anon','public.admin_tuktuk_company_print_market_contact_get(uuid)','EXECUTE') then raise exception 'Contact ACL mismatch';end if;
 if has_table_privilege('authenticated','public.tuktuk_company_accounts','SELECT') or has_table_privilege('authenticated','public.tuktuk_company_memberships','SELECT') or has_function_privilege('authenticated','public.tuktuk_company_claim(uuid)','EXECUTE') then raise exception 'Access pilot boundary mismatch';end if;
end $$;
\echo PASS: exact applied migrations reconstruct empty, disabled access and private contacts in disposable DB.
