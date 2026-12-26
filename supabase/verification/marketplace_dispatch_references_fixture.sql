-- DISPOSABLE DATABASE ONLY. No production connection, no real offers or customer data.
\set ON_ERROR_STOP on
create schema if not exists app_private;
create schema if not exists auth;
create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;
do $$ begin
  if not exists(select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
end $$;
create function auth.uid() returns uuid language sql stable as
$$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
grant usage on schema auth to authenticated,anon;
grant execute on function auth.uid() to authenticated,anon;

create table public.projects(id uuid primary key,slug text not null);
create table public.project_members(project_id uuid,user_id uuid,role text);
create function app_private.require_marketplace_care_manual_admin(p_project uuid)
returns uuid language plpgsql stable set search_path to '' as $$
begin
 if not exists(select 1 from public.project_members m join public.projects p on p.id=m.project_id
 where m.project_id=p_project and m.user_id=auth.uid() and m.role in ('owner','admin') and p.slug='tuktuk-control')
 then raise exception 'ADMIN_REQUIRED' using errcode='42501'; end if;
 return auth.uid();
end $$;
create table public.service_requests(id uuid primary key,project_id uuid not null);
create table public.jobs(id uuid primary key,project_id uuid not null,service_request_id uuid not null,
 is_test boolean not null default false,test_deleted_at timestamptz,unique(project_id,service_request_id));
create table public.marketplace_admin_whatsapp_quotes(id uuid primary key,project_id uuid not null,
 job_id uuid,status text not null default 'quoted',request_key uuid);
create table app_private.marketplace_scheduled_assignments(id uuid primary key,project_id uuid not null,
 reassigned_from_id uuid,created_at timestamptz not null default clock_timestamp(),status text default 'pending');
create table app_private.marketplace_scheduled_commercial_links(assignment_id uuid primary key,project_id uuid not null,job_id uuid not null);
create table app_private.marketplace_open_scheduled_route_proofs(id uuid primary key,project_id uuid not null,
 distance_m integer,waypoints jsonb,origin jsonb,destination jsonb);
create table app_private.marketplace_open_scheduled_offers(id uuid primary key,project_id uuid not null,
 status text default 'quoted',assignment_id uuid,job_id uuid,claimed_driver_id uuid,claimed_vehicle_id uuid,
 route_proof_id uuid,pickup_at timestamptz,claim_deadline timestamptz,confirmed_at timestamptz,
 origin_area text,destination_area text,vehicle_code text,price_cup int,passenger_count int,notes text);
create table app_private.fixture_open_policy(project_id uuid primary key,enabled bool not null);
create function app_private.require_open_scheduled_admin(p_project uuid)
returns uuid language plpgsql stable set search_path to '' as $$
begin
 perform app_private.require_marketplace_care_manual_admin(p_project);
 if not exists(select 1 from app_private.fixture_open_policy p where p.project_id=p_project and p.enabled)
 then raise exception 'OPEN_DISABLED' using errcode='42501';end if;
 return auth.uid();
end $$;
create function app_private.open_scheduled_valid_area(p text) returns boolean language sql immutable as
$$select coalesce(p in ('Centro Habana','Playa'),false)$$;

\ir ../migrations/20261226164500_marketplace_dispatch_references.sql
create function pg_temp.assert_true(ok boolean,description text) returns void language plpgsql as
$$ begin if ok is distinct from true then raise exception 'ASSERTION: %',description;end if;end $$;
insert into public.projects values
 ('10000000-0000-0000-0000-000000000001','tuktuk-control'),
 ('10000000-0000-0000-0000-000000000002','tuktuk-control');
insert into public.project_members values
 ('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','owner'),
 ('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000002','operator'),
 ('10000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000003','admin');
select set_config('request.jwt.claim.sub','20000000-0000-0000-0000-000000000001',false);
-- Disabled by default, including inserts for old data. No migration backfill.
insert into public.marketplace_admin_whatsapp_quotes(id,project_id) values
 ('30000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001'),
 ('30000000-0000-0000-0000-000000000009','10000000-0000-0000-0000-000000000001');
select pg_temp.assert_true(not public.admin_marketplace_dispatch_references_ready('10000000-0000-0000-0000-000000000001'),'dormant readiness false');
select pg_temp.assert_true(public.admin_get_marketplace_dispatch_reference('10000000-0000-0000-0000-000000000001','quote','30000000-0000-0000-0000-000000000001') is null,'dormant no ref');
select pg_temp.assert_true((select count(*)=0 from app_private.marketplace_dispatch_references),'no dormant allocations');
select pg_temp.assert_true(not has_table_privilege('authenticated','app_private.marketplace_dispatch_references','select')
 and not has_table_privilege('anon','app_private.marketplace_dispatch_references','select')
 and not has_function_privilege('authenticated','app_private.ensure_marketplace_dispatch_reference(uuid,text,uuid)','execute')
 and not has_function_privilege('anon','public.admin_get_marketplace_dispatch_reference(uuid,text,uuid)','execute'),'deny direct registry or anon RPC');

-- Explicit fixture rollout only. Historic quote is assigned on first authorized read.
insert into app_private.marketplace_dispatch_reference_policy(project_id,enabled) values
 ('10000000-0000-0000-0000-000000000001',true),('10000000-0000-0000-0000-000000000002',true);
insert into app_private.fixture_open_policy values ('10000000-0000-0000-0000-000000000001',true);
select pg_temp.assert_true(public.admin_marketplace_dispatch_references_ready('10000000-0000-0000-0000-000000000001'),'authorized readiness true');
create temp table fixture_refs(label text primary key,ref text);
insert into fixture_refs select 'historic',public.admin_get_marketplace_dispatch_reference('10000000-0000-0000-0000-000000000001','quote','30000000-0000-0000-0000-000000000001');
insert into public.marketplace_admin_whatsapp_quotes(id,project_id) values
 ('30000000-0000-0000-0000-000000000002','10000000-0000-0000-0000-000000000001');
select pg_temp.assert_true(exists(select 1 from app_private.marketplace_dispatch_references where entity_id='30000000-0000-0000-0000-000000000002'),'automatic quote allocation');
insert into fixture_refs select 'return',public.admin_get_marketplace_dispatch_reference('10000000-0000-0000-0000-000000000001','quote','30000000-0000-0000-0000-000000000002');
select pg_temp.assert_true((select count(distinct ref)=2 and bool_and(ref ~ '^TUK-[2-9A-HJ-NP-Z]{5}$') from fixture_refs),'distinct ida/regreso and exact format');

-- Quote publication inserts request/job then updates link in the same transaction.
begin;
insert into public.service_requests values ('40000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001');
insert into public.jobs values ('50000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000001',false,null);
update public.marketplace_admin_whatsapp_quotes set job_id='50000000-0000-0000-0000-000000000001',status='published' where id='30000000-0000-0000-0000-000000000001';
commit;
select pg_temp.assert_true(public.admin_get_marketplace_dispatch_reference('10000000-0000-0000-0000-000000000001','job','50000000-0000-0000-0000-000000000001')=(select ref from fixture_refs where label='historic')
 and public.admin_get_marketplace_dispatch_reference('10000000-0000-0000-0000-000000000001','request','40000000-0000-0000-0000-000000000001')=(select ref from fixture_refs where label='historic'),'same reference pre and post job');
select pg_temp.assert_true((select count(*)=2 from app_private.marketplace_dispatch_references),'no orphan request/job alias');
select pg_temp.assert_true(public.admin_lookup_marketplace_dispatch_reference('10000000-0000-0000-0000-000000000001',lower((select ref from fixture_refs where label='historic')))->>'job_id'='50000000-0000-0000-0000-000000000001','authorized exact case-insensitive lookup');

-- Direct job gets request canonical; synthetic/test jobs get no code.
begin;
insert into public.service_requests values
 ('40000000-0000-0000-0000-000000000002','10000000-0000-0000-0000-000000000001'),
 ('40000000-0000-0000-0000-000000000003','10000000-0000-0000-0000-000000000001');
insert into public.jobs values
 ('50000000-0000-0000-0000-000000000002','10000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000002',false,null),
 ('50000000-0000-0000-0000-000000000003','10000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000003',true,null);
commit;
select pg_temp.assert_true(public.admin_get_marketplace_dispatch_reference('10000000-0000-0000-0000-000000000001','job','50000000-0000-0000-0000-000000000002') is not null
 and public.admin_get_marketplace_dispatch_reference('10000000-0000-0000-0000-000000000001','job','50000000-0000-0000-0000-000000000003') is null
 and not exists(select 1 from app_private.marketplace_dispatch_references where entity_id='40000000-0000-0000-0000-000000000003'),'direct live request and deny synthetic test');

-- Future independent care correction schema: new private acceptance reference,
-- same public dispatch reference, even when successor is inserted first.
alter table public.marketplace_admin_whatsapp_quotes add column superseded_by_quote_id uuid;
insert into public.marketplace_admin_whatsapp_quotes(id,project_id) values
 ('30000000-0000-0000-0000-000000000003','10000000-0000-0000-0000-000000000001');
insert into fixture_refs select 'corrected',public.admin_get_marketplace_dispatch_reference('10000000-0000-0000-0000-000000000001','quote','30000000-0000-0000-0000-000000000003');
begin;
insert into public.marketplace_admin_whatsapp_quotes(id,project_id) values
 ('30000000-0000-0000-0000-000000000004','10000000-0000-0000-0000-000000000001');
update public.marketplace_admin_whatsapp_quotes set superseded_by_quote_id='30000000-0000-0000-0000-000000000004', status='superseded'
 where id='30000000-0000-0000-0000-000000000003';
commit;
select pg_temp.assert_true(public.admin_get_marketplace_dispatch_reference('10000000-0000-0000-0000-000000000001','quote','30000000-0000-0000-0000-000000000004')=(select ref from fixture_refs where label='corrected')
 and not exists(select 1 from app_private.marketplace_dispatch_references where entity_id='30000000-0000-0000-0000-000000000004')
 and public.admin_lookup_marketplace_dispatch_reference('10000000-0000-0000-0000-000000000001',(select ref from fixture_refs where label='corrected'))->>'entity_id'='30000000-0000-0000-0000-000000000004','correction preserves public reference and resolves current quote');
begin;
insert into public.service_requests values ('40000000-0000-0000-0000-000000000004','10000000-0000-0000-0000-000000000001');
insert into public.jobs values ('50000000-0000-0000-0000-000000000004','10000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000004',false,null);
update public.marketplace_admin_whatsapp_quotes set job_id='50000000-0000-0000-0000-000000000004',status='published' where id='30000000-0000-0000-0000-000000000004';
commit;
select pg_temp.assert_true(public.admin_lookup_marketplace_dispatch_reference('10000000-0000-0000-0000-000000000001',(select ref from fixture_refs where label='corrected'))->>'job_id'='50000000-0000-0000-0000-000000000004','original reference resolves corrected job');

-- Open offer only shares coarse areas; after claim the same ref survives.
insert into app_private.marketplace_open_scheduled_route_proofs values
 ('60000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001',4200,'[]',
 '{"private":"Exact origin, phone 55512345"}','{"private":"Exact destination"}');
insert into app_private.marketplace_open_scheduled_offers(id,project_id,status,route_proof_id,pickup_at,claim_deadline,confirmed_at,origin_area,destination_area,vehicle_code,price_cup,passenger_count,notes) values
 ('70000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001','open','60000000-0000-0000-0000-000000000001',
 now()+interval '2 hours',now()+interval '1 hour',now(),'Centro Habana','Playa','tricycle',2500,3,'PRIVATE NAME AND PHONE');
insert into fixture_refs select 'offer',public.admin_get_marketplace_dispatch_reference('10000000-0000-0000-0000-000000000001','open_offer','70000000-0000-0000-0000-000000000001');
do $$declare p jsonb;begin
 p:=public.admin_get_marketplace_open_offer_whatsapp_payload('10000000-0000-0000-0000-000000000001','70000000-0000-0000-0000-000000000001');
 if p->>'origin'<>'Centro Habana' or p->>'destination'<>'Playa' or p->>'passengers'<>'3'
  or p->>'price'<>'2500' or p->>'reference'<>(select ref from fixture_refs where label='offer')
  or p::text like '%PRIVATE%' or p::text like '%Exact%' or p::text like '%55512345%' or p ? 'comment'
 then raise exception 'OPEN_PAYLOAD_PRIVACY_OR_REFERENCE';end if;
end $$;
begin;
insert into app_private.marketplace_scheduled_assignments(id,project_id,status) values
 ('80000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001','accepted');
insert into public.service_requests values ('40000000-0000-0000-0000-000000000005','10000000-0000-0000-0000-000000000001');
insert into public.jobs values ('50000000-0000-0000-0000-000000000005','10000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000005',false,null);
insert into app_private.marketplace_scheduled_commercial_links values
 ('80000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001','50000000-0000-0000-0000-000000000005');
update app_private.marketplace_open_scheduled_offers set status='claimed',assignment_id='80000000-0000-0000-0000-000000000001',
 job_id='50000000-0000-0000-0000-000000000005' where id='70000000-0000-0000-0000-000000000001';
commit;
select pg_temp.assert_true(public.admin_get_marketplace_dispatch_reference('10000000-0000-0000-0000-000000000001','job','50000000-0000-0000-0000-000000000005')=(select ref from fixture_refs where label='offer')
 and public.admin_get_marketplace_dispatch_reference('10000000-0000-0000-0000-000000000001','assignment','80000000-0000-0000-0000-000000000001')=(select ref from fixture_refs where label='offer')
 and not exists(select 1 from app_private.marketplace_dispatch_references where entity_id in ('80000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000005')),'claim preserves offer reference without assignment alias');
do $$begin
 begin perform public.admin_get_marketplace_open_offer_whatsapp_payload('10000000-0000-0000-0000-000000000001','70000000-0000-0000-0000-000000000001');
 raise exception 'CLAIMED_SHARE_ALLOWED'; exception when invalid_parameter_value then null;end;
end $$;

-- Private assignment + later reassignment, independent return retained separately.
insert into app_private.marketplace_scheduled_assignments(id,project_id,status) values
 ('80000000-0000-0000-0000-000000000002','10000000-0000-0000-0000-000000000001','pending');
insert into fixture_refs select 'assigned',public.admin_get_marketplace_dispatch_reference('10000000-0000-0000-0000-000000000001','assignment','80000000-0000-0000-0000-000000000002');
begin;
insert into app_private.marketplace_scheduled_assignments(id,project_id,reassigned_from_id,status) values
 ('80000000-0000-0000-0000-000000000003','10000000-0000-0000-0000-000000000001','80000000-0000-0000-0000-000000000002','accepted');
insert into public.service_requests values ('40000000-0000-0000-0000-000000000006','10000000-0000-0000-0000-000000000001');
insert into public.jobs values ('50000000-0000-0000-0000-000000000006','10000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000006',false,null);
insert into app_private.marketplace_scheduled_commercial_links values
 ('80000000-0000-0000-0000-000000000003','10000000-0000-0000-0000-000000000001','50000000-0000-0000-0000-000000000006');
commit;
select pg_temp.assert_true(public.admin_get_marketplace_dispatch_reference('10000000-0000-0000-0000-000000000001','job','50000000-0000-0000-0000-000000000006')=(select ref from fixture_refs where label='assigned')
 and public.admin_lookup_marketplace_dispatch_reference('10000000-0000-0000-0000-000000000001',(select ref from fixture_refs where label='assigned'))->>'job_id'='50000000-0000-0000-0000-000000000006','same private assignment across reassignment');

-- Project boundary and read-only operator. The code is never a permission.
select set_config('request.jwt.claim.sub','20000000-0000-0000-0000-000000000002',false);
set role authenticated;
do $$begin
 if public.admin_marketplace_dispatch_references_ready('10000000-0000-0000-0000-000000000001') then raise exception 'OPERATOR_READY';end if;
 begin perform public.admin_get_marketplace_dispatch_reference('10000000-0000-0000-0000-000000000001','quote','30000000-0000-0000-0000-000000000001');
 raise exception 'OPERATOR_ALLOWED';exception when insufficient_privilege then null;end;
end $$;
reset role;
select set_config('request.jwt.claim.sub','20000000-0000-0000-0000-000000000003',false);
select pg_temp.assert_true(public.admin_get_marketplace_dispatch_reference('10000000-0000-0000-0000-000000000002','quote','30000000-0000-0000-0000-000000000001') is null
 and public.admin_lookup_marketplace_dispatch_reference('10000000-0000-0000-0000-000000000002',(select ref from fixture_refs where label='historic')) is null,'cross project source/ref denied');
insert into public.marketplace_admin_whatsapp_quotes(id,project_id) values
 ('30000000-0000-0000-0000-000000000005','10000000-0000-0000-0000-000000000002');
select pg_temp.assert_true((select count(*)=count(distinct reference) and bool_and(reference ~ '^TUK-[2-9A-HJ-NP-Z]{5}$') from app_private.marketplace_dispatch_references),'global exact uniqueness');
select set_config('request.jwt.claim.sub','20000000-0000-0000-0000-000000000001',false);

-- Seed 300...009 was created dormant; leave it unallocated for race test.
select pg_temp.assert_true(not exists(select 1 from app_private.marketplace_dispatch_references where entity_id='30000000-0000-0000-0000-000000000009'),'deferred historical race seed unallocated');
do $$begin
  begin
    insert into app_private.marketplace_dispatch_references(project_id,entity_kind,entity_id,reference)
    values('10000000-0000-0000-0000-000000000002','quote','30000000-0000-0000-0000-000000000010',(select ref from fixture_refs where label='historic'));
    raise exception 'DUPLICATE_CODE_ACCEPTED';
  exception when unique_violation then null;end;
end $$;
-- Browser fixture: a separate still-open offer, safe coarse payload and no PII.
insert into app_private.marketplace_open_scheduled_route_proofs values
 ('60000000-0000-0000-0000-000000000002','10000000-0000-0000-0000-000000000001',3100,'[{"area":"private intermediate"}]',
 '{"private":"Exact location"}','{"private":"Exact destination"}');
insert into app_private.marketplace_open_scheduled_offers(id,project_id,status,route_proof_id,pickup_at,claim_deadline,confirmed_at,origin_area,destination_area,vehicle_code,price_cup,passenger_count,notes) values
 ('70000000-0000-0000-0000-000000000002','10000000-0000-0000-0000-000000000001','open','60000000-0000-0000-0000-000000000002',
 now()+interval '3 hours',now()+interval '2 hours',now(),'Playa','Centro Habana','light_car',3000,4,'PRIVATE NOT TO SHARE');
-- A closed/expired or disabled future offer cannot generate a group payload.
begin;
update app_private.marketplace_open_scheduled_offers
 set claim_deadline=now()-interval '1 second' where id='70000000-0000-0000-0000-000000000002';
do $$begin
 begin perform public.admin_get_marketplace_open_offer_whatsapp_payload('10000000-0000-0000-0000-000000000001','70000000-0000-0000-0000-000000000002');
 raise exception 'EXPIRED_SHARE_ALLOWED';exception when invalid_parameter_value then null;end;
end $$;
rollback;
begin;
update app_private.marketplace_dispatch_reference_policy set enabled=false
 where project_id='10000000-0000-0000-0000-000000000001';
select pg_temp.assert_true(not public.admin_marketplace_dispatch_references_ready('10000000-0000-0000-0000-000000000001')
 and public.admin_get_marketplace_dispatch_reference('10000000-0000-0000-0000-000000000001','quote','30000000-0000-0000-0000-000000000001') is null
 and public.admin_lookup_marketplace_dispatch_reference('10000000-0000-0000-0000-000000000001',(select ref from fixture_refs where label='historic')) is null,'emergency gate stops reads but preserves registry');
do $$begin
 begin perform public.admin_get_marketplace_open_offer_whatsapp_payload('10000000-0000-0000-0000-000000000001','70000000-0000-0000-0000-000000000002');
 raise exception 'DISABLED_SHARE_ALLOWED';exception when invalid_parameter_value then null;end;
end $$;
rollback;
select pg_temp.assert_true(public.admin_get_marketplace_dispatch_reference('10000000-0000-0000-0000-000000000001','quote','30000000-0000-0000-0000-000000000001')=(select ref from fixture_refs where label='historic'),'re-enable keeps code');
begin;
update public.marketplace_admin_whatsapp_quotes set superseded_by_quote_id='30000000-0000-0000-0000-000000000003'
 where id='30000000-0000-0000-0000-000000000004';
select pg_temp.assert_true(public.admin_get_marketplace_dispatch_reference('10000000-0000-0000-0000-000000000001','quote','30000000-0000-0000-0000-000000000004') is null,'correction cycle fails closed');
rollback;
select 'dispatch references SQL fixture passed' as result;
