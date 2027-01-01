import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import {PGlite} from './delegated-db-fixture.mjs';
const read=path=>fs.readFile(new URL('../'+path,import.meta.url),'utf8');
const id=n=>'00000000-0000-0000-0000-'+String(n).padStart(12,'0');
const project=id(1),owner=id(3),delegate=id(99);
test('scoped native reporting returns verified aggregates and omits raw private/security diagnostics',async()=>{
 const db=new PGlite();try{
 const fixture=await read('supabase/verification/admin_operational_pulse_fixture.sql');
 const havana=await read('supabase/migrations/20261104003627_tuktuk_havana_official_time_v3.sql');
 const helper=havana.match(/create or replace function app_private\.marketplace_havana_official_time\([\s\S]*?\$fn\$;/)?.[0];assert.ok(helper);
 const [pre,post]=fixture.split('-- @HAVANA_HELPER@');await db.exec(pre);await db.exec(helper);await db.exec(post.split('-- @MIGRATION@')[0]);
 await db.exec(`
 create role service_role;create schema auth;
 create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('fixture.actor',true),'')::uuid$$;
 create table auth.users(id uuid primary key,email_confirmed_at timestamptz,deleted_at timestamptz,is_anonymous boolean,banned_until timestamptz);
 insert into auth.users values('${owner}',now(),null,false,null),('${delegate}',now(),null,false,null);
 create table public.projects(id uuid primary key,slug text,owner_id uuid);
 insert into public.projects values('${project}','tuktuk-control','${owner}');
 create table public.project_members(project_id uuid,user_id uuid,role text);
 insert into public.project_members values('${project}','${owner}','owner');
 create table public.tuktuk_company_accounts(id uuid primary key,project_id uuid,active boolean,name text);
 insert into public.tuktuk_company_accounts values('${id(70)}','${project}',true,'Empresa fixture'),('${id(71)}','${project}',true,'Otra empresa fixture');
 create table app_private.tuktuk_company_intakes_v3(id uuid primary key,project_id uuid,company_id uuid,created_at timestamptz default now());
 insert into app_private.tuktuk_company_intakes_v3(id,project_id,company_id) values('${id(72)}','${project}','${id(70)}'),('${id(73)}','${project}','${id(71)}');
 create table app_private.tuktuk_company_intake_parcels_v3(intake_id uuid,parcel_key text,recipient_name text,phone text,alternate_phone text,address text,reference text,weight_g integer,length_mm integer,width_mm integer,height_mm integer,window_from text,window_until text);
 insert into app_private.tuktuk_company_intake_parcels_v3(intake_id,parcel_key,recipient_name,address) values('${id(72)}','p1','Recipient fixture','Address fixture'),('${id(73)}','p2','Other recipient','Other address');
 create table app_private.tuktuk_company_intake_loads_v3(intake_id uuid,parcel_key text,weight_g integer);
 create table app_private.tuktuk_company_intake_reviews_v3(intake_id uuid);
 create function app_private.tuktuk_company_tracking_merge_manual_v1(uuid,uuid,date) returns jsonb language sql as $$select '{}'::jsonb$$;
 create function app_private.tuktuk_company_tracking_with_own_v2(pid uuid,cid uuid,d date,p boolean,data jsonb) returns jsonb language sql as $$select jsonb_build_object('own_fleet_enabled',false,'truncated',false,'routes',jsonb_build_array(jsonb_build_object('id','${id(74)}','company_id',cid,'company_name','Empresa fixture','mode','contracted','driver_name','Conductor fixture','route_ordinal',1,'state','in_service','geometry',jsonb_build_array(jsonb_build_object('lat',23.1,'lon',-82.3)),'stops',jsonb_build_array(jsonb_build_object('status','delivered','lat',23.1,'lon',-82.3)),'gps',jsonb_build_object('lat',23.1,'lon',-82.3),'distance_m',4000,'duration_s',1000)))$$;
 create function app_private.tuktuk_company_tracking_position_core_v1(pid uuid,cid uuid,eid uuid,d date) returns jsonb language sql as $$select case when cid='${id(70)}'::uuid and eid='${id(74)}'::uuid then jsonb_build_object('execution_id',eid,'company_id',cid,'gps',jsonb_build_object('lat',23.1,'lon',-82.3,'accuracy_m',10,'captured_at',now(),'secret','never expose')) end$$;
 create function app_private.tuktuk_company_manual_tracking_position_v1(uuid,uuid,uuid,date) returns jsonb language sql as $$select null::jsonb$$;
 create function app_private.tuktuk_own_fleet_tracking_position_v2(uuid,uuid,uuid,date,boolean) returns jsonb language sql as $$select null::jsonb$$;
 create table public.profiles(id uuid primary key,email text,display_name text);
 insert into public.profiles values('${owner}','private@example.test','Owner fixture');
 create table public.audit_events(id bigint primary key,project_id uuid,actor_id uuid,action text,entity_type text,entity_id text,metadata jsonb,ip_address text,user_agent text,created_at timestamptz);
 insert into public.audit_events values(1,'${project}','${owner}','insert','payments','payment-fixture','{"secret":"never expose"}','192.0.2.1','private-agent',now()-interval '1 minute');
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
 create table app_private.system_health_samples_v2(sampled_at timestamptz,snapshot jsonb);
 create table app_private.system_health_incidents_v2(opened_at timestamptz,resolved_at timestamptz,acknowledged_by uuid,code text,severity text,last_seen_at timestamptz,detail text);
 create table app_private.system_health_provider_v3(requested_at timestamptz,completed_at timestamptz,metrics jsonb);
 create table app_private.system_health_operations_v4(sampled_at timestamptz,metrics jsonb);
 create table app_private.system_health_logs_v5(window_end timestamptz,sampled_at timestamptz,status integer,metrics jsonb);
 insert into app_private.system_health_samples_v2 values(now(),'{"database_bytes":100,"blocked_queries":0,"secret":"never expose","essential_cron":[{"name":"fixture","enabled":true,"secret":"never expose"}]}');
 insert into app_private.system_health_provider_v3 values(now(),now(),'{"cpu_pct":4.2,"ram_pct":35.2,"secret":"never expose"}');
 insert into app_private.system_health_operations_v4 values(now(),'{"published_jobs":1,"secret":"never expose"}');
 insert into app_private.system_health_logs_v5 values(now()-interval '15 minutes',now(),200,'{"http5xx":0,"secret":"never expose"}');
 insert into app_private.system_health_incidents_v2 values(now()-interval '1 hour',null,null,'test','warning',now(),'secret detail');
 grant usage on schema auth,app_private to authenticated;
 `);
 await db.exec(await read('supabase/verification/delegated_reporting_native_metadata_fixture.sql'));
 await db.exec(await read('docs/security/vrixora-delegated-operator-v1-candidate.sql'));
 await db.exec(await read('docs/security/vrixora-delegated-reporting-v1-candidate.sql'));
 const scopes=['reporting-operational-pulse','reporting-system-health','reporting-business-audit','company-intake-list','company-intake-details','company-tracking-summary','company-tracking-position'];
 assert.equal((await db.query('select count(*)::int n from app_private.vrixora_delegated_release_actions_v1')).rows[0].n,0);
 await db.query("insert into app_private.vrixora_delegated_release_actions_v1(action,release_reference) select unnest($1::text[]),'fixture only'",[scopes]);
 const auth=async(v)=>{await db.exec('reset role;set role authenticated');await db.query("select set_config('fixture.actor',$1,false)",[v]);};
 await auth(owner);for(const a of scopes)await db.query("select public.vrixora_owner_set_delegated_action_v1($1,$2,$3,true,now()+interval '1 day')",[project,delegate,a]);await db.query('select public.vrixora_owner_set_delegated_console_v1($1,true)',[project]);await auth(delegate);
 const call=(action,args)=>db.query('select public.vrixora_delegated_reporting_call_v1($1,$2,gen_random_uuid(),$3::jsonb) as r',[project,action,JSON.stringify(args)]).then(r=>r.rows[0].r);
 const pulse=await call('reporting-operational-pulse',{});assert.ok(pulse.periods.today);assert.equal(pulse.topups.pending_amount,50);assert.ok(pulse.commissions);
 const health=await call('reporting-system-health',{});assert.equal(health.provider.cpu_pct,4.2);assert.equal(health.snapshot.database_bytes,100);assert.equal(health.logs.metrics.http5xx,0);assert.ok(!JSON.stringify(health).includes('secret'));assert.equal(health.essential_cron[0].name,'fixture');
 const now=new Date();const audit=await call('reporting-business-audit',{target_from:new Date(now-86400000).toISOString(),target_to:now.toISOString(),target_limit:20});assert.equal(audit.length,1);assert.equal(audit[0].actor_name,'Owner fixture');assert.ok(!JSON.stringify(audit).includes('private@example.test')&&!JSON.stringify(audit).includes('192.0.2.1')&&!JSON.stringify(audit).includes('secret'));
 await assert.rejects(call('reporting-business-audit',{target_from:new Date(now-30*86400000).toISOString(),target_to:now.toISOString(),target_limit:20}),/PERIOD_INVALID/);
 const list=await call('company-intake-list',{target_company_id:id(70),target_limit:20});assert.equal(list.intakes.length,1);assert.equal(list.intakes[0].intake_id,id(72));
 const details=await call('company-intake-details',{target_company_id:id(70),target_intake_id:id(72)});assert.equal(details[0].recipient_name,'Recipient fixture');
 await assert.rejects(call('company-intake-details',{target_company_id:id(70),target_intake_id:id(73)}),/INTAKE_NOT_FOUND/);
 await db.exec('reset role');const day=(await db.query("select (now() at time zone 'America/Havana')::date::text service_day")).rows[0].service_day;await auth(delegate);
 const routes=await call('company-tracking-summary',{target_company_id:id(70),target_day:day});assert.equal(routes.routes[0].delivered,1);assert.ok(!Object.hasOwn(routes.routes[0],'geometry')&&!Object.hasOwn(routes.routes[0],'gps'));
 const position=await call('company-tracking-position',{target_company_id:id(70),target_day:day,target_execution_id:id(74)});assert.equal(position.gps.lat,23.1);assert.ok(!Object.hasOwn(position.gps,'secret'));
 assert.equal(await call('company-tracking-position',{target_company_id:id(71),target_day:day,target_execution_id:id(74)}),null);
 await assert.rejects(db.query('select app_private.require_project_permission($1,$2)',[project,'settings.manage']),/DENIED/);
 await db.exec('reset role');assert.equal((await db.query('select count(*)::int n from app_private.vrixora_delegated_operator_scope_v1')).rows[0].n,0);
 }finally{await db.close();}
});
