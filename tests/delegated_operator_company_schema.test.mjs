// In-memory canonical Empresas migrations, not production. Minimal shared
// prerequisites are fixture-shaped; financial/driver bodies loaded to verify
// candidate patch anchors, not executed against missing marketplace tables.
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
const p=process.env.DELEGATED_PGLITE_MODULE;if(!p)throw Error('DELEGATED_PGLITE_MODULE is required');
const {PGlite}=await import(p);
const read=path=>fs.readFile(new URL('../'+path,import.meta.url),'utf8');
const owner='00000000-0000-4000-8000-000000000001',delegate='00000000-0000-4000-8000-000000000002',driver='00000000-0000-4000-8000-000000000003',project='00000000-0000-4000-8000-000000000010';
test('delegated gateway calls actual source Empresas migrations; snapshots, revision guards, no invites or owner escalation',async()=>{
 const db=new PGlite();try{
 await db.exec(`
 create role authenticated nologin;create role anon nologin;create role service_role nologin;
 create schema auth;create schema app_private;grant usage on schema auth,app_private to authenticated;
 create table auth.users(id uuid primary key,email text,email_confirmed_at timestamptz,deleted_at timestamptz,is_anonymous boolean,banned_until timestamptz);
 create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('test.actor',true),'')::uuid$$;
 create table public.projects(id uuid primary key,owner_id uuid not null,slug text);
 create table public.project_members(project_id uuid,user_id uuid,role text,primary key(project_id,user_id));
 create function app_private.has_project_permission(uuid,text) returns boolean language sql stable security definer set search_path='' as $$select exists(select 1 from public.project_members where project_id=$1 and user_id=auth.uid() and role='owner')$$;
 create function app_private.require_project_permission(uuid,text) returns uuid language plpgsql stable set search_path='' as $$begin if not app_private.has_project_permission($1,$2) then raise exception 'DENIED' using errcode='42501';end if;return auth.uid();end$$;
 create table public.project_exchange_settings(project_id uuid primary key,base_currency text,charge_currency text,auto_currency text,auto_sync_enabled boolean,rate_mode text,rate_source text,last_auto_sync_status text,current_rate numeric,rate_updated_at timestamptz);
 create table public.profiles(id uuid primary key,display_name text);
 create table public.driver_profiles(project_id uuid,user_id uuid,status text,primary key(project_id,user_id));
 insert into auth.users values ('${owner}','owner@example.test',now(),null,false,null),('${delegate}','delegate@example.test',now(),null,false,null),('${driver}','driver@example.test',now(),null,false,null);
 insert into public.projects values('${project}','${owner}','tuktuk-control');
 insert into public.project_members values('${project}','${owner}','owner');
 insert into public.profiles values('${owner}','Owner'),('${delegate}','Delegate'),('${driver}','Driver');
 insert into public.driver_profiles values('${project}','${driver}','active');
 `);
 for(const file of ['20261229224243_tuktuk_company_access_only_disabled_pilot.sql','20261229231604_tuktuk_company_contact_admin_only_v1.sql','20261231131401_tuktuk_company_manual_register_v1.sql','20261231141602_tuktuk_company_manual_cancel_v1.sql','20261231142403_tuktuk_company_profile_terms_v2.sql','20261231155557_tuktuk_company_manual_assignment_adjustment_v1.sql'])await db.exec(await read('supabase/migrations/'+file));
 // Verify the candidate's real source anchors with exact definitions, not
 // simulated guard text. Their complete dependent schemas aren't installed.
 const loadFunction=async(file,name)=>{const text=await read('supabase/migrations/'+file);const match=text.match(new RegExp('create or replace function public\\.'+name+'\\([\\s\\S]+?\\$function\\$;','i'));if(!match)throw Error('Canonical definition missing: '+name);await db.exec('set check_function_bodies=off;'+match[0]+';set check_function_bodies=on;');};
 await loadFunction('20261004180756_tuktuk_2_0_driver_360.sql','admin_get_marketplace_driver_360');
 await loadFunction('20261130180416_marketplace_refund_history_projection_v1.sql','admin_get_marketplace_driver_financial_360');
 await db.exec(await read('docs/security/vrixora-delegated-operator-v1-candidate.sql'));
 const actor=async(v)=>{await db.exec('reset role;set role authenticated');await db.query("select set_config('test.actor',$1,false)",[v]);};
 await actor(owner);
 const company=(await db.query("select public.tuktuk_company_manual_create_v1($1,'Empresa fixture',200,50,300000) as c",[project])).rows[0].c;
 const day=(await db.query("select public.tuktuk_company_manual_add_day_v1($1,$2,gen_random_uuid(),timezone('America/Havana',now())::date,$3,10) as d",[project,company,driver])).rows[0].d;
 const regular=(await db.query("select public.tuktuk_company_save_contract($1,null,'Regular fixture',250,1500) as r",[project])).rows[0].r.company_id;
 for(const action of ['company-profile','company-contract-history','company-journals','company-rename','company-contact','company-contract-terms','company-manual-terms','company-adjust-journal','company-record-journal']){
  await db.query("select public.vrixora_owner_set_delegated_action_v1($1,$2,$3,true,now()+interval '1 day')",[project,delegate,action]);
 }
 await actor(delegate);
 const call=(action,args)=>db.query('select public.vrixora_delegated_operator_call_v1($1,$2,gen_random_uuid(),$3::jsonb) as result',[project,action,JSON.stringify(args)]).then(r=>r.rows[0].result);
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
 await assert.rejects(db.query("select public.admin_tuktuk_company_profile_v2($1,$2)",[project,company]),/FORBIDDEN/);
 await assert.rejects(db.query("select public.admin_tuktuk_company_prepare_access_v2($1,$2,'driver@example.test')",[project,company]),/FORBIDDEN/);
 await assert.rejects(db.query("select public.tuktuk_company_invite($1,'driver@example.test',48)",[company]),/FORBIDDEN/);
 await db.exec('reset role');
 assert.equal((await db.query('select count(*)::int n from public.project_members')).rows[0].n,1);
 assert.equal((await db.query('select count(*)::int n from public.tuktuk_company_memberships')).rows[0].n,0);
 assert.equal((await db.query('select count(*)::int n from app_private.tuktuk_company_invitations')).rows[0].n,0);
 assert.equal((await db.query('select actor from app_private.tuktuk_company_manual_journal_revisions_v1 where journal_id=$1 order by version desc limit 1',[day])).rows[0].actor,delegate);
 assert.equal((await db.query('select count(*)::int n from app_private.vrixora_delegated_operator_scope_v1')).rows[0].n,0);
 }finally{await db.close();}
});
