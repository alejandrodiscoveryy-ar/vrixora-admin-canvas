import {test} from 'node:test';
import assert from 'node:assert/strict';
import {makeCompanyMapHandler} from './tuktuk-company-map-adapter-candidate.mjs';
const u=n=>'00000000-0000-4000-8000-'+String(n).padStart(12,'0');
const body={operation:'verify_route_plan',company_id:u(1),order_id:u(2),plan_id:u(3)};
const project=u(4),actor=u(5),batch=u(6),proof=u(7),p1=u(8),p2=u(9),route=u(10);
const token='synthetic.jwttoken.test12345';
const pointA={lat:23.12,lon:-82.35},pointB={lat:23.13,lon:-82.36};
const feature=(a,p)=>({properties:{feature_type:'address',full_address:a,match_code:{confidence:'exact'}},geometry:{coordinates:[p.lon,p.lat]}});
function fixture(overrides={}) {
  const calls=[];let geocodes;
  const input={company_id:body.company_id,order_id:body.order_id,plan_id:body.plan_id,project_id:project,pickup_address:'Almacén 1 Habana',depart_at:new Date(Date.now()+600000).toISOString(),
    parcels:[{parcel_id:p1,address:'Destino 1 Habana'},{parcel_id:p2,address:'Destino 1 Habana'}].map(p=>({...p,weight_g:1000,length_mm:100,width_mm:100,height_mm:100,window_start:new Date(Date.now()+600000).toISOString(),window_end:new Date(Date.now()+3600000).toISOString()}))};
  const settings={projectId:project,projectSlug:'tuktuk-control',provider:'mapbox',geocodeEnabled:true,routeEnabled:true,persistedGeocodeAuthorized:true,existingBudgetAuthorized:true};
  const bundle={batch_id:batch,expires_at:new Date(Date.now()+600000).toISOString(),pickup:pointA,routes:[{route_id:route,vehicle_type:'triciclo',stops:[{parcel_id:p1,...pointB},{parcel_id:p2,...pointB}]}]};
  const raw={code:'Ok',routes:[{legs:[{distance:1400.1,duration:90.1},{distance:0,duration:0}],geometry:{type:'LineString',coordinates:[[pointA.lon,pointA.lat],[pointB.lon,pointB.lat]]}}],waypoints:[pointA,pointB,pointB].map(p=>({location:[p.lon,p.lat],distance:5}))};
  const defaults={
    enabled:true,
    verifyUser:async t=>{calls.push(['auth',t]);return {id:actor,emailVerified:true,anonymous:false};},
    userRpc:async(t,name,args)=>{calls.push(['user',name,args]);return input;},
    projectSettings:async p=>{calls.push(['settings',p]);return settings;},
    reserveQuota:async x=>{calls.push(['quota',x]);return true;},
    managedCredential:async args=>{calls.push(['credential',args]);return 'private-mock';},
    provider:async(op,args,cred,signal)=>{calls.push(['provider',op,args]);assert.equal(cred,'private-mock');assert.equal(signal.aborted,false);
      return op==='geocode'?{features:[feature(args.address,args.address===input.pickup_address?pointA:pointB)]}:raw;},
    capacityReference:async args=>{calls.push(['capacity',args]);return 'private-test-vehicle';},
    serviceRpc:async(name,args)=>{calls.push(['service',name,args]);assert.equal(args.p_actor,actor);
      for(const key of ['company','order','plan'])assert.equal(args['p_'+key],body[key+'_id']);
      if(name.endsWith('record_geocodes')){geocodes=args;return batch;}
      if(name.endsWith('route_bundle'))return bundle;
      if(name.endsWith('record_route_proof'))return proof;
      throw Error('unexpected');
    }
  };
  const ports={...defaults,...overrides};
  const request=(b=body,headers={authorization:'Bearer '+token,'content-type':'application/json'})=>new Request('https://invalid.example/map',{method:'POST',headers,body:JSON.stringify(b)});
  return {calls,input,settings,bundle,raw,ports,request,handler:makeCompanyMapHandler(ports),get geocodes(){return geocodes;}};
}
const execute=async(f,b,headers)=>{const r=await f.handler(f.request(b,headers));return [r.status,await r.json()];};
const external=f=>f.calls.filter(c=>c[0]==='provider');
const writes=f=>f.calls.filter(c=>c[0]==='service'&&c[1].includes('record_'));
test('authorized exact plan; existing project credential args; all provider attempts reserved; duplicate addresses deduplicated; exact proof-only response',async()=>{
  const f=fixture();assert.deepEqual(await execute(f),[200,{proof_id:proof}]);
  assert.deepEqual(f.calls.slice(0,3).map(x=>x[0]),['auth','user','settings']);
  assert.equal(external(f).length,3);assert.equal(f.calls.filter(c=>c[0]==='quota').length,4);
  for(const c of external(f)){const prior=f.calls[f.calls.indexOf(c)-1];assert.equal(prior[0],'quota');assert.equal(prior[1].scope.actor,actor);assert.equal(prior[1].scope.company_id,body.company_id);assert.equal(prior[1].scope.project_id,project);}
  assert.deepEqual(f.calls.find(c=>c[0]==='credential')[1],{target_project_id:project,target_provider_code:'mapbox',target_secret_kind:'server'});
  assert.equal(f.geocodes.p_parcels.length,2);
  const result=writes(f).at(-1)[2].p_results[0];
  assert.equal(result.capacity_reference_vehicle_id,'private-test-vehicle');
  assert.deepEqual(result.legs,[{parcel_id:p1,distance_m:1401,duration_seconds:91},{parcel_id:p2,distance_m:0,duration_seconds:0}]);
});
test('disabled, no bearer, unverified, cross-company and unauthenticated membership deny before credentials/provider',async()=>{
  for(const [override,b,headers] of [
    [{enabled:false},undefined,undefined],
    [{},undefined,{'content-type':'application/json'}],
    [{verifyUser:async()=>({id:actor,emailVerified:false,anonymous:false})},undefined,undefined],
    [{verifyUser:async()=>({id:actor,emailVerified:true,anonymous:true})},undefined,undefined],
    [{userRpc:async()=>{throw Error('RLS denied containing address');}},undefined,undefined],
    [{userRpc:async()=>({company_id:u(99),order_id:body.order_id,plan_id:body.plan_id,project_id:project})},undefined,undefined]
  ]){const f=fixture(override);const [status,payload]=await execute(f,b,headers);assert.ok(status>=400);assert.equal(external(f).length,0);assert.equal(f.calls.some(c=>c[0]==='credential'),false);assert.equal(writes(f).length,0);assert.equal(JSON.stringify(payload).includes('address'),false);}
});
test('caller coordinates, actor, provider credentials, price or vehicle overrides are denied; body bound',async()=>{
  for(const key of ['actor','project_id','coordinates','provider','vehicle_id','price','proof_id','parcel_ids']){
    const f=fixture();assert.deepEqual(await execute(f,{...body,[key]:u(100)}),[400,{error:'INVALID_REQUEST'}]);assert.equal(f.calls.length,0);
  }
  const f=fixture();assert.equal((await execute(f,{...body,garbage:'x'.repeat(3000)}))[0],413);assert.equal(f.calls.length,0);
});
test('missing or cross project config, capability, persistence license, existing budget or credential denies all provider calls',async()=>{
  for(const mutation of [{projectId:u(100)},{projectSlug:'other'},{geocodeEnabled:false},{routeEnabled:false},{persistedGeocodeAuthorized:false},{existingBudgetAuthorized:false}]){
    const f=fixture();Object.assign(f.settings,mutation);assert.equal((await execute(f))[0],503);assert.equal(external(f).length,0);
  }
  const f=fixture({managedCredential:async()=>null});assert.equal((await execute(f))[0],503);assert.equal(external(f).length,0);
});
test('quota denied before provider; per attempt no retry; provider failure sanitized',async()=>{
  let n=0;const f=fixture({reserveQuota:async()=>++n===1});assert.equal((await execute(f))[0],429);assert.equal(external(f).length,0);
  let attempts=0;const g=fixture({provider:async()=>{attempts++;throw Object.assign(Error('private-mock user address'),{safeCode:'LEAK',status:200});}});
  assert.deepEqual(await execute(g),[503,{error:'MAP_ADAPTER_UNAVAILABLE'}]);assert.equal(attempts,1);assert.equal(writes(g).length,0);
});
test('ambiguous, low confidence, wrong address or outside Havana never persist a geocode batch',async()=>{
  for(const features of [[feature('Almacén 1 Habana',pointA),feature('Almacén 1 Habana',pointB)],
     [{...feature('Almacén 1 Habana',pointA),properties:{feature_type:'address',full_address:'Almacén 1 Habana',match_code:{confidence:'medium'}}}],
     [feature('Wrong address',pointA)],[feature('Almacén 1 Habana',{lat:40,lon:-82})],[]]){
    const f=fixture({provider:async()=>({features})});assert.equal((await execute(f))[0],422);assert.equal(writes(f).length,0);
  }
});
test('invalid draft size, duplicated parcel, bad window denied before any provider',async()=>{
  for(const modify of [f=>f.input.parcels=Array.from({length:21},(_,i)=>({...f.input.parcels[0],parcel_id:u(100+i)})),
     f=>f.input.parcels[1].parcel_id=p1,f=>f.input.parcels[0].window_end='2000-01-01']){
    const f=fixture();modify(f);assert.equal((await execute(f))[0],422);assert.equal(external(f).length,0);
  }
});
test('route bundle wrong IDs, coordinates, missing/duplicate coverage or stale expires blocks directions and proof',async()=>{
  for(const modify of [f=>f.bundle.routes[0].stops[0].parcel_id=u(99),
    f=>f.bundle.routes[0].stops[0].lat=23.14,f=>f.bundle.routes[0].stops.pop(),
    f=>f.bundle.routes[0].stops[1].parcel_id=p1,f=>f.bundle.expires_at='2000-01-01',
    f=>f.bundle.batch_id=u(99),f=>f.bundle.routes=Array(9).fill(f.bundle.routes[0])]){
    const f=fixture();modify(f);assert.equal((await execute(f))[0],422);assert.equal(external(f).filter(c=>c[1]==='directions').length,0);assert.equal(writes(f).length,1);
  }
});
test('no capacity reference or provider legs/snap/geometry mismatch cannot create proof',async()=>{
  const f=fixture({capacityReference:async()=>null});assert.equal((await execute(f))[0],422);assert.equal(writes(f).length,1);
  for(const modify of [f=>f.raw.routes[0].legs.pop(),f=>f.raw.waypoints[1].distance=301,
    f=>f.raw.routes[0].geometry.coordinates[1]=[0,0],f=>f.raw.routes[0].legs[0].distance=0,
    f=>f.raw.routes[0].legs[0].duration=86401,f=>f.raw.routes.push(f.raw.routes[0])]){
    const f=fixture();modify(f);assert.equal((await execute(f))[0],422);assert.equal(writes(f).length,1);
  }
});

import {createMapboxProvider,createExistingClientPorts} from './tuktuk-company-map-ports-candidate.mjs';
test('fixed Mapbox host and query settings, no redirects, bounded body, no network',async()=>{
  const observed=[];
  const provider=createMapboxProvider(async(url,options)=>{
    observed.push([url,options]);
    return new Response(JSON.stringify({ok:true}));
  });
  const signal=new AbortController().signal;
  await provider('geocode',{address:'Almacén 1 Habana',permanent:true},'synthetic-key',signal);
  await provider('directions',{profile:'mapbox/driving',points:[pointA,pointB]},'synthetic-key',signal);
  assert.equal(observed[0][0].origin,'https://api.mapbox.com');
  assert.equal(observed[0][0].searchParams.get('permanent'),'true');
  assert.equal(observed[0][0].searchParams.get('q'),'Almacén 1 Habana');
  assert.equal(observed[1][0].pathname,'/directions/v5/mapbox/driving/-82.35,23.12;-82.36,23.13');
  assert.equal(observed[1][1].redirect,'error');
  assert.equal(observed[1][1].signal,signal);
  await assert.rejects(provider('arbitrary',{},'synthetic-key',signal));
  const huge=createMapboxProvider(async()=>new Response('x'.repeat(2_000_001)));
  await assert.rejects(huge('geocode',{address:'test',permanent:true},'synthetic-key',signal),/RESPONSE_LIMIT/);
  assert.equal(observed.length,2);
});
test('existing clients use Auth getUser and JWT-scoped versus service-only RPCs, managed server key, disabled by default',async()=>{
  const calls=[];
  const rpc=kind=>(name,args)=>({abortSignal:async signal=>{calls.push([kind,name,args,signal]);return {data:'mock'};}});
  const ports=createExistingClientPorts({
    authClient:{auth:{getUser:async jwt=>{calls.push(['auth',jwt]);return {data:{user:{id:actor,email_confirmed_at:'now',is_anonymous:false}}};}}},
    clientForJwt:jwt=>{assert.equal(jwt,token);return {rpc:rpc('user')};},
    serviceClient:{rpc:rpc('service')},serverFetch:()=>{throw Error('no network');}
  });
  assert.equal(ports.enabled,false);
  assert.deepEqual(await ports.verifyUser(token),{id:actor,emailVerified:true,anonymous:false});
  const signal=new AbortController().signal;
  await ports.userRpc(token,'tuktuk_company_route_input',{},signal);
  await ports.serviceRpc('service_tuktuk_company_record_geocodes',{},signal);
  await ports.managedCredential({target_project_id:project,target_provider_code:'mapbox',target_secret_kind:'server'},signal);
  assert.deepEqual(calls.map(c=>c[0]),['auth','user','service','service']);
  assert.equal(calls.at(-1)[1],'get_marketplace_map_provider_secret_service');
});
