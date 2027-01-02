import assert from 'node:assert/strict';
import test from 'node:test';
import {createSyntheticAsistencia} from './pilot.mjs';
const sender='+5350000001', other='+5350000002', chatId='chat-a';
const message={chatId,sender,raw:'Cliente: Prueba\nOrigen: Punto A\nDestino: Punto B\nServicio: triciclo'};
const route={confirmed:true,requestKey:'req-1',service:'passenger',vehicle:'tricycle',
  origin:{label:'A confirmado',point:{lat:23.1,lon:-82.3}},destination:{label:'B confirmado',point:{lat:23.2,lon:-82.4}}};
function fixture({caps=['asistencia.pilot'],record={id:'customer-a',phone:sender},priceCup=357,environment='synthetic'}={}){
  let now=100;
  const calls=[],evidence={out:{id:'out',channel:'whatsapp',chatId,counterparty:sender,direction:'outbound',reference:'QUOTE-A',priceCup,at:101},
    in:{id:'in',channel:'whatsapp',chatId,counterparty:sender,direction:'inbound',text:'ACEPTO QUOTE-A '+priceCup+' CUP',at:102}};
  const port=(name,value)=>async (scope,params)=>{
    assert.deepEqual(scope,{projectId:'test-a',operatorId:'op-a'});
    calls.push([name,params]);return typeof value==='function'?value(params):value;
  };
  const api=createSyntheticAsistencia({projectId:'test-a',environment,operator:{id:'op-a',projectId:'test-a',capabilities:caps},
    clock:()=>now,ports:{lookupCustomer:port('lookup',record),registerCustomer:port('register',{id:'new',phone:sender}),
      verifyRoute:port('verify',{id:'proof-a',distanceKm:8.74,priceCup}),
      prepareQuote:port('prepare',{id:'quote-a',status:'quoted',reference:'QUOTE-A',priceCup,expiresAt:200}),
      observeMessage:port('observe',id=>evidence[id]),markQuoteSent:port('mark',{id:'quote-a',status:'sent'}),
      confirmQuote:port('confirm',{id:'quote-a',status:'accepted'})}});
  return {api,evidence,calls,time:n=>{now=n;}};
}
async function quoted(f){await f.api.intake(message);await f.api.lookupCustomer();return f.api.prepare(route);}
async function sent(f){await quoted(f);f.time(102);await f.api.markSent({approved:true,evidenceId:'out'});}

test('existing parser hints, no guessed fields or contact override',async ()=>{
  const f=fixture();
  const x=await f.api.intake({...message,raw:'Hola'});
  assert.deepEqual(x.missing,['origin','destination','service','vehicle']);
  assert.equal(f.calls.length,0);
  await assert.rejects(fixture().api.intake({...message,raw:'Contacto: '+other}),/CONTACT_REQUIRES_MANUAL/);
  assert.throws(()=>fixture({environment:'production'}),/PILOT_DENIED/);
});

test('unknown customer is not created without separate capability and confirmation',async ()=>{
  for(const [caps,confirmed] of [[['asistencia.pilot'],true],[['asistencia.pilot','asistencia.customer.create'],false]]){
    const f=fixture({caps,record:null});await f.api.intake(message);
    assert.deepEqual(await f.api.lookupCustomer(),{found:false});
    await assert.rejects(f.api.createCustomer({confirmed}),/CUSTOMER_CREATE_DENIED/);
    await assert.rejects(f.api.prepare(route),/CONFIRM_ROUTE_AND_CUSTOMER/);
    assert.deepEqual(f.calls.map(x=>x[0]),['lookup']);
  }
  const f=fixture({caps:['asistencia.pilot','asistencia.customer.create'],record:null});
  await f.api.intake(message);await f.api.lookupCustomer();
  assert.deepEqual(await f.api.createCustomer({confirmed:true}),{found:true});
  assert.deepEqual(f.calls.at(-1),['register',{phone:sender,name:'Prueba'}]);
});

test('official road distance and price are used verbatim and unsupported inputs stop early',async ()=>{
  const f=fixture();
  const q=await quoted(f);assert.equal(q.distanceKm,8.74);assert.equal(q.priceCup,357);
  assert.deepEqual(f.calls.at(-1),['prepare',{customerId:'customer-a',requestKey:'req-1',routeProofId:'proof-a',
    expectedPriceCup:357,origin:'A confirmado',destination:'B confirmado'}]);
  for(const changes of [{confirmed:false},{vehicle:'confort'},{destination:route.origin},{service:'cargo'}]){
    const x=fixture();await x.api.intake(message);await x.api.lookupCustomer();
    await assert.rejects(x.api.prepare({...route,...changes}),/CONFIRM_ROUTE_AND_CUSTOMER/);
    assert.deepEqual(x.calls.map(c=>c[0]),['lookup']);
  }
  const x=fixture({priceCup:0});
  await assert.rejects(quoted(x),/OFFICIAL_ROUTE_OR_PRICE_UNAVAILABLE/);
  assert.deepEqual(x.calls.map(c=>c[0]),['lookup','verify']);
});

test('receipt requires approved verified outbound and explicit current acceptance from exact sender',async ()=>{
  const f=fixture();await quoted(f);f.time(102);
  await assert.rejects(f.api.accept({evidenceId:'in'}),/WRONG_STATE/);
  await assert.rejects(f.api.markSent({evidenceId:'out'}),/EVIDENCE_REQUIRED/);
  f.evidence.out.priceCup=1;
  await assert.rejects(f.api.markSent({approved:true,evidenceId:'out'}),/EVIDENCE_MISMATCH/);
  assert.equal(f.calls.filter(x=>x[0]==='mark').length,0);
  f.evidence.out.priceCup=357;await f.api.markSent({approved:true,evidenceId:'out'});
  const incoming={...f.evidence.in};
  for(const bad of [{counterparty:other},{chatId:'chat-b'},{text:'sí'},{text:'ACEPTO OTHER 357 CUP'},
    {text:'ACEPTO QUOTE-A 358 CUP'},{at:101}]){
    f.evidence.in={...incoming,...bad};
    await assert.rejects(f.api.accept({evidenceId:'in'}),/EVIDENCE_MISMATCH/);
  }
  f.time(201);f.evidence.in=incoming;
  await assert.rejects(f.api.accept({evidenceId:'in'}),/WRONG_STATE/);
  assert.equal(f.calls.filter(x=>x[0]==='confirm').length,0);
});

test('acceptance ends in inert readiness marker and cannot replay or publish',async ()=>{
  const f=fixture();await sent(f);
  const r=await f.api.accept({evidenceId:'in'});
  assert.equal(r.status,'accepted');
  assert.deepEqual(r.readyForExistingPublish,{quoteId:'quote-a',customerId:'customer-a',reference:'QUOTE-A',
    origin:'A confirmado',destination:'B confirmado',routeProofId:'proof-a',
    distanceKm:8.74,priceCup:357,service:'passenger',vehicle:'tricycle'});
  await assert.rejects(f.api.accept({evidenceId:'in'}),/WRONG_STATE/);
  assert.equal(f.calls.filter(x=>x[0]==='confirm').length,1);
  assert.equal(typeof f.api.publish,'undefined');
  assert.equal(typeof f.api.send,'undefined');
  assert.equal(typeof f.api.rpc,'undefined');
});

test('ask only for the missing stop and do not quote a nearby landmark before confirmation',async ()=>{
  const f=fixture();
  const intake=await f.api.intake({...message,raw:'Origen: Punto A\nServicio: triciclo'});
  assert.equal(intake.origin,'Punto A');
  assert.deepEqual(intake.missing,['destination']);
  assert.equal(f.calls.length,0);
  await f.api.lookupCustomer();

  // Synthetic operator proposes a nearby landmark, not an exact address.
  const destination={label:'Referencia cercana B (confirmada)',point:{lat:23.19,lon:-82.39}};
  await assert.rejects(f.api.prepare({...route,destination,confirmed:false}),/CONFIRM_ROUTE_AND_CUSTOMER/);
  assert.deepEqual(f.calls.map(x=>x[0]),['lookup']);

  const q=await f.api.prepare({...route,destination,confirmed:true});
  assert.equal(q.priceCup,357);
  assert.deepEqual(f.calls.find(x=>x[0]==='verify')?.[1],{
    origin:route.origin.point,destination:destination.point,service:'passenger',vehicle:'tricycle',cargoWeightKg:null});
  assert.equal(f.calls.at(-1)[1].destination,destination.label);
});
