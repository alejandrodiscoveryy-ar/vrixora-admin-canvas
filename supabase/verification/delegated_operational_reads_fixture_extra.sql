-- Additional synthetic relations for exact installed read bodies. Not a
-- production schema dump; never run against live data.
alter table public.profiles add column phone text;
alter table public.driver_profiles add column activated_at timestamptz,add column suspended_at timestamptz,add column suspension_reason text,add column created_at timestamptz default now();
alter table public.driver_vehicle_assignments alter column vehicle_id type text using vehicle_id::text,add column updated_at timestamptz default now(),add column is_active boolean default true,add column is_available boolean default true;
alter table public.vehicles alter column id type text using id::text,add column name text,add column marketplace_status text,add column category_code text,add column propulsion_code text,add column brand text,add column model text,add column deleted_at timestamptz;
alter table public.vehicle_services alter column vehicle_id type text using vehicle_id::text,add column enabled boolean default true;
alter table public.marketplace_work_trials add column started_at timestamptz,add column ends_at timestamptz;
create table public.wallets(project_id uuid,user_id uuid,initial_deposit_confirmed_at timestamptz);
alter table public.jobs add column published_at timestamptz,add column expires_at timestamptz,add column incident_from_status text,add column incident_opened_at timestamptz,add column incident_reason text;
create table public.customers(id uuid primary key,project_id uuid,display_name text,whatsapp_phone text);
alter table public.service_requests add column customer_id uuid,add column service_code text,add column scheduled_for timestamptz,add column passenger_count integer,add column cargo_weight_kg numeric,add column cargo_volume_m3 numeric,add column cargo_length_cm numeric,add column cargo_width_cm numeric,add column cargo_height_cm numeric,add column required_body_type text,add column created_at timestamptz default now(),add column notes text;
create table public.job_assignments(id uuid primary key default gen_random_uuid(),project_id uuid,job_id uuid,driver_user_id uuid,vehicle_id text,accepted_at timestamptz,completed_at timestamptz,cancelled_at timestamptz,billing_mode text,commission_amount_snapshot numeric);
alter table public.commission_reservations add column id uuid default gen_random_uuid(),add column job_id uuid,add column currency text,add column opened_at timestamptz,add column consumed_at timestamptz,add column released_at timestamptz,add column release_reason text,add column ledger_transaction_id uuid;
create table public.marketplace_incident_resolutions(id uuid primary key,project_id uuid,job_id uuid,resolution text,resolution_note text,resolved_at timestamptz,resolved_by uuid,ledger_transaction_id uuid);
create table public.job_events(id uuid primary key default gen_random_uuid(),project_id uuid,job_id uuid,from_status text,to_status text,action text,actor_kind text,actor_user_id uuid,reason text,created_at timestamptz default now(),customer_id uuid,metadata jsonb);
alter table public.topups add column status text;
create table public.marketplace_job_radar_trace(project_id uuid,job_id uuid,radar_used boolean,first_evaluation_at timestamptz,first_radar_at timestamptz,evaluation_count integer,total_offers_enqueued integer,radar_settings jsonb);
create table public.notification_outbox(id bigint generated always as identity,project_id uuid,user_id uuid,kind text,dedupe_key text,data jsonb,created_at timestamptz default now());
create table app_private.marketplace_dispatch_reference_policy(project_id uuid primary key,enabled boolean);
create table app_private.marketplace_dispatch_references(project_id uuid,reference text,entity_kind text,entity_id uuid);
create table public.marketplace_admin_whatsapp_quotes(id uuid primary key,project_id uuid,job_id uuid);
create table app_private.marketplace_open_scheduled_offers(id uuid primary key,project_id uuid,job_id uuid,assignment_id uuid);
create table app_private.marketplace_scheduled_assignments(id uuid primary key,project_id uuid,reassigned_from_id uuid,created_at timestamptz default now());
create table app_private.marketplace_scheduled_commercial_links(project_id uuid,assignment_id uuid,job_id uuid);
-- Ancillary trial/wallet helper responses are fixture-only; the exact source
-- wallet projection and calculation helpers are exercised separately.
create function app_private.has_active_marketplace_work_trial(uuid) returns boolean language sql stable as $$select false$$;
create function app_private.has_confirmed_marketplace_initial_deposit(uuid) returns boolean language sql stable as $$select true$$;
create function app_private.wallet_transition_active(uuid) returns boolean language sql stable as $$select true$$;
create function app_private.wallet_debt(uuid,uuid) returns numeric language sql stable as $$select 0::numeric$$;
create function app_private.marketplace_wallet_total_balance(uuid,uuid) returns numeric language sql stable as $$select 0::numeric$$;
create function app_private.marketplace_wallet_available_balance(uuid,uuid) returns numeric language sql stable as $$select 0::numeric$$;
