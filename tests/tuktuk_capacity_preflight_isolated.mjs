import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const {PGlite}=await import(process.env.LABEL_PGLITE_MODULE);
const db=new PGlite();
const p='dfb41cea-a812-46f2-b511-7a60bd3d78af'; const other='aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
const actor='bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb'; const deny='cccccccc-cccc-cccc-cccc-cccccccccccc';
try{
await db.exec(`create role anon; create role authenticated; create role service_role; create schema auth; create schema app_private; create schema cron;
create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
create function app_private.require_project_permission(uuid,text) returns uuid language plpgsql stable as $$begin if auth.uid() is distinct from '${actor}'::uuid then raise exception 'denied' using errcode='42501';end if; return auth.uid();end$$;
create function app_private.require_open_scheduled_admin_actor(uuid) returns uuid language sql stable as $$select app_private.require_project_permission($1,'marketplace.manage')$$;
create table app_private.marketplace_scheduled_assignments(id uuid,project_id uuid,status text,pickup_at timestamptz);
create table app_private.marketplace_scheduled_commercial_links(assignment_id uuid,project_id uuid,job_id uuid);
create table public.jobs(id uuid,project_id uuid,status text,is_test boolean,test_deleted_at timestamptz);
create table app_private.marketplace_open_scheduled_offers(id uuid,project_id uuid,status text,pickup_at timestamptz,claim_deadline timestamptz,assignment_id uuid,job_id uuid);
create table cron.job(jobid bigint,jobname text,active boolean);create table cron.job_run_details(runid bigint,jobid bigint,status text,end_time timestamptz);
insert into cron.job values(1,'marketplace-dispatch-waves',true),(2,'tuktuk-job-reminders-v1',true),(3,'marketplace-impulsa-reconcile-v1',true),(4,'tuktuk-push-dispatch',true),(5,'tuktuk-expire-inactive-shifts-v2',true);
insert into cron.job_run_details select jobid,jobid,'succeeded',now()-interval '1 second' from cron.job;
grant usage on schema app_private to authenticated;`);
await db.exec(readFileSync(new URL('../supabase/migrations/20261229032000_tuktuk_capacity_preflight_v2.sql',import.meta.url),'utf8'));
const fn='public.admin_get_tuktuk_capacity_preflight_v2';
const run=async(project=p)=> (await db.query(`select ${fn}($1::uuid) as x`,[project])).rows[0].x;
const set=async(a)=>db.query("select set_config('request.jwt.claim.sub',$1,false)",[a]);
await assert.rejects(run(),/CAPACITY_PREFLIGHT_NOT_AUTHORIZED/);await set(deny);await assert.rejects(run(),/denied/);await set(actor);await assert.rejects(run(other),/CAPACITY_PREFLIGHT_NOT_AUTHORIZED/);
for(const role of ['anon','service_role']) for(const proc of [`${fn}(uuid)`,'app_private.tuktuk_capacity_preflight_v2(uuid)']){
assert.equal((await db.query('select has_function_privilege($1,$2,$3) as x',[role,proc,'EXECUTE'])).rows[0].x,false);}
await db.exec('set role authenticated');assert.deepEqual(Object.keys(await run()).sort(),['checked_at','cron_clear','open_clear','private_clear']);await db.exec('reset role');
const a='10000000-0000-0000-0000-000000000001',j='20000000-0000-0000-0000-000000000001',o='30000000-0000-0000-0000-000000000001';
const assertClear=async(priv=true,open=true,cron=true)=>{const x=await run();assert.equal(x.private_clear,priv);assert.equal(x.open_clear,open);assert.equal(x.cron_clear,cron)};
await assertClear();
await db.exec(`insert into app_private.marketplace_scheduled_assignments values('${a}','${p}','accepted',now()-interval '3 days');`);await assertClear(false);
await db.exec(`insert into app_private.marketplace_scheduled_commercial_links values('${a}','${p}','${j}'); insert into public.jobs values('${j}','${other}','settled',false,null);`);await assertClear(false);
await db.exec(`update public.jobs set project_id='${p}',status='in_progress'`);await assertClear(false);
await db.exec(`update public.jobs set status='settled'`);await assertClear();
await db.exec(`update public.jobs set is_test=true`);await assertClear(false);await db.exec(`update public.jobs set is_test=false`);
await db.exec(`insert into app_private.marketplace_scheduled_commercial_links values('${a}','${p}','${j}')`);await assertClear(false);await db.exec(`delete from app_private.marketplace_scheduled_commercial_links;insert into app_private.marketplace_scheduled_commercial_links values('${a}','${p}','${j}')`);
await db.exec(`insert into app_private.marketplace_open_scheduled_offers select '${o}','${p}','claimed',pickup_at,now()-interval '3 days',id,'${j}' from app_private.marketplace_scheduled_assignments`);await assertClear();
await db.exec(`update app_private.marketplace_open_scheduled_offers set job_id=null`);await assertClear(true,false);
await db.exec(`update app_private.marketplace_open_scheduled_offers set status='claiming'`);await assertClear(true,false);
await db.exec(`update app_private.marketplace_open_scheduled_offers set status='cancelled';update app_private.marketplace_scheduled_assignments set pickup_at=now()+interval '20 min'`);await assertClear(false);
await db.exec(`update app_private.marketplace_scheduled_assignments set status='pending',pickup_at=now()-interval '1 day'`);await assertClear();
await db.exec(`update app_private.marketplace_open_scheduled_offers set status='unknown'`);await assertClear(true,false);await db.exec(`update app_private.marketplace_open_scheduled_offers set status='cancelled'`);
await db.exec(`update cron.job_run_details set end_time=now()-interval '4 minutes' where jobid=1`);await assertClear(true,true,false);
await db.exec(`update cron.job_run_details set end_time=now()-interval '1 second' where jobid=1;insert into cron.job_run_details values(6,1,'failed',now())`);await assertClear(true,true,false);
await db.exec(`delete from cron.job_run_details where status='failed';update cron.job set active=false where jobid=3`);await assertClear(true,true,false);
console.log('Actual isolated preflight SQL: denied unauthorized, keeps unknown/active/mismatch blocking, passes terminal linked and expired; live cron checks.');
}finally{await db.close()}
