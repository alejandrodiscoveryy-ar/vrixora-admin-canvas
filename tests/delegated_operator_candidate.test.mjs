// In-memory fixture only; verifies delegation boundary and static gateway.
// Canonical company/driver methods here are small contract-matching fixtures;
// deployment requires tests with complete deployed functions.
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import {PGlite} from './delegated-db-fixture.mjs';
const sql=await fs.readFile(new URL('../docs/security/vrixora-delegated-operator-v1-candidate.sql',import.meta.url),'utf8');
const owner='00000000-0000-4000-8000-000000000001',delegate='00000000-0000-4000-8000-000000000002',outsider='00000000-0000-4000-8000-000000000003',project='00000000-0000-4000-8000-000000000010',company='00000000-0000-4000-8000-000000000020',other='00000000-0000-4000-8000-000000000021';
const req='00000000-0000-4000-8000-000000000030';
test('private static delegated gateway: denied by default, owner-only grant, exact action/project, audited write, no role elevation, revoke',async()=>{
 const db=new PGlite();try{
 await db.exec(`
 create role authenticated nologin;create role anon nologin;create role service_role nologin;
 create schema auth;create schema app_private;grant usage on schema auth,app_private to authenticated;
 create table auth.users(id uuid primary key,email_confirmed_at timestamptz,deleted_at timestamptz,is_anonymous boolean,banned_until timestamptz);
 create table auth.identities(user_id uuid,provider text);
 create table public.profiles(id uuid primary key);
 -- Test rig emulates verified Supabase auth.uid() only in isolated database.
 create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('test.actor',true),'')::uuid$$;
 create table public.projects(id uuid primary key,owner_id uuid not null,slug text);
 create table public.project_members(project_id uuid,user_id uuid,role text);
 create table public.tuktuk_company_accounts(id uuid primary key,project_id uuid,active boolean,name text,version integer);
 create table app_private.fixture_business_audit(company_id uuid,actor uuid,action text);
 create function app_private.has_project_permission(uuid,text) returns boolean language sql stable security definer set search_path='' as $$select exists(select 1 from public.project_members where project_id=$1 and user_id=auth.uid() and role='owner')$$;
 create function app_private.require_project_permission(uuid,text) returns uuid language plpgsql stable set search_path='' as $$begin if not app_private.has_project_permission($1,$2) then raise exception 'DENIED' using errcode='42501';end if;return auth.uid();end$$;
 create function app_private.tuktuk_company_actor() returns uuid language sql stable security definer set search_path='' as $$select id from auth.users where id=auth.uid() and email_confirmed_at is not null$$;
 create function app_private.tuktuk_company_manager(p_project uuid) returns boolean language sql stable security definer set search_path='' as $$select app_private.has_project_permission(p_project,'members.manage')$$;
 create function public.admin_tuktuk_company_profile_v2(p_project uuid,p_company uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$begin if not app_private.tuktuk_company_manager(p_project) then raise exception 'DENIED' using errcode='42501';end if;return (select jsonb_build_object('company_id',id,'name',name,'contract_version',version) from public.tuktuk_company_accounts where id=p_company and project_id=p_project);end$$;
 create function public.admin_tuktuk_company_profile_rename_v2(p_project uuid,p_company uuid,p_expected integer,p_name text) returns jsonb language plpgsql security definer set search_path='' as $$declare v integer;begin if not app_private.tuktuk_company_manager(p_project) then raise exception 'DENIED' using errcode='42501';end if;update public.tuktuk_company_accounts set name=p_name,version=version+1 where id=p_company and project_id=p_project and version=p_expected returning version into v;if not found then raise exception 'STALE' using errcode='22023';end if;insert into app_private.fixture_business_audit values(p_company,auth.uid(),'rename');return jsonb_build_object('company_id',p_company,'version',v);end$$;
 create function public.admin_get_marketplace_driver_360(target_project_id uuid,target_driver_user_id uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$begin
  perform app_private.require_project_permission(
    target_project_id,
    'marketplace.view'
  );
  return jsonb_build_object('driver',jsonb_build_object('user_id',target_driver_user_id,'project_id',target_project_id,'status','active','private','secret'),'account',jsonb_build_object('id',target_driver_user_id,'display_name','Driver','private','secret'),'jobs_summary',jsonb_build_object('total',2));
 end$$;
 create function public.admin_get_marketplace_driver_record(target_project_id uuid,target_driver_user_id uuid,target_limit integer,target_before_created_at timestamptz,target_before_job_id uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$begin
  perform app_private.require_project_permission(target_project_id, 'marketplace.view');
  return jsonb_build_object('summary',jsonb_build_object('services',2,'completed',1,'rating_count',0,'incidents',0),'items',jsonb_build_array('private'));
 end$$;
 create function public.admin_get_marketplace_driver_financial_360(target_project_id uuid,target_driver_user_id uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$begin
  perform app_private.require_project_permission(
    target_project_id,
    'payments.manage'
  );
  return jsonb_build_object('wallet',jsonb_build_object('real_balance',5),'topups',jsonb_build_array('private'));
 end$$;
 create function public.fixture_invite(p_project uuid) returns boolean language plpgsql security definer set search_path='' as $$begin if not app_private.tuktuk_company_manager(p_project) then raise exception 'DENIED' using errcode='42501';end if;return true;end$$;
 insert into auth.users values ('${owner}',now(),null,false,null),('${delegate}',now(),null,false,null),('${outsider}',now(),null,false,null);
 insert into auth.identities values ('${delegate}','google'),('${owner}','google');
 insert into public.projects values('${project}','${owner}','tuktuk-control');
 insert into public.project_members values('${project}','${owner}','owner');
 insert into public.tuktuk_company_accounts values('${company}','${project}',true,'Empresa',1);
 `);
 await db.exec(await fs.readFile(new URL('../docs/security/vrixora-delegated-bootstrap-v1-candidate.sql',import.meta.url),'utf8'));
 const actor=async(v)=>{await db.exec('reset role;set role authenticated');await db.query("select set_config('test.actor',$1,false)",[v]);};
 await actor(delegate);
 const setup=(await db.query('select public.vrixora_delegated_actor_setup_v1($1) as r',[project])).rows[0].r;
 assert.deepEqual(setup,{actor_id:delegate,eligible:true,setup_only:true});
 await assert.rejects(db.query('select public.vrixora_owner_check_delegated_actor_setup_v1($1,$2)',[project,delegate]),/DELEGATED_OWNER_REQUIRED/);
 await actor(owner);
 assert.equal((await db.query('select public.vrixora_delegated_actor_setup_v1($1) as r',[project])).rows[0].r.eligible,false);
 assert.equal((await db.query('select public.vrixora_owner_check_delegated_actor_setup_v1($1,$2) as r',[project,delegate])).rows[0].r.eligible,true);
 assert.equal((await db.query('select public.vrixora_owner_check_delegated_actor_setup_v1($1,$2) as r',[project,outsider])).rows[0].r.eligible,false);
 await db.exec('reset role');
 assert.equal((await db.query("select to_regprocedure('public.vrixora_delegated_operator_call_v1(uuid,text,uuid,jsonb,text)') is null as absent")).rows[0].absent,true);
 assert.equal((await db.query("select has_function_privilege('anon','public.vrixora_delegated_actor_setup_v1(uuid)','execute') as allowed")).rows[0].allowed,false);
 await db.exec(sql);
 const grant=(action,on=true,who=delegate)=>db.query('select public.vrixora_owner_set_delegated_action_v1($1,$2,$3,$4,now()+interval \'1 day\')',[project,who,action,on]);
 const call=(action,args,key=req,pid=project,ref=action==='company-rename'?'Orden fixture 123':null)=>db.query('select public.vrixora_delegated_operator_call_v1($1,$2,$3,$4::jsonb,$5) as result',[pid,action,key,JSON.stringify(args),ref]).then(r=>r.rows[0].result);
 await actor(delegate);await assert.rejects(call('company-profile',{p_company:company}),/DELEGATED_CONSOLE_DISABLED/);
 await assert.rejects(db.query('select public.vrixora_owner_set_delegated_console_v1($1,true)',[project]),/DELEGATED_OWNER_REQUIRED/);
 await assert.rejects(grant('company-profile'),/DELEGATED_OWNER_REQUIRED/);
 await actor(owner);await assert.rejects(grant('company-profile'),/DELEGATED_ACTION_NOT_RELEASED/);
 await assert.rejects(db.query('select public.vrixora_owner_set_delegated_console_v1($1,true)',[project]),/DELEGATED_NO_ACTIONS_RELEASED/);
 await db.exec('reset role');
 await db.exec(await fs.readFile(new URL('../docs/security/vrixora-delegated-release-profile-read-v1-candidate.sql',import.meta.url),'utf8'));
 await actor(owner);assert.deepEqual((await db.query('select public.vrixora_owner_delegated_console_status_v1($1) as r',[project])).rows[0].r.released_actions,['company-profile']);
 await assert.rejects(grant('company-rename'),/DELEGATED_ACTION_NOT_RELEASED/);
 await grant('company-profile');
 // Further releases in this synthetic fixture only. Production first-release
 // candidate contains one read scope, not these additional test actions.
 await db.exec('reset role');await db.exec("insert into app_private.vrixora_delegated_release_actions_v1(action,release_reference) values ('company-rename','fixture only'),('driver-summary','fixture only'),('driver-wallet','fixture only'),('company-contact','fixture only')");
 await actor(owner);await grant('company-rename');await grant('driver-summary');
 assert.equal((await db.query('select public.vrixora_owner_delegated_console_status_v1($1) as r',[project])).rows[0].r.enabled,false);
 await db.query('select public.vrixora_owner_set_delegated_console_v1($1,true)',[project]);
 await assert.rejects(grant('members.manage'),/DELEGATED_ACTION_UNKNOWN/);
 await assert.rejects(grant('company-profile',true,owner),/DELEGATED_OWNER_REQUIRED/);
 await assert.rejects(db.query('select public.vrixora_owner_set_delegated_action_v1($1,$2,$3,true,now()+interval \'31 days\')',[project,delegate,'company-contact']),/DELEGATED_IDENTITY_OR_LEASE_INVALID/);
 await actor(delegate);
 assert.equal((await db.query('select public.vrixora_delegated_console_status_v1($1) as r',[project])).rows[0].r.actions.includes('company-rename'),true);
 await assert.rejects(db.query('select public.vrixora_owner_delegated_console_status_v1($1)',[project]),/DELEGATED_OWNER_REQUIRED/);
 assert.equal((await call('company-profile',{p_company:company})).name,'Empresa');
 await assert.rejects(call('company-profile',{p_company:company}),/duplicate key/);
 await assert.rejects(db.query('select public.admin_tuktuk_company_profile_v2($1,$2)',[project,company]),/DENIED/);
 await assert.rejects(db.query('select public.fixture_invite($1)',[project]),/DENIED/);
 await assert.rejects(db.query('select app_private.vrixora_delegated_operator_scope_matches_v1($1,array[\'company-profile\'])',[project]),/permission denied/);
 await assert.rejects(db.query('select * from app_private.vrixora_delegated_operator_scope_v1'),/permission denied/);
 await assert.rejects(call('company-profile',{p_company:company,p_project:project},other),/DELEGATED_ARGUMENTS_INVALID/);
 await assert.rejects(call('company-profile',{p_company:other},other),/DELEGATED_TARGET_INVALID/);
 await assert.rejects(call('company-contact',{p_company:company},other),/DELEGATED_ACTION_DENIED/);
 await assert.rejects(call('company-profile',{p_company:company},other,other),/DELEGATED_CONSOLE_DISABLED/);
 const rename={p_company:company,p_expected:1,p_name:'Nuevo'};
 await assert.rejects(call('company-rename',rename,other,project,null),/DELEGATED_AUTHORIZATION_REFERENCE_REQUIRED/);
 assert.equal((await call('company-rename',rename,other)).version,2);
 await assert.rejects(call('company-rename',rename,'00000000-0000-4000-8000-000000000031'),/STALE/);
 const d=await call('driver-summary',{target_driver_user_id:outsider},'00000000-0000-4000-8000-000000000032');
 assert.equal(d.account.display_name,'Driver');assert.equal(d.jobs_summary.services,2);assert.equal(d.jobs_summary.completed,1);assert.ok(!JSON.stringify(d).includes('secret'));
 await assert.rejects(call('driver-wallet',{target_driver_user_id:outsider},'00000000-0000-4000-8000-000000000033'),/DELEGATED_ACTION_DENIED/);
 await assert.rejects(db.query('select public.admin_get_marketplace_driver_360($1,$2)',[project,outsider]),/DENIED/);
 await actor(owner);await grant('driver-wallet');await grant('company-rename',false);
 await actor(delegate);
 const w=await call('driver-wallet',{target_driver_user_id:outsider},'00000000-0000-4000-8000-000000000033');assert.deepEqual(w,{wallet:{real_balance:5}});
 await assert.rejects(call('company-rename',{...rename,p_expected:2},'00000000-0000-4000-8000-000000000034'),/DELEGATED_ACTION_DENIED/);
 await db.exec('reset role');
 assert.equal((await db.query('select count(*)::int as n from app_private.vrixora_delegated_operator_scope_v1')).rows[0].n,0);
 assert.equal((await db.query('select count(*)::int as n from public.project_members')).rows[0].n,1);
 assert.equal((await db.query('select actor from app_private.fixture_business_audit')).rows[0].actor,delegate);
 assert.equal((await db.query("select authorization_reference from app_private.vrixora_delegated_operator_audit_v1 where action='company-rename' and event='execute'")).rows[0].authorization_reference,'Orden fixture 123');
 assert.equal((await db.query("select count(*)::int as n from app_private.vrixora_delegated_operator_audit_v1 where event='execute'")).rows[0].n,4);
 await actor(owner);assert.equal((await db.query('select public.admin_tuktuk_company_profile_v2($1,$2) as r',[project,company])).rows[0].r.name,'Nuevo');
 await db.exec('reset role');await db.query('update app_private.vrixora_delegated_operator_grants_v1 set expires_at=now()-interval \'1 sec\' where actor_id=$1 and action=\'company-profile\'',[delegate]);
 await actor(delegate);await assert.rejects(call('company-profile',{p_company:company},'00000000-0000-4000-8000-000000000035'),/DELEGATED_ACTION_DENIED/);
 if(db.newSession){
  // Real PostgreSQL cross-session test: an authorized request takes a SHARE
  // lock through its transaction. Disable is ordered after it, not racing.
  const ownerSession=await db.newSession(), observer=await db.newSession();
  await ownerSession.query('set role authenticated');
  await ownerSession.query("select set_config('test.actor',$1,false)",[owner]);
  const pid=(await ownerSession.query('select pg_backend_pid() pid')).rows[0].pid;
  await actor(delegate);await db.exec('begin');
  await call('driver-wallet',{target_driver_user_id:outsider},'00000000-0000-4000-8000-000000000037');
  const disable=ownerSession.query('select public.vrixora_owner_set_delegated_console_v1($1,false)',[project]);
  let blocked=false;
  for(let i=0;i<60;i++){
   blocked=(await observer.query("select wait_event_type='Lock' as blocked from pg_stat_activity where pid=$1",[pid])).rows[0]?.blocked===true;
   if(blocked)break;await new Promise(r=>setTimeout(r,50));
  }
  await db.exec('commit');await disable;assert.equal(blocked,true,'owner disable waits for already authorized transaction');
  await assert.rejects(call('driver-wallet',{target_driver_user_id:outsider},'00000000-0000-4000-8000-000000000038'),/DELEGATED_CONSOLE_DISABLED/);
  await ownerSession.query('select public.vrixora_owner_set_delegated_console_v1($1,true)',[project]);
 }
 await actor(owner);await db.query('select public.vrixora_owner_set_delegated_console_v1($1,false)',[project]);
 await actor(delegate);await assert.rejects(call('driver-wallet',{target_driver_user_id:outsider},'00000000-0000-4000-8000-000000000036'),/DELEGATED_CONSOLE_DISABLED/);
 }finally{await db.close();}
});
