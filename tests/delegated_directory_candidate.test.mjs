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
test('delegated directory uses exact native lookup, customer summary and scoped contact correction',async()=>{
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
 await db.exec(`
 alter table public.profiles add column phone text,add column updated_at timestamptz default now();
 update public.profiles set phone='+5355555555' where id='${driver}';
 create table public.customers(id uuid primary key,project_id uuid,display_name text,whatsapp_phone text,email text,created_at timestamptz default now(),updated_at timestamptz default now());
 create table public.marketplace_admin_test_customers(project_id uuid,customer_id uuid);
 alter table public.marketplace_incident_resolutions add column resolution text,add column resolved_at timestamptz;
 create table public.audit_events(project_id uuid,actor_id uuid,action text,entity_type text,entity_id text,metadata jsonb);
 create table app_private.marketplace_driver_identity_reviews(project_id uuid,driver_user_id uuid,verified_at timestamptz);
 create function app_private.marketplace_driver_identity_verified_v1(pid uuid,uid uuid) returns boolean language sql as $$select exists(select 1 from app_private.marketplace_driver_identity_reviews where project_id=pid and driver_user_id=uid)$$;
 `);
 await db.exec(await read('supabase/verification/delegated_directory_native_metadata_fixture.sql'));
 await db.exec(await read('docs/security/vrixora-delegated-directory-v1-candidate.sql'));
 const scopes=['directory-customer-find','directory-customer-summary','directory-driver-contact-state','directory-driver-contact-update','directory-driver-verification'];
 assert.equal((await db.query('select count(*)::int n from app_private.vrixora_delegated_release_actions_v1')).rows[0].n,0);
 await db.query("insert into app_private.vrixora_delegated_release_actions_v1(action,release_reference) select unnest($1::text[]),'fixture only'",[[...BATCH_ASSIGNMENT_ACTIONS,'support-job-state','support-reservation-state','support-cancel-customer','support-republish','support-finish','support-cancel-reservation']]);
 await db.exec(await read('docs/security/vrixora-delegated-release-directory-v1-candidate.sql'));
 assert.equal((await db.query('select count(*)::int n from app_private.vrixora_delegated_release_actions_v1')).rows[0].n,51);
 assert.equal((await db.query('select count(*)::int n from app_private.vrixora_delegated_operator_grants_v1')).rows[0].n,0);
 const customer='00000000-0000-4000-8000-000000000003',testCustomer='00000000-0000-4000-8000-000000000081',foreignProject='00000000-0000-4000-8000-000000000082';
 await db.query("insert into public.customers(id,project_id,display_name,whatsapp_phone,email) values($1,$2,'Cliente real','+5355555555','hidden@example.test'),($3,$2,'Cliente prueba','+5355555556','test@example.test')",[customer,project,testCustomer]);
 await db.query("insert into public.marketplace_admin_test_customers values($1,$2)",[project,testCustomer]);
 const job=(await db.query("select public.direct_fixture_job(66,'settled') as id")).rows[0].id;
 await db.query("update public.jobs set pricing_breakdown='{\"distance_km\":10}' where id=$1",[job]);
 await db.query("insert into app_private.marketplace_driver_identity_reviews values($1,$2,now())",[project,driver]);
 const actor=async(v)=>{await db.exec('reset role;set role authenticated');await db.query("select set_config('app.test_actor',$1,false)",[v]);};
 await actor(owner);for(const a of scopes)await db.query("select public.vrixora_owner_set_delegated_action_v1($1,$2,$3,true,now()+interval '1 day')",[project,delegate,a]);await db.query('select public.vrixora_owner_set_delegated_console_v1($1,true)',[project]);await actor(delegate);
 const call=(action,args,reference=null)=>db.query('select public.vrixora_delegated_directory_call_v1($1,$2,gen_random_uuid(),$3::jsonb,$4) as r',[project,action,JSON.stringify(args),reference]).then(r=>r.rows[0].r);
 const clients=await call('directory-customer-find',{target_query:'Cliente',target_limit:20,target_before_created_at:null,target_before_customer_id:null});assert.equal(clients.length,1);assert.equal(clients[0].customer_id,customer);
 const summary=await call('directory-customer-summary',{target_customer_id:customer});assert.equal(summary.summary.trips_completed,1);assert.equal(summary.summary.total_spent,1000);assert.ok(!Object.hasOwn(summary.customer,'email'));
 await assert.rejects(call('directory-customer-summary',{target_customer_id:testCustomer}),/CUSTOMER_NOT_ELIGIBLE/);
 const state=await call('directory-driver-contact-state',{target_driver_id:driver});assert.equal(state.phone,'+5355555555');assert.equal(state.cross_project,false);
 const proof={target_driver_id:driver,target_expected_name:state.display_name,target_expected_phone:state.phone,target_new_name:'Conductor corregido',target_new_phone:'+5355555557',target_reason:'Solicitud real conductor',target_identity_confirmed:true};
 await assert.rejects(call('directory-driver-contact-update',{...proof,target_identity_confirmed:false},'Orden fixture 123'),/IDENTITY_EVIDENCE_REQUIRED/);
 await assert.rejects(call('directory-driver-contact-update',{...proof,target_expected_phone:'+5355555556'},'Orden fixture 123'),/CONTACT_CHANGED/);
 await db.exec('reset role');await db.query("insert into public.projects(id,slug,owner_id) values($1,'foreign',$2)",[foreignProject,owner]);await db.query("insert into public.driver_profiles(project_id,user_id,status,activated_at) values($1,$2,'active',now())",[foreignProject,driver]);await actor(delegate);
 await assert.rejects(call('directory-driver-contact-update',proof,'Orden fixture 123'),/CROSS_PROJECT_PROFILE/);
 await db.exec('reset role');await db.query('delete from public.driver_profiles where project_id=$1 and user_id=$2',[foreignProject,driver]);await actor(delegate);assert.equal((await call('directory-driver-contact-update',proof,'Orden fixture 123')).phone,'+5355555557');
 assert.equal((await call('directory-driver-contact-state',{target_driver_id:driver})).display_name,'Conductor corregido');
 const verification=await call('directory-driver-verification',{target_driver_id:driver});assert.equal(verification.verified,true);
 await db.exec('reset role');const audit=(await db.query("select actor_id,metadata from public.audit_events where action='admin_edit_driver_contact'")).rows[0];assert.equal(audit.actor_id,delegate);assert.equal(audit.metadata.old.phone,'+5355555555');
 }finally{await db.close();}
});
