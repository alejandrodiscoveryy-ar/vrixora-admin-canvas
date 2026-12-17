import {PGlite} from '@electric-sql/pglite';
import {readFileSync} from 'node:fs';
import assert from 'node:assert/strict';

const baseline = readFileSync(new URL('../migrations/20261115153944_marketplace_cancellation_policy_v1.sql', import.meta.url), 'utf8');
const rpc = baseline.slice(baseline.indexOf('create or replace function app_private.marketplace_recover_cancelled_job('), baseline.indexOf('-- Deny the cancelling driver'));
const guard = readFileSync(new URL('../../docs/security/marketplace-scheduled-recovery-guard-candidate.sql',import.meta.url),'utf8');
const db = new PGlite();
const id = value => '00000000-0000-0000-0000-' + String(value).padStart(12,'0');
const p=id(1), c=id(2), other=id(3), driver=id(4);
function table(name, required, extra='') {
  const columns = new Map(Object.entries(required));
  const match = rpc.match(new RegExp('insert into ' + name.replace('.','\\.') + '\\(([^)]+)\\)'));
  for (const col of match?.[1]?.split(',') ?? []) if (!columns.has(col)) columns.set(col,'text');
  return `create table ${name}(${Array.from(columns).map(([k,v])=>k+' '+v).join(',')}${extra});`;
}

try {
  await db.exec(`
    create role anon; create role authenticated; create role service_role;
    create schema app_private;
    create table projects(id uuid primary key, slug text);
    create table app_private.marketplace_cancellation_settings(project_id uuid,recovery_enabled boolean);
    create table job_assignments(project_id uuid,job_id uuid,cancelled_at timestamptz,completed_at timestamptz);
    create table commission_reservations(project_id uuid,job_id uuid,status text);
    create table project_marketplace_financial_settings(project_id uuid,commission_rate numeric);
    ${table('public.jobs',{id:'uuid primary key default gen_random_uuid()',project_id:'uuid',service_request_id:'uuid',assigned_driver_user_id:'uuid',is_test:'boolean default false',test_deleted_at:'timestamp',expires_at:'timestamptz',published_at:'timestamptz',state_version:'int default 0',commission_rate_snapshot:'numeric'})}
    ${table('public.service_requests',{id:'uuid primary key default gen_random_uuid()',project_id:'uuid',customer_id:'uuid',scheduled_for:'timestamptz'})}
    ${table('public.job_events',{project_id:'uuid',job_id:'uuid',created_at:'timestamptz default now()',reason:'text',actor_user_id:'uuid',customer_id:'uuid',operation_idempotency_key:'uuid',metadata:'jsonb'})}
    ${table('public.marketplace_admin_care_jobs',{project_id:'uuid',customer_id:'uuid',job_id:'uuid',actor_user_id:'uuid',idempotency_key:'uuid'})}
    ${table('app_private.marketplace_cancellation_retries',{project_id:'uuid',previous_job_id:'uuid',replacement_job_id:'uuid',excluded_driver_user_id:'uuid'})}
    ${table('app_private.marketplace_driver_promo_attribution',{project_id:'uuid',job_id:'uuid',service_request_id:'uuid',driver_user_id:'uuid',released_at:'timestamptz'})}
    create function app_private.resolve_marketplace_customer_session(uuid,text) returns uuid language sql as $$select $1$$;
    create function app_private.require_project_permission(uuid,text) returns uuid language sql as $$select '${id(5)}'::uuid$$;
    insert into projects values ('${p}','tuktuk-control');
    insert into project_marketplace_financial_settings values ('${p}',.15);
    ${rpc}
  `);
  await assert.rejects(() => db.exec(guard), /SCHEDULED_RECOVERY_GUARD_MISSING_LINK_TABLE/);
  await db.exec('rollback');
  await db.exec('create table app_private.marketplace_scheduled_commercial_links(project_id uuid,job_id uuid,unique(project_id,job_id))');
  await db.exec(guard);
  await db.exec(guard); // migration body is idempotent
  for (const n of [11,12,13]) {
    await db.exec(`
      insert into service_requests(id,project_id,customer_id,scheduled_for,origin_text) values ('${id(n)}','${p}','${c}',now()+interval '30 minutes','Origen sintético');
      insert into jobs(id,project_id,service_request_id,status,assigned_driver_user_id) values ('${id(n)}','${p}','${id(n)}','cancelled_by_driver','${driver}');
      insert into job_assignments values ('${p}','${id(n)}',now(),null);
      insert into job_events(project_id,job_id,action,reason) values ('${p}','${id(n)}','cancel_by_driver','avería');
    `);
  }
  await db.exec(`
    insert into app_private.marketplace_scheduled_commercial_links values ('${p}','${id(11)}'),('${p}','${id(12)}');
    insert into app_private.marketplace_cancellation_retries values ('${p}','${id(12)}','${id(14)}','${driver}');
  `);
  const admin=n=>db.query(`select public.admin_recover_marketplace_customer_job('${p}','${id(n)}') as value`);
  const customer=(n,cid=c)=>db.query(`select public.recover_marketplace_customer_job('${cid}','fixture','${id(n)}') as value`);
  await assert.rejects(() => admin(11), /MARKETPLACE_RECOVERY_NOT_AVAILABLE/);
  await assert.rejects(() => customer(11), /MARKETPLACE_RECOVERY_NOT_AVAILABLE/);
  await assert.rejects(() => admin(12), /MARKETPLACE_RECOVERY_NOT_AVAILABLE/); // even if ordinary retry record already existed
  await assert.rejects(() => customer(11,other), /ACCESS_DENIED/); // ownership evaluated before guard
  assert.deepEqual((await db.query("select count(*)::integer as n from jobs where status='published'")).rows,[{n:0}]);
  const replacement = (await admin(13)).rows[0].value;
  assert.equal(replacement.repeated,false);
  assert.deepEqual((await customer(13)).rows[0].value,{job_id:replacement.job_id,repeated:true});
  assert.deepEqual((await db.query('select status from jobs where id=$1',[replacement.job_id])).rows,[{status:'published'}]);
  assert.deepEqual((await db.query("select count(*)::integer as n from job_events where action='publish_replacement'")).rows,[{n:1}]);
  console.log('Scheduled recovery guard: 10 disposable PostgreSQL boundary checks passed');
} finally {
  await db.close();
}
