import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import {PGlite} from './delegated-db-fixture.mjs';
const read=path=>fs.readFile(new URL('../'+path,import.meta.url),'utf8');
const id=n=>'00000000-0000-4000-8000-'+String(n).padStart(12,'0');
const project=id(1),actor=id(2);
test('native topup reference uniqueness protects legacy and received proof without double credit',async()=>{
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
 // Historical source confirmed before release; no received reference row.
 await db.query("insert into public.wallets values($1,$2,0),($1,$3,0),($1,$4,0),($1,$5,0)",[project,id(3),id(4),id(5),id(6)]);
 for(const [tid,uid,status,amount,ref] of [[10,3,'confirmed',100,'BANK-OLD-123'],[11,3,'requested',200,null],[12,4,'requested',250,null],[13,5,'requested',300,'BANK OLD 123'],[14,6,'requested',400,'BANK-RACE-999'],[15,5,'requested',450,null],[16,4,'requested',125,null],[17,5,'requested',225,'BANK-RACE-888']])
 await db.query("insert into public.topups(id,project_id,user_id,status,amount,currency,method,reference) values($1,$2,$3,$4,$5,'CUP','transfer',$6)",[id(tid),project,id(uid),status,amount,ref]);
 await db.exec(await read('docs/security/marketplace-topup-bank-reference-uniqueness-v1-candidate.sql'));
 await db.exec('set role authenticated');await db.query("select set_config('fixture.actor',$1,false)",[actor]);
 const withRef=(tid,key,ref)=>db.query('select to_jsonb(public.admin_confirm_marketplace_topup_with_reference($1,$2,$3,$4)) as r',[project,tid,key,ref]).then(r=>r.rows[0].r);
 const generic=(tid,key)=>db.query('select to_jsonb(public.admin_confirm_marketplace_topup($1,$2,$3)) as r',[project,tid,key]).then(r=>r.rows[0].r);
 await assert.rejects(withRef(id(11),id(21),'bank old123'),/PAYMENT_REFERENCE_ALREADY_USED_FOR_ANOTHER_TOPUP/);
 assert.equal((await withRef(id(11),id(21),'BANK-NEW-456')).status,'confirmed');
 assert.equal((await withRef(id(11),id(21),'BANK-NEW-456')).status,'confirmed');
 await assert.rejects(withRef(id(12),id(22),'bank new456'),/duplicate key|PAYMENT_REFERENCE_ALREADY_USED/);
 await assert.rejects(generic(id(13),id(23)),/PAYMENT_REFERENCE_ALREADY_USED_FOR_ANOTHER_TOPUP/);
 if(db.newSession){
  const legacy=await db.newSession(),received=await db.newSession();
  for(const c of [legacy,received]){await c.query('set role authenticated');await c.query("select set_config('fixture.actor',$1,false)",[actor]);}
  await legacy.query('begin');
  await legacy.query('select public.admin_confirm_marketplace_topup($1,$2,$3)',[project,id(14),id(24)]);
  const race=received.query('select public.admin_confirm_marketplace_topup_with_reference($1,$2,$3,$4)',[project,id(15),id(25),'bank race999']).then(()=>null,e=>e);
  await new Promise(r=>setTimeout(r,150));await legacy.query('commit');
  const error=await race;assert.match(error?.message??'',/PAYMENT_REFERENCE_ALREADY_USED_FOR_ANOTHER_TOPUP/);
  await received.query('begin');await received.query('select public.admin_confirm_marketplace_topup_with_reference($1,$2,$3,$4)',[project,id(16),id(26),'bank race888']);
  const inverse=legacy.query('select public.admin_confirm_marketplace_topup($1,$2,$3)',[project,id(17),id(27)]).then(()=>null,e=>e);
  await new Promise(r=>setTimeout(r,150));await received.query('commit');assert.match((await inverse)?.message??'',/PAYMENT_REFERENCE_ALREADY_USED_FOR_ANOTHER_TOPUP/);
 }else{
  await generic(id(14),id(24));await assert.rejects(withRef(id(15),id(25),'bank race999'),/PAYMENT_REFERENCE_ALREADY_USED_FOR_ANOTHER_TOPUP/);await withRef(id(16),id(26),'bank race888');await assert.rejects(generic(id(17),id(27)),/PAYMENT_REFERENCE_ALREADY_USED_FOR_ANOTHER_TOPUP/);
 }
 await db.exec('reset role');
 assert.equal((await db.query('select count(*)::int n from public.wallet_transactions')).rows[0].n,3);
 assert.equal(Number((await db.query('select sum(balance) balance from public.wallets')).rows[0].balance),725);
 assert.equal((await db.query('select count(*)::int n from public.marketplace_financial_documents')).rows[0].n,3);
 }finally{await db.close();}
});
