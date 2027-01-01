// Actual native direct-assignment source and its disposable ledger fixture.
// Operator core company/driver guard definitions are fixture prerequisites;
// no production database, no external request.
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import {PGlite} from './delegated-db-fixture.mjs';
import {BATCH_CARE_ACTIONS,BATCH_ASSIGNMENT_ACTIONS} from '../src/features/delegated-operator-candidate/console-model.mjs';
const read=path=>fs.readFile(new URL('../'+path,import.meta.url),'utf8');
const project='00000000-0000-4000-8000-000000000001',driver='00000000-0000-4000-8000-000000000002',owner='00000000-0000-4000-8000-000000000004',delegate='00000000-0000-4000-8000-000000000099';
test('delegated support exact native operations preserve state, proof and financial integrity',async()=>{
 const db=new PGlite();try{
 await db.exec((await read('supabase/verification/marketplace_settlement_fixture.sql')).replace('create extension if not exists pgcrypto;',''));
 await db.exec(await read('supabase/verification/marketplace_direct_assignment_fixture_extra.sql'));
 const source=await read('supabase/migrations/20261226233100_marketplace_comfort_runtime_dark.sql');
 const extract=(name)=>{const start=source.indexOf('CREATE FUNCTION '+name+'('),first=source.indexOf('$function$',start),last=source.indexOf('$function$',first+10);if(start<0||first<0||last<0)throw Error('missing source');return source.slice(start,last+10)+';';};
 await db.exec(extract('app_private.accept_job_comfort_core')+extract('public.accept_job_v2'));
 await db.exec(await read('docs/security/tuktuk-marketplace-direct-assignment-candidate.sql'));
 await db.exec(`
 create table auth.users(id uuid primary key,email_confirmed_at timestamptz,deleted_at timestamptz,is_anonymous boolean,banned_until timestamptz);
 alter table public.projects add column owner_id uuid;
 update public.projects set owner_id='${owner}' where id='${project}';
 create table public.project_members(project_id uuid,user_id uuid,role text);
 insert into public.project_members values('${project}','${owner}','owner');
 insert into auth.users values('${owner}',now(),null,false,null),('${delegate}',now(),null,false,null);
 create table public.tuktuk_company_accounts(id uuid primary key,project_id uuid,active boolean);
 create function app_private.has_project_permission(uuid,text) returns boolean language sql stable as $$select auth.uid()='${owner}'::uuid$$;
 create function app_private.tuktuk_company_actor() returns uuid language sql stable security definer set search_path='' as $$select id from auth.users where id=auth.uid() and email_confirmed_at is not null$$;
 create function app_private.tuktuk_company_manager(p_project uuid) returns boolean language sql stable security definer set search_path='' as $$select auth.uid()='${owner}'::uuid$$;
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
 grant usage on schema app_private,auth to authenticated;
 `);

 await db.exec(await read('docs/security/vrixora-delegated-operator-v1-candidate.sql'));
 await db.exec(await read('docs/security/vrixora-delegated-direct-assignment-v1-candidate.sql'));
 await db.exec(`
 alter table public.jobs add column published_at timestamptz default now()-interval '2 minutes';
 alter table public.commission_reservations add column released_at timestamptz,add column release_reason text,add column credit_reserved_amount numeric not null default 0;
 create table public.marketplace_admin_care_jobs(project_id uuid,job_id uuid,customer_id uuid,actor_user_id uuid);
 create table public.marketplace_pricing_rules(project_id uuid,service_code text,active boolean,publication_ttl_minutes integer);
 insert into public.marketplace_pricing_rules values('${project}','passenger',true,20);
 create table app_private.marketplace_scheduled_commercial_links(project_id uuid,job_id uuid);
 alter table app_private.marketplace_scheduled_assignments add column project_id uuid,add column driver_id uuid,add column price_cup integer,add column cancelled_at timestamptz,add column cancelled_by_user_id uuid;
 create table app_private.marketplace_scheduled_pilot_accounts(project_id uuid,user_id uuid,access_role text,enabled boolean);
 create function app_private.marketplace_private_scheduled_finish_at(uuid,uuid) returns boolean language sql as $$select true$$;
 -- Offer wave adapter is synthetic; the actual native republish calls it
 -- exactly once. No dispatch provider, network or external notification.
 create table app_private.fixture_offer_wave(job_id uuid);
 create function app_private.enqueue_marketplace_job_offer_wave(target uuid) returns integer language plpgsql as $$begin insert into app_private.fixture_offer_wave values(target);return 1;end$$;
 create or replace function app_private.marketplace_job_transition_allowed(previous_state text,next_state text,target_actor_kind text) returns boolean language sql as $$select (previous_state='published' and next_state='accepted' and target_actor_kind='driver') or (previous_state in ('published','accepted','en_route','pickup') and next_state='cancelled_by_customer' and target_actor_kind='admin')$$;
 `);
 await db.exec(await read('supabase/verification/delegated_support_native_metadata_fixture.sql'));
 await db.exec(await read('docs/security/vrixora-delegated-support-v1-candidate.sql'));
 const actor=async(v)=>{await db.exec('reset role;set role authenticated');await db.query("select set_config('app.test_actor',$1,false)",[v]);};
 const scopes=['support-cancel-customer','support-republish','support-finish','support-cancel-reservation','support-job-state','support-reservation-state'];
 const call=(action,args,reference='Orden fixture 123')=>db.query('select public.vrixora_delegated_support_call_v1($1,$2,gen_random_uuid(),$3::jsonb,$4) as r',[project,action,JSON.stringify(args),reference]).then(r=>r.rows[0].r);
 // Synthetic release rows only after testing the installation is dormant.
 assert.equal((await db.query('select count(*)::int n from app_private.vrixora_delegated_release_actions_v1')).rows[0].n,0);
 await db.query("insert into app_private.vrixora_delegated_release_actions_v1(action,release_reference) select unnest($1::text[]),'fixture only'",[BATCH_ASSIGNMENT_ACTIONS]);
 await db.exec(await read('docs/security/vrixora-delegated-release-support-v1-candidate.sql'));
 assert.equal((await db.query('select count(*)::int n from app_private.vrixora_delegated_release_actions_v1')).rows[0].n,46);
 assert.equal((await db.query('select count(*)::int n from app_private.vrixora_delegated_operator_grants_v1')).rows[0].n,0);
 await actor(owner);for(const a of [...scopes,'direct-ready','direct-drivers','direct-assign'])await db.query("select public.vrixora_owner_set_delegated_action_v1($1,$2,$3,true,now()+interval '1 day')",[project,delegate,a]);
 await db.query('select public.vrixora_owner_set_delegated_console_v1($1,true)',[project]);await db.exec('reset role');
 const customer='00000000-0000-4000-8000-000000000003';
 const cancelJob=(await db.query('select public.direct_fixture_job(51) as id')).rows[0].id;
 const assignedCancelJob=(await db.query('select public.direct_fixture_job(54) as id')).rows[0].id;
 await db.query('insert into public.marketplace_admin_care_jobs values($1,$2,$3,$4),($1,$5,$3,$4)',[project,cancelJob,customer,owner,assignedCancelJob]);
 const republishJob=(await db.query("select public.direct_fixture_job(52,'expired') as id")).rows[0].id;
 const finishJob=(await db.query('select public.direct_fixture_job(53) as id')).rows[0].id;
 const reserveId='00000000-0000-4000-8000-000000000090',pickup=(await db.query("select now()+interval '2 hours' as t")).rows[0].t;
 await db.query("insert into app_private.marketplace_scheduled_assignments(id,status,pickup_at,project_id,driver_id,price_cup) values($1,'pending',$2,$3,$4,1000)",[reserveId,pickup,project,driver]);
 const evidence={target_reason:'Petición verificada',target_evidence:'Llamada fixture verificada',target_attested:true};
 const jobInput=(id,status,version,key)=>({target_job_id:id,target_expected_status:status,target_expected_version:version,target_expected_price:1000,target_idempotency_key:key,...evidence});
 await actor(delegate);
 const state=await call('support-job-state',{target_job_id:cancelJob},null);assert.equal(state.state_version,1);assert.equal(state.assisted,true);
 const cancelInput=jobInput(cancelJob,'published',1,'00000000-0000-4000-8000-000000000091');
 await assert.rejects(call('support-cancel-customer',{...cancelInput,target_attested:false}),/ATTESTATION_REQUIRED/);
 await assert.rejects(call('support-cancel-customer',{...cancelInput,target_expected_version:2}),/JOB_CHANGED/);
 assert.equal((await call('support-cancel-customer',cancelInput)).status,'cancelled_by_customer');
 await assert.rejects(call('support-cancel-customer',cancelInput),/JOB_CHANGED/);
 const republishInput=jobInput(republishJob,'expired',1,'00000000-0000-4000-8000-000000000092');
 assert.equal((await call('support-republish',republishInput)).job_id,republishJob);
 await assert.rejects(call('support-republish',republishInput),/JOB_CHANGED/);
 const directInput={target_job_id:finishJob,target_driver_user_id:driver,target_vehicle_id:'veh-1',target_expected_price:1000,target_confirmation_channel:'phone',target_confirmation_evidence:'Consentimiento sintético',target_driver_confirmed:true,target_idempotency_key:'00000000-0000-4000-8000-000000000093'};
 await db.query('select public.vrixora_delegated_direct_call_v1($1,$2,gen_random_uuid(),$3::jsonb,$4)',[project,'direct-assign',JSON.stringify(directInput),'Orden fixture 123']);
 await db.exec('reset role');
 const initial=(await db.query('select status,state_version from public.jobs where id=$1',[finishJob])).rows[0];
 await actor(delegate);
 const finishInput={...jobInput(finishJob,initial.status,initial.state_version,'00000000-0000-4000-8000-000000000094'),target_driver_id:driver};
 await assert.rejects(call('support-finish',finishInput),/FINISH_REQUIRES_COMPLETED_SERVICE/);
 await db.exec('reset role');await db.query("update public.jobs set status='in_progress',state_version=state_version+1 where id=$1",[finishJob]);
 await actor(delegate);const finished=await call('support-finish',{...finishInput,target_expected_status:'in_progress',target_expected_version:initial.state_version+1});assert.equal(finished.status,'settled');
 const assignedInput={...directInput,target_job_id:assignedCancelJob,target_idempotency_key:'00000000-0000-4000-8000-000000000095'};
 await db.query('select public.vrixora_delegated_direct_call_v1($1,$2,gen_random_uuid(),$3::jsonb,$4)',[project,'direct-assign',JSON.stringify(assignedInput),'Orden fixture 123']);
 await db.exec('reset role');const accepted=(await db.query('select status,state_version from public.jobs where id=$1',[assignedCancelJob])).rows[0];await actor(delegate);
 const assignedCancel=jobInput(assignedCancelJob,accepted.status,accepted.state_version,'00000000-0000-4000-8000-000000000096');
 await assert.rejects(call('support-cancel-customer',{...assignedCancel,target_expected_price:999}),/JOB_CHANGED/);
 assert.equal((await call('support-cancel-customer',assignedCancel)).status,'cancelled_by_customer');

 const reserveInput={target_reservation_id:reserveId,target_expected_status:'pending',target_expected_price:1000,target_expected_pickup_at:new Date(pickup).toISOString(),target_driver_id:driver,...evidence};
 await assert.rejects(call('support-cancel-reservation',reserveInput),/SCHEDULED_PILOT_NOT_AUTHORIZED/);
 await assert.rejects(call('support-reservation-state',{target_reservation_id:reserveId},null),/SCHEDULED_PILOT_NOT_AUTHORIZED/);
 await db.exec('reset role');await db.query("insert into app_private.marketplace_scheduled_pilot_accounts values($1,$2,'admin',true)",[project,delegate]);await actor(delegate);
 assert.equal((await call('support-reservation-state',{target_reservation_id:reserveId},null)).status,'pending');
 assert.equal((await call('support-cancel-reservation',reserveInput)).status,'cancelled');
 assert.equal((await call('support-reservation-state',{target_reservation_id:reserveId},null)).status,'cancelled');
 await db.exec('reset role');
 assert.equal((await db.query('select count(*)::int n from public.wallet_transactions where actor_id=$1',[delegate])).rows[0].n,1);
 assert.equal((await db.query('select status from public.commission_reservations where job_id=$1',[assignedCancelJob])).rows[0].status,'released');
 assert.equal(Number((await db.query('select balance from public.wallets where user_id=$1',[driver])).rows[0].balance),850);
 assert.equal((await db.query('select count(*)::int n from public.marketplace_driver_customer_ratings')).rows[0].n,0);
 assert.equal((await db.query('select count(*)::int n from app_private.fixture_offer_wave')).rows[0].n,1);
 const ev=(await db.query("select actor_user_id,metadata from public.job_events where job_id=$1 and action='cancel_by_customer'",[cancelJob])).rows[0];assert.equal(ev.actor_user_id,delegate);assert.equal(ev.metadata.requested_by_customer,true);
 assert.equal((await db.query('select count(*)::int n from app_private.vrixora_delegated_operator_scope_v1')).rows[0].n,0);
 }finally{await db.close();}
});
