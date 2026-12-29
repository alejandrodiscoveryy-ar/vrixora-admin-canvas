\set ON_ERROR_STOP on
-- After access → orders → route proof → verified quote fixtures, in SAME fresh disposable database.
-- This test uses actual candidate verified_acceptances (no stub) + synthetic native fleet/Storage metadata.
reset role;
create table public.jobs(id uuid primary key,project_id uuid not null,status text not null,final_price numeric not null,currency text not null,is_test boolean not null,test_deleted_at timestamptz,unique(project_id,id));
create table public.driver_profiles(project_id uuid not null,user_id uuid not null,status text not null,suspended_at timestamptz,activated_at timestamptz,primary key(project_id,user_id));
create table app_private.marketplace_impulsa_applications(project_id uuid not null,driver_user_id uuid not null,status text not null,primary key(project_id,driver_user_id));
create table public.job_assignments(id uuid primary key,project_id uuid not null,job_id uuid not null,driver_user_id uuid not null,vehicle_id text not null,accepted_at timestamptz not null,completed_at timestamptz,billing_mode text not null,commission_amount_snapshot numeric not null,unique(project_id,id),unique(project_id,job_id));
create schema storage;
create table storage.objects(id uuid primary key,bucket_id text not null,name text not null,metadata jsonb not null,unique(bucket_id,name));
\ir ../../docs/security/tuktuk-company-delivery-evidence-candidate.sql
-- Re-authorize the fixture's original company actor after verification fixture's explicit revocation test.
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
select public.tuktuk_company_invite(current_setting('vquote.ca')::uuid,'verified-a@example.test',48) as restore_invite \gset
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',false);
select public.tuktuk_company_claim(:'restore_invite');
reset role;
set role service_role;
do $$begin
 if not public.service_tuktuk_company_require_accepted_route_quote('00000000-0000-0000-0000-000000000240',current_setting('vquote.ca')::uuid,current_setting('vquote.order')::uuid,current_setting('vquote.plan')::uuid,current_setting('vquote.proof3')::uuid,current_setting('vquote.qid3')::uuid) then raise exception 'verified dispatch gate failed';end if;
end $$;
reset role;
\set ON_ERROR_STOP on
-- Runs after full access/orders/proof/quote/integrated evidence fixtures, same disposable DB.
-- These minimal additional native shapes intentionally ALLOW zero commission/new mode for candidate
-- tests. Real main rejects the new mode; no parity or activation claimed.
reset role;
alter table public.jobs add column commission_rate_snapshot numeric not null default 0,
 add column service_code text not null default 'cargo',add column expires_at timestamptz,
 add column assigned_driver_user_id uuid,add column assigned_vehicle_id text;
alter table public.job_assignments add column acceptance_idempotency_key uuid not null default gen_random_uuid(),
 add column cancelled_at timestamptz;
create table public.driver_vehicle_assignments(project_id uuid,driver_user_id uuid,vehicle_id text,is_active boolean,is_available boolean,accepting_jobs boolean,primary key(project_id,driver_user_id,vehicle_id));
create table public.commission_reservations(project_id uuid,job_id uuid,amount numeric);
create table public.wallet_transactions(project_id uuid,source_id text,source_type text,amount_delta numeric);
create table app_private.fixture_driver_finance(project_id uuid,driver_id uuid,balance numeric,debt numeric,verified boolean,onboarded boolean,primary key(project_id,driver_id));
create function app_private.marketplace_driver_identity_verified_v1(p uuid,d uuid) returns boolean language sql stable as $$select verified from app_private.fixture_driver_finance where project_id=p and driver_id=d$$;
create function app_private.marketplace_onboarding_requirements_complete(d uuid,v text) returns boolean language sql stable as $$select onboarded from app_private.fixture_driver_finance where driver_id=d$$;
create function app_private.marketplace_wallet_available_balance(p uuid,d uuid) returns numeric language sql stable as $$select balance from app_private.fixture_driver_finance where project_id=p and driver_id=d$$;
create function app_private.wallet_debt(p uuid,d uuid) returns numeric language sql stable as $$select debt from app_private.fixture_driver_finance where project_id=p and driver_id=d$$;
\ir ../../docs/security/tuktuk-company-native-dispatch-candidate.sql
insert into auth.users(id,email,email_confirmed_at) values
 ('00000000-0000-0000-0000-000000000801','dispatch-driver@example.test',now()),
 ('00000000-0000-0000-0000-000000000802','unverified-driver@example.test',now());
insert into public.driver_profiles values
 ('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000801','active',null,now()),
 ('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000802','active',null,now());
insert into app_private.marketplace_impulsa_applications values
 ('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000801','approved'),
 ('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000802','approved');
insert into app_private.fixture_driver_finance values
 ('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000801',1000,0,true,true),
 ('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000802',1000,0,false,true);
insert into public.driver_vehicle_assignments values
 ('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000801','fixture-moto',true,true,true),
 ('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000801','fixture-tricycle',true,true,true),
 ('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000802','fixture-moto',true,true,true);

-- Additional authoritative native column shapes from read-only production metadata (no real data).
alter table public.profiles add column display_name text;
alter table public.vehicles add column owner_user_id uuid;
create table public.vehicle_categories(project_id uuid,code text,active boolean,primary key(project_id,code));
create table app_private.marketplace_scheduled_assignments(project_id uuid,driver_id uuid,status text,cancelled_at timestamptz,pickup_at timestamptz,duration_minutes integer);
create table app_private.marketplace_open_scheduled_offers(project_id uuid,claimed_driver_id uuid,claimed_vehicle_id text,status text,cancelled_at timestamptz,pickup_at timestamptz,duration_minutes integer);
insert into public.profiles(id,email,display_name) values
 ('00000000-0000-0000-0000-000000000801','dispatch-driver@example.test','Conductor prueba Uno'),
 ('00000000-0000-0000-0000-000000000802','unverified-driver@example.test','Conductor prueba Dos');
update public.vehicles set owner_user_id='00000000-0000-0000-0000-000000000801' where id in ('fixture-moto','fixture-tricycle');
insert into public.vehicles(project_id,id,category_code,marketplace_status,deleted_at,cargo_capacity_kg,cargo_volume_m3,cargo_length_cm,cargo_width_cm,cargo_height_cm,owner_user_id)
 select project_id,'fixture-unverified',category_code,marketplace_status,deleted_at,cargo_capacity_kg,cargo_volume_m3,cargo_length_cm,cargo_width_cm,cargo_height_cm,'00000000-0000-0000-0000-000000000802'::uuid from public.vehicles where id='fixture-moto';
insert into public.vehicle_services(project_id,vehicle_id,service_code,enabled) select project_id,'fixture-unverified',service_code,enabled from public.vehicle_services where vehicle_id='fixture-moto';
insert into public.driver_vehicle_assignments values('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000802','fixture-unverified',true,true,true);
insert into public.vehicle_categories values('00000000-0000-0000-0000-000000000100','motorcycle',true),('00000000-0000-0000-0000-000000000100','tricycle',true);
\ir ../../docs/security/tuktuk-company-verified-roster-candidate.sql

\ir ../../docs/security/tuktuk-company-personal-selection-candidate.sql
\ir ../../docs/security/tuktuk-company-quote-revision-v2-candidate.sql
-- Actual native roster prerequisites in synthetic fixture; separate driver per simultaneous route.
update app_private.fixture_driver_finance set verified=true where driver_id='00000000-0000-0000-0000-000000000802';
update public.vehicles set owner_user_id='00000000-0000-0000-0000-000000000802' where id='fixture-tricycle';
insert into public.driver_vehicle_assignments values('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000802','fixture-tricycle',true,true,true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
select app_private.tuktuk_company_dispatch_approve(current_setting('vquote.ca')::uuid,current_setting('vquote.order')::uuid,current_setting('vquote.plan')::uuid,current_setting('vquote.proof3')::uuid,current_setting('vquote.qid3')::uuid,current_setting('vquote.r1')::uuid,gen_random_uuid()) as appr1 \gset
select app_private.tuktuk_company_dispatch_approve(current_setting('vquote.ca')::uuid,current_setting('vquote.order')::uuid,current_setting('vquote.plan')::uuid,current_setting('vquote.proof3')::uuid,current_setting('vquote.qid3')::uuid,current_setting('vquote.r2')::uuid,gen_random_uuid()) as appr2 \gset
select set_config('v2.appr1',:'appr1',false),set_config('v2.appr2',:'appr2',false);
select set_config('v2.inputs',jsonb_build_array(jsonb_build_object('approval_id',:'appr1','driver_id','00000000-0000-0000-0000-000000000802','vehicle_id','fixture-tricycle'),jsonb_build_object('approval_id',:'appr2','driver_id','00000000-0000-0000-0000-000000000801','vehicle_id','fixture-moto'))::text,false);
select app_private.tuktuk_company_propose_revision_v2('00000000-0000-0000-0000-000000000100',current_setting('vquote.order')::uuid,current_setting('v2.inputs')::jsonb,'00000000-0000-0000-0000-000000000891')->>'revision_id' as rev1 \gset
select set_config('v2.rev1',:'rev1',false);
do $$declare q jsonb;begin
 q:=app_private.tuktuk_company_propose_revision_v2('00000000-0000-0000-0000-000000000100',current_setting('vquote.order')::uuid,current_setting('v2.inputs')::jsonb,'00000000-0000-0000-0000-000000000891');
 if q->>'revision_id'<>current_setting('v2.rev1') or q->>'gross_cup_cents'<>'1599400' or q->>'accepted_at' is not null or q::text like '%driver_id%' or q::text like '%commission%' then raise exception 'wrong revision result %',q;end if;
 if (select cup_cents from app_private.tuktuk_company_order_quotes where id=current_setting('vquote.qid3')::uuid)<>1336250 then raise exception 'v1 accepted changed';end if;
 begin perform app_private.tuktuk_company_propose_revision_v2('00000000-0000-0000-0000-000000000100',current_setting('vquote.order')::uuid,jsonb_build_array(current_setting('v2.inputs')::jsonb->0),gen_random_uuid());raise exception 'partial quote';exception when invalid_parameter_value then null;end;
end $$;
-- Stale daily allocation is rejected on acceptance. Synthetic prior award tests zero
-- additional helper revision arithmetic, not a real selection or allocation.
do $$declare day date;c uuid:=current_setting('vquote.ca')::uuid; q jsonb;begin
 begin
 select (depart_at at time zone 'America/Havana')::date into day from public.tuktuk_company_route_plans where id=current_setting('vquote.plan')::uuid;
 insert into app_private.tuktuk_company_daily_helper_candidates(project_id,driver_id,service_day,company_id,first_approval_id,helper_gross_cup_cents)
 values('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000802',day,c,current_setting('v2.appr2')::uuid,500000);
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',true);
 begin perform app_private.tuktuk_company_accept_revision_v2(c,current_setting('v2.rev1')::uuid,gen_random_uuid());raise exception 'stale helper accepted';exception when invalid_parameter_value then null;end;
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',true);
 q:=app_private.tuktuk_company_propose_revision_v2('00000000-0000-0000-0000-000000000100',current_setting('vquote.order')::uuid,current_setting('v2.inputs')::jsonb,gen_random_uuid());
 if q->>'gross_cup_cents'<>'1099400' or (select helper_cup_cents from app_private.tuktuk_company_quote_revisions_v2 where id=(q->>'revision_id')::uuid)<>500000 then raise exception 'zero extra daily support incorrect %',q;end if;
 raise exception 'rollback synthetic award and revision' using errcode='P0002';
 exception when no_data_found then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
update public.project_exchange_settings set current_rate=1001,rate_updated_at=now();
select app_private.tuktuk_company_propose_revision_v2('00000000-0000-0000-0000-000000000100',current_setting('vquote.order')::uuid,current_setting('v2.inputs')::jsonb,'00000000-0000-0000-0000-000000000892')->>'revision_id' as rev2 \gset
select set_config('v2.rev2',:'rev2',false);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000241',false);
do $$begin
 begin perform app_private.tuktuk_company_accept_revision_v2(current_setting('vquote.ca')::uuid,current_setting('v2.rev2')::uuid,gen_random_uuid());raise exception 'other company accepted';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',false);
do $$begin
 begin perform app_private.tuktuk_company_accept_revision_v2(current_setting('vquote.ca')::uuid,current_setting('v2.rev1')::uuid,gen_random_uuid());raise exception 'superseded accepted';exception when invalid_parameter_value then null;end;
end $$;
select app_private.tuktuk_company_accept_revision_v2(current_setting('vquote.ca')::uuid,current_setting('v2.rev2')::uuid,'00000000-0000-0000-0000-000000000893') as accepted \gset
select set_config('v2.accepted',:'accepted',false);
update public.project_exchange_settings set current_rate=1002,rate_updated_at=now();
do $$declare q jsonb;begin
 q:=app_private.tuktuk_company_accept_revision_v2(current_setting('vquote.ca')::uuid,current_setting('v2.rev2')::uuid,'00000000-0000-0000-0000-000000000893');
 if q<>current_setting('v2.accepted')::jsonb or q->>'previous_revision'<>current_setting('v2.rev1') or q->>'gross_cup_cents'<>'1600600' or q->>'accepted_at' is null then raise exception 'accepted revision mutated %',q;end if;
 if (select count(*) from app_private.tuktuk_company_quote_revision_acceptances_v2)<>1 or (select cup_cents from app_private.tuktuk_company_order_quotes where id=current_setting('vquote.qid3')::uuid)<>1336250 or exists(select 1 from app_private.tuktuk_company_personal_selection_candidates) or exists(select 1 from app_private.tuktuk_company_daily_helper_candidates) or exists(select 1 from public.jobs) or exists(select 1 from public.wallet_transactions) then raise exception 'unexpected real allocation or v1 change';end if;
 if has_function_privilege('authenticated','app_private.tuktuk_company_accept_revision_v2(uuid,uuid,uuid)','execute') then raise exception 'v2 exposed';end if;
end $$;
\echo PASS: immutable v2 revision chain, fresh company acceptance and current FX/contract, daily helper reduction and stale reject, no mutation of v1 or native/finance.
