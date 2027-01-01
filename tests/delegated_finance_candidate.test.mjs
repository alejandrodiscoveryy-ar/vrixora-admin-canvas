import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import {PGlite} from './delegated-db-fixture.mjs';
const read=path=>fs.readFile(new URL('../'+path,import.meta.url),'utf8');
const id=n=>'00000000-0000-4000-8000-'+String(n).padStart(12,'0');
const project=id(1),actor=id(2);
test('delegated finance requires exact owner-attested bank transfer and native uniqueness',async()=>{
 const db=new PGlite();try{
 await db.exec(`
 create role anon;create role authenticated;create role service_role;
 create schema app_private;create schema auth;
 create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('fixture.actor',true),'')::uuid$$;
 create function app_private.require_project_permission(uuid,text) returns uuid language plpgsql as $$begin if auth.uid() is distinct from '${actor}'::uuid then raise exception 'ACCESS_DENIED';end if;return auth.uid();end$$;
 create table public.topups(id uuid primary key,project_id uuid,user_id uuid,status text,amount numeric,currency text,method text,reference text,confirmation_idempotency_key uuid,ledger_transaction_id uuid,confirmed_by uuid,confirmed_at timestamptz,updated_at timestamptz);
 create table public.wallets(project_id uuid,user_id uuid,balance numeric,primary key(project_id,user_id));
 create table public.wallet_transactions(id uuid primary key default gen_random_uuid(),project_id uuid,user_id uuid,currency text,transaction_type text,amount_delta numeric,balance_after numeric,source_type text,source_id text,idempotency_key uuid,actor_id uuid,metadata jsonb,unique(project_id,source_type,source_id),unique(project_id,user_id,idempotency_key));
 create table public.marketplace_financial_documents(id uuid primary key,topup_id uuid unique);
 create table app_private.marketplace_topup_received_references(project_id uuid,topup_id uuid,payment_reference text,recorded_by uuid,primary key(project_id,topup_id));
 create function app_private.marketplace_wallet_total_balance(pid uuid,uid uuid) returns numeric language sql stable as $$select balance from public.wallets where project_id=pid and user_id=uid$$;
 create function app_private.issue_marketplace_topup_receipt(pid uuid,tid uuid,actor uuid,key uuid) returns public.marketplace_financial_documents language plpgsql as $$declare r public.marketplace_financial_documents%rowtype;begin insert into public.marketplace_financial_documents values(gen_random_uuid(),tid) on conflict(topup_id) do nothing;select * into r from public.marketplace_financial_documents where topup_id=tid;return r;end$$;
 create function app_private.fixture_apply_credit() returns trigger language plpgsql as $$begin update public.wallets set balance=new.balance_after where project_id=new.project_id and user_id=new.user_id;return new;end$$;
 create trigger fixture_credit after insert on public.wallet_transactions for each row execute function app_private.fixture_apply_credit();
 grant usage on schema auth,app_private to authenticated;
 `);
 await db.exec(await read('supabase/verification/delegated_topup_native_metadata_fixture.sql'));

 await db.exec(`
 create table public.projects(id uuid primary key,slug text,owner_id uuid);
 insert into public.projects values('${project}','tuktuk-control','${actor}');
 create table auth.users(id uuid primary key,email_confirmed_at timestamptz,deleted_at timestamptz,is_anonymous boolean,banned_until timestamptz);
 insert into auth.users values('${actor}',now(),null,false,null),('${id(9)}',now(),null,false,null);
 create table public.project_members(project_id uuid,user_id uuid,role text);
 insert into public.project_members values('${project}','${actor}','owner');
 create table public.profiles(id uuid primary key,display_name text,phone text);
 insert into public.profiles values('${id(3)}','Conductor uno','55555555'),('${id(4)}','Conductor dos','55555556');
 alter table public.topups add column notes text,add column was_initial_candidate boolean,add column initial_minimum_snapshot numeric,add column requested_at timestamptz default now(),add column rejected_at timestamptz,add column rejection_reason text;
 create table public.tuktuk_company_accounts(id uuid primary key,project_id uuid,active boolean);
 create function app_private.has_project_permission(uuid,text) returns boolean language sql stable as $$select auth.uid()='${actor}'::uuid$$;
 create function app_private.tuktuk_company_actor() returns uuid language sql stable security definer set search_path='' as $$select id from auth.users where id=auth.uid() and email_confirmed_at is not null$$;
 create function app_private.tuktuk_company_manager(p_project uuid) returns boolean language sql stable security definer set search_path='' as $$select auth.uid()='${actor}'::uuid$$;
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
 `);
 await db.exec(await read('supabase/verification/delegated_finance_list_native_fixture.sql'));
 await db.exec(await read('docs/security/marketplace-topup-bank-reference-uniqueness-v1-candidate.sql'));
 assert.equal((await db.query("select md5(prosrc) h from pg_proc where oid='public.admin_confirm_marketplace_topup(uuid,uuid,uuid)'::regprocedure")).rows[0].h,'942446bdb7a2a52f094d2f26fb6ab77d');
 await db.exec(await read('docs/security/vrixora-delegated-operator-v1-candidate.sql'));
 await db.exec(await read('docs/security/vrixora-delegated-finance-v1-candidate.sql'));
 assert.equal((await db.query('select count(*)::int n from app_private.vrixora_delegated_release_actions_v1')).rows[0].n,0);
 const delegate=id(9),scopes=['finance-topup-list','finance-topup-state','finance-confirm-verified-topup'];
 await db.query("insert into app_private.vrixora_delegated_release_actions_v1(action,release_reference) select unnest($1::text[]),'fixture only'",[scopes]);
 await db.query("insert into public.wallets values($1,$2,0),($1,$3,0)",[project,id(3),id(4)]);
 for(const [tid,uid,amount,method] of [[11,3,2350,'transfer'],[12,4,2350,'transfer'],[13,3,100,'cash']])await db.query("insert into public.topups(id,project_id,user_id,status,amount,currency,method) values($1,$2,$3,'requested',$4,'CUP',$5)",[id(tid),project,id(uid),amount,method]);
 const auth=async(v)=>{await db.exec('reset role;set role authenticated');await db.query("select set_config('fixture.actor',$1,false)",[v]);};
 await auth(actor);for(const a of scopes)await db.query("select public.vrixora_owner_set_delegated_action_v1($1,$2,$3,true,now()+interval '1 day')",[project,delegate,a]);await db.query('select public.vrixora_owner_set_delegated_console_v1($1,true)',[project]);
 await auth(delegate);
 const call=(action,args,reference=null)=>db.query('select public.vrixora_delegated_finance_call_v1($1,$2,gen_random_uuid(),$3::jsonb,$4) as r',[project,action,JSON.stringify(args),reference]).then(r=>r.rows[0].r);
 const list=await call('finance-topup-list',{target_limit:20,target_before_requested_at:null,target_before_topup_id:null});assert.equal(list.length,3);assert.ok(!Object.hasOwn(list[0],'driver_phone'));
 const before=await call('finance-topup-state',{target_topup_id:id(11)});assert.equal(before.amount,2350);assert.equal(before.status,'requested');
 const proof={target_topup_id:id(11),target_user_id:id(3),target_amount_cup:2350,target_bank_reference:'BANK-FIXTURE-456',target_evidence_reference:'Owner bank fixture verified',target_bank_verified_by_owner:true,target_idempotency_key:id(21)};
 await assert.rejects(call('finance-confirm-verified-topup',proof),/EVIDENCE_REQUIRED/);
 await assert.rejects(call('finance-confirm-verified-topup',{...proof,target_bank_verified_by_owner:false},'Owner instruction 123'),/ATTESTATION_REQUIRED/);
 await assert.rejects(call('finance-confirm-verified-topup',{...proof,target_user_id:id(4)},'Owner instruction 123'),/TOPUP_CHANGED/);
 await assert.rejects(call('finance-confirm-verified-topup',{...proof,target_amount_cup:2349},'Owner instruction 123'),/TOPUP_CHANGED/);
 await assert.rejects(call('finance-confirm-verified-topup',{...proof,target_topup_id:id(13),target_amount_cup:100},'Owner instruction 123'),/TOPUP_CHANGED/);
 const receipt=await call('finance-confirm-verified-topup',proof,'Owner instruction 123');assert.equal(receipt.status,'confirmed');assert.ok(receipt.ledger_id);
 const after=await call('finance-topup-state',{target_topup_id:id(11)});assert.equal(after.ledger_id,receipt.ledger_id);assert.equal(after.received_bank_reference,'BANK-FIXTURE-456');
 await assert.rejects(call('finance-confirm-verified-topup',proof,'Owner instruction 123'),/TOPUP_CHANGED/);
 await assert.rejects(call('finance-confirm-verified-topup',{...proof,target_topup_id:id(12),target_user_id:id(4),target_bank_reference:'bank fixture456',target_idempotency_key:id(22)},'Owner instruction 123'),/duplicate key|PAYMENT_REFERENCE_ALREADY_USED/);
 await assert.rejects(db.query('select public.admin_confirm_marketplace_topup($1,$2,$3)',[project,id(12),id(22)]),/ACCESS_DENIED/);
 await db.exec('reset role');
 assert.equal((await db.query('select count(*)::int n from public.wallet_transactions')).rows[0].n,1);assert.equal(Number((await db.query('select sum(balance) balance from public.wallets')).rows[0].balance),2350);
 assert.equal((await db.query('select actor_id from public.wallet_transactions')).rows[0].actor_id,delegate);
 }finally{await db.close();}
});
