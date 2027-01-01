// In-memory canonical Empresas migrations and real marketplace read functions.
// Shared prerequisites are fixture-shaped; no deployed full schema or real records.
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import {execFileSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';
import {PGlite} from './delegated-db-fixture.mjs';
const read=path=>fs.readFile(new URL('../'+path,import.meta.url),'utf8');
const owner='00000000-0000-4000-8000-000000000001',delegate='00000000-0000-4000-8000-000000000002',driver='00000000-0000-4000-8000-000000000003',project='00000000-0000-4000-8000-000000000010';
test('delegated gateway calls actual source Empresas migrations; snapshots, revision guards, no invites or owner escalation',async()=>{
 const db=new PGlite();try{
 await db.exec(`
 create role authenticated nologin;create role anon nologin;create role service_role nologin;
 create schema auth;create schema app_private;grant usage on schema auth,app_private to authenticated;
 create table auth.users(id uuid primary key,email text,email_confirmed_at timestamptz,deleted_at timestamptz,is_anonymous boolean,banned_until timestamptz);
 create table auth.identities(user_id uuid,provider text);
 create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('test.actor',true),'')::uuid$$;
 create table public.projects(id uuid primary key,owner_id uuid not null,slug text);
 create table public.project_members(project_id uuid,user_id uuid,role text,primary key(project_id,user_id));
 create function app_private.has_project_permission(uuid,text) returns boolean language sql stable security definer set search_path='' as $$select exists(select 1 from public.project_members where project_id=$1 and user_id=auth.uid() and role='owner')$$;
 create function app_private.require_project_permission(uuid,text) returns uuid language plpgsql stable set search_path='' as $$begin if not app_private.has_project_permission($1,$2) then raise exception 'DENIED' using errcode='42501';end if;return auth.uid();end$$;
 create table public.project_exchange_settings(project_id uuid primary key,base_currency text,charge_currency text,auto_currency text,auto_sync_enabled boolean,rate_mode text,rate_source text,last_auto_sync_status text,current_rate numeric,rate_updated_at timestamptz);
 create table public.profiles(id uuid primary key,display_name text);
 create table public.driver_profiles(project_id uuid,user_id uuid,status text,primary key(project_id,user_id));
 create table public.driver_vehicle_assignments(project_id uuid,driver_user_id uuid,vehicle_id uuid,created_at timestamptz);
 create table public.vehicles(project_id uuid,id uuid);
 create table public.vehicle_services(project_id uuid,vehicle_id uuid,service_code text);
 create table public.marketplace_work_trials(project_id uuid,user_id uuid);
 create table public.jobs(id uuid,project_id uuid,assigned_driver_user_id uuid,status text,is_test boolean default false,test_deleted_at timestamptz,created_at timestamptz default now(),service_code text,final_price numeric,currency text,service_request_id uuid);
 create table public.service_requests(id uuid,project_id uuid,origin_text text,destination_text text);
 create table public.marketplace_driver_customer_ratings(id uuid,project_id uuid,job_id uuid,driver_user_id uuid,stars integer,created_at timestamptz default now());
 create table public.project_referral_codes(project_id uuid,user_id uuid,code text);
 create table public.referral_relationships(project_id uuid,referrer_user_id uuid);
 create table public.marketplace_referral_rewards(project_id uuid,referrer_user_id uuid,id uuid,qualified_at timestamptz);
 create table public.wallet_transactions(project_id uuid,user_id uuid,id uuid,created_at timestamptz,transaction_type text,real_delta numeric,promotional_delta numeric,impulsa_delta numeric,amount_delta numeric,balance_after numeric);
 create table public.commission_reservations(project_id uuid,user_id uuid,status text,amount numeric,real_reserved_amount numeric,promotional_reserved_amount numeric,credit_reserved_amount numeric,impulsa_reserved_amount numeric);
 create table public.topups(project_id uuid,user_id uuid,id uuid,requested_at timestamptz,private_note text);
 create table public.marketplace_financial_documents(project_id uuid,user_id uuid,id uuid,issued_at timestamptz,private_note text);
 create table app_private.marketplace_cash_refunds(project_id uuid,user_id uuid,id uuid,amount numeric,currency text,status text,created_at timestamptz,paid_at timestamptz,reason text,payment_reference text,topup_id uuid,ledger_transaction_id uuid);
 create table app_private.marketplace_impulsa_withdrawals(project_id uuid,user_id uuid,amount numeric,status text);
 insert into auth.users values ('${owner}','owner@example.test',now(),null,false,null),('${delegate}','delegate@example.test',now(),null,false,null),('${driver}','driver@example.test',now(),null,false,null);
 insert into auth.identities values ('${owner}','google'),('${delegate}','google');
 insert into public.projects values('${project}','${owner}','tuktuk-control');
 insert into public.project_members values('${project}','${owner}','owner');
 insert into public.profiles values('${owner}','Owner'),('${delegate}','Delegate'),('${driver}','Driver');
 insert into public.driver_profiles values('${project}','${driver}','active');
 `);
 for(const file of ['20261229224243_tuktuk_company_access_only_disabled_pilot.sql','20261229231604_tuktuk_company_contact_admin_only_v1.sql','20261231131401_tuktuk_company_manual_register_v1.sql','20261231141602_tuktuk_company_manual_cancel_v1.sql','20261231142403_tuktuk_company_profile_terms_v2.sql','20261231155557_tuktuk_company_manual_assignment_adjustment_v1.sql'])await db.exec(await read('supabase/migrations/'+file));
 // Install actual source bodies, with fixture-shaped dependency tables.
 const loadFunction=async(file,name,schema='public')=>{const text=await read('supabase/migrations/'+file);const match=text.match(new RegExp('create (?:or replace )?function '+schema+'\\.'+name+'\\([\\s\\S]+?(?:\\$function\\$|\\$\\$);','i'));if(!match)throw Error('Canonical definition missing: '+name);await db.exec(match[0]);};
 await loadFunction('20261114215438_marketplace_wallet_credit_engine_staged.sql','wallet_withdrawal_hold','app_private');
 await loadFunction('20261129234350_marketplace_voluntary_cash_refunds_v1.sql','marketplace_cash_refund_hold','app_private');
 await loadFunction('20261129234350_marketplace_voluntary_cash_refunds_v1.sql','marketplace_wallet_reserved_balance','app_private');
 await loadFunction('20261129234350_marketplace_voluntary_cash_refunds_v1.sql','marketplace_wallet_source_balances','app_private');
 await loadFunction('20261130180416_marketplace_refund_history_projection_v1.sql','cash_refund_balance_snapshot_v1','app_private');
 const nativeReads=await read('supabase/verification/delegated_native_read_metadata_fixture.sql');
 await db.exec(nativeReads.slice(0,nativeReads.indexOf('-- prosrc md5:',nativeReads.indexOf('-- prosrc md5:')+1)));
 await loadFunction('20261130180416_marketplace_refund_history_projection_v1.sql','admin_get_marketplace_driver_financial_360');
 await loadFunction('20270101143236_marketplace_driver_activity_outcomes_v1.sql','admin_get_marketplace_driver_record');
 // Reproduce the exact installed effective ACLs of the source functions loaded
 // above: migration extraction of a single CREATE omits original ACL statements.
 for(const sig of [
 'app_private.tuktuk_company_manager(uuid)','public.admin_get_marketplace_driver_360(uuid,uuid)',
 'public.admin_get_marketplace_driver_financial_360(uuid,uuid)','public.admin_get_marketplace_driver_record(uuid,uuid,integer,timestamptz,uuid)',
 'public.admin_tuktuk_company_profile_v2(uuid,uuid)','app_private.admin_tuktuk_company_profile_v2(uuid,uuid)',
 'app_private.tuktuk_company_actor()','app_private.tuktuk_company_contact_get(uuid)'
 ])await db.exec('revoke all on function '+sig+' from public,anon,authenticated,service_role;grant execute on function '+sig+' to authenticated');
 const rollout=stage=>execFileSync(process.execPath,[fileURLToPath(new URL('../scripts/vrixora-ops/render-rollout.mjs',import.meta.url)),stage],{encoding:'utf8'});
 // Execute the exact offline renderer outputs, in the supported order.
 await db.exec(rollout('bootstrap'));await db.exec(rollout('core'));await db.exec(rollout('profile-read'));
 await db.exec(`
 insert into public.service_requests values('00000000-0000-4000-8000-000000000090','${project}','Private origin','Private destination');
 insert into public.jobs(id,project_id,assigned_driver_user_id,status,is_test,test_deleted_at,service_request_id)
 select gen_random_uuid(),'${project}','${driver}',status,is_test,deleted,'00000000-0000-4000-8000-000000000090'
 from (values('settled',false,null::timestamptz),('completed',false,null::timestamptz),('settled',true,null::timestamptz),('settled',true,now()),('cancelled_by_driver',false,null::timestamptz),('cancelled_by_customer',false,null::timestamptz),('accepted',false,null::timestamptz)) v(status,is_test,deleted);
 insert into public.wallet_transactions values('${project}','${driver}',gen_random_uuid(),now(),'topup',1955.15,0,0,1955.15,1955.15);
 insert into public.commission_reservations values('${project}','${driver}','open',1633.20,1633.20,0,0,0);
 insert into public.topups values('${project}','${driver}',gen_random_uuid(),now(),'private bank reference');
 `);
 const actor=async(v)=>{await db.exec('reset role;set role authenticated');await db.query("select set_config('test.actor',$1,false)",[v]);};
 await actor(owner);
 const company=(await db.query("select public.tuktuk_company_manual_create_v1($1,'Empresa fixture',200,50,300000) as c",[project])).rows[0].c;
 const day=(await db.query("select public.tuktuk_company_manual_add_day_v1($1,$2,gen_random_uuid(),timezone('America/Havana',now())::date,$3,10) as d",[project,company,driver])).rows[0].d;
 const regular=(await db.query("select public.tuktuk_company_save_contract($1,null,'Regular fixture',250,1500) as r",[project])).rows[0].r.company_id;
 // First operational smoke: exact source profile lookup, no mutation.
 const before=(await db.query('select public.admin_tuktuk_company_profile_v2($1,$2) as r',[project,company])).rows[0].r;
 await db.query("select public.vrixora_owner_set_delegated_action_v1($1,$2,'company-profile',true,now()+interval '1 day')",[project,delegate]);
 await assert.rejects(db.query("select public.vrixora_owner_set_delegated_action_v1($1,$2,'company-rename',true,now()+interval '1 day')",[project,delegate]),/DELEGATED_ACTION_NOT_RELEASED/);
 await db.query('select public.vrixora_owner_set_delegated_console_v1($1,true)',[project]);
 await actor(delegate);
 const smoke=(await db.query("select public.vrixora_delegated_operator_call_v1($1,'company-profile',gen_random_uuid(),jsonb_build_object('p_company',$2::text),null) as r",[project,company])).rows[0].r;
 assert.equal(smoke.name,before.name);assert.equal(smoke.contract_version,before.contract_version);
 await assert.rejects(db.query("select public.vrixora_delegated_operator_call_v1($1,'company-rename',gen_random_uuid(),jsonb_build_object('p_company',$2::text,'p_expected',1,'p_name','should not change'),'Fixture approval')",[project,company]),/DELEGATED_ACTION_NOT_RELEASED/);
 await actor(owner);
 assert.deepEqual((await db.query('select public.admin_tuktuk_company_profile_v2($1,$2) as r',[project,company])).rows[0].r,before);
 // Next-read release occurs while the first profile policy/lease is live;
 // source migration does not modify those or create any new leases.
 await db.exec('reset role');
 for(const sig of [
 'app_private.wallet_withdrawal_hold(uuid,uuid)','app_private.marketplace_cash_refund_hold(uuid,uuid)',
 'app_private.marketplace_wallet_reserved_balance(uuid,uuid)','app_private.marketplace_wallet_source_balances(uuid,uuid)',
 'app_private.cash_refund_balance_snapshot_v1(uuid,uuid,uuid)'
 ])await db.exec('revoke all on function '+sig+' from public,anon,authenticated,service_role');
 await db.exec(rollout('next-reads'));
 await actor(delegate);
 assert.deepEqual((await db.query('select public.vrixora_delegated_console_status_v1($1) as r',[project])).rows[0].r.actions,['company-profile']);
 await assert.rejects(db.query("select public.vrixora_delegated_operator_call_v1($1,'driver-wallet',gen_random_uuid(),jsonb_build_object('target_driver_user_id',$2::text),null)",[project,driver]),/DELEGATED_ACTION_DENIED/);
 await db.exec('reset role');
 // Load exact installed read bodies, with synthetic additional relations.
 await db.exec(await read('supabase/verification/delegated_operational_reads_fixture_extra.sql'));
 await db.exec(await read('supabase/verification/delegated_native_operational_reads_metadata_fixture.sql'));
 for(const sig of [
 'public.admin_list_marketplace_drivers(uuid,integer,timestamptz,uuid)',
 'public.admin_list_marketplace_jobs(uuid,text,text,integer,timestamptz,uuid)',
 'public.admin_get_marketplace_overview(uuid)','public.admin_get_marketplace_job_radar_analysis(uuid,uuid)',
 'public.admin_get_marketplace_job_detail(uuid,uuid)','public.admin_lookup_marketplace_dispatch_reference(uuid,text)',
 'public.admin_marketplace_dispatch_references_ready(uuid)'
 ])await db.exec('revoke all on function '+sig+' from public,anon,authenticated,service_role;grant execute on function '+sig+' to authenticated');
 for(const sig of ['app_private.dispatch_references_live(uuid)','app_private.resolve_marketplace_dispatch_reference(uuid,text,uuid)','app_private.require_marketplace_care_manual_admin(uuid)'])
  await db.exec('revoke all on function '+sig+' from public,anon,authenticated,service_role');
 await db.exec(rollout('operational-reads'));
 const realJob='00000000-0000-4000-8000-000000000091',request='00000000-0000-4000-8000-000000000092',client='00000000-0000-4000-8000-000000000093',testJob='00000000-0000-4000-8000-000000000094',testRequest='00000000-0000-4000-8000-000000000095';
 await db.exec(`
 update public.profiles set phone='+5351111111' where id='${driver}';
 update public.driver_profiles set activated_at=now() where user_id='${driver}';
 insert into public.customers values('${client}','${project}','Client fixture','+5352222222');
 insert into public.service_requests(id,project_id,origin_text,destination_text,customer_id,service_code,passenger_count,notes) values('${request}','${project}','Fixture pickup','Fixture destination','${client}','passenger',2,'Private test note'),('${testRequest}','${project}','Test pickup','Test destination','${client}','passenger',1,'Synthetic test');
 insert into public.jobs(id,project_id,status,is_test,created_at,service_code,final_price,currency,service_request_id,expires_at) values
 ('${realJob}','${project}','published',false,now(),'passenger',4089,'CUP','${request}',now()-interval '1 minute'),
 ('${testJob}','${project}','published',true,now(),'passenger',1001,'CUP','${testRequest}',now()+interval '1 hour');
 insert into public.job_assignments(project_id,job_id,driver_user_id,vehicle_id,billing_mode,commission_amount_snapshot) values('${project}','${realJob}','${driver}','fixture-vehicle','wallet_commission',613.35);
 insert into public.marketplace_job_radar_trace values('${project}','${realJob}',true,now(),now(),2,1,'{"radius":5}');
 insert into public.notification_outbox(project_id,user_id,kind,dedupe_key,data) values('${project}','${driver}','marketplace_job_available','marketplace-job:${realJob}','{"radar_stage":1,"radar_radius_km":5,"radar_distance_km_at_selection":2}');
 insert into app_private.marketplace_dispatch_reference_policy values('${project}',true);
 -- Canonical request resolves a single real job; test jobs are separate.
 insert into app_private.marketplace_dispatch_references values('${project}','TUK-ABCDE','request','${request}');
 `);
 const readCall=(action,args={})=>db.query('select public.vrixora_delegated_read_call_v1($1,$2,gen_random_uuid(),$3::jsonb) as r',[project,action,JSON.stringify(args)]).then(r=>r.rows[0].r);
 const reads=['company-profile','company-contract-history','company-journals','driver-summary','driver-wallet','driver-find','ride-list','ride-overview','ride-radar','ride-reference-ready','ride-reference','care-job-detail'];
 await actor(delegate);
 await assert.rejects(readCall('ride-overview'),/DELEGATED_ACTION_DENIED/);
 await assert.rejects(db.query("select public.vrixora_owner_grant_released_reads_v1($1,$2,array['ride-overview'],now()+interval '1 day')",[project,delegate]),/DELEGATED_OWNER_REQUIRED/);
 await actor(owner);
 // Mixed read/write or duplicate inputs must not partially grant.
 await assert.rejects(db.query("select public.vrixora_owner_grant_released_reads_v1($1,$2,array['ride-overview','company-rename'],now()+interval '1 day')",[project,delegate]),/DELEGATED_BATCH_READ_ACTIONS_INVALID/);
 await assert.rejects(db.query("select public.vrixora_owner_grant_released_reads_v1($1,$2,array['ride-overview','ride-overview'],now()+interval '1 day')",[project,delegate]),/DELEGATED_BATCH_READ_ACTIONS_INVALID/);
 const beforeBatch=(await db.query('select public.vrixora_owner_delegated_console_status_v1($1) as r',[project])).rows[0].r;
 assert.equal(beforeBatch.grants.length,1);
 // A synthetic failure in the SECOND canonical grant rolls back the first
 // lease and audit entry too. This trigger exists only in the disposable DB.
 await db.exec('reset role');
 await db.exec("create function app_private.fixture_batch_failure() returns trigger language plpgsql as $$begin if new.action='driver-wallet' then raise exception 'FIXTURE_SECOND_GRANT_FAILED';end if;return new;end$$;create trigger fixture_batch_failure before insert on app_private.vrixora_delegated_operator_grants_v1 for each row execute function app_private.fixture_batch_failure()");
 await actor(owner);
 await assert.rejects(db.query("select public.vrixora_owner_grant_released_reads_v1($1,$2,array['driver-summary','driver-wallet'],now()+interval '1 day')",[project,delegate]),/FIXTURE_SECOND_GRANT_FAILED/);
 const afterFailure=(await db.query('select public.vrixora_owner_delegated_console_status_v1($1) as r',[project])).rows[0].r;
 assert.equal(afterFailure.grants.length,1);assert.deepEqual(afterFailure.recent_audit,beforeBatch.recent_audit);
 await db.exec('reset role');await db.exec('drop trigger fixture_batch_failure on app_private.vrixora_delegated_operator_grants_v1;drop function app_private.fixture_batch_failure()');
 await actor(owner);
 const batch=(await db.query("select public.vrixora_owner_grant_released_reads_v1($1,$2,$3::text[],now()+interval '1 day') as r",[project,delegate,reads])).rows[0].r;
 assert.deepEqual(batch.granted_actions,reads);
 assert.equal((await db.query('select public.vrixora_owner_delegated_console_status_v1($1) as r',[project])).rows[0].r.grants.length,12);
 await actor(delegate);
 assert.equal((await readCall('ride-overview')).drivers_total,1);
 assert.equal((await readCall('driver-find',{target_query:'Driver'})).items[0].driver_user_id,driver);
 const found=await readCall('driver-find',{target_query:'51111111'});assert.equal(found.items[0].driver_user_id,driver);assert.ok(!JSON.stringify(found).includes('+5351111111'));
 assert.equal((await readCall('ride-list',{target_status:'expired',target_limit:10})).items[0].job_id,realJob);
 assert.deepEqual((await readCall('ride-list',{target_status:'published',target_limit:10})).items,[]);
 await actor(owner);
 assert.equal((await db.query("select job_id from public.admin_list_marketplace_jobs($1,'published','passenger',10,null,null)",[project])).rows[0].job_id,testJob);
 await actor(delegate);
 const radar=await readCall('ride-radar',{target_job_id:realJob});assert.equal(radar.impacts[0].driver_user_id,driver);assert.equal(radar.total_offers_enqueued,1);
 assert.equal(await readCall('ride-reference-ready'),true);
 const ref=await readCall('ride-reference',{target_reference:'TUK-ABCDE'});assert.equal(ref.job_id,realJob);
 const detail=await readCall('care-job-detail',{target_job_id:realJob});assert.equal(detail.job.status,'expired');assert.equal(detail.job.final_price,4089);assert.equal(detail.assignment.billing_mode,null);assert.equal(detail.financial,null);
 await assert.rejects(readCall('care-job-detail',{target_job_id:testJob}),/DELEGATED_REAL_JOB_REQUIRED/);
 await assert.rejects(db.query('select public.admin_get_marketplace_job_detail($1,$2)',[project,realJob]),/DENIED/);
 await assert.rejects(readCall('ride-reference',{target_reference:'TUK-ABCDE',target_project_id:project}),/DELEGATED_ARGUMENTS_INVALID/);
 await db.exec('reset role');
 assert.equal((await db.query('select count(*)::int n from app_private.marketplace_dispatch_references')).rows[0].n,1);
 assert.equal((await db.query('select count(*)::int n from public.notification_outbox')).rows[0].n,1);
 // Reviewed fixed company-write release, still no automatic grant.
 await db.exec(rollout('company-writes'));
 await actor(delegate);
 await assert.rejects(db.query("select public.vrixora_delegated_operator_call_v1($1,'company-rename',gen_random_uuid(),jsonb_build_object('p_company',$2::text,'p_expected',1,'p_name','should not change'),'Fixture approval')",[project,company]),/DELEGATED_ACTION_DENIED/);
 await db.exec('reset role');
 await actor(owner);
 for(const action of ['company-profile','company-contract-history','company-journals','company-rename','company-contact','company-contract-terms','company-manual-terms','company-adjust-journal','company-record-journal','driver-summary','driver-wallet']){
  await db.query("select public.vrixora_owner_set_delegated_action_v1($1,$2,$3,true,now()+interval '1 day')",[project,delegate,action]);
 }
 await db.query('select public.vrixora_owner_set_delegated_console_v1($1,true)',[project]);
 await actor(delegate);
 const call=(action,args)=>db.query('select public.vrixora_delegated_operator_call_v1($1,$2,gen_random_uuid(),$3::jsonb,$4) as result',[project,action,JSON.stringify(args),['company-rename','company-contact','company-contract-terms','company-manual-terms','company-adjust-journal','company-record-journal'].includes(action)?'Orden fixture verificada':null]).then(r=>r.rows[0].result);
 assert.equal((await call('company-profile',{p_company:company})).manual_terms.driver_usd_cents,200);
 assert.equal((await call('company-rename',{p_company:regular,p_expected:1,p_name:'Regular revisada'})).version,2);
 assert.equal((await call('company-contact',{p_company:regular,p_expected:0,p_email:'contact@example.test',p_phone:'+5355555555'})).version,1);
 assert.equal((await call('company-contract-terms',{p_company:regular,p_expected:2,p_gross:250,p_commission:2000,p_helper:300000})).version,3);
 assert.equal((await call('company-contract-history',{p_company:regular}))[0].commission_bps,2000);
 const k1='00000000-0000-4000-8000-000000000030',k2='00000000-0000-4000-8000-000000000031',k3='00000000-0000-4000-8000-000000000032';
 assert.equal((await call('company-manual-terms',{p_company:company,p_expected:1,p_key:k1,p_driver:240,p_agency:60,p_helper:300000,p_reason:'Términos nuevos'})).version,2);
 const old=(await call('company-journals',{p_company:company}))[0];assert.equal(old.driver_usd_cents,200);assert.equal(old.agency_usd_cents,50);
 assert.equal(await call('company-adjust-journal',{p_company:company,p_day:day,p_key:k2,p_expected:0,p_assigned:8,p_reason:'Llegaron ocho paquetes'}),1);
 assert.equal(await call('company-record-journal',{p_company:company,p_day:day,p_key:k3,p_expected:1,p_delivered:8,p_not_performed:0,p_closed:true,p_agency:null,p_driver:null,p_helper:null,p_note:''}),2);
 const result=(await call('company-journals',{p_company:company}))[0];assert.equal(result.assigned_original,10);assert.equal(result.assigned,8);assert.equal(result.closed,true);assert.equal(result.driver_paid_usd_cents,null);
 const summary=await call('driver-summary',{target_driver_user_id:driver});
 assert.equal(summary.jobs_summary.services,5);assert.equal(summary.jobs_summary.completed,2);assert.equal(summary.jobs_summary.test_services,1);assert.equal(summary.jobs_summary.cancelled_by_driver,1);
 assert.ok(!JSON.stringify(summary).includes('Private origin'));
 const wallet=await call('driver-wallet',{target_driver_user_id:driver});
 assert.equal(wallet.wallet.real_balance,1955.15);assert.equal(wallet.wallet.real_reserved_balance,1633.2);assert.equal(wallet.wallet.real_available_balance,321.95);
 assert.ok(!JSON.stringify(wallet).includes('private bank reference'));
 await assert.rejects(db.query('select public.admin_get_marketplace_driver_financial_360($1,$2)',[project,driver]),/DENIED/);
 await assert.rejects(db.query("select public.admin_tuktuk_company_profile_v2($1,$2)",[project,company]),/FORBIDDEN/);
 await assert.rejects(db.query("select public.admin_tuktuk_company_prepare_access_v2($1,$2,'driver@example.test')",[project,company]),/FORBIDDEN/);
 await assert.rejects(db.query("select public.tuktuk_company_invite($1,'driver@example.test',48)",[company]),/FORBIDDEN/);
 await db.exec('reset role');
 assert.equal((await db.query('select count(*)::int n from public.project_members')).rows[0].n,1);
 assert.equal((await db.query('select count(*)::int n from public.tuktuk_company_memberships')).rows[0].n,0);
 assert.equal((await db.query('select count(*)::int n from app_private.tuktuk_company_invitations')).rows[0].n,0);
 assert.equal((await db.query('select actor from app_private.tuktuk_company_manual_journal_revisions_v1 where journal_id=$1 order by version desc limit 1',[day])).rows[0].actor,delegate);
 assert.equal((await db.query('select count(*)::int n from app_private.vrixora_delegated_operator_scope_v1')).rows[0].n,0);
 // Canonical directory pagination crosses 200 rows; exact name match on
 // the second page is not falsely declared missing.
 await db.exec(`insert into public.profiles(id,display_name) select md5('driver-fixture-'||n)::uuid,case when n=1 then 'Target on second page' else 'Synthetic '+n::text end from generate_series(1,205) n;
 insert into public.driver_profiles(project_id,user_id,status,created_at) select '${project}',md5('driver-fixture-'||n)::uuid,'active',now()-make_interval(mins=>206-n) from generate_series(1,205) n;`.replace("'Synthetic '+n::text","'Synthetic '||n::text"));
 await actor(delegate);const later=await readCall('driver-find',{target_query:'Target on second page'});assert.equal(later.items.length,1);assert.equal(later.items[0].display_name,'Target on second page');assert.ok(later.scanned>200);assert.equal(later.complete,true);

 }finally{await db.close();}
});
