-- Run only after the repository's synthetic wallet-credit fixture.
-- Minimal staging mirrors extend existing canonical fixture relations only.
alter table public.jobs alter column id set default gen_random_uuid(),
  add column pricing_version text, add unique(project_id,id);
alter table public.service_requests alter column id set default gen_random_uuid(),
  add column service_code text, add column notes text,add column details jsonb;
create table app_private.marketplace_scheduled_assignments(
  id uuid primary key,project_id uuid,customer_id uuid,driver_id uuid,status text,price_cup numeric,pickup_at timestamptz,
  origin_text text,origin_lat numeric,origin_lng numeric,
  destination_text text,destination_lat numeric,destination_lng numeric,
  vehicle_code text,notes text,responded_at timestamptz
);
create table app_private.marketplace_scheduled_route_proofs(
  id uuid,project_id uuid,reservation_id uuid,distance_m integer,duration_seconds integer,
  origin_lat numeric,origin_lng numeric,destination_lat numeric,destination_lng numeric
);
create table app_private.marketplace_scheduled_customer_confirmations(
  project_id uuid,reservation_id uuid,price_cup numeric,pickup_at timestamptz,channel text
);
create function app_private.marketplace_scheduled_assignments_enabled(uuid) returns boolean
language sql stable as $$ select true $$;
create function app_private.marketplace_scheduled_driver_eligible(uuid,uuid,text) returns boolean
language sql stable as $$ select exists(
  select 1 from public.driver_profiles d where d.project_id=$1 and d.user_id=$2 and d.status='active'
) $$;
