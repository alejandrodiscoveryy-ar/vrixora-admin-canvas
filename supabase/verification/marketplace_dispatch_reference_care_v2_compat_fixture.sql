\set ON_ERROR_STOP on
-- Disposable care_fixture ONLY, AFTER marketplace_care_immediate_v2_fixture.sql.
-- The care fixture contains the real immediate v2 RPCs; future tables aren't
-- involved in this browser run, so only their resolver schema is provided.
-- Actual dispatch reference migration below is unchanged.
alter table public.jobs add column test_deleted_at timestamptz;
alter table public.jobs add unique(project_id,service_request_id);
create table app_private.marketplace_scheduled_assignments(
 id uuid primary key,project_id uuid not null,reassigned_from_id uuid,
 created_at timestamptz not null default clock_timestamp(),status text default 'pending'
);
create table app_private.marketplace_scheduled_commercial_links(
 assignment_id uuid primary key,project_id uuid not null,job_id uuid not null,unique(project_id,job_id)
);
create table app_private.marketplace_open_scheduled_route_proofs(
 id uuid primary key,project_id uuid not null,distance_m integer,waypoints jsonb,origin jsonb,destination jsonb
);
create table app_private.marketplace_open_scheduled_offers(
 id uuid primary key,project_id uuid not null,status text default 'quoted',assignment_id uuid unique,job_id uuid unique,
 claimed_driver_id uuid,claimed_vehicle_id uuid,route_proof_id uuid,pickup_at timestamptz,claim_deadline timestamptz,
 confirmed_at timestamptz,origin_area text,destination_area text,vehicle_code text,price_cup int,passenger_count int,notes text
);
-- This fixture must never create or share a future offer.
create function app_private.require_open_scheduled_admin(p_project uuid)
returns uuid language plpgsql stable set search_path to '' as $$
begin raise exception 'FUTURE_FIXTURE_DISABLED' using errcode='42501';end
$$;
create function app_private.open_scheduled_valid_area(p text)
returns boolean language sql immutable as $$select false$$;
\ir ../migrations/20261226164500_marketplace_dispatch_references.sql
