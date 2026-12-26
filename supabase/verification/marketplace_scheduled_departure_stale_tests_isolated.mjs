import { PGlite } from '@electric-sql/pglite';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const db = new PGlite();
const src = readFileSync('docs/security/marketplace-scheduled-finance-core-candidate.sql', 'utf8');
const start = src.indexOf('create function app_private.claim_scheduled_marketplace_vehicle_on_departure()');
const trigger = src.indexOf('execute function app_private.claim_scheduled_marketplace_vehicle_on_departure();', start);
assert.ok(start >= 0 && trigger > start, 'production-equivalent pre-fix trigger exists in candidate fixture');
const end = src.indexOf(';', trigger) + 1;
const q = (sql, args = []) => db.query(sql, args);
const u = (n) => '00000000-0000-0000-0000-' + String(n).padStart(12, '0');
const [project, driver, target, request, deletedTrial, separateJob, broad] = [1, 2, 3, 4, 5, 6, 7].map(u);

const depart = (job = target) => q("update public.jobs set status='en_route' where id=$1 returning status", [job]);
const reset = () => q("update public.jobs set status='accepted' where id=$1", [target]);
const vehicle = async () => (await q('select is_available,accepting_jobs from public.driver_vehicle_assignments')).rows[0];
const disable = () => q('update public.driver_vehicle_assignments set is_available=false,accepting_jobs=false');
const conflicts = (status, isTest, deleted, assignedVehicle='v') => q(
  `insert into public.jobs(id,project_id,status,assigned_driver_user_id,assigned_vehicle_id,is_test,test_deleted_at)
   values($1,$2,$3,$4,$5,$6,case when $7::boolean then clock_timestamp() else null end)
   on conflict (id) do update set status=excluded.status,assigned_vehicle_id=excluded.assigned_vehicle_id,
     is_test=excluded.is_test,test_deleted_at=excluded.test_deleted_at`,
  [separateJob,project,status,driver,assignedVehicle,isTest,deleted],
);
try {
  await db.exec(`
    create role anon; create role authenticated; create role service_role;
    create schema app_private;
    create table public.jobs(
      id uuid primary key, project_id uuid, service_request_id uuid, status text,
      assigned_driver_user_id uuid, assigned_vehicle_id text,
      is_test boolean not null default false, test_deleted_at timestamptz
    );
    create table public.service_requests(project_id uuid,id uuid,scheduled_for timestamptz);
    create table app_private.marketplace_scheduled_commercial_links(
      project_id uuid,job_id uuid,driver_id uuid,vehicle_id text
    );
    create table public.driver_vehicle_assignments(
      project_id uuid,driver_user_id uuid,vehicle_id text,is_active boolean,
      is_available boolean,accepting_jobs boolean
    );
    create table public.driver_profiles(
      project_id uuid,user_id uuid,status text,activated_at timestamptz,suspended_at timestamptz
    );
    create table public.vehicles(
      project_id uuid,id text,owner_user_id uuid,marketplace_status text,deleted_at timestamptz
    );
    create table app_private.synthetic_onboarding(user_id uuid,vehicle_id text,complete boolean);
    create function app_private.marketplace_onboarding_requirements_complete(uuid,text)
      returns boolean language sql stable as $body$
        select exists(select 1 from app_private.synthetic_onboarding
          where user_id=$1 and vehicle_id=$2 and complete)
      $body$;
  `);
  await db.exec(src.slice(start,end));
  await q("insert into public.driver_profiles values($1,$2,'active',clock_timestamp(),null)", [project,driver]);
  await q("insert into public.vehicles values($1,'v',$2,'active',null)", [project,driver]);
  await q("insert into app_private.synthetic_onboarding values($1,'v',true)", [driver]);
  await q("insert into public.driver_vehicle_assignments values($1,$2,'v',true,true,true)", [project,driver]);
  await q("insert into public.service_requests values($1,$2,clock_timestamp()-interval '1 minute')", [project,request]);
  await q("insert into app_private.marketplace_scheduled_commercial_links values($1,$2,$3,'v')", [project,target,driver]);
  await q(`insert into public.jobs values
      ($1,$2,$3,'accepted',$4,'v',false,null),
      ($5,$2,null,'en_route',$4,'v',true,clock_timestamp()),
      ($6,$2,null,'settled',$4,'v',false,null)`, [target,project,request,driver,deletedTrial,broad]);

  await assert.rejects(depart(), /SCHEDULED_DEPARTURE_DRIVER_OCCUPIED/, 'reproduce false blocker from soft-deleted test');
  await disable();
  const patch = readFileSync('supabase/migrations/20261226152200_marketplace_private_scheduled_departure_stale_tests.sql','utf8');
  await db.exec(patch);
  await db.exec(patch);
  assert.deepEqual(await vehicle(), {is_available:false,accepting_jobs:false}, 'install never changes vehicle state');
  assert.equal((await depart()).rows[0].status,'en_route','resting reserved driver departs, despite deleted test history');
  assert.deepEqual(await vehicle(), {is_available:false,accepting_jobs:false}, 'private departure does not enable radar');
  assert.deepEqual((await q('select status,is_test,test_deleted_at is not null as deleted from public.jobs where id=$1',[deletedTrial])).rows[0], {
    status:'en_route',is_test:true,deleted:true,
  }, 'does not touch old test record');
  await reset();
  for (const status of ['accepted','en_route','pickup','in_progress','completed','incident']) {
    await conflicts(status,false,false,'other-vehicle');
    await assert.rejects(depart(), /SCHEDULED_DEPARTURE_DRIVER_OCCUPIED/, 'real active work or unresolved incident blocks ' + status);
  }
  await conflicts('en_route', false, true);
  await assert.rejects(depart(), /SCHEDULED_DEPARTURE_DRIVER_OCCUPIED/, 'a wrongly soft-deleted REAL row still blocks');
  await conflicts('en_route', true, false);
  await assert.rejects(depart(), /SCHEDULED_DEPARTURE_DRIVER_OCCUPIED/, 'live test is not silently ignored');
  await conflicts('accepted', false, false);
  await q("insert into app_private.marketplace_scheduled_commercial_links values($1,$2,$3,'v')", [project,separateJob,driver]);
  assert.equal((await depart()).rows[0].status,'en_route','unstarted other private reservation does not claim availability');
  await reset();
  await q('delete from app_private.marketplace_scheduled_commercial_links where job_id=$1',[separateJob]);
  await conflicts('settled', false, false);

  await q("update public.service_requests set scheduled_for=clock_timestamp()+interval '1 hour'");
  await assert.rejects(depart(), /SCHEDULED_DEPARTURE_NOT_DUE/);
  await q("update public.service_requests set scheduled_for=clock_timestamp()-interval '1 minute'");
  await q("update public.driver_vehicle_assignments set is_active=false");
  await assert.rejects(depart(), /SCHEDULED_DEPARTURE_DRIVER_OCCUPIED/);
  await q("update public.driver_vehicle_assignments set is_active=true");
  await q("update public.driver_profiles set suspended_at=clock_timestamp()");
  await assert.rejects(depart(), /SCHEDULED_DEPARTURE_DRIVER_OCCUPIED/);
  await q("update public.driver_profiles set suspended_at=null");
  await q("update public.vehicles set owner_user_id=$1",[u(99)]);
  await assert.rejects(depart(), /SCHEDULED_DEPARTURE_DRIVER_OCCUPIED/);
  await q("update public.vehicles set owner_user_id=$1",[driver]);
  await q("update app_private.synthetic_onboarding set complete=false");
  await assert.rejects(depart(), /SCHEDULED_DEPARTURE_DRIVER_OCCUPIED/);
  await q("update app_private.synthetic_onboarding set complete=true");
  await q("update public.driver_vehicle_assignments set accepting_jobs=true");
  await assert.rejects(depart(), /SCHEDULED_DEPARTURE_DRIVER_OCCUPIED/, 'accepting_jobs does not bypass unavailable claim');
  await q("update public.driver_vehicle_assignments set is_available=true");
  assert.equal((await depart()).rows[0].status,'en_route','normal working driver still proceeds when available');
  assert.deepEqual(await vehicle(), {is_available:false,accepting_jobs:true}, 'normal claim still marks busy');
  await q("update public.jobs set status='accepted' where id=$1",[broad]);
  assert.equal((await depart(broad)).rows[0].status,'en_route','no touch to the ordinary trigger path without the private link');
  console.log('private scheduled departure: deleted test, resting, ownership, due time, conflicts, privacy boundary and unchanged radar verified');
} finally {
  await db.close();
}
