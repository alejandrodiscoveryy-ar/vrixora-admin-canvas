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
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',false);
do $$begin
 begin perform app_private.tuktuk_company_dispatch_approve(current_setting('vquote.ca')::uuid,current_setting('vquote.order')::uuid,current_setting('vquote.plan')::uuid,current_setting('vquote.proof3')::uuid,current_setting('vquote.qid3')::uuid,current_setting('vquote.r2')::uuid,gen_random_uuid());raise exception 'company self-approved dispatch';exception when insufficient_privilege then null;end;
 if has_function_privilege('authenticated','app_private.tuktuk_company_dispatch_approve(uuid,uuid,uuid,uuid,uuid,uuid,uuid)','execute') or has_function_privilege('service_role','app_private.tuktuk_company_bind_native_offer(uuid,uuid)','execute') or has_function_privilege('authenticated','app_private.tuktuk_company_driver_offer_ticket(uuid,text)','execute') or has_table_privilege('service_role','app_private.tuktuk_company_net_payable_candidates','insert') then raise exception 'candidate exposed callable interface';end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
select app_private.tuktuk_company_dispatch_approve(current_setting('vquote.ca')::uuid,current_setting('vquote.order')::uuid,current_setting('vquote.plan')::uuid,current_setting('vquote.proof3')::uuid,current_setting('vquote.qid3')::uuid,current_setting('vquote.r2')::uuid,'00000000-0000-0000-0000-000000000811') as approval \gset
select set_config('dispatch.approval',:'approval',false);
do $$declare a uuid:=current_setting('dispatch.approval')::uuid; s jsonb;begin
 if app_private.tuktuk_company_dispatch_approve(current_setting('vquote.ca')::uuid,current_setting('vquote.order')::uuid,current_setting('vquote.plan')::uuid,current_setting('vquote.proof3')::uuid,current_setting('vquote.qid3')::uuid,current_setting('vquote.r2')::uuid,'00000000-0000-0000-0000-000000000811')<>a then raise exception 'approval retry changed';end if;
 begin perform app_private.tuktuk_company_dispatch_approve(current_setting('vquote.ca')::uuid,current_setting('vquote.order')::uuid,current_setting('vquote.plan')::uuid,current_setting('vquote.proof3')::uuid,current_setting('vquote.qid3')::uuid,current_setting('vquote.r2')::uuid,gen_random_uuid());raise exception 'double approval';exception when invalid_parameter_value then null;end;
 begin perform app_private.tuktuk_company_dispatch_approve(current_setting('vquote.ca')::uuid,current_setting('vquote.order')::uuid,current_setting('vquote.plan')::uuid,current_setting('vquote.proof1')::uuid,current_setting('vquote.qid1')::uuid,current_setting('vquote.r2')::uuid,gen_random_uuid());raise exception 'unaccepted proof authorized';exception when insufficient_privilege then null;end;
 s:=app_private.tuktuk_company_native_job_spec(a);
 if s->>'billing_mode'<>'company_net_paid' or s->>'category_code'<>'motorcycle' or (s->>'commission_rate_snapshot')::numeric<>0 or (s->>'final_price')::numeric<>(select driver_net_cup_cents::numeric/100 from app_private.tuktuk_company_quote_route_lines where quote_id=current_setting('vquote.qid3')::uuid and route_id=current_setting('vquote.r2')::uuid) then raise exception 'incorrect native price';end if;
end $$;
-- The candidate does not write jobs: synthetic fixture provides native published row, intentionally using future zero-rate shape.
insert into public.jobs(id,project_id,status,final_price,currency,is_test,test_deleted_at,commission_rate_snapshot,service_code,expires_at)
 values('00000000-0000-0000-0000-000000000820','00000000-0000-0000-0000-000000000100','published',1,'CUP',false,null,0,'cargo',now()+interval '5 minutes');
do $$begin
 begin perform app_private.tuktuk_company_bind_native_offer(current_setting('dispatch.approval')::uuid,'00000000-0000-0000-0000-000000000820');raise exception 'wrong job net bound';exception when invalid_parameter_value then null;end;
end $$;
update public.jobs set final_price=(app_private.tuktuk_company_native_job_spec(current_setting('dispatch.approval')::uuid)->>'final_price')::numeric where id='00000000-0000-0000-0000-000000000820';
insert into public.commission_reservations values('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000820',1);
do $$begin
 begin perform app_private.tuktuk_company_bind_native_offer(current_setting('dispatch.approval')::uuid,'00000000-0000-0000-0000-000000000820');raise exception 'wallet reservation job bound';exception when invalid_parameter_value then null;end;
end $$;
delete from public.commission_reservations;
select app_private.tuktuk_company_bind_native_offer(:'approval','00000000-0000-0000-0000-000000000820');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000801',false);
do $$declare t jsonb; a uuid:=current_setting('dispatch.approval')::uuid;begin
 t:=app_private.tuktuk_company_driver_offer_ticket(a,'fixture-moto');
 if t-'offer_id'-'currency'-'net_cup_cents'-'support_cup_cents'-'support_included'-'stop_count'-'vehicle_type'<>'{}'::jsonb or t->>'support_included'<>'true'
 or (t->>'net_cup_cents')::bigint<>(select driver_net_cup_cents from app_private.tuktuk_company_quote_route_lines where quote_id=current_setting('vquote.qid3')::uuid and route_id=current_setting('vquote.r2')::uuid)
 then raise exception 'offer financial scope invalid';end if;
 begin perform app_private.tuktuk_company_driver_offer_ticket(a,'fixture-tricycle');raise exception 'wrong modality ticket';exception when insufficient_privilege then null;end;
 update app_private.fixture_driver_finance set balance=0 where driver_id=auth.uid();
 begin perform app_private.tuktuk_company_driver_offer_ticket(a,'fixture-moto');raise exception 'zero wallet ticket';exception when insufficient_privilege then null;end;
 update app_private.fixture_driver_finance set balance=1000,debt=1 where driver_id=auth.uid();
 begin perform app_private.tuktuk_company_driver_offer_ticket(a,'fixture-moto');raise exception 'debt ticket';exception when insufficient_privilege then null;end;
 update app_private.fixture_driver_finance set debt=0 where driver_id=auth.uid();
 update public.vehicles set cargo_capacity_kg=0.1 where id='fixture-moto';
 begin perform app_private.tuktuk_company_driver_offer_ticket(a,'fixture-moto');raise exception 'under-capacity ticket';exception when insufficient_privilege then null;end;
 update public.vehicles set cargo_capacity_kg=10 where id='fixture-moto';
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000802',false);
do $$begin
 begin perform app_private.tuktuk_company_driver_offer_ticket(current_setting('dispatch.approval')::uuid,'fixture-moto');raise exception 'unverified driver ticket';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000801',false);
-- Simulated native atomic assignment; this fixture is not the native accept path.
update public.jobs set status='accepted',assigned_driver_user_id=auth.uid(),assigned_vehicle_id='fixture-moto' where id='00000000-0000-0000-0000-000000000820';
insert into public.job_assignments(id,project_id,job_id,driver_user_id,vehicle_id,accepted_at,completed_at,billing_mode,commission_amount_snapshot,acceptance_idempotency_key)
 values('00000000-0000-0000-0000-000000000821','00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000820',auth.uid(),'fixture-moto',now(),null,'platform_free',0,'00000000-0000-0000-0000-000000000822');
do $$begin
 begin perform app_private.tuktuk_company_bind_native_assignment(current_setting('dispatch.approval')::uuid,'00000000-0000-0000-0000-000000000821','00000000-0000-0000-0000-000000000822');raise exception 'legacy mode bound';exception when insufficient_privilege then null;end;
end $$;
update public.job_assignments set billing_mode='company_net_paid' where id='00000000-0000-0000-0000-000000000821';
select app_private.tuktuk_company_bind_native_assignment(:'approval','00000000-0000-0000-0000-000000000821','00000000-0000-0000-0000-000000000822') as exec \gset
select set_config('dispatch.exec',:'exec',false);
do $$declare b jsonb;e uuid:=current_setting('dispatch.exec')::uuid;begin
 if app_private.tuktuk_company_bind_native_assignment(current_setting('dispatch.approval')::uuid,'00000000-0000-0000-0000-000000000821','00000000-0000-0000-0000-000000000822')<>e then raise exception 'assignment retry changed';end if;
 b:=app_private.tuktuk_company_assigned_itinerary(e);
 if jsonb_array_length(b->'stops')<>1 or b->'stops'->0->>'recipient_name'<>'Receptor ficticio Q2' or b->'stops'->0->>'phone'<>'55550002' or b->'stops'->0->>'address'<>'Calle fixture dos' or b->'stops'->0->>'reference'<>'Puerta 2' then raise exception 'assigned itinerary mismatch';end if;
 begin update app_private.tuktuk_company_execution_links set quote_id=gen_random_uuid() where id=e;raise exception 'link rewrite allowed';exception when object_not_in_prerequisite_state then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000802',false);
do $$begin
 begin perform app_private.tuktuk_company_assigned_itinerary(current_setting('dispatch.exec')::uuid);raise exception 'other driver read contact';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000801',false);
update public.jobs set status='in_progress' where id='00000000-0000-0000-0000-000000000820';
do $$begin
 begin perform app_private.tuktuk_company_require_all_deliveries(current_setting('dispatch.exec')::uuid);raise exception 'finish without receipts authorized';exception when invalid_parameter_value then null;end;
end $$;
-- Actual candidate evidence APIs, fixture storage metadata only.
set role service_role;
select public.service_tuktuk_company_prepare_delivery('00000000-0000-0000-0000-000000000801',:'exec',current_setting('vquote.p2')::uuid,'00000000-0000-0000-0000-000000000831') as intent \gset
select (:'intent'::jsonb->>'intent_id') as iid,(:'intent'::jsonb->>'signature_path') as sigpath,(:'intent'::jsonb->>'photo_path') as photopath \gset
reset role;
insert into storage.objects values
 ('00000000-0000-0000-0000-000000000841','marketplace-media',:'sigpath','{"mimetype":"image/png","size":256}'),
 ('00000000-0000-0000-0000-000000000842','marketplace-media',:'photopath','{"mimetype":"image/jpeg","size":512}');
set role service_role;
select public.service_tuktuk_company_verify_delivery_asset('00000000-0000-0000-0000-000000000801',:'iid','signature','00000000-0000-0000-0000-000000000841','image/png',256,repeat('a',64));
select public.service_tuktuk_company_verify_delivery_asset('00000000-0000-0000-0000-000000000801',:'iid','photo','00000000-0000-0000-0000-000000000842','image/jpeg',512,repeat('b',64));
reset role;
set role authenticated;
select public.tuktuk_company_confirm_delivery(:'exec',current_setting('vquote.p2')::uuid,:'iid','Receptor fixture','00000000-0000-0000-0000-000000000851');
reset role;
select app_private.tuktuk_company_require_all_deliveries(:'exec');
-- Only synthetic native state transition; no actual payment, no wallet mutation.
update public.jobs set status='settled' where id='00000000-0000-0000-0000-000000000820';
update public.job_assignments set completed_at=now() where id='00000000-0000-0000-0000-000000000821';
insert into public.wallet_transactions values('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000820','job_commission',-1);
do $$begin
 begin perform app_private.tuktuk_company_record_net_due_candidate(current_setting('dispatch.exec')::uuid,gen_random_uuid());raise exception 'second wallet commission accepted';exception when invalid_parameter_value then null;end;
end $$;
delete from public.wallet_transactions;
select app_private.tuktuk_company_record_net_due_candidate(:'exec','00000000-0000-0000-0000-000000000861');
do $$declare e uuid:=current_setting('dispatch.exec')::uuid;begin
 if app_private.tuktuk_company_record_net_due_candidate(e,'00000000-0000-0000-0000-000000000861')<>e then raise exception 'due retry changed';end if;
 begin perform app_private.tuktuk_company_record_net_due_candidate(e,gen_random_uuid());raise exception 'duplicate payable';exception when invalid_parameter_value then null;end;
 if (select count(*) from app_private.tuktuk_company_net_payable_candidates)<>1 or (select net_cup_cents from app_private.tuktuk_company_net_payable_candidates where execution_id=e)<>(select driver_net_cup_cents from app_private.tuktuk_company_quote_route_lines where quote_id=current_setting('vquote.qid3')::uuid and route_id=current_setting('vquote.r2')::uuid)
 or (select balance from app_private.fixture_driver_finance where driver_id=auth.uid())<>1000 or exists(select 1 from public.wallet_transactions) or exists(select 1 from public.commission_reservations) then raise exception 'incorrect net due or double charge';end if;
end $$;
\echo Candidate native approval, net-only ticket, eligibility, assigned itinerary, evidence gate and one no-debit payable spec passed. Native jobs/settlement are synthetic only.
