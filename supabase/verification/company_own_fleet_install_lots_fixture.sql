\set ON_ERROR_STOP on
-- Existing production tracking candidate runs its direct/manual fixtures first;
-- added shapes represent other preflight-confirmed native/auth dependencies.
-- Full own lifecycle and receipt chains run separately with original candidates.
\ir company_tracking_fixture.sql
create schema auth;
create schema storage;
create table auth.users(id uuid primary key,email text,email_confirmed_at timestamptz,deleted_at timestamptz,banned_until timestamptz,is_anonymous boolean default false);
create table auth.identities(user_id uuid references auth.users(id),provider text);
create function auth.uid() returns uuid language sql stable as $$select app_private.tuktuk_company_actor()$$;
create table public.projects(id uuid primary key,owner_id uuid references auth.users(id),slug text);
create table public.project_members(project_id uuid,user_id uuid,role text);
insert into auth.users(id,email,email_confirmed_at) values(public.fixture_id(999),'owner@example.test',now());
insert into public.projects values(public.fixture_id(100),public.fixture_id(999),'tuktuk-control');
insert into public.project_members values(public.fixture_id(100),public.fixture_id(999),'owner');
alter table public.tuktuk_company_accounts add unique(id,project_id);
alter table public.vehicles add column registration text,add column updated_at timestamptz default now();
alter table public.vehicles add unique(project_id,id);
alter table public.job_assignments add column cancelled_at timestamptz,add column vehicle_id text;
create table app_private.tuktuk_company_private_dispatch_policy_v2(project_id uuid primary key,enabled boolean not null default false);
create function app_private.has_project_permission(uuid,text) returns boolean language sql stable as $$select exists(select 1 from public.project_members where project_id=$1 and user_id=auth.uid() and role='owner')$$;
create function app_private.tuktuk_company_intake_measure_v3(d jsonb,k text,m integer) returns integer language plpgsql immutable set search_path='' as $$declare v jsonb:=d->k;begin if v is null or v='null'::jsonb then return null;end if;if jsonb_typeof(v)<>'number' or (d->>k)!~'^[0-9]{1,9}$' or (d->>k)::numeric not between 1 and m then raise exception 'INTAKE_INVALID_MEASUREMENT' using errcode='22023';end if;return (d->>k)::integer;end $$;
create function app_private.tuktuk_company_lock_shared_occupancy_v3(p_project uuid,p_driver uuid,p_vehicle text) returns void language plpgsql security definer set search_path='' as $$begin if p_project is null or p_driver is null or p_vehicle is null or length(p_vehicle)=0 then raise exception 'COMPANY_OCCUPANCY_INVALID' using errcode='22023';end if;perform pg_advisory_xact_lock(hashtextextended('tuktuk-company-active-driver:'||p_project::text||':'||p_driver::text,0));perform pg_advisory_xact_lock(hashtextextended('tuktuk-company-active-vehicle:'||p_project::text||':'||p_vehicle,0));end $$;
create table storage.buckets(id text primary key,public boolean not null);
create table storage.objects(id uuid primary key,bucket_id text references storage.buckets(id),name text,metadata jsonb,unique(bucket_id,name));
insert into storage.buckets values('marketplace-media',false);
insert into storage.objects values(gen_random_uuid(),'marketplace-media','existing/profile.jpg','{}');
alter table storage.objects enable row level security;
grant usage on schema app_private,storage to authenticated;
grant select on storage.objects to authenticated;
create policy fixture_existing_media on storage.objects for select to authenticated using(true);
-- Hash all existing business and native fixture rows; DDL must not change any.
create temporary table before_lot_rows(rel regclass primary key,digest text);
do $$declare t record;h text;begin for t in select c.oid::regclass rel from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname in ('public','app_private','storage') and c.relkind='r' loop execute format('select md5(coalesce(string_agg(to_jsonb(x)::text,''|'' order by to_jsonb(x)::text),'''')) from %s x',t.rel) into h;insert into before_lot_rows values(t.rel,h);end loop;end $$;
select set_config('fixture.actor',public.fixture_id(999)::text,false);
select set_config('fixture.admin_before',app_private.admin_tuktuk_company_tracking_v1(public.fixture_id(100),null,(now() at time zone 'America/Havana')::date)::text,false);
select set_config('fixture.actor',public.fixture_id(998)::text,false);
select set_config('fixture.portal_before',app_private.tuktuk_company_portal_tracking_v1(public.fixture_id(200),(now() at time zone 'America/Havana')::date)::text,false);
create function public.fixture_lot_guard(tables int,triggers int,policies int) returns void language plpgsql as $$declare t record;r text;h text;n int;begin
 if (select count(*) from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='app_private' and c.relkind='r' and (c.relname like 'tuktuk_own_fleet_%' or c.relname='tuktuk_logistics_orgs_v1'))<>tables then raise exception 'table count';end if;
 if (select count(*) from pg_trigger where not tgisinternal and tgname like '%own_fleet%')<>triggers then raise exception 'trigger count';end if;
 if (select count(*) from pg_policies where schemaname='storage' and policyname='own_fleet_media_no_direct_client_v1')<>policies then raise exception 'storage policy count';end if;
 for t in select c.oid::regclass rel,c.relrowsecurity from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='app_private' and c.relkind='r' and (c.relname like 'tuktuk_own_fleet_%' or c.relname='tuktuk_logistics_orgs_v1') loop
  if not t.relrowsecurity then raise exception 'RLS %',t.rel;end if;
  execute format('select count(*) from %s',t.rel) into n;if n<>0 then raise exception 'seed %',t.rel;end if;
  foreach r in array array['anon','authenticated','service_role'] loop if has_table_privilege(r,t.rel,'select,insert,update,delete,truncate,trigger,references') then raise exception 'table ACL % %',r,t.rel;end if;end loop;
 end loop;
 for t in select p.oid,n.nspname,p.proname from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname in ('public','app_private') and (p.proname like 'tuktuk_own_fleet_%' or p.proname like 'tuktuk_fleet_%' or p.proname like 'service_tuktuk_fleet_%' or p.proname like 'tuktuk_logistics_%' or p.proname='tuktuk_company_tracking_with_own_v2') loop
  foreach r in array array['anon','authenticated','service_role'] loop if has_function_privilege(r,t.oid,'execute') then raise exception 'RPC ACL % %.%',r,t.nspname,t.proname;end if;end loop;
 end loop;
 for t in select * from before_lot_rows loop execute format('select md5(coalesce(string_agg(to_jsonb(x)::text,''|'' order by to_jsonb(x)::text),'''')) from %s x',t.rel) into h;if h<>t.digest then raise exception 'changed baseline rows %',t.rel;end if;end loop;
end $$;
\ir ../../docs/security/own-fleet-install/01-foundation-intake-adapters.sql
select public.fixture_lot_guard(9,5,0);
\ir ../../docs/security/own-fleet-install/02-review-preselection.sql
select public.fixture_lot_guard(16,12,0);
\ir ../../docs/security/own-fleet-install/03-occupancy-execution-driver.sql
select public.fixture_lot_guard(24,24,0);
do $$begin if app_private.tuktuk_own_fleet_interlock_required_v1(public.fixture_id(100)) then raise exception 'new native interlock enabled';end if;end $$;
\ir ../../docs/security/own-fleet-install/04-private-receipts.sql
select public.fixture_lot_guard(26,26,1);
set role authenticated;
do $$begin if (select count(*) from storage.objects)<>1 then raise exception 'existing media hidden';end if;end $$;
reset role;
\ir ../../docs/security/own-fleet-install/05-tracking.sql
select public.fixture_lot_guard(27,31,1);
-- Exact existing wrapper results stay unchanged while no own execution exists.
select set_config('fixture.actor',public.fixture_id(999)::text,false);
do $$declare x jsonb;begin x:=app_private.admin_tuktuk_company_tracking_v1(public.fixture_id(100),null,(now() at time zone 'America/Havana')::date);if x is distinct from current_setting('fixture.admin_before')::jsonb or x->>'own_fleet_enabled'<>'false' then raise exception 'admin changed with own disabled: %',x;end if;end $$;
select set_config('fixture.actor',public.fixture_id(998)::text,false);
do $$declare x jsonb;begin x:=app_private.tuktuk_company_portal_tracking_v1(public.fixture_id(200),(now() at time zone 'America/Havana')::date);if x is distinct from current_setting('fixture.portal_before')::jsonb then raise exception 'portal changed while own disabled';end if;end $$;
-- Native/contracted activity still proceeds with own policy and occupancy empty.
begin;
insert into public.job_assignments(project_id,job_id,driver_user_id,vehicle_id) values(public.fixture_id(100),public.fixture_id(9901),public.fixture_id(304),'manual-fixture');
update public.vehicles set registration='SYNTHETIC-ONLY' where id='manual-fixture';
insert into app_private.tuktuk_company_route_occupancies_v3 values(public.fixture_id(9902),public.fixture_id(100),public.fixture_id(304),'manual-fixture',now(),null);
rollback;
select public.fixture_lot_guard(27,31,1);
\echo PASS canonical all five lots, baseline rows/old admin and portal unchanged, no access/activation, disabled native guards permit normal DML.
