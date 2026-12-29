import assert from 'node:assert/strict';
import {execFileSync,spawn} from 'node:child_process';
import {performance} from 'node:perf_hooks';
import {fixtureSql,setupSql,tiers,validate,percentile} from './tuktuk_stress_fixture.mjs';

// No URL, DB credentials, service tokens or configurable host. Dedicated
// GitHub job container has no network or published ports; socket only.
const container=process.env.TUKTUK_STRESS_POSTGRES;
const runId=process.env.GITHUB_RUN_ID;
assert.ok(process.env.GITHUB_ACTIONS==='true' && /^\d+$/.test(runId??'') && container===`tuktuk-stress-ci-${runId}`, 'Disposable CI container required');
const info=JSON.parse(execFileSync('docker',['inspect',container],{encoding:'utf8'}))[0];
assert.equal(info.Name,`/${container}`);assert.equal(info.HostConfig.NetworkMode,'none');
assert.equal(info.Config.Labels['com.vrixora.stress'],'isolated-ci');
assert.equal(info.HostConfig.PortBindings===null || Object.keys(info.HostConfig.PortBindings).length===0,true);
const db='stress_fixture';
const args=(label)=>['exec','-i','-e',`PGAPPNAME=${label}`,'-e','PGOPTIONS=-c statement_timeout=20000 -c lock_timeout=3000 -c idle_in_transaction_session_timeout=20000',container,'psql','-X','-U','postgres','-d',db,'-v','ON_ERROR_STOP=1','-Atq'];
const run=(sql,label='stress_observer')=>execFileSync('docker',args(label),{input:sql,encoding:'utf8',timeout:45000,maxBuffer:8*1024*1024}).trim();
assert.equal(run("select count(*) from pg_namespace where nspname='stress_fixture';"),'0','Fresh fixture required');
run(fixtureSql()+'\n'+setupSql,'stress_seed');
const delay=ms=>new Promise(resolve=>setTimeout(resolve,ms));
function asyncRun(sql,label){
 const t=performance.now();
 return new Promise(resolve=>{
  const p=spawn('docker',args(label));let stdout='',stderr='';let timedOut=false;
  const timer=setTimeout(()=>{timedOut=true;p.kill('SIGTERM');},25000);
  p.stdout.on('data',d=>stdout+=d);p.stderr.on('data',d=>stderr+=d);p.stdin.on('error',()=>{});
  p.on('error',e=>{clearTimeout(timer);resolve({ok:false,error:e.message,wall_ms:performance.now()-t});});
  p.on('close',code=>{clearTimeout(timer);if(code!==0||timedOut){resolve({ok:false,error:stderr.trim()||'timeout',wall_ms:performance.now()-t});return;}
   try{const line=stdout.trim().split('\n').at(-1);resolve({ok:true,data:JSON.parse(line),wall_ms:performance.now()-t});}catch(e){resolve({ok:false,error:`invalid result: ${e.message}`,wall_ms:performance.now()-t});}});
  p.stdin.end(sql);
 });
}
async function wave(n,makeSql,label){
 const boundary=new Date(Date.now()+7000).toISOString();
 const workers=Array.from({length:n},(_,i)=>asyncRun(`select pg_sleep_until('${boundary}'::timestamptz);\n${makeSql(i+1)}`,`${label}_${i+1}`));
 // One observation of backends waiting at the same barrier, then the result.
 await delay(4000);let ready=0;
 try {ready=Number(run(`select count(*) from pg_stat_activity where datname='stress_fixture' and application_name like '${label}\\_%' escape '\\' and wait_event='PgSleep';`));}catch{}
 const results=await Promise.all(workers);
 const good=results.filter(x=>x.ok);const failures=results.length-good.length;
 const metrics={scope:'DISPOSABLE_POSTGRES_ONLY',tier:n,ready_at_barrier:ready,completed:good.length,failures,errors:results.filter(x=>!x.ok).slice(0,3).map(x=>x.error),p95_sql_ms:good.length?percentile(good.map(x=>x.data.total_ms),.95):null,p99_sql_ms:good.length?percentile(good.map(x=>x.data.total_ms),.99):null,p95_client_wall_ms_includes_barrier_and_docker:good.length?percentile(good.map(x=>x.wall_ms),.95):null};
 return {good,metrics};
}
let highest=0,stop=null;
for(const tier of tiers){
 run(`select stress_fixture.seed(${tier});`);
 const {good,metrics}=await wave(tier,i=>`select stress_fixture.run_lane(${tier},${i});`,`stress_t${tier}`);
 if(good.length){metrics.p95_accept_ms=percentile(good.map(x=>x.data.accept_ms),.95);metrics.p95_close_ms=percentile(good.map(x=>x.data.close_ms),.95);metrics.p95_replay_ms=percentile(good.map(x=>x.data.replay_ms),.95);}
 const verification=JSON.parse(run(`select stress_fixture.verify(${tier});`));
 console.log(JSON.stringify({...metrics,verification}));
 if(metrics.failures){stop='unexpected database error or timeout';break;}
 // Exactly one assignment, reservation and 150 CUP debit per lane even with retries.
 validate(tier,verification);
 if(metrics.ready_at_barrier!==tier){stop='concurrency not fully observed';break;}
 if(metrics.p95_sql_ms>=2000){stop='local p95 reached 2s';break;}
 highest=tier;
}
console.log(JSON.stringify({scope:'DISPOSABLE_POSTGRES_ONLY',highest_fully_observed_tier:highest,stop:stop??'configured ceiling 100; actual limit unknown',production_capacity_certified:false}));
// Collision verification is a separate small wave. Never add load after cutoff.
if(!stop){run('select stress_fixture.seed_collision();');const {good,metrics}=await wave(10,i=>`select stress_fixture.race_lane(${i});`,'stress_collision');
 const verification=JSON.parse(run('select stress_fixture.verify_collision();'));
 console.log(JSON.stringify({...metrics,winners:good.filter(x=>x.data.won).length,verification}));
 assert.equal(metrics.failures,0);assert.equal(metrics.ready_at_barrier,10);assert.equal(good.filter(x=>x.data.won).length,1);
 assert.deepEqual(verification,{assignments:1,reservations:1,accepted:1,charged:0});}
assert.ok(highest>=10,'No reliable 10-client tier; inspect output');
// Unexpected SQL errors are regressions, not evidence of server saturation.
assert.notEqual(stop,'unexpected database error or timeout');
