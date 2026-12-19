import {PGlite} from '@electric-sql/pglite';
import {readFileSync} from 'node:fs';
import {strict as assert} from 'node:assert';
const d=new PGlite(), fd='.';
const ids=Array.from({length:10},(_,i)=>'00000000-0000-0000-0000-'+String(i+1).padStart(12,'0'));
const [p,driver,other,admin,c,a,proof,ik,realj,req]=ids;
const q=(sql,args=[])=>d.query(sql,args);
const call=(key=ik)=>q('select public.driver_confirm_marketplace_scheduled_commercial($1,\'veh\',$2) result',[a,key]).then(r=>r.rows[0].result);
const who=x=>q("select set_config('request.jwt.claim.sub',$1,false)",[x]);
try {
 await d.exec(readFileSync(fd+'/supabase/verification/marketplace_scheduled_assignments_isolated.sql','utf8'));
 await d.exec(`alter table public.jobs add column project_id uuid, add column service_request_id uuid,
 add column status text, add column is_test boolean, add column assigned_driver_user_id uuid,
 add column assigned_vehicle_id text, add column final_price numeric, add column currency text,
 add unique(project_id,id);
 create table public.service_requests(id uuid, project_id uuid,customer_id uuid,scheduled_for timestamptz);
 create table public.job_assignments(project_id uuid,job_id uuid,driver_user_id uuid,vehicle_id text,acceptance_idempotency_key uuid);`);
 await d.exec(readFileSync(fd+'/supabase/migrations/20261217183619_marketplace_private_scheduled_assignments.sql','utf8'));
 for (const name of ['route-proof','customer-confirmation','commercial-bridge','real-job-views']) {
   await d.exec(readFileSync('docs/security/marketplace-scheduled-'+name+'-candidate.sql','utf8'));
 }
 await q("insert into public.projects values ($1,'tuktuk-control')",[p]);
 await q("insert into public.profiles values ($1,'driver','private'),($2,'other','private'),($3,'admin','private')",[driver,other,admin]);
 await q("insert into public.customers values ($1,$2,'customer','private')",[p,c]);
 await q("insert into public.driver_profiles values ($1,$2,'active',now(),null)",[p,driver]);
 await q("insert into public.vehicle_categories values ($1,'tricycle',true)",[p]);
 await q("insert into public.vehicles values ($1,'veh','tricycle','active',null)",[p]);
 await q("insert into public.driver_vehicle_assignments values ($1,$2,'veh',true,true,false)",[p,driver]);
 await q("insert into public.vehicle_services values ($1,'veh','passenger',true)",[p]);
 await q("insert into app_private.marketplace_scheduled_assignments(id,project_id,customer_id,driver_id,actor_user_id,idempotency_key,vehicle_code,origin_text,origin_lat,origin_lng,destination_text,destination_lat,destination_lng,pickup_at,duration_minutes,price_cup) values ($1,$2,$3,$4,$5,$1,'tricycle','origin',23.1,-82.3,'destination',23.2,-82.4,now()+interval '20 minutes',30,3500)",[a,p,c,driver,admin]);
 await d.exec('set role authenticated'); await who(other);
 await assert.rejects(call(),/SCHEDULED_ASSIGNMENT_NOT_FOUND/);
 await who(driver); await assert.rejects(call(),/SCHEDULED_COMMERCIAL_DISABLED/);
 await d.exec('reset role');
 await q('insert into app_private.marketplace_scheduled_assignment_policy values ($1,true)',[p]);
 await q('insert into app_private.marketplace_scheduled_commercial_policy values ($1,true)',[p]);
 await d.exec('set role authenticated'); await assert.rejects(call(),/SCHEDULED_COMMERCIAL_DISABLED/);
 await assert.rejects(q('select public.driver_respond_marketplace_scheduled_assignment($1,true)',[a]),
   /SCHEDULED_USE_COMMERCIAL_ACCEPTANCE/);
 await d.exec('reset role');
 // Stub only: proves orchestration/rollback, NOT canonical accounting or production privacy.
 const adapter=(price,bind=true)=>d.exec(`create or replace function app_private.marketplace_scheduled_canonical_accept_v1(x uuid,y text,z uuid,k uuid) returns uuid language plpgsql as $$ begin
 insert into public.service_requests select '${req}',project_id,customer_id,pickup_at from app_private.marketplace_scheduled_assignments where id=x;
 insert into public.jobs select '${realj}',project_id,'${req}','accepted',false,driver_id,y,${price},'CUP' from app_private.marketplace_scheduled_assignments where id=x;
 insert into public.job_assignments select project_id,'${realj}',driver_id,y,k from app_private.marketplace_scheduled_assignments where id=x;
 ${bind ? `insert into app_private.marketplace_scheduled_commercial_links(assignment_id,project_id,job_id,driver_id,vehicle_id,route_proof_id,idempotency_key)
 select id,project_id,'${realj}',driver_id,y,z,k from app_private.marketplace_scheduled_assignments where id=x;` : ''}
 return '${realj}'; end $$;`);
 await adapter(3500);
 await d.exec(`create table public.notification_outbox(
  id bigint generated always as identity primary key,project_id uuid,user_id uuid,kind text,notification_date date,
  dedupe_key text,title text,body text,data jsonb,next_attempt_at timestamptz,delivery_status text default 'pending',
  last_error text,claim_id uuid,claimed_at timestamptz,unique(project_id,user_id,kind,dedupe_key));`);
 for(const n of ['push','pilot']) await d.exec(readFileSync('docs/security/marketplace-scheduled-'+n+'-candidate.sql','utf8'));
 await q("insert into app_private.fixture_permissions values ($1,$2,'marketplace.manage'),($1,$2,'customers.view')",[p,admin]);
 const ready=()=>q("select public.driver_marketplace_scheduled_assignments_ready() ok").then(r=>r.rows[0].ok);
 const adminReady=()=>q("select public.admin_marketplace_scheduled_assignments_ready($1) ok",[p]).then(r=>r.rows[0].ok);
 await d.exec('set role authenticated'); assert.equal(await ready(),false);
 await who(admin); assert.equal(await adminReady(),false);
 await d.exec('reset role');
 await q("insert into app_private.marketplace_scheduled_pilot_accounts values($1,$2,'admin',true),($1,$3,'driver',true)",[p,admin,driver]);
 // Same project permissions and active driver status do not grant pilot access.
 await q("insert into app_private.fixture_permissions values ($1,$2,'marketplace.manage'),($1,$2,'customers.view')",[p,other]);
 await q("insert into public.driver_profiles values ($1,$2,'active',now(),null)",[p,other]);
 await d.exec('set role authenticated'); assert.equal(await adminReady(),true);
 await who(other); assert.equal(await ready(),false); assert.equal(await adminReady(),false);
 await d.exec('reset role');
 await d.exec(readFileSync('supabase/migrations/20261219220000_marketplace_scheduled_active_driver_scope.sql','utf8'));
 await q("insert into public.driver_vehicle_assignments values ($1,$2,'veh',true,true,false)",[p,other]);
 await q("update public.driver_vehicle_assignments set is_active=false where project_id=$1 and driver_user_id=$2",[p,driver]);
 await d.exec('set role authenticated'); await who(driver); assert.equal(await ready(),true);
 await d.exec('reset role');
 await q("update public.driver_vehicle_assignments set is_active=true where project_id=$1 and driver_user_id=$2",[p,driver]);
 await d.exec('set role authenticated'); await who(other); assert.equal(await ready(),false);
 await d.exec('reset role');
 await q('insert into app_private.marketplace_scheduled_driver_scope values ($1,true)',[p]);
 await q("insert into public.projects values ($1,'other-project')",[other]);
 await q('insert into app_private.marketplace_scheduled_assignment_policy values ($1,true)',[other]);
 await q('insert into app_private.marketplace_scheduled_commercial_policy values ($1,true)',[other]);
 await q('insert into app_private.marketplace_scheduled_driver_scope values ($1,true)',[other]);
 await q("insert into public.driver_profiles values ($1,$2,'active',now(),null)",[other,driver]);
 assert.equal((await q('select app_private.marketplace_scheduled_pilot_driver_live($1,$2) allowed',[other,driver])).rows[0].allowed,false);
 await d.exec('set role authenticated'); await who(other);
 assert.equal(await ready(),true);
 assert.equal(await adminReady(),false);
 assert.deepEqual((await q('select public.driver_list_marketplace_scheduled_assignments() items')).rows[0].items,[]);
 await assert.rejects(call(),/SCHEDULED_ASSIGNMENT_NOT_FOUND/);
 await d.exec('reset role');
 await q('insert into app_private.marketplace_scheduled_push_policy values ($1,true)',[p]);
 const pushKind='marketplace_scheduled_assignment_offer';
 for(const [recipient,want] of [[driver,true],[other,false]]){
   const n=(await q(`insert into public.notification_outbox(project_id,user_id,kind,dedupe_key,data,next_attempt_at,delivery_status,claim_id)
     values($1,$2,$3,$3::text||':'||$4::text,jsonb_build_object('scheduled_assignment_id',$4::text),now(),'processing',$5)
     returning id`,[p,recipient,pushKind,a,ik])).rows[0].id;
   assert.equal((await q('select public.marketplace_scheduled_push_current($1,$2,$3) allowed',[p,n,ik])).rows[0].allowed,want);
 }
 await d.exec('set role authenticated');
 await who(admin);
 const drivers=(await q("select public.admin_list_marketplace_scheduled_drivers($1,'tricycle') items",[p])).rows[0].items;
 assert.deepEqual(drivers.map(d=>d.id).sort(),[driver,other].sort());
 const extra=(await q("select public.admin_create_marketplace_scheduled_assignment($1,$2,$3,'Synthetic A',23.1,-82.3,'Synthetic B',23.2,-82.4,'tricycle',now()+interval '3 days',30,3500,'',gen_random_uuid()) item",[p,c,other])).rows[0].item.id;
 await who(other);
 assert.deepEqual((await q('select public.driver_list_marketplace_scheduled_assignments() items')).rows[0].items.map(x=>x.id),[extra]);
 await who(driver);
 const mine=(await q('select public.driver_list_marketplace_scheduled_assignments() items')).rows[0].items;
 assert.deepEqual(mine.map(x=>x.id),[a]);
 await assert.rejects(q('select public.driver_respond_marketplace_scheduled_assignment($1,true)',[extra]),/SCHEDULED_ASSIGNMENT_NOT_FOUND/);
 await who(other);
 assert.equal((await q('select public.driver_respond_marketplace_scheduled_assignment($1,false) result',[extra])).rows[0].result.status,'rejected');
 await who(driver); assert.equal(await ready(),true);
 await assert.rejects(call(),/ROUTE_PROOF_REQUIRED/);
 await d.exec('reset role');
 await q(`insert into app_private.marketplace_scheduled_route_proofs
 (reservation_id,project_id,id,actor_user_id,origin_lat,origin_lng,destination_lat,destination_lng,distance_m,duration_seconds)
 select id,project_id,$1,actor_user_id,origin_lat,origin_lng,destination_lat,destination_lng,5900,1200 from app_private.marketplace_scheduled_assignments where id=$2`,[proof,a]);
 await d.exec('set role authenticated'); await assert.rejects(call(),/CUSTOMER_CONFIRMATION_REQUIRED/);
 await d.exec('reset role');
 await q(`insert into app_private.marketplace_scheduled_customer_confirmations
 (project_id,reservation_id,price_cup,pickup_at,channel,recorded_by)
 select project_id,id,price_cup,pickup_at,'phone',actor_user_id from app_private.marketplace_scheduled_assignments where id=$1`,[a]);
 await adapter(3500,false);
 await d.exec('set role authenticated'); await assert.rejects(call(),/LINK_POSTCONDITION/);
 await d.exec('reset role');
 await adapter(3499);
 await d.exec('set role authenticated'); await assert.rejects(call(),/ADAPTER_POSTCONDITION/);
 await d.exec('reset role');
 assert.equal((await q('select count(*)::int n from public.jobs')).rows[0].n,0);
 assert.equal((await q('select status from app_private.marketplace_scheduled_assignments where id=$1',[a])).rows[0].status,'pending');
 await adapter(3500);
 await d.exec('set role authenticated');
 const before=(await q('select public.driver_list_marketplace_scheduled_assignments() items')).rows[0].items;
 assert.deepEqual([before[0].commercial_mode,before[0].commercial_ready,before[0].market_job_id],[true,true,null]);
 assert.deepEqual(await call(),{job_id:realj,status:'accepted',repeated:false});
 const after=(await q('select public.driver_list_marketplace_scheduled_assignments() items')).rows[0].items;
 assert.deepEqual([after[0].commercial_mode,after[0].commercial_ready,after[0].market_job_id],[true,false,realj]);
 assert.deepEqual(await call(),{job_id:realj,status:'accepted',repeated:true});
 await assert.rejects(call(other),/REPLAY_MISMATCH/);
 await d.exec('reset role');
 const reminderKind='marketplace_scheduled_assignment_reminder';
 const validReminder=(await q("update public.notification_outbox set delivery_status='processing',claim_id=$1 where kind=$2 and user_id=$3 and data->>'scheduled_assignment_id'=$4::text returning id",[ik,reminderKind,driver,a])).rows[0].id;
 const wrongReminder=(await q(`insert into public.notification_outbox(project_id,user_id,kind,dedupe_key,data,next_attempt_at,delivery_status,claim_id)
   values($1,$2,$3,$3::text||':'||$4::text,jsonb_build_object('scheduled_assignment_id',$4::text),now(),'processing',$5) returning id`,[p,other,reminderKind,a,ik])).rows[0].id;
 for(const [notification,want] of [[validReminder,true],[wrongReminder,false]])
   assert.equal((await q('select public.marketplace_scheduled_push_current($1,$2,$3) allowed',[p,notification,ik])).rows[0].allowed,want);
 assert.equal((await q('select count(*)::int n from public.jobs')).rows[0].n,1);
 await assert.rejects(q("update app_private.marketplace_scheduled_assignments set status='cancelled' where id=$1",[a]),
   /SCHEDULED_USE_LINKED_JOB_CANCELLATION/);
 await q("update app_private.marketplace_scheduled_assignment_policy set enabled=false where project_id=$1",[p]);
 await d.exec('set role authenticated'); assert.equal(await ready(),false); await d.exec('reset role');
 await q("update public.jobs set status='cancelled_by_driver' where id=$1",[realj]);
 assert.equal((await q('select status from app_private.marketplace_scheduled_assignments where id=$1',[a])).rows[0].status,'cancelled');
 console.log('Pilot readiness, commercial bridge, kill switch and linked cancellation checks passed (canonical adapter mocked)');
} finally {await d.close();}
