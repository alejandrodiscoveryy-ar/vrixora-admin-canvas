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
test('delegated direct assignment invokes actual native acceptance and preserves actor, job, financial reservation and outbox',async()=>{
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
 assert.equal((await db.query("select count(*)::int as n from app_private.vrixora_delegated_release_actions_v1")).rows[0].n,0);
 assert.equal((await db.query("select count(*)::int as n from app_private.vrixora_delegated_operator_grants_v1")).rows[0].n,0);

 // Prior 31 scopes simulated; exact owner batch definition from Care
 // candidate, then exact assignment release. No Care table stubs required.
 await db.query("insert into app_private.vrixora_delegated_release_actions_v1(action,release_reference) select unnest($1::text[]),'fixture only'",[BATCH_CARE_ACTIONS]);
 const care=await read('docs/security/vrixora-delegated-release-care-v1-candidate.sql');
 await db.exec(care.slice(care.indexOf('create function public.vrixora_owner_grant_reviewed_operations_v1'),care.lastIndexOf('commit;')));
 await db.exec(await read('docs/security/vrixora-delegated-release-assignment-v1-candidate.sql'));
 assert.equal((await db.query('select count(*)::int as n from app_private.vrixora_delegated_release_actions_v1')).rows[0].n,40);
 assert.equal((await db.query('select count(*)::int as n from app_private.vrixora_delegated_operator_grants_v1')).rows[0].n,0);
 const job=(await db.query('select public.direct_fixture_job(31) as j')).rows[0].j;
 await db.query("insert into public.notification_outbox(project_id,user_id,kind,notification_date,dedupe_key,title,body,data) values($1,$2,'marketplace_job_available',current_date,'offer-test','Offer','Offer',jsonb_build_object('job_id',$3::text))",[project,driver,job]);
 const actor=async(v)=>{await db.exec('reset role;set role authenticated');await db.query("select set_config('app.test_actor',$1,false)",[v]);};
 await actor(owner);
 await assert.rejects(db.query("select public.vrixora_owner_grant_reviewed_operations_v1($1,$2,array['direct-assign','wallet-credit'],now()+interval '1 day')",[project,delegate]),/DELEGATED_BATCH_OPERATIONS_INVALID/);
 const granted=(await db.query("select public.vrixora_owner_grant_reviewed_operations_v1($1,$2,$3::text[],now()+interval '1 day') as r",[project,delegate,BATCH_ASSIGNMENT_ACTIONS])).rows[0].r;
 assert.equal(granted.granted_actions.length,40);
 await db.query('select public.vrixora_owner_set_delegated_console_v1($1,true)',[project]);await actor(delegate);
 const call=(action,args)=>db.query('select public.vrixora_delegated_direct_call_v1($1,$2,gen_random_uuid(),$3::jsonb,$4) as r',[project,action,JSON.stringify(args),action==='direct-assign'?'Orden delegada 123':null]).then(r=>r.rows[0].r);
 assert.equal(await call('direct-ready',{}),true);
 assert.ok((await call('direct-drivers',{target_job_id:job})).some(d=>d.driver_id===driver&&d.vehicle_id==='veh-1'));
 const input={target_job_id:job,target_driver_user_id:driver,target_vehicle_id:'veh-1',target_expected_price:1000,target_confirmation_channel:'phone',target_confirmation_evidence:'Consentimiento sintético',target_driver_confirmed:true,target_idempotency_key:'00000000-0000-4000-8000-000000000090'};
 await assert.rejects(call('direct-assign',{...input,target_driver_confirmed:false}),/DIRECT_ASSIGNMENT_DRIVER_CONFIRMATION_REQUIRED/);
 await assert.rejects(call('direct-assign',{...input,target_expected_price:999}),/DIRECT_ASSIGNMENT_JOB_NOT_ELIGIBLE/);
 const result=await call('direct-assign',input);assert.equal(result.status,'accepted');assert.equal(result.job_id,job);assert.equal(result.driver_user_id,driver);assert.equal(result.final_price,1000);
 await assert.rejects(db.query('select public.admin_marketplace_direct_assignment_ready_v1($1)',[project]),/ACCESS_DENIED/);
 await db.exec('reset role');
 assert.equal((await db.query("select count(*)::int n from public.job_assignments where job_id=$1",[job])).rows[0].n,1);
 assert.equal(Number((await db.query("select amount from public.commission_reservations where job_id=$1",[job])).rows[0].amount),150);
 const event=(await db.query("select actor_user_id,metadata from public.job_events where job_id=$1 and action='admin_assign_attested'",[job])).rows[0];assert.equal(event.actor_user_id,delegate);assert.equal(event.metadata.driver_user_id,driver);
 assert.equal((await db.query("select count(*)::int n from public.notification_outbox where data->>'job_id'=$1 and kind='marketplace_job_direct_assigned'",[job])).rows[0].n,1);
 }finally{await db.close();}
});
