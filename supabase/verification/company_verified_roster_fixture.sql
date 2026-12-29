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
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
select app_private.tuktuk_company_dispatch_approve(current_setting('vquote.ca')::uuid,current_setting('vquote.order')::uuid,current_setting('vquote.plan')::uuid,current_setting('vquote.proof3')::uuid,current_setting('vquote.qid3')::uuid,current_setting('vquote.r2')::uuid,'00000000-0000-0000-0000-000000000811') as approval \gset
select set_config('roster.approval',:'approval',false);
begin read only;
do $$declare x jsonb;c jsonb;begin
 x:=public.admin_tuktuk_company_verified_roster('00000000-0000-0000-0000-000000000100',current_setting('roster.approval')::uuid,'',20);
 if x->>'snapshot_only'<>'true' or jsonb_array_length(x->'candidates')<>1 then raise exception 'wrong eligible roster %',x;end if;
 c:=x->'candidates'->0;
 if c->>'driver_id'<>'00000000-0000-0000-0000-000000000801' or c->>'vehicle_id'<>'fixture-moto' or c->>'category_code'<>'motorcycle' or c-array['driver_id','display_name','vehicle_id','category_code']::text[]<>'{}'::jsonb then raise exception 'wrong roster projection';end if;
 if jsonb_array_length(public.admin_tuktuk_company_verified_roster('00000000-0000-0000-0000-000000000100',current_setting('roster.approval')::uuid,'otro',20)->'candidates')<>0 then raise exception 'prefix leak';end if;
 begin perform public.admin_tuktuk_company_verified_roster('00000000-0000-0000-0000-000000000100',current_setting('roster.approval')::uuid,'',21);raise exception 'unbounded list';exception when invalid_parameter_value then null;end;
 begin perform public.admin_tuktuk_company_verified_roster('00000000-0000-0000-0000-000000000100',gen_random_uuid(),'',20);raise exception 'unapproved route';exception when insufficient_privilege then null;end;
 if has_function_privilege('authenticated','public.admin_tuktuk_company_verified_roster(uuid,uuid,text,integer)','execute') or has_function_privilege('service_role','app_private.tuktuk_company_admin_verified_roster(uuid,uuid,text,integer)','execute') then raise exception 'candidate grant exposed';end if;
end $$;
commit;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',false);
do $$begin
 begin perform public.admin_tuktuk_company_verified_roster('00000000-0000-0000-0000-000000000100',current_setting('roster.approval')::uuid,'',20);raise exception 'company saw roster';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
-- Mutate only isolated fixture, prove each gate denies.
do $$declare stmt text;begin
 foreach stmt in array array[
  'update app_private.fixture_driver_finance set balance=0 where driver_id=''00000000-0000-0000-0000-000000000801''',
  'update app_private.fixture_driver_finance set debt=1 where driver_id=''00000000-0000-0000-0000-000000000801''',
  'update app_private.fixture_driver_finance set verified=false where driver_id=''00000000-0000-0000-0000-000000000801''',
  'update app_private.fixture_driver_finance set onboarded=false where driver_id=''00000000-0000-0000-0000-000000000801''',
  'update public.driver_vehicle_assignments set is_available=false where driver_user_id=''00000000-0000-0000-0000-000000000801''',
  'update public.vehicles set cargo_capacity_kg=0.1 where id=''fixture-moto''',
  'update public.vehicles set cargo_length_cm=0.1,cargo_width_cm=0.1,cargo_height_cm=0.1 where id=''fixture-moto''',
  'update public.vehicle_categories set active=false where code=''motorcycle''',
  'update app_private.marketplace_impulsa_applications set status=''pending'' where driver_user_id=''00000000-0000-0000-0000-000000000801'''
 ] loop
  begin
   execute stmt;
   if jsonb_array_length(public.admin_tuktuk_company_verified_roster('00000000-0000-0000-0000-000000000100',current_setting('roster.approval')::uuid,'',20)->'candidates')<>0 then raise exception 'roster gate bypass: %',stmt;end if;
   raise exception 'rollback synthetic gate test' using errcode='P0002';
  exception when no_data_found then null;end;
 end loop;
end $$;
insert into app_private.marketplace_scheduled_assignments
 select project_id,'00000000-0000-0000-0000-000000000801'::uuid,'accepted',null,depart_at,60 from public.tuktuk_company_route_plans where id=current_setting('vquote.plan')::uuid;
do $$begin
 if jsonb_array_length(public.admin_tuktuk_company_verified_roster('00000000-0000-0000-0000-000000000100',current_setting('roster.approval')::uuid,'',20)->'candidates')<>0 then raise exception 'scheduled conflict bypass';end if;
end $$;
delete from app_private.marketplace_scheduled_assignments;
insert into app_private.marketplace_open_scheduled_offers
 select project_id,'00000000-0000-0000-0000-000000000801'::uuid,'fixture-moto','claimed',null,depart_at,60 from public.tuktuk_company_route_plans where id=current_setting('vquote.plan')::uuid;
do $$begin
 if jsonb_array_length(public.admin_tuktuk_company_verified_roster('00000000-0000-0000-0000-000000000100',current_setting('roster.approval')::uuid,'',20)->'candidates')<>0 then raise exception 'open scheduled conflict bypass';end if;
 if exists(select 1 from app_private.tuktuk_company_native_offers) or exists(select 1 from public.wallet_transactions) or exists(select 1 from public.commission_reservations) then raise exception 'roster wrote dispatch/finance';end if;
end $$;
\echo PASS: read-only approved-proof roster, no grants, no customer visibility, current Impulsa/identity/vehicle/wallet/capacity/schedule gates, no jobs or wallet writes from lookup.
