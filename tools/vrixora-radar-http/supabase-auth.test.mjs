import test from 'node:test';
import assert from 'node:assert/strict';
import {createVrixoraRadarAuthenticator} from './supabase-auth.mjs';
import {createRadarReadHandler} from './radar-read.mjs';

const subject='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb';
const projectId='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa';
const other='cccccccc-cccc-4ccc-cccc-cccccccccccc';
const issuer='https://vvxvnywzgtqhlaqpxyqh.supabase.co/auth/v1';
const jwt=(overrides={})=>'e30.'+Buffer.from(JSON.stringify({
  sub:subject,iss:issuer,aud:'authenticated',role:'authenticated',exp:4102444800,...overrides,
})).toString('base64url')+'.mock';
const key='sb_publishable_SYNTHETIC_TEST_ONLY';
const fixture=({user={id:subject,role:'authenticated',phone:'private'}, status=200,
  permission=[{permission_code:'marketplace.view'}], grant=true,publishableKey=key, permissionsStatus=200}={})=>{
  const calls=[],grants=[];
  const authenticate=createVrixoraRadarAuthenticator({projectId,publishableKey,
    hasGrant:async (scope)=>{grants.push(scope);return grant;},
    fetchImpl:async (url,init)=>{
      calls.push({url,init});
      return url.pathname==='/auth/v1/user' ? Response.json(user,{status})
        : url.pathname.endsWith('/get_my_project_permissions') ? Response.json(permission,{status:permissionsStatus})
        : Response.json({outcome:'enqueued',evaluated_at:'2026-12-21T17:00:00Z',email:'private'});
    }});
  return {authenticate,calls,grants};
};
const invoke=(authenticate,token=jwt())=>createRadarReadHandler({projectId,authenticate})(
  new Request('https://local.invalid/radar?job_id='+other,{headers:{authorization:'Bearer '+token}}));

test('default deny, bad configuration, expired/malformed and wrong issuer/audience/role',async ()=>{
  assert.equal(await createVrixoraRadarAuthenticator({projectId,publishableKey:key})(jwt()),null);
  for (const publishableKey of ['sb_secret_not_allowed',null]){
    const f=fixture({publishableKey});
    assert.equal(await f.authenticate(jwt()),null);
    assert.equal(f.calls.length,0);
  }
  const f=fixture();
  for(const value of ['invalid',jwt({exp:1}),jwt({iss:'https://other.invalid'}),jwt({aud:'wrong'}),jwt({role:'service_role'})]){
    assert.equal(await f.authenticate(value),null);
  }
  assert.equal(f.calls.length,0);
});

test('Auth rejects forged bearer and mismatched verified subject before grants or database',async ()=>{
  for(const f of [fixture({status:401}),fixture({user:{id:other,role:'authenticated'}})]){
    assert.equal((await invoke(f.authenticate)).status,401);
    assert.equal(f.calls.length,1);
    assert.equal(f.grants.length,0);
  }
});

test('strict grant, project membership, and marketplace.view gate the outcome RPC',async ()=>{
  for(const [f,n] of [[fixture({grant:false}),1],[fixture({grant:'true'}),1],
    [fixture({permission:{code:'42501'},permissionsStatus:403}),2],[fixture({permission:[{permission_code:'project.view'}]}),2]]){
    assert.equal((await invoke(f.authenticate)).status,403);
    assert.equal(f.calls.length,n);
    assert.deepEqual(f.grants,[{operatorId:subject,projectId,capability:'radar.read'}]);
  }
});

test('authorized operator response is narrow; RPC and project are fixed and use exact same bearer',async ()=>{
  const f=fixture(),token=jwt();
  const r=await invoke(f.authenticate,token);
  assert.deepEqual(await r.json(),{outcome:'enqueued',evaluated_at:'2026-12-21T17:00:00.000Z'});
  assert.deepEqual(f.calls.map(x=>x.url.pathname),['/auth/v1/user','/rest/v1/rpc/get_my_project_permissions','/rest/v1/rpc/admin_get_marketplace_dispatch_outcome']);
  for(const {url,init} of f.calls){
    assert.equal(url.origin, new URL(issuer).origin);
    assert.equal(init.headers.Authorization,'Bearer '+token);
    assert.equal(init.headers.apikey,key);
    assert.equal(init.redirect,'error');
  }
  assert.deepEqual(JSON.parse(f.calls[1].init.body),{target_project_id:projectId});
  assert.deepEqual(JSON.parse(f.calls[2].init.body),{target_project_id:projectId,target_job_id:other});
  const operator=await f.authenticate(token);
  const count=f.calls.length;
  for(const [name,args] of [['other_rpc',{target_project_id:projectId,target_job_id:other}],
    ['admin_get_marketplace_dispatch_outcome',{target_project_id:other,target_job_id:other}]]){
    assert.equal((await operator.rpc(name,args)).error.code,'42501');
  }
  assert.equal(f.calls.length,count);
  assert.equal('phone' in operator,false);
});
