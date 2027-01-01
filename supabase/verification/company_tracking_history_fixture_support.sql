-- Synthetic shapes for manual journal/owner preview only; never production rows.
alter table app_private.tuktuk_company_manual_journals_v1 add column if not exists assigned integer default 15, add column if not exists created_at timestamptz default now();
alter table app_private.tuktuk_company_manual_journal_revisions_v1 add column if not exists delivered integer, add column if not exists not_performed integer;
create table if not exists app_private.tuktuk_company_manual_assignment_adjustments_v1(journal_id uuid,revision int,assigned int);
create table if not exists app_private.tuktuk_company_manual_cancellations_v1(journal_id uuid);
create table if not exists app_private.tuktuk_company_manual_cancellation_corrections_v1(journal_id uuid);
create table if not exists app_private.tuktuk_company_owner_preview_stops_v1(project_id uuid,owner_user_id uuid,ordinal int,expires_at timestamptz);
create function public.driver_tuktuk_company_owner_preview_ready_v1() returns boolean language sql stable as $$select app_private.tuktuk_company_actor()=public.fixture_id(999)$$;
