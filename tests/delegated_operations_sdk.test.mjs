import test from 'node:test';
import assert from 'node:assert/strict';
import {Readable} from 'node:stream';
import {createOpsClient,intentDigest,PROJECT_ID} from '../scripts/vrixora-ops/client.mjs';
import {runCli} from '../scripts/vrixora-ops/cli.mjs';
import {catalog} from '../scripts/vrixora-ops/catalog.mjs';
const actor='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',customer='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',req='cccccccc-cccc-4ccc-8ccc-cccccccccccc',quote='dddddddd-dddd-4ddd-8ddd-dddddddddddd',proof='eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee',job='ffffffff-ffff-4fff-8fff-ffffffffffff',reservation='11111111-1111-4111-8111-111111111111';
const origin='https://vvxvnywzgtqhlaqpxyqh.supabase.co';
// Synthetic credentials accepted only by the injected mock; no real credential or network calls.
const jwt=(body)=>['eyJhbGciOiJIUzI1NiJ9',Buffer.from(JSON.stringify(body)).toString('base64url'),'synthetic'].join('.');
const config={actorId:actor,projectId:PROJECT_ID,accessToken:jwt({role:'authenticated',sub:actor,iss:`${origin}/auth/v1`}),publishableKey:'sb_publishable_fixture_key'};
const route={origin:{lat:23.1,lon:-82.3,label:'Origen de prueba'},destination:{lat:23.2,lon:-82.4,label:'Destino de prueba'},vehicle:'tricycle',passenger_count:2,points_reviewed:true};
const facts={customer_id:customer,request_key:req,route,platform_price:4000,price_mode:'platform',agreed_price:4000,notes:null};
const q={id:quote,customer_id:customer,request_key:req,origin_text:route.origin.label,destination_text:route.destination.label,origin_point:{lat:route.origin.lat,lon:route.origin.lon},destination_point:{lat:route.destination.lat,lon:route.destination.lon},notes:null,service_code:'passenger',vehicle_category_code:'tricycle',passenger_count:2,price_mode:'platform',expected_price:4000,platform_price:4000,status:'quoted',care_immediate_v2:true,quote_expires_at:'2027-01-01T15:00:00Z'};
const auth=(op,input)=>({approved_by:'Dueño (fixture)',source_reference:'fixture-message-123',intent_sha256:intentDigest(actor,op,input)});
const makeResponse=(body,status=200)=>new Response(JSON.stringify(body),{status,headers:{'Content-Type':'application/json'}});
function fixture(overrides={}) {
  const calls=[];let quoteState={...q};let existing=false;
  const fetchImpl=async(url,opts)=>{
    assert.ok(url.startsWith(origin));assert.equal(opts.redirect,'error');assert.equal(opts.headers.Authorization,`Bearer ${config.accessToken}`);
    const path=new URL(url).pathname;const name=path.startsWith('/functions/')?JSON.parse(opts.body).operation:path.split('/').at(-1);const body=opts.body?JSON.parse(opts.body):null;
    calls.push({name,body,path});
    if(overrides[name])return overrides[name]({body,quoteState,calls});
    switch(name){
      case 'user':return makeResponse({id:actor,role:'authenticated'});
      case 'admin_lookup_marketplace_care_customer':return makeResponse(existing?{found:true,phone:body.target_phone,customer:{id:customer,display_name:'Cliente de prueba',whatsapp_phone:body.target_phone}}:{found:false,phone:body.target_phone});
      case 'admin_register_marketplace_care_customer':existing=true;return makeResponse({found:true,created:true,phone:body.target_phone,customer:{id:customer,display_name:body.target_display_name,whatsapp_phone:body.target_phone}});
      case 'admin_marketplace_care_attested_confirmation_ready':case 'admin_marketplace_care_manual_price_ready':case 'admin_marketplace_dispatch_references_ready':case 'admin_marketplace_scheduled_assignments_ready':return makeResponse(true);
      case 'geocode':return makeResponse({data:[route.origin,{lat:null,lon:null,label:'Mala coincidencia'},route.destination]});
      case 'route_quote':return makeResponse({data:{distance_km:9.2,duration_seconds:1440,prices:{passenger_by_category:{tricycle:{recommended_price:4000}}}}});
      case 'care_route_verify_v2':return makeResponse({data:{verified_route_id:proof,recommended_price:4000,distance_km:9.2,duration_seconds:1440,passenger_count:2,care_immediate_v2:true}});
      case 'admin_prepare_marketplace_whatsapp_quote':quoteState={...q};return makeResponse(quoteState);
      case 'admin_prepare_marketplace_care_manual_quote':quoteState={...q,price_mode:'manual',expected_price:body.target_manual_price,manual_reason:body.target_manual_reason};return makeResponse(quoteState);
      case 'admin_prepare_marketplace_care_corrected_quote':quoteState={...q,id:'22222222-2222-4222-8222-222222222222',request_key:body.target_request_key,origin_text:body.target_origin_text};return makeResponse(quoteState);
      case 'admin_list_marketplace_whatsapp_quotes':return makeResponse(quoteState.status==='published'?[]:[quoteState]);
      case 'admin_mark_marketplace_whatsapp_quote_sent':quoteState.status='sent';return makeResponse(quoteState);
      case 'admin_confirm_marketplace_care_quote_attested':quoteState.status='accepted';return makeResponse(quoteState);
      case 'admin_publish_marketplace_whatsapp_accepted_job':case 'admin_publish_marketplace_care_manual_job':quoteState.status='published';return makeResponse({job_id:job,customer_id:customer,status:'published',final_price:quoteState.expected_price,repeated:false});
      case 'admin_get_marketplace_job_detail':return makeResponse({job:{job_id:job,status:'published',final_price:quoteState.expected_price,currency:'CUP'},service_request:{customer_id:customer,origin_text:route.origin.label,destination_text:route.destination.label,passenger_count:2}});
      case 'admin_get_marketplace_dispatch_reference':return makeResponse('TUK-ABCDE');
      case 'admin_lookup_marketplace_dispatch_reference':return makeResponse({reference:'TUK-ABCDE',entity_kind:'quote',entity_id:quote,job_id:job});
      case 'admin_list_marketplace_scheduled_assignments':return makeResponse([{id:reservation,status:'accepted',driver_id:actor,driver_display_name:'Conductor de prueba',market_job_id:job,price_cup:4000},{id:quote,status:'pending'}]);
      case 'admin_list_marketplace_scheduled_drivers':return makeResponse([{id:actor,display_name:'Conductor de prueba'}]);
      case 'admin_tuktuk_company_profile_v2':return makeResponse({company_id:body.p_company,name:'Empresa de prueba'});
      default:throw new Error(`Unplanned ${name}`);
    }
  };
  return {client:createOpsClient(config,fetchImpl),calls,fetchImpl,setQuote:next=>{quoteState=next;}};
}
const write=(client,op,input)=>client.execute(op,input,auth(op,input));
const reject=async(p,code,uncertain=false)=>assert.rejects(p,e=>e.code===code&&e.uncertain===uncertain);
const prepare={facts};
const confirm={quote_id:quote,facts,confirmation_channel:'phone',confirmation_evidence:'El solicitante confirmó origen, destino, 2 plazas e importe de prueba.',confirmed_facts:true};

test('SDK rejects service role and different actor/project; Auth verification precedes action',async()=>{
  for(const invalid of [{...config,accessToken:jwt({role:'service_role',sub:actor,iss:`${origin}/auth/v1`})},{...config,publishableKey:jwt({role:'service_role',ref:'vvxvnywzgtqhlaqpxyqh'})},{...config,actorId:customer},{...config,projectId:customer}])assert.throws(()=>createOpsClient(invalid,()=>{throw Error('network');}));
  const x=fixture({user:()=>makeResponse({id:customer,role:'authenticated'})});await reject(x.client.execute('lookup-customer',{phone:'55555555'}),'SESSION_IDENTITY_MISMATCH');assert.equal(x.calls.length,1);
});
test('exact intent and owner evidence required; arbitrary RPC and project override blocked',async()=>{
  const x=fixture();await reject(x.client.execute('prepare-quote',prepare),'INVALID_INPUT_FIELDS');
  await reject(x.client.execute('prepare-quote',{facts:{...facts,agreed_price:4500}},auth('prepare-quote',prepare)),'OWNER_AUTHORIZATION_INTENT_MISMATCH');assert.equal(x.calls.length,0);
  await reject(x.client.execute('admin_confirm_marketplace_topup_with_reference',{}),'OPERATION_NOT_ALLOWLISTED');
  await reject(x.client.execute('lookup-customer',{phone:'55555555',target_project_id:customer}),'INVALID_INPUT_FIELDS');assert.ok(!x.calls.some(c=>c.name.startsWith('admin_')));
});
test('lookup/register use matching phone; never creates duplicates or renames existing',async()=>{
  const x=fixture();const input={phone:'55555555',display_name:'Cliente de prueba'};
  const a=await write(x.client,'register-customer',input);assert.equal(a.created,true);const b=await write(x.client,'register-customer',{...input,display_name:'Otro nombre'});assert.equal(b.customer.display_name,input.display_name);assert.equal(x.calls.filter(c=>c.name==='admin_register_marketplace_care_customer').length,1);
});
test('geocode never auto-selects; explicit points and count before canonical quote',async()=>{
  const x=fixture();const geocode=await x.client.execute('geocode',{query:'calle de prueba'});assert.equal(geocode.selection_required,true);assert.equal(geocode.candidates.length,2);
  await reject(x.client.execute('route-quote',{route:{...route,points_reviewed:false}}),'ROUTE_POINTS_MUST_BE_REVIEWED');await reject(x.client.execute('route-quote',{route:{...route,vehicle:'motorcycle'}}),'MOTORCYCLE_ONE_PASSENGER');
  const result=await x.client.execute('route-quote',{route});assert.equal(result.platform_price,4000);const call=x.calls.find(c=>c.name==='route_quote');assert.deepEqual(call.body.pricing,{service_code:'passenger',vehicle_category_code:'tricycle',passenger_count:2,cargo_weight_kg:null,stop_count:0});
});
test('full passenger workflow: quote, actual phone attestation, reproof, published/readback, no messaging',async()=>{
  const x=fixture();const prepared=await write(x.client,'prepare-quote',prepare);assert.equal(prepared.status,'quoted');assert.equal(prepared.passenger_count,2);
  await reject(write(x.client,'publish-quote',{quote_id:quote,facts}),'QUOTE_NOT_ACCEPTED');
  const accepted=await write(x.client,'confirm-quote',confirm);assert.equal(accepted.status,'accepted');
  const result=await write(x.client,'publish-quote',{quote_id:quote,facts});assert.equal(result.job_id,job);assert.equal(result.final_price,4000);
  assert.deepEqual(x.calls.filter(c=>c.name==='care_route_verify_v2').map(c=>c.body.target_passenger_count),[2,2]);
  const acceptedRpc=x.calls.find(c=>c.name==='admin_confirm_marketplace_care_quote_attested');assert.equal(acceptedRpc.body.target_confirmation_channel,'phone');assert.equal(acceptedRpc.body.target_confirmed_facts,true);assert.equal(acceptedRpc.body.target_project_id,PROJECT_ID);assert.ok(!x.calls.some(c=>c.name==='admin_mark_marketplace_whatsapp_quote_sent'));
  await reject(write(x.client,'publish-quote',{quote_id:quote,facts}),'QUOTE_NOT_CURRENT_RECONCILE_REFERENCE');assert.equal(x.calls.filter(c=>c.name==='admin_publish_marketplace_whatsapp_accepted_job').length,1);
});
test('atomic correction uses canonical replace; preserves prior identity and new request key',async()=>{
  const x=fixture();const next={...facts,request_key:reservation};const input={facts:next,old_quote_id:quote,reason:'Corrección autorizada'};
  const result=await write(x.client,'correct-quote',input);assert.equal(result.request_key,reservation);const rpc=x.calls.find(c=>c.name==='admin_prepare_marketplace_care_corrected_quote');assert.equal(rpc.body.target_old_quote_id,quote);assert.equal(rpc.body.target_request_key,reservation);assert.equal(rpc.body.target_manual_price,null);assert.ok(!x.calls.some(c=>c.name==='admin_prepare_marketplace_whatsapp_quote'));
});
test('manual price uses separate RPC and proof; comfort cannot silently become ordinary car',async()=>{
  const x=fixture();const f={...facts,price_mode:'manual',agreed_price:3900,manual_reason:'Autorizado por titular'};await write(x.client,'prepare-quote',{facts:f});assert.equal(x.calls.find(c=>c.name==='admin_prepare_marketplace_care_manual_quote').body.target_manual_price,3900);
  await write(x.client,'confirm-quote',{...confirm,facts:f});const out=await write(x.client,'publish-quote',{quote_id:quote,facts:f});assert.equal(out.final_price,3900);assert.ok(x.calls.some(c=>c.name==='admin_publish_marketplace_care_manual_job'));
  await reject(write(x.client,'prepare-quote',{facts:{...f,route:{...route,vehicle:'comfort'}}}),'MANUAL_PRICE_NOT_ALLOWED');
});
test('repricing, stale facts or proof mismatch prevent any downstream write',async()=>{
  let x=fixture({route_quote:()=>makeResponse({data:{distance_km:9,duration_seconds:1440,prices:{passenger_by_category:{tricycle:{recommended_price:4100}}}}})});await reject(write(x.client,'prepare-quote',prepare),'CARE_PRICE_CHANGED');assert.ok(!x.calls.some(c=>c.name.includes('admin_prepare')));
  x=fixture({care_route_verify_v2:()=>makeResponse({data:{verified_route_id:proof,recommended_price:4000,passenger_count:1,care_immediate_v2:true,distance_km:9,duration_seconds:1440}})});await reject(write(x.client,'prepare-quote',prepare),'CARE_ROUTE_VERIFICATION_FAILED');assert.ok(!x.calls.some(c=>c.name.includes('admin_prepare')));
  x=fixture();await reject(write(x.client,'confirm-quote',{...confirm,facts:{...facts,notes:'new'}}),'SAVED_QUOTE_FACTS_CHANGED');assert.ok(!x.calls.some(c=>c.name.includes('admin_confirm')));
});
test('literal ACEPTO requires independently verified send and canonical server ambiguity gate',async()=>{
  const x=fixture();await reject(write(x.client,'confirm-quote',{...confirm,confirmation_channel:'whatsapp',confirmation_evidence:'ACEPTO'}),'CARE_BARE_ACCEPTANCE_REQUIRES_WHATSAPP_SENT');
  await write(x.client,'mark-sent',{quote_id:quote,facts,delivery_evidence:'fixture-entregado-123'});await write(x.client,'confirm-quote',{...confirm,confirmation_channel:'whatsapp',confirmation_evidence:'ACEPTO'});
  const y=fixture({admin_confirm_marketplace_care_quote_attested:()=>makeResponse({code:'22023',message:'CARE_BARE_ACCEPTANCE_AMBIGUOUS'},400)});y.setQuote({...q,status:'sent'});await reject(write(y.client,'confirm-quote',{...confirm,confirmation_channel:'whatsapp',confirmation_evidence:'ACEPTO'}),'CARE_BARE_ACCEPTANCE_AMBIGUOUS');
});
test('timeout or undecodable mutation never retried; uncertain carries idempotency key',async()=>{
  const x=fixture({admin_prepare_marketplace_whatsapp_quote:()=>{throw new Error('timeout');}});
  await assert.rejects(write(x.client,'prepare-quote',prepare),e=>e.code==='WRITE_OUTCOME_UNKNOWN_RECONCILE_FIRST'&&e.requestKey===req&&e.uncertain);assert.equal(x.calls.filter(c=>c.name==='admin_prepare_marketplace_whatsapp_quote').length,1);
  const y=fixture({admin_publish_marketplace_whatsapp_accepted_job:()=>makeResponse({gateway:'timeout'},504)});y.setQuote({...q,status:'accepted'});await reject(write(y.client,'publish-quote',{quote_id:quote,facts}),'WRITE_OUTCOME_UNKNOWN_RECONCILE_FIRST',true);assert.equal(y.calls.filter(c=>c.name==='admin_publish_marketplace_whatsapp_accepted_job').length,1);
});
test('recovery and references are exact; reservation read only and limited to chosen ID',async()=>{
  const x=fixture();const r=await x.client.execute('recover-quote',{facts});assert.equal(r.id,quote);assert.equal(await write(x.client,'ensure-reference',{entity_id:quote,entity_kind:'quote'}),'TUK-ABCDE');assert.equal((await x.client.execute('reference-status',{reference:'TUK-ABCDE'})).job_id,job);
  const read=await x.client.execute('reservation-status',{reservation_id:reservation});assert.equal(read.driver_user_id,actor);assert.equal(read.market_job_id,job);assert.equal(read.status,'accepted');assert.ok(!Array.isArray(read));assert.equal((await x.client.execute('reservation-drivers',{vehicle:'tricycle'}))[0].driver_user_id,actor);
  assert.equal((await x.client.execute('company-profile',{company_id:customer})).company_id,customer);assert.ok(x.calls.some(c=>c.body?.p_project===PROJECT_ID));
});
test('CLI entrypoint with mocked network: plan, execute and no secret output',async()=>{
  const x=fixture();let out='',err='';const env={VRIXORA_OPS_ACTOR_ID:actor,VRIXORA_OPS_PROJECT_ID:PROJECT_ID,VRIXORA_OPS_ACCESS_TOKEN:config.accessToken,VRIXORA_OPS_PUBLISHABLE_KEY:config.publishableKey};
  const run=(op,value)=>runCli({argv:[op],env,stdin:Readable.from([JSON.stringify(value)]),stdout:{write:s=>out+=s},stderr:{write:s=>err+=s},fetchImpl:x.fetchImpl});
  assert.equal(await run('plan',{operation:'prepare-quote',input:prepare}),0);assert.equal(x.calls.length,0);const digest=JSON.parse(out).intent_sha256;out='';
  assert.equal(await run('prepare-quote',{input:prepare,authorization:{approved_by:'Dueño fixture',source_reference:'fixture-ref',intent_sha256:digest}}),0);assert.equal(JSON.parse(out).result.id,quote);assert.ok(!out.includes(config.accessToken));assert.equal(err,'');
  assert.ok(catalog.domains.some(d=>d.module.includes('Billeteras')&&d.ready.join(',')==='driver-wallet'));
});
test('failed v2 readiness is terminal, no legacy or mutation; comfort readiness and independent price checked',async()=>{
  const disabled=fixture({admin_marketplace_care_attested_confirmation_ready:()=>makeResponse(false)});await reject(write(disabled.client,'prepare-quote',prepare),'CARE_IMMEDIATE_V2_NOT_READY');assert.equal(disabled.calls.length,2);
  const cRoute={...route,vehicle:'comfort'};const x=fixture({admin_get_marketplace_comfort_settings:()=>makeResponse({enabled:true,ready:true,runtime_certified:true,tariff_active:true,eligible_count:3}),list_marketplace_published_modalities_v2:()=>makeResponse([{service_code:'passenger',vehicle_category_code:'comfort'}]),route_quote:()=>makeResponse({data:{distance_km:9,duration_seconds:1400,prices:{passenger_by_category:{comfort:{recommended_price:5200,currency:'CUP',pricing_vehicle_category_code:'comfort',pricing_breakdown:{vehicle_category_code:'comfort'}}}}}})});
  const out=await x.client.execute('route-quote',{route:cRoute});assert.equal(out.platform_price,5200);assert.equal(x.calls.find(c=>c.name==='route_quote').body.comfort_client_capable,true);
  const y=fixture({admin_get_marketplace_comfort_settings:()=>makeResponse({enabled:false}),list_marketplace_published_modalities_v2:()=>makeResponse([])});await reject(y.client.execute('route-quote',{route:cRoute}),'CARE_COMFORT_UNAVAILABLE');assert.ok(!y.calls.some(c=>c.name==='route_quote'));
});
test('proof readback after publication failure returns uncertainty rather than another job',async()=>{
  const x=fixture({admin_get_marketplace_job_detail:()=>makeResponse({job:{job_id:job,status:'published',final_price:9999,currency:'CUP'},service_request:{}})});x.setQuote({...q,status:'accepted'});await reject(write(x.client,'publish-quote',{quote_id:quote,facts}),'WRITE_OUTCOME_UNKNOWN_RECONCILE_FIRST',true);assert.equal(x.calls.filter(c=>c.name==='admin_publish_marketplace_whatsapp_accepted_job').length,1);
});

test('company contact uses revision and project scope, verifies exact readback and rejects stale versions',async()=>{
  let profile={company_id:customer,name:'Company',contract_version:2,contact:{version:1,email:'old@example.test',whatsapp:'+5355555555'}};
  const x=fixture({
    admin_tuktuk_company_profile_v2:({body})=>{assert.equal(body.p_project,PROJECT_ID);return makeResponse(profile);},
    admin_tuktuk_company_profile_contact_v2:({body})=>{assert.deepEqual(body,{p_project:PROJECT_ID,p_company:customer,p_expected:1,p_email:'new@example.test',p_phone:'+5355555556'});profile={...profile,contact:{version:2,email:body.p_email,whatsapp:body.p_phone}};return makeResponse({company_id:customer,...profile.contact});}
  });
  const i={company_id:customer,expected_version:1,email:'new@example.test',phone:'55555556'};
  assert.equal((await write(x.client,'company-contact',i)).contact.version,2);
  await reject(write(x.client,'company-contact',i),'STALE_VERSION');
  assert.equal(x.calls.filter(c=>c.name==='admin_tuktuk_company_profile_contact_v2').length,1);
});
test('manual company term revision never uses automated agreement RPC; exact integer cents and readback',async()=>{
  let p={company_id:customer,contract_version:2,manual_terms:{version:1,driver_usd_cents:200,agency_usd_cents:50,helper_cup_cents:300000}};
  const x=fixture({
    admin_tuktuk_company_profile_v2:()=>makeResponse(p),
    admin_tuktuk_company_manual_terms_v2:({body})=>{assert.equal(body.p_key,req);p={...p,manual_terms:{version:2,driver_usd_cents:body.p_driver,agency_usd_cents:body.p_agency,helper_cup_cents:body.p_helper}};return makeResponse({company_id:customer,version:2});}
  });
  await reject(write(x.client,'company-contract-terms',{company_id:customer,expected_version:2,gross_usd_cents:250,commission_bps:2000,helper_cup_cents:300000}),'USE_MANUAL_TERMS_OR_ACTIVE_AGREEMENT');
  const i={company_id:customer,expected_version:1,request_key:req,driver_usd_cents:210,agency_usd_cents:50,helper_cup_cents:300000,reason:'Cambio acordado'};
  assert.equal((await write(x.client,'company-manual-terms',i)).manual_terms.driver_usd_cents,210);
  assert.equal(x.calls.filter(c=>c.name==='admin_tuktuk_company_contract_terms_v2').length,0);
});
test('journal closes corrected eight deliveries with no invented payment or reason; financial edit requires evidence and note',async()=>{
  let d={id:reservation,version:2,assigned:8,assigned_original:10,assignment_confirmed:true,delivered:null,not_performed:null,closed:false,cancelled:false,agency_usd_cents:50,driver_usd_cents:200,helper_cup_cents:300000,agency_received_usd_cents:null,driver_paid_usd_cents:null,helper_paid_cup_cents:null};
  const x=fixture({
    admin_tuktuk_company_profile_v2:()=>makeResponse({company_id:customer}),
    tuktuk_company_manual_days_v1:({body})=>{assert.deepEqual(body,{p_project:PROJECT_ID,p_company:customer});return makeResponse([d]);},
    tuktuk_company_manual_record_v1:({body})=>{assert.equal(body.p_note,'');d={...d,version:3,delivered:body.p_delivered,not_performed:body.p_not_performed,closed:body.p_closed};return makeResponse(3);}
  });
  const i={company_id:customer,journal_id:reservation,expected_version:2,request_key:req,delivered:8,not_performed:0,closed:true,agency_received_usd_cents:null,driver_paid_usd_cents:null,helper_paid_cup_cents:null,note:'',financial_evidence:null};
  await reject(write(x.client,'company-record-journal',{...i,delivered:7}),'JOURNAL_COUNTS_OR_CLOSED');
  await reject(write(x.client,'company-record-journal',{...i,agency_received_usd_cents:400}),'INVALID_TEXT');
  const r=await write(x.client,'company-record-journal',i);assert.equal(r.closed,true);assert.equal(r.assigned_original,10);assert.equal(r.agency_received_usd_cents,null);
  assert.equal(x.calls.filter(c=>c.name==='tuktuk_company_manual_record_v1').length,1);
});
test('driver summary strips private profile details, wallet uses existing financial gate only and does not infer debt',async()=>{
  const x=fixture({
    admin_get_marketplace_driver_360:()=>makeResponse({driver:{user_id:customer,project_id:PROJECT_ID,status:'active',private:'secret'},account:{id:customer,display_name:'Driver',private:'secret'},jobs_summary:{total:2},ratings:{count:1},incidents:0}),
    admin_get_marketplace_driver_financial_360:()=>makeResponse({wallet:{real_balance:1955.15,promotional_balance:0,real_reserved_balance:1633.2,promotional_reserved_balance:0,real_available_balance:321.95,promotional_available_balance:0},topups:[{private:'secret'}]})
  });
  const a=await x.client.execute('driver-summary',{driver_id:customer});assert.ok(!JSON.stringify(a).includes('secret'));
  const w=await x.client.execute('driver-wallet',{driver_id:customer});assert.equal(w.wallet.real_available_balance,321.95);assert.equal(w.credit_debt_not_available_in_projection,true);assert.ok(!JSON.stringify(w).includes('secret'));
});
test('scheduled reservation uses server UTC and Havana civil time, exact price and route readback; no radar or duplicate',async()=>{
  const f={customer_id:customer,driver_id:actor,vehicle:'tricycle',pickup_at:'2027-01-02T16:00:00.000Z',pickup_local:'2027-01-02T12:00',price_cup:6799,origin:route.origin,destination:route.destination,duration_minutes:32,notes:'Dos pasajeros',points_reviewed:true};
  let r;
  const x=fixture({
    marketplace_server_time_v1:({body})=>{assert.deepEqual(body,{});return makeResponse('2027-01-01T12:00:00Z');},
    admin_create_marketplace_scheduled_assignment:({body})=>{assert.equal(body.p_project_id,PROJECT_ID);assert.equal(body.p_price_cup,6799);assert.equal(body.p_pickup_at,'2027-01-02T16:00:00.000Z');r={id:reservation,project_id:PROJECT_ID,status:'pending',customer_id:customer,driver_id:actor,vehicle_code:'tricycle',pickup_at:body.p_pickup_at,pickup_local:'2027-01-02 12:00',price_cup:6799,origin_text:f.origin.label,destination_text:f.destination.label,origin_lat:f.origin.lat,origin_lng:f.origin.lon,destination_lat:f.destination.lat,destination_lng:f.destination.lon,duration_minutes:32,notes:f.notes,route_verified:false,customer_confirmed:false};return makeResponse({id:reservation,status:'pending'});},
    admin_list_marketplace_scheduled_assignments:()=>makeResponse(r?[r]:[]),
    care_scheduled_route_verify_v1:({body})=>{assert.equal(body.reservation_id,reservation);r.route_verified=true;return makeResponse({data:{verified_route_id:proof}});},
    admin_record_marketplace_scheduled_customer_confirmation:({body})=>{assert.equal(body.p_price_cup,6799);r.customer_confirmed=true;return makeResponse({reservation_id:reservation,channel:'phone'});}
  });
  await reject(write(x.client,'reservation-create',{facts:{...f,pickup_at:'2027-01-02T17:00:00Z'},request_key:req}),'HAVANA_PICKUP_MISMATCH');
  const result=await write(x.client,'reservation-create',{facts:f,request_key:req});assert.equal(result.status,'pending');
  const cf={reservation_id:reservation,facts:f,channel:'phone',confirmation_evidence:'El cliente confirmó el servicio exacto'};
  await reject(write(x.client,'reservation-confirm-customer',cf),'RESERVATION_CONFIRMATION_NOT_READY');
  assert.equal((await write(x.client,'reservation-verify-route',{reservation_id:reservation,facts:f})).route_verified,true);
  assert.equal((await write(x.client,'reservation-confirm-customer',cf)).customer_confirmed,true);
  await reject(x.client.execute('reservation-cancel',{}),'OPERATION_NOT_ALLOWLISTED');
  await reject(x.client.execute('admin_cancel_assisted_marketplace_job',{}),'OPERATION_NOT_ALLOWLISTED');
});

test('delegated transport uses exact static gateways and refuses unmapped operations without fallback',async()=>{
  const calls=[];
  const fetchImpl=async(url,opts)=>{
    const endpoint=new URL(url).pathname.split('/').at(-1),body=opts.body?JSON.parse(opts.body):null;calls.push({endpoint,body});
    if(endpoint==='user')return makeResponse({id:actor,role:'authenticated'});
    if(endpoint==='vrixora_delegated_transport_call_v1'){
      if(body.p_action==='customer-lookup')return makeResponse({found:false,phone:body.p_args.target_phone});
      if(body.p_action==='care-ready')return makeResponse(false);
      if(body.p_action==='reservation-ready')return makeResponse(false);
    }
    if(endpoint==='vrixora_delegated_read_call_v1'){
      assert.equal(body.p_project,PROJECT_ID);assert.equal(body.p_authorization_ref,undefined);
      if(body.p_action==='ride-overview')return makeResponse({drivers_active:3});
      if(body.p_action==='ride-radar')return makeResponse({status:'yes',impacts:[]});
      if(body.p_action==='ride-reference-ready')return makeResponse(true);
      if(body.p_action==='ride-reference')return makeResponse({reference:'TUK-ABCDE',entity_kind:'job',entity_id:job,job_id:job});
    }
    if(endpoint==='vrixora_delegated_operator_call_v1'){
      assert.equal(body.p_project,PROJECT_ID);assert.equal(body.p_action,'company-profile');assert.deepEqual(body.p_args,{p_company:customer});
      assert.match(body.p_request,/^[0-9a-f-]{36}$/);
      return makeResponse({company_id:customer,name:'Empresa'});
    }
    throw Error('unexpected direct call');
  };
  const client=createOpsClient({...config,transportMode:'delegated-v1'},fetchImpl);
  assert.equal((await client.execute('company-profile',{company_id:customer})).name,'Empresa');
  assert.equal((await client.execute('lookup-customer',{phone:'55555555'})).found,false);
  await reject(client.execute('geocode',{query:'direccion'}),'CARE_IMMEDIATE_V2_NOT_READY');
  await reject(client.execute('reservation-status',{reservation_id:reservation}),'SCHEDULED_ASSIGNMENTS_NOT_READY');
  assert.equal((await client.execute('overview',{})).drivers_active,3);
  assert.equal((await client.execute('radar',{job_id:job})).status,'yes');
  assert.equal((await client.execute('reference-status',{reference:'TUK-ABCDE'})).job_id,job);
  await reject(client.execute('reservation-cancel',{}),'OPERATION_NOT_ALLOWLISTED');
  assert.equal(calls.filter(c=>c.endpoint!=='user').length,8);
});

test('delegated write persists only authorization reference on gateway receipt, not owner credentials',async()=>{
 let profile={company_id:customer,contract_version:1,name:'Before'};
 const calls=[];const fetchImpl=async(url,opts)=>{
  const endpoint=new URL(url).pathname.split('/').at(-1),body=opts.body?JSON.parse(opts.body):null;
  if(endpoint==='user')return makeResponse({id:actor,role:'authenticated'});
  assert.equal(endpoint,'vrixora_delegated_operator_call_v1');calls.push(body);
  if(body.p_action==='company-profile'){assert.equal(body.p_authorization_ref,undefined);return makeResponse(profile);}
  assert.equal(body.p_action,'company-rename');assert.equal(body.p_authorization_ref,'fixture-message-123');
  profile={...profile,contract_version:2,name:body.p_args.p_name};return makeResponse({company_id:customer,version:2});
 };
 const client=createOpsClient({...config,transportMode:'delegated-v1'},fetchImpl);
 assert.equal((await write(client,'company-rename',{company_id:customer,expected_version:1,name:'After'})).name,'After');
 assert.equal(calls.filter(c=>c.p_action==='company-rename').length,1);
});
