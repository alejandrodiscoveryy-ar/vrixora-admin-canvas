// Disposable PGlite with canonical Care/scheduled source functions, synthetic
// prerequisite relations, deterministic pricing/native dispatch fixtures (not
// production). Never uses a network or a real identity/session.
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import {PGlite,pgcrypto} from './delegated-db-fixture.mjs';
const read=path=>fs.readFile(new URL('../'+path,import.meta.url),'utf8');
const ids=Array.from({length:12},(_,i)=>'00000000-0000-4000-8000-'+String(i+1).padStart(12,'0'));
const [owner,delegate,driver,project,customer,ordinary,req1,req2,req3,req4]=ids;
test('actual Care and private reservation canonical functions from source use scoped actor, proof tickets, exact price and consent',async()=>{
 const db=new PGlite({extensions:{pgcrypto}});try{
 const fixture=await read('supabase/verification/marketplace_care_manual_price_fixture.sql');
 await db.exec(fixture.slice(fixture.indexOf('create role'),fixture.indexOf('\\ir')).replace('create extension pgcrypto schema extensions;','create extension pgcrypto schema extensions;')+'\ncreate role service_role;');
 await db.exec(await read('supabase/migrations/20261109233324_marketplace_care_whatsapp_manual_quote.sql'));
 await db.exec(await read('supabase/migrations/20261226140000_marketplace_care_manual_price.sql'));
 const immediate=await read('supabase/verification/marketplace_care_immediate_v2_fixture.sql');
 await db.exec(immediate.slice(immediate.indexOf('alter table public.jobs add column'),immediate.indexOf('\\ir ../migrations/20261226163000')));
 await db.exec(await read('supabase/migrations/20261226163000_marketplace_care_immediate_passengers_attestation.sql'));
 await db.exec(await read('supabase/migrations/20261226170000_marketplace_care_natural_acceptance.sql'));
 await db.exec(`
 create table auth.users(id uuid primary key,email text,email_confirmed_at timestamptz,deleted_at timestamptz,is_anonymous boolean,banned_until timestamptz);
 grant usage on schema auth,app_private to authenticated;
 alter table public.projects add column owner_id uuid;
 alter table public.customers add column created_at timestamptz default now();
 alter table public.customers alter column id set default gen_random_uuid();
 create table public.profiles(id uuid primary key,display_name text not null,phone text);
 create table public.driver_profiles(project_id uuid references public.projects(id),user_id uuid references public.profiles(id),status text,activated_at timestamptz,suspended_at timestamptz,primary key(project_id,user_id));
 create table public.vehicle_categories(project_id uuid,code text,active boolean,primary key(project_id,code));
 create table public.vehicles(project_id uuid,id text,category_code text,marketplace_status text,deleted_at timestamptz,primary key(project_id,id));
 create table public.driver_vehicle_assignments(project_id uuid,driver_user_id uuid,vehicle_id text,is_active boolean,is_available boolean,accepting_jobs boolean);
 create table public.vehicle_services(project_id uuid,vehicle_id text,service_code text,enabled boolean);
 create function app_private.has_project_permission(pid uuid,p text) returns boolean language sql stable security definer set search_path='' as $$select exists(select 1 from public.project_members m where m.project_id=pid and m.user_id=auth.uid() and m.role in ('owner','admin','support'))$$;
 create function app_private.tuktuk_company_actor() returns uuid language sql stable security definer set search_path='' as $$select id from auth.users where id=auth.uid() and email_confirmed_at is not null$$;
 create function app_private.tuktuk_company_manager(p_project uuid) returns boolean language sql stable security definer set search_path='' as $$select app_private.has_project_permission(p_project,'members.manage')$$;
 create table public.tuktuk_company_accounts(id uuid primary key,project_id uuid,active boolean);
 -- Core v1 company/driver branches are not tested in this fixture; exact
 -- driver guard anchors are prerequisite-only stubs (actual tested in #657).
 create function public.admin_get_marketplace_driver_360(target_project_id uuid,target_driver_user_id uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$begin
  perform app_private.require_project_permission(
    target_project_id,
    'marketplace.view'
  );return '{}'::jsonb;
 end$$;
 create function public.admin_get_marketplace_driver_record(target_project_id uuid,target_driver_user_id uuid,target_limit integer,target_before_created_at timestamptz,target_before_job_id uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$begin
  perform app_private.require_project_permission(target_project_id, 'marketplace.view');return '{}'::jsonb;
 end$$;
 create function public.admin_get_marketplace_driver_financial_360(target_project_id uuid,target_driver_user_id uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$begin
  perform app_private.require_project_permission(
    target_project_id,
    'payments.manage'
  );return '{}'::jsonb;
 end$$;
 insert into public.projects values ('${project}','tuktuk-control','${owner}');
 insert into auth.users values ('${owner}','owner@example.test',now(),null,false,null),('${delegate}','delegate@example.test',now(),null,false,null),('${driver}','driver@example.test',now(),null,false,null);
 insert into public.project_members values('${project}','${owner}','owner');
 insert into public.profiles values('${owner}','Owner',null),('${delegate}','Delegate',null),('${driver}','Driver',null);
 insert into public.customers(project_id,id,display_name,whatsapp_phone) values('${project}','${customer}','Fixture','+5355555555');
 insert into public.driver_profiles values('${project}','${driver}','active',now(),null);
 insert into public.vehicle_categories values('${project}','tricycle',true);
 insert into public.vehicles values('${project}','vehicle-fixture','tricycle','active',null);
 insert into public.driver_vehicle_assignments values('${project}','${driver}','vehicle-fixture',true,true,true);
 insert into public.vehicle_services values('${project}','vehicle-fixture','passenger',true);
 `);
 await db.exec(await read('supabase/migrations/20261217183619_marketplace_private_scheduled_assignments.sql'));
 await db.exec(await read('docs/security/marketplace-scheduled-route-proof-candidate.sql'));
 await db.exec(await read('docs/security/marketplace-scheduled-customer-confirmation-candidate.sql'));
 // Actual augmented reservation list contract, with fixture empty native
 // commercial link tables; no commercial acceptance in this test.
 await db.exec("create table app_private.marketplace_scheduled_commercial_links(project_id uuid,assignment_id uuid,job_id uuid,driver_id uuid);create table app_private.marketplace_scheduled_commercial_policy(project_id uuid,enabled boolean)");
 await db.exec(await read('docs/security/marketplace-scheduled-real-job-views-candidate.sql'));
 const extract=async(file,name,delimiter='\\$fn\\$')=>{const text=await read('supabase/migrations/'+file);const match=text.match(new RegExp('create or replace function public\\.'+name+'\\([\\s\\S]+?'+delimiter+';','i'));if(!match)throw Error('source missing '+name);await db.exec(match[0]);};
 await extract('20261031002958_marketplace_care_phase2_verified_20261030.sql','admin_lookup_marketplace_care_customer');
 await extract('20261031002958_marketplace_care_phase2_verified_20261030.sql','admin_register_marketplace_care_customer');
 // Actual deployed read metadata (without real records) additionally
 // requires the job detail relations. Add only the necessary synthetic columns.
 await db.exec(`
 alter table public.jobs add column service_code text default 'passenger',add column assigned_driver_user_id uuid,add column created_at timestamptz default now(),add column incident_from_status text,add column incident_opened_at timestamptz,add column incident_reason text;
 alter table public.service_requests add column scheduled_for timestamptz,add column cargo_weight_kg numeric,add column cargo_volume_m3 numeric,add column cargo_length_cm numeric,add column cargo_width_cm numeric,add column cargo_height_cm numeric,add column required_body_type text,add column created_at timestamptz default now(),add column notes text;
 alter table public.job_events add column id uuid default gen_random_uuid(),add column reason text,add column created_at timestamptz default now();
 create table public.job_assignments(id uuid primary key,project_id uuid,job_id uuid,driver_user_id uuid,vehicle_id text,accepted_at timestamptz,completed_at timestamptz,cancelled_at timestamptz,billing_mode text,commission_amount_snapshot numeric);
 create table public.commission_reservations(id uuid primary key,project_id uuid,job_id uuid,status text,amount numeric,currency text,opened_at timestamptz,consumed_at timestamptz,released_at timestamptz,release_reason text,ledger_transaction_id uuid);
 create table public.marketplace_incident_resolutions(id uuid primary key,project_id uuid,job_id uuid,resolution text,resolution_note text,resolved_at timestamptz,resolved_by uuid,ledger_transaction_id uuid);
 `);
 const nativeReads=await read('supabase/verification/delegated_native_read_metadata_fixture.sql');
 await db.exec(nativeReads.slice(nativeReads.indexOf('-- prosrc md5:',nativeReads.indexOf('-- prosrc md5:')+1)));
 // Install the real deployed pilot scope, ready check, write trigger and
 // driver picker/list wrappers. A synthetic canonical adapter signature is
 // prerequisite-only; commercial acceptance is not exercised in this fixture.
 await db.exec("create function app_private.marketplace_scheduled_canonical_accept_v1(uuid,text,uuid,uuid) returns jsonb language sql as $$select '{}'::jsonb$$");
 const pilot=await read('docs/security/marketplace-scheduled-pilot-candidate.sql');
 await db.exec(pilot.slice(0,pilot.indexOf('alter function public.marketplace_scheduled_push_current'))+'\ncommit;');
 await db.exec("insert into app_private.marketplace_scheduled_commercial_policy values ('"+project+"',true)");
 await db.exec(await read('docs/security/vrixora-delegated-operator-v1-candidate.sql'));
 const nativeProofBefore=(await db.query("select md5(pg_get_functiondef('public.service_record_marketplace_scheduled_route(uuid,uuid,uuid,numeric,numeric,numeric,numeric,integer,integer)'::regprocedure)) as hash")).rows[0].hash;
 await db.exec(await read('docs/security/vrixora-delegated-transport-v1-candidate.sql'));
 assert.equal((await db.query("select md5(pg_get_functiondef('public.service_record_marketplace_scheduled_route(uuid,uuid,uuid,numeric,numeric,numeric,numeric,integer,integer)'::regprocedure)) as hash")).rows[0].hash,nativeProofBefore);
 // A normal route proof continues to be accepted before any delegated release.
 const legacyProof="insert into public.marketplace_admin_care_verified_routes(project_id,actor_user_id,service_code,vehicle_category_code,origin_point,destination_point,distance_km,duration_seconds,recommended_price,care_immediate_v2,passenger_count,delegated_request_id) values($1,$2,'passenger','tricycle','{\"lat\":23.11,\"lon\":-82.36}','{\"lat\":23.12,\"lon\":-82.37}',5.9,1200,1975,true,2,$3) returning id";
 assert.ok((await db.query(legacyProof,[project,owner,null])).rows[0].id);
 await assert.rejects(db.query(legacyProof,[project,delegate,req4]),/DELEGATED_/);

 // Exact Care promotion after existing company/read release is represented
 // by the exact registry fixture. No business records are read or changed.
 const prior=['company-profile','company-contract-history','company-journals','driver-summary','driver-wallet','driver-find','ride-list','ride-overview','ride-radar','ride-reference-ready','ride-reference','care-job-detail','company-rename','company-contact','company-contract-terms','company-manual-terms','company-adjust-journal','company-record-journal'];
 await db.query("insert into app_private.vrixora_delegated_release_actions_v1(action,release_reference) select unnest($1::text[]),'fixture only'",[prior]);
 await db.exec(await read('docs/security/vrixora-delegated-release-care-v1-candidate.sql'));
 assert.equal((await db.query('select count(*)::int as n from app_private.vrixora_delegated_release_actions_v1')).rows[0].n,31);
 assert.equal((await db.query('select count(*)::int as n from app_private.vrixora_delegated_operator_grants_v1')).rows[0].n,0);
 // Reservation release is synthetic and NOT part of Care promotion.
 await db.exec("insert into app_private.vrixora_delegated_release_actions_v1(action,release_reference) values ('reservation-ready','fixture only'),('reservation-drivers','fixture only'),('reservation-list','fixture only'),('reservation-create','fixture only'),('reservation-proof-points','fixture only'),('reservation-confirm','fixture only')");
 await db.query('insert into app_private.marketplace_scheduled_assignment_policy values($1,true)',[project]);
 await db.query('insert into app_private.marketplace_care_immediate_v2_policy(project_id,enabled) values($1,true)',[project]);
 const actor=async(v)=>{await db.exec('reset role;set role authenticated');await db.query("select set_config('request.jwt.claim.sub',$1,false)",[v]);};
 await actor(delegate);await assert.rejects(db.query("select public.vrixora_owner_grant_reviewed_operations_v1($1,$2,array['care-confirm'],now()+interval '1 day')",[project,delegate]),/DELEGATED_OWNER_REQUIRED/);
 await actor(owner);
 for(const invalid of [['care-confirm','care-confirm'],['care-confirm','reservation-create'],['driver-wallet','wallet-credit'],[]])await assert.rejects(db.query("select public.vrixora_owner_grant_reviewed_operations_v1($1,$2,$3::text[],now()+interval '1 day')",[project,delegate,invalid]),/DELEGATED_BATCH_OPERATIONS_INVALID/);
 await db.exec('reset role');await db.exec("create function app_private.fixture_ops_batch_failure() returns trigger language plpgsql as $$begin if new.action='care-confirm' then raise exception 'FIXTURE_OPS_BATCH_FAILURE';end if;return new;end$$;create trigger fixture_ops_batch_failure before insert on app_private.vrixora_delegated_operator_grants_v1 for each row execute function app_private.fixture_ops_batch_failure()");
 await actor(owner);await assert.rejects(db.query("select public.vrixora_owner_grant_reviewed_operations_v1($1,$2,array['company-profile','care-confirm'],now()+interval '1 day')",[project,delegate]),/FIXTURE_OPS_BATCH_FAILURE/);
 await db.exec('reset role');assert.equal((await db.query('select count(*)::int as n from app_private.vrixora_delegated_operator_grants_v1')).rows[0].n,0);
 await db.exec('drop trigger fixture_ops_batch_failure on app_private.vrixora_delegated_operator_grants_v1;drop function app_private.fixture_ops_batch_failure()');
 await actor(owner);const batch=(await db.query("select public.vrixora_owner_grant_reviewed_operations_v1($1,$2,array['company-profile','care-confirm'],now()+interval '1 day') as r",[project,delegate])).rows[0].r;
 assert.deepEqual(batch.granted_actions,['company-profile','care-confirm']);
 for(const action of ['customer-lookup','customer-register','reservation-ready','reservation-drivers','reservation-list','reservation-create','reservation-proof-points','reservation-confirm','care-ready','care-manual-ready','care-list','care-prepare','care-prepare-manual','care-mark-sent','care-confirm','care-publish','care-publish-manual','care-job-detail','care-proof-ticket']){
  await db.query("select public.vrixora_owner_set_delegated_action_v1($1,$2,$3,true,now()+interval '1 day')",[project,delegate,action]);
 }
 await db.query('select public.vrixora_owner_set_delegated_console_v1($1,true)',[project]);
 const write=['customer-register','reservation-create','reservation-proof-points','reservation-confirm','care-prepare','care-prepare-manual','care-mark-sent','care-confirm','care-publish','care-publish-manual','care-proof-ticket'];
 const invoke=(action,args,request=null)=>db.query('select public.vrixora_delegated_transport_call_v1($1,$2,coalesce($5::uuid,gen_random_uuid()),$3::jsonb,$4) as r',[project,action,JSON.stringify(args),write.includes(action)?'Orden fixture':null,request]).then(r=>r.rows[0].r);
 await actor(delegate);
 assert.equal((await invoke('customer-lookup',{target_phone:'55555555'})).customer.id,customer);
 assert.equal((await invoke('customer-register',{target_phone:'55555556',target_display_name:'Nuevo fixture'})).created,true);
 assert.equal((await invoke('customer-register',{target_phone:'55555556',target_display_name:'Nuevo fixture'})).created,false);
 assert.equal(await invoke('reservation-ready',{}),false);
 assert.deepEqual(await invoke('reservation-drivers',{p_vehicle_code:'tricycle'}),[]);
 // Normal admin with marketplace permission is ALSO denied before pilot
 // authorization. Then pilot authorization of delegate alone is insufficient
 // to discover or schedule a non-pilot driver.
 await actor(owner);
 assert.equal((await db.query('select public.admin_marketplace_scheduled_assignments_ready($1) as ready',[project])).rows[0].ready,false);
 await db.exec('reset role');
 await db.query("insert into app_private.marketplace_scheduled_pilot_accounts values($1,$2,'admin',true),($1,$3,'admin',true)",[project,delegate,owner]);
 await actor(owner);assert.equal((await db.query('select public.admin_marketplace_scheduled_assignments_ready($1) as ready',[project])).rows[0].ready,true);
 assert.deepEqual((await db.query("select public.admin_list_marketplace_scheduled_drivers($1,'tricycle') as drivers",[project])).rows[0].drivers,[]);
 await actor(delegate);assert.equal(await invoke('reservation-ready',{}),true);
 assert.deepEqual(await invoke('reservation-drivers',{p_vehicle_code:'tricycle'}),[]);

 const pickup=(await db.query("select now()+interval '2 hours' as t")).rows[0].t;
 const reservationArgs={p_customer_id:customer,p_driver_id:driver,p_origin_text:'Origen',p_origin_lat:23.11,p_origin_lng:-82.36,p_destination_text:'Destino',p_destination_lat:23.12,p_destination_lng:-82.37,p_vehicle_code:'tricycle',p_pickup_at:new Date(pickup).toISOString(),p_duration_minutes:30,p_price_cup:3500,p_notes:'Dos pasajeros',p_idempotency_key:req1};
 await assert.rejects(invoke('reservation-create',reservationArgs),/SCHEDULED_PILOT_NOT_AUTHORIZED/);
 await db.exec('reset role');await db.query("insert into app_private.marketplace_scheduled_pilot_accounts values($1,$2,'driver',true)",[project,driver]);
 await actor(owner);assert.equal((await db.query("select public.admin_list_marketplace_scheduled_drivers($1,'tricycle') as drivers",[project])).rows[0].drivers[0].id,driver);
 await actor(driver);assert.equal((await db.query('select public.driver_marketplace_scheduled_assignments_ready() as ready')).rows[0].ready,true);
 await actor(delegate);assert.equal((await invoke('reservation-drivers',{p_vehicle_code:'tricycle'}))[0].id,driver);
 const reservation=await invoke('reservation-create',reservationArgs);assert.equal(reservation.status,'pending');
 assert.equal((await invoke('reservation-create',reservationArgs)).id,reservation.id);
 await assert.rejects(invoke('reservation-confirm',{p_reservation_id:reservation.id,p_price_cup:3500,p_pickup_at:reservationArgs.p_pickup_at,p_channel:'phone'}),/SCHEDULED_PROOF_REQUIRED/);
 await invoke('reservation-proof-points',{p_reservation_id:reservation.id},req3);
 const recordProof=(request=req3,origin=23.11)=>db.query('select public.service_record_vrixora_delegated_scheduled_route_v1($1,$2,$3,$4,$5,-82.36,23.12,-82.37,5900,1200)',[project,reservation.id,delegate,request,origin]);
 assert.equal((await db.query("select has_function_privilege('authenticated','public.service_record_vrixora_delegated_scheduled_route_v1(uuid,uuid,uuid,uuid,numeric,numeric,numeric,numeric,integer,integer)','execute') as allowed")).rows[0].allowed,false);
 await db.exec('reset role');await db.query("update app_private.marketplace_scheduled_pilot_accounts set enabled=false where project_id=$1 and user_id=$2 and access_role='admin'",[project,delegate]);
 await assert.rejects(recordProof(),/SCHEDULED_PILOT_NOT_AUTHORIZED/);
 await db.query("update app_private.marketplace_scheduled_pilot_accounts set enabled=true where project_id=$1 and user_id=$2 and access_role='admin'",[project,delegate]);
 // Emulate already-trusted provider inserting its receipt in the disposable
 // database as fixture owner, never grant or use a real service-role secret.
 await db.exec('reset role;set role service_role');
 await assert.rejects(recordProof(req4),/DELEGATED_RESERVATION_TICKET_MISMATCH/);
 await assert.rejects(recordProof(req3,23.15),/DELEGATED_RESERVATION_TICKET_MISMATCH/);
 await recordProof();
 await assert.rejects(recordProof(),/DELEGATED_RESERVATION_TICKET_MISMATCH/);
 await actor(delegate);assert.equal((await invoke('reservation-confirm',{p_reservation_id:reservation.id,p_price_cup:3500,p_pickup_at:reservationArgs.p_pickup_at,p_channel:'phone'})).reservation_id,reservation.id);
 const row=(await invoke('reservation-list',{})).find(r=>r.id===reservation.id);assert.equal(row.route_verified,true);assert.equal(row.customer_confirmed,true);assert.equal(row.price_cup,3500);
 assert.equal(await invoke('care-ready',{}),true);
 const facts={target_origin_point:{lat:23.11,lon:-82.36},target_destination_point:{lat:23.12,lon:-82.37},target_vehicle_category_code:'tricycle',target_passenger_count:2};
 const ticket=await invoke('care-proof-ticket',facts);
 await db.exec('reset role');
 const proof=await db.query("insert into public.marketplace_admin_care_verified_routes(project_id,actor_user_id,service_code,vehicle_category_code,origin_point,destination_point,distance_km,duration_seconds,recommended_price,care_immediate_v2,passenger_count,delegated_request_id) values($1,$2,'passenger','tricycle',$3,$4,5.9,1200,1975,true,2,$5) returning id",[project,delegate,JSON.stringify(facts.target_origin_point),JSON.stringify(facts.target_destination_point),ticket.proof_ticket]);
 await actor(delegate);
 const prepared=await invoke('care-prepare',{target_customer_id:customer,target_request_key:req2,target_verified_route_id:proof.rows[0].id,target_expected_price:1975,target_origin_text:'Origen',target_destination_text:'Destino',target_notes:'Dos pasajeros'});
 assert.equal(prepared.expected_price,1975);assert.equal(prepared.passenger_count,2);
 await invoke('care-mark-sent',{target_quote_id:prepared.id});
 const accepted=await invoke('care-confirm',{target_quote_id:prepared.id,target_confirmation_channel:'whatsapp',target_confirmation_evidence:'ACEPTO',target_confirmed_facts:true});
 assert.equal(accepted.status,'accepted');
 const nextTicket=await invoke('care-proof-ticket',facts);
 await db.exec('reset role');
 const p2=(await db.query("insert into public.marketplace_admin_care_verified_routes(project_id,actor_user_id,service_code,vehicle_category_code,origin_point,destination_point,distance_km,duration_seconds,recommended_price,care_immediate_v2,passenger_count,delegated_request_id) values($1,$2,'passenger','tricycle',$3,$4,5.9,1200,1975,true,2,$5) returning id",[project,delegate,JSON.stringify(facts.target_origin_point),JSON.stringify(facts.target_destination_point),nextTicket.proof_ticket])).rows[0].id;
 await actor(delegate);
 const published=await invoke('care-publish',{target_quote_id:prepared.id,target_verified_route_id:p2});assert.equal(published.status,'published');assert.equal(published.final_price,1975);
 const jobId=published.job_id;
 const detail=await invoke('care-job-detail',{target_job_id:jobId});
 assert.equal(detail.job.job_id,jobId);assert.equal(detail.job.final_price,1975);assert.equal(detail.service_request.passenger_count,2);assert.equal(detail.financial,null);
 await db.exec('reset role');
 await db.query("insert into public.job_assignments(id,project_id,job_id,driver_user_id,vehicle_id,billing_mode,commission_amount_snapshot) values(gen_random_uuid(),$1,$2,$3,'vehicle-fixture','wallet_commission',296.25)",[project,jobId,driver]);
 await db.query("insert into public.commission_reservations(id,project_id,job_id,status,amount,currency) values(gen_random_uuid(),$1,$2,'reserved',296.25,'CUP')",[project,jobId]);
 await db.query("update public.jobs set expires_at=clock_timestamp()-interval '1 minute' where id=$1",[jobId]);
 await actor(delegate);
 const redacted=await invoke('care-job-detail',{target_job_id:jobId});
 assert.equal(redacted.job.status,'expired');assert.equal(redacted.assignment.billing_mode,null);assert.equal(redacted.assignment.commission_amount_snapshot,null);assert.equal(redacted.financial,null);
 await actor(owner);
 const nativeAdmin=(await db.query('select public.admin_get_marketplace_job_detail($1,$2) as r',[project,jobId])).rows[0].r;
 assert.equal(nativeAdmin.assignment.billing_mode,'wallet_commission');assert.equal(nativeAdmin.financial.amount,296.25);
 await actor(delegate);
 await assert.rejects(db.query('select public.admin_list_marketplace_whatsapp_quotes($1)',[project]),/PERMISSION_DENIED/);
 const lostTicket=await invoke('care-proof-ticket',facts);
 await actor(owner);await db.query('select public.vrixora_owner_set_delegated_action_v1($1,$2,$3,false,null)',[project,delegate,'care-proof-ticket']);
 await db.exec('reset role');await assert.rejects(db.query("insert into public.marketplace_admin_care_verified_routes(project_id,actor_user_id,service_code,vehicle_category_code,origin_point,destination_point,distance_km,duration_seconds,recommended_price,care_immediate_v2,passenger_count,delegated_request_id) values($1,$2,'passenger','tricycle',$3,$4,5.9,1200,1975,true,2,$5)",[project,delegate,JSON.stringify(facts.target_origin_point),JSON.stringify(facts.target_destination_point),lostTicket.proof_ticket]),/DELEGATED_PROOF_GRANT_DENIED/);
 }finally{await db.close();}
});
