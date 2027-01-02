import test from 'node:test';
import assert from 'node:assert/strict';
import {createRadarReadHandler} from './radar-read.mjs';

const p='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa', j='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb';
const invoke=(handler,{method='GET',query='?job_id='+j,token='test'}={})=>
  handler(new Request('https://sandbox.invalid/radar'+query,{method,headers:token ? {authorization:'Bearer '+token} : {}}));
const fixture=(overrides={}, result={data:{outcome:'enqueued',evaluated_at:'2026-12-21T17:00:00Z',driver_name:'never'}})=>{
  const calls=[];
  const authenticate=async token=>{
    calls.push(token);
    return {id:j,role:'authenticated',projectId:p,capabilities:['radar.read'],
      rpc:async (name,args)=>{calls.push({name,args});return result;},...overrides};
  };
  return {calls,handler:createRadarReadHandler({projectId:p,authenticate})};
};

test('default off and rejects unsigned, malformed, duplicate and excessive input',async ()=>{
  assert.equal((await invoke(createRadarReadHandler())).status,503);
  const {handler,calls}=fixture();
  assert.equal((await invoke(handler,{method:'POST'})).status,405);
  assert.equal((await invoke(handler,{token:null})).status,401);
  for (const query of ['', '?job_id=x','?job_id='+j+'&job_id='+j,'?job_id='+j+'&project_id='+p,'?job_id='+'x'.repeat(600)]) {
    assert.equal((await invoke(handler,{query})).status,400);
  }
  assert.deepEqual(calls,[]);
});

test('denies wrong role, project and capability before RPC',async ()=>{
  for (const [overrides,status] of [
    [{role:'service_role'},401],[{projectId:j},403],[{capabilities:[]},403],
  ]) {
    const {handler,calls}=fixture(overrides);
    assert.equal((await invoke(handler)).status,status);
    assert.deepEqual(calls,['test']);
  }
});

test('honors database marketplace.view and redacts RPC and auth failures',async ()=>{
  for (const [error,status] of [[{code:'42501',message:'secret'},403],[{code:'XX',message:'secret'},502]]) {
    const {handler}=fixture({},{error});
    const r=await invoke(handler);
    assert.equal(r.status,status);
    assert.doesNotMatch(await r.text(),/secret/);
  }
  const r=await invoke(createRadarReadHandler({projectId:p,authenticate:async()=>{throw Error('secret');}}));
  assert.equal(r.status,503);
  assert.doesNotMatch(await r.text(),/secret/);
});

test('exact RPC and project; returns outcome and timestamp only, not personal data',async ()=>{
  const {handler,calls}=fixture();
  const r=await invoke(handler);
  assert.equal(r.status,200);
  assert.equal(r.headers.get('cache-control'),'no-store');
  assert.deepEqual(await r.json(),{outcome:'enqueued',evaluated_at:'2026-12-21T17:00:00.000Z'});
  assert.deepEqual(calls,['test',{name:'admin_get_marketplace_dispatch_outcome',
    args:{target_project_id:p,target_job_id:j}}]);
});

test('missing, private or stale trace stays unrecorded rather than inventing a cause',async ()=>{
  for (const data of [{},{outcome:'private field',evaluated_at:'2026-12-21T17:00:00Z'}]) {
    assert.deepEqual(await (await invoke(fixture({},{data}).handler)).json(),{outcome:null,evaluated_at:null});
  }
});

test('auth and RPC are request-local with concurrent operators',async ()=>{
  const handler=createRadarReadHandler({projectId:p,authenticate:async token=>({
    id:j,role:'authenticated',projectId:p,capabilities: token==='yes'?['radar.read']:[],
    rpc:async()=>({data:{outcome:'enqueued'}}),
  })});
  const [ok,denied]=await Promise.all([invoke(handler,{token:'yes'}),invoke(handler,{token:'no'})]);
  assert.equal(ok.status,200);
  assert.equal(denied.status,403);
});
