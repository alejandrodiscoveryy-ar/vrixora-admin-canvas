-- Minimal synthetic direct-contact shapes, only where omitted by tracking fixture.
create table if not exists public.tuktuk_company_routes(id uuid primary key,company_id uuid,project_id uuid,order_id uuid,ordinal integer);
create table if not exists public.tuktuk_company_route_plans(id uuid primary key,company_id uuid,project_id uuid,order_id uuid,depart_at timestamptz);
create table if not exists app_private.tuktuk_company_execution_links(id uuid primary key,company_id uuid,project_id uuid,order_id uuid,route_id uuid,quote_id uuid,proof_id uuid,private_offer_id uuid,native_job_id uuid,native_assignment_id uuid,private_net_cup_cents bigint);
create table if not exists app_private.tuktuk_company_private_offers_v2(id uuid primary key,company_id uuid,project_id uuid,route_id uuid,revision_id uuid,approval_id uuid,driver_id uuid,vehicle_id text,snapshot_digest bytea);
create table if not exists app_private.tuktuk_company_dispatch_selections_v2(revision_id uuid,approval_id uuid,route_id uuid,driver_id uuid,vehicle_id text,company_id uuid,project_id uuid,snapshot_digest bytea,net_cup_cents bigint);
create table if not exists app_private.tuktuk_company_quote_revisions_v2(id uuid,order_id uuid,proof_id uuid,v1_quote_id uuid,company_id uuid,project_id uuid);
create table if not exists app_private.tuktuk_company_quote_revision_acceptances_v2(revision_id uuid,snapshot_digest bytea,company_id uuid);
create table if not exists app_private.tuktuk_company_route_proofs(id uuid,company_id uuid,project_id uuid,order_id uuid,batch_id uuid,plan_id uuid);
create table if not exists app_private.tuktuk_company_route_proof_routes(proof_id uuid,route_id uuid,company_id uuid,project_id uuid,geometry jsonb,distance_m integer,driving_seconds integer);
create table if not exists app_private.tuktuk_company_order_cancellations_v7(order_id uuid,project_id uuid,company_id uuid,cancelled_at timestamptz);
create table if not exists app_private.tuktuk_company_route_proof_stops(proof_id uuid,route_id uuid,company_id uuid,project_id uuid,parcel_id uuid,batch_id uuid,ordinal integer);
create table if not exists app_private.tuktuk_company_geocode_parcels(batch_id uuid,parcel_id uuid,company_id uuid,project_id uuid,order_id uuid,lat numeric,lon numeric);
create table if not exists app_private.tuktuk_company_delivery_receipts(id uuid,execution_id uuid,parcel_id uuid);
create table if not exists public.tuktuk_company_parcels(id uuid primary key,company_id uuid,project_id uuid,order_id uuid,recipient_name text,address text,phone text,alternate_phone text,reference text);
create table if not exists app_private.tuktuk_company_geocode_batches(id uuid,company_id uuid,project_id uuid,order_id uuid,pickup_lat numeric,pickup_lon numeric);
alter table app_private.tuktuk_company_geocode_batches add column if not exists plan_id uuid;
alter table app_private.tuktuk_company_route_proof_routes add column if not exists order_id uuid,add column if not exists plan_id uuid,add column if not exists batch_id uuid;
alter table app_private.tuktuk_company_route_proof_stops add column if not exists order_id uuid,add column if not exists plan_id uuid;
alter table app_private.tuktuk_company_geocode_parcels add column if not exists plan_id uuid;
create table if not exists app_private.tuktuk_own_fleet_parcels_v1(batch_id uuid,org_id uuid,project_id uuid,parcel_key text,recipient_name text,address text,phone text,alternate_phone text,reference text,primary key(batch_id,org_id,project_id,parcel_key));
\echo Ensuring explicit Admin permission fixture.
do $$begin
 if to_regprocedure('app_private.has_project_permission(uuid,text)') is null then
 execute 'create function app_private.has_project_permission(uuid,text) returns boolean language sql stable as $fn$select $1=public.fixture_id(100) and $2=''members.manage'' and app_private.tuktuk_company_actor()=public.fixture_id(999)$fn$';
 end if;
end $$;
-- Mirror the live manager helper's broader delegated-scope recognition in the
-- synthetic test; 998 still lacks actual members.manage.
create or replace function app_private.tuktuk_company_manager(p uuid) returns boolean language sql stable as $$select p=public.fixture_id(100) and app_private.tuktuk_company_actor() in (public.fixture_id(999),public.fixture_id(998))$$;
