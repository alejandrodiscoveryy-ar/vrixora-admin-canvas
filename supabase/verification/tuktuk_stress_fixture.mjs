import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
const root = new URL('../../', import.meta.url);
const read = (p) => readFileSync(new URL(p,root),'utf8');
const fixture = read('supabase/verification/wallet_credit_engine_fixture.sql');
const core = read('docs/security/mi-tuktuk-impulsa-finance-adapter-candidate.sql');
function func(src,name) {
  const start = src.indexOf('CREATE OR REPLACE FUNCTION '+name+'(');
  const end = src.indexOf('$function$', src.indexOf('$function$',start)+10);
  assert.ok(start>=0 && end>=0,`Missing ${name}`);
  return src.slice(start,end+10)+';';
}
export function fixtureSql() {
  const extra = {
    '/tmp/impulsa-wallet-adapter.sql': [...(core.match(/ALTER TABLE public\.wallet_transactions ADD CONSTRAINT [\s\S]*?;/g)||[]),func(core,'app_private.marketplace_classify_wallet_transaction')].join('\n'),
    '/tmp/impulsa-acceptance-adapter.sql': [read('supabase/verification/impulsa_finance_reservation_baseline.sql'),...['public.accept_job','app_private.finish_marketplace_job_core','public.list_my_marketplace_available_jobs'].map(n=>func(core,n))].join('\n'),
  };
  return fixture.split('\n').map(line => line.startsWith('\\set')?'':line.startsWith('\\i ')?extra[line.slice(3).trim()]||read(line.slice(3).trim()):line).join('\n');
}
export const tiers = Object.freeze(Array.from({length:10},(_,i)=>(i+1)*10));
// Fixture-only synthetic identifiers and balances. Reuse 100 actors over the ladder.
// This is the actual wallet acceptance and settlement adapter with a reduced schema,
// NOT the live Comfort revision, GPS, radar, auth, network or push workers.
export const setupSql = `
create schema stress_fixture;
create table stress_fixture.lanes (tier int, lane int, driver uuid, vehicle text, job uuid unique, primary key(tier,lane));
create table stress_fixture.drivers (lane int primary key, driver uuid unique, vehicle text unique);
DO $$
declare i int; s int; uid uuid; vid text;
begin
 for i in 1..100 loop
  uid:=md5('stress-driver-'||i)::uuid; vid:='stress-v-'||i;
  perform pg_temp.add_driver(uid,vid); perform pg_temp.confirm_topup(uid,5000);
  insert into stress_fixture.drivers values(i,uid,vid);
 end loop;
end $$;
create function stress_fixture.seed(s int) returns int language plpgsql as $$
declare d record; p constant uuid:='10000000-0000-0000-0000-000000000001'; j uuid; sr uuid;
begin
 if s not between 10 and 100 or s%10<>0 then raise exception 'invalid tier'; end if;
 for d in select * from stress_fixture.drivers where lane<=s order by lane loop
  j:=gen_random_uuid(); sr:=gen_random_uuid();
  insert into public.service_requests(project_id,id,customer_id,origin_text,destination_text,passenger_count,vehicle_category_code)
   values(p,sr,gen_random_uuid(),'Origen sintético','Destino sintético',1,'tricycle');
  insert into public.jobs(id,project_id,service_request_id,status,final_price,recommended_price,commission_rate_snapshot,expires_at)
   values(j,p,sr,'requested',1000,1000,.15,now()+interval '1 hour');
  update public.jobs set status='published' where id=j;
  insert into stress_fixture.lanes values(s,d.lane,d.driver,d.vehicle,j);
 end loop;
 return s;
end $$;
create function stress_fixture.run_lane(s int,n int) returns jsonb language plpgsql as $$
declare r stress_fixture.lanes%rowtype; j public.jobs%rowtype; p constant uuid:='10000000-0000-0000-0000-000000000001';
 a uuid:=gen_random_uuid(); f uuid:=gen_random_uuid(); t timestamptz; start_t timestamptz:=clock_timestamp(); accept_ms numeric; replay_ms numeric; close_ms numeric;
begin
 select * into strict r from stress_fixture.lanes where tier=s and lane=n;
 perform set_config('request.jwt.claim.sub',r.driver::text,true);
 t:=clock_timestamp(); j:=public.accept_job(r.job,r.vehicle,a);
 accept_ms:=extract(epoch from clock_timestamp()-t)*1000;
 if j.status<>'accepted' or j.assigned_driver_user_id is distinct from r.driver then raise exception 'invalid assignment';end if;
 t:=clock_timestamp(); j:=public.accept_job(r.job,r.vehicle,a);
 replay_ms:=extract(epoch from clock_timestamp()-t)*1000;
 if j.status<>'accepted' or j.assigned_driver_user_id is distinct from r.driver then raise exception 'invalid replay';end if;
 -- Stub only the state progression and rating, as the canonical fixture does.
 update public.jobs set status='in_progress' where id=r.job;
 insert into public.marketplace_driver_customer_ratings values(p,r.job,r.driver);
 t:=clock_timestamp(); j:=app_private.finish_marketplace_job_core(r.job,'driver',r.driver,null,null,f);
 close_ms:=extract(epoch from clock_timestamp()-t)*1000;
 if j.status<>'settled' then raise exception 'invalid settlement';end if;
 j:=app_private.finish_marketplace_job_core(r.job,'driver',r.driver,null,null,f);
 if j.status<>'settled' then raise exception 'invalid settlement replay';end if;
 return jsonb_build_object('lane',n,'accept_ms',accept_ms,'replay_ms',replay_ms,'close_ms',close_ms,'total_ms',extract(epoch from clock_timestamp()-start_t)*1000);
end $$;
create function stress_fixture.verify(s int) returns jsonb language sql as $$
select jsonb_build_object('lanes',count(*), 'settled',count(*) filter (where j.status='settled'),
 'assignments',count(a.job_id), 'paid_reservations',count(r.job_id) filter (where r.amount=150 and r.status='consumed'),
 'ledger_entries',count(w.id), 'charged_cup',coalesce(-sum(w.amount_delta),0))
from stress_fixture.lanes l join public.jobs j on j.id=l.job
left join public.job_assignments a on a.job_id=j.id and a.driver_user_id=l.driver
left join public.commission_reservations r on r.job_id=j.id and r.user_id=l.driver
left join public.wallet_transactions w on w.id=r.ledger_transaction_id where l.tier=s
$$;
create table stress_fixture.contended(job uuid primary key);
create function stress_fixture.seed_collision() returns uuid language plpgsql as $$
declare p constant uuid:='10000000-0000-0000-0000-000000000001'; j uuid:=gen_random_uuid(); sr uuid:=gen_random_uuid();
begin
 if exists(select 1 from stress_fixture.contended) then raise exception 'collision already seeded'; end if;
 insert into public.service_requests(project_id,id,customer_id,origin_text,destination_text,passenger_count,vehicle_category_code)
 values(p,sr,gen_random_uuid(),'Origen sintético','Destino sintético',1,'tricycle');
 insert into public.jobs(id,project_id,service_request_id,status,final_price,recommended_price,commission_rate_snapshot,expires_at)
 values(j,p,sr,'requested',1000,1000,.15,now()+interval '1 hour');
 update public.jobs set status='published' where id=j;
 insert into stress_fixture.contended values(j);return j;
end $$;
create function stress_fixture.race_lane(n int) returns jsonb language plpgsql as $$
declare d stress_fixture.drivers%rowtype; j public.jobs%rowtype; target uuid; t timestamptz:=clock_timestamp();
begin
 select * into strict d from stress_fixture.drivers where lane=n;
 select job into strict target from stress_fixture.contended;
 perform set_config('request.jwt.claim.sub',d.driver::text,true);
 begin
  j:=public.accept_job(target,d.vehicle,gen_random_uuid());
  if j.assigned_driver_user_id is distinct from d.driver then raise exception 'invalid winner';end if;
  return jsonb_build_object('lane',n,'won',true,'total_ms',extract(epoch from clock_timestamp()-t)*1000);
 exception when raise_exception then
  if sqlerrm<>'JOB_NOT_AVAILABLE' then raise; end if;
  return jsonb_build_object('lane',n,'won',false,'total_ms',extract(epoch from clock_timestamp()-t)*1000);
 end;
end $$;
create function stress_fixture.verify_collision() returns jsonb language sql as $$
 select jsonb_build_object('assignments',count(a.job_id),'reservations',count(r.job_id),'accepted',count(*) filter (where j.status='accepted'),'charged',count(r.ledger_transaction_id))
 from stress_fixture.contended c join public.jobs j on j.id=c.job left join public.job_assignments a on a.job_id=j.id left join public.commission_reservations r on r.job_id=j.id
$$;
`;
export function validate(s,r){assert.deepEqual(r,{lanes:s,settled:s,assignments:s,paid_reservations:s,ledger_entries:s,charged_cup:s*150});}
export function percentile(values,p){const a=[...values].sort((a,b)=>a-b);return Number(a[Math.max(0,Math.ceil(a.length*p)-1)].toFixed(2));}
