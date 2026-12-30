\set ON_ERROR_STOP on
-- Exact, already-applied migration history from main. This is a fresh disposable PG17 service, never production.
\ir company_applied_migrations_fixture.sql
\ir ../migrations/20261230000556_tuktuk_company_intake_admin_only_v3.sql
\ir ../migrations/20261230001538_tuktuk_company_portal_intake_disabled_v3.sql
\ir ../migrations/20261230002524_tuktuk_company_intake_route_draft_admin_v4.sql
do $$begin
 if exists(select 1 from app_private.tuktuk_company_intakes_v3) or exists(select 1 from app_private.tuktuk_company_intake_route_drafts_v4) or exists(select 1 from app_private.tuktuk_company_access_pilots where enabled)
 or has_function_privilege('authenticated','public.tuktuk_company_portal_intake_submit_v3(uuid,uuid,jsonb)','execute') or has_function_privilege('authenticated','public.tuktuk_company_claim(uuid)','execute') then raise exception 'existing live boundary mismatch';end if;
end $$;
insert into public.projects values('00000000-0000-0000-0000-000000000100','tuktuk-control'),('00000000-0000-0000-0000-000000000101','other');
insert into auth.users(id,email,email_confirmed_at) values('00000000-0000-0000-0000-000000000201','admin@example.test',now());
insert into public.project_members values('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000201','owner');
insert into public.project_exchange_settings values('00000000-0000-0000-0000-000000000100','USD','CUP','USD',true,'automatic','elTOQUE','ok',970,now());
create table public.profiles(id uuid primary key references auth.users(id),email text,created_at timestamptz not null default now());
-- Temporary actor sandbox rights only for exercising older candidate tests.
-- They do not represent, change, or request production grants.
grant select on public.tuktuk_company_accounts,public.tuktuk_company_memberships to authenticated;
grant execute on function app_private.tuktuk_company_claim(uuid),public.tuktuk_company_claim(uuid),app_private.tuktuk_company_price_preview(uuid,integer,integer),public.tuktuk_company_price_preview(uuid,integer,integer),app_private.tuktuk_company_invite(uuid,text,integer),public.tuktuk_company_invite(uuid,text,integer),app_private.tuktuk_company_save_contract(uuid,uuid,text,integer,integer,bigint),public.tuktuk_company_save_contract(uuid,uuid,text,integer,integer,bigint) to authenticated;
\echo PASS: exact deployed company access, contact, intake, portal, and route-draft history reconstructed; temporary legacy candidate rights only in isolated database.
