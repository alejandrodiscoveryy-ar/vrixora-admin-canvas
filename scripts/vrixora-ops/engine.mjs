import { isPublishedCareComfort, isExactComfortPrice, isExactComfortProof } from '../../src/lib/marketplace-care-comfort.mjs';
import { OpsError, UUID, PROJECT_ID } from './contracts.mjs';
import { phase2Reads, phase2Writes, executePhase2 } from './phase2.mjs';
export { OpsError, PROJECT_ID };
const VEHICLES = ['motorcycle','bicitaxi','tricycle','light_car','comfort'];
export const WRITES = new Set([...phase2Writes,'ensure-reference','register-customer','prepare-quote','correct-quote','mark-sent','confirm-quote','publish-quote','direct-assign']);
export const READS = new Set([...phase2Reads,'identify','lookup-customer','geocode','route-quote','quote-status','recover-quote','job-status','reference-status','reservation-status','reservation-drivers','overview','radar','company-profile','direct-drivers']);
const fail = (code, options) => { throw new OpsError(code,options); };
const obj = (v) => v && typeof v === 'object' && !Array.isArray(v);
function keys(v, required, optional=[]) {
  if (!obj(v) || required.some(x=>!Object.hasOwn(v,x)) || Object.keys(v).some(x=>!required.includes(x)&&!optional.includes(x))) fail('INVALID_INPUT_FIELDS');
  return v;
}
function s(v,min=1,max=240) { if (typeof v!=='string'||v!==v.trim()||v.length<min||v.length>max||/[\x00-\x1f\x7f]/.test(v)) fail('INVALID_TEXT'); return v; }
function id(v) { if (typeof v!=='string'||!UUID.test(v)) fail('INVALID_ID'); return v.toLowerCase(); }
function cents(v) {
  if (typeof v!=='number' && (typeof v!=='string'||!/^\d+(\.\d{1,2})?$/.test(v))) fail('INVALID_AMOUNT');
  const n=Number(v);const c=Math.round(n*100);if(!Number.isSafeInteger(c)||c<=0||Math.abs(n*100-c)>1e-5)fail('INVALID_AMOUNT');return c;
}
function price(v) { return cents(v)/100; }
function phone(v) { let p=s(v,8,30).replace(/[\s()-]/g,'');if(/^5\d{7}$/.test(p))p='+53'+p;else if(/^535\d{7}$/.test(p))p='+'+p;if(!/^\+[1-9]\d{7,14}$/.test(p))fail('INVALID_PHONE');return p; }
function point(v, labelRequired=true) {
  keys(v,['lat','lon',...(labelRequired?['label']:[])],labelRequired?[]:['label']);
  if(typeof v.lat!=='number'||typeof v.lon!=='number'||!Number.isFinite(v.lat)||!Number.isFinite(v.lon)||Math.abs(v.lat)>90||Math.abs(v.lon)>180)fail('INVALID_COORDINATES');
  return {lat:v.lat,lon:v.lon,...(labelRequired?{label:s(v.label,3,500)}:{})};
}
const eqPoint=(a,b)=>a?.lat===b?.lat&&a?.lon===b?.lon;
function route(v) {
  keys(v,['origin','destination','vehicle','passenger_count','points_reviewed']);
  const origin=point(v.origin),destination=point(v.destination);
  if(v.points_reviewed!==true||eqPoint(origin,destination))fail('ROUTE_POINTS_MUST_BE_REVIEWED');
  if(!VEHICLES.includes(v.vehicle)||!Number.isInteger(v.passenger_count)||v.passenger_count<1||v.passenger_count>64)fail('INVALID_PASSENGERS_OR_VEHICLE');
  if(v.vehicle==='motorcycle'&&v.passenger_count!==1)fail('MOTORCYCLE_ONE_PASSENGER');
  return {origin,destination,vehicle:v.vehicle,passenger_count:v.passenger_count,points_reviewed:true};
}
function facts(v) {
  keys(v,['customer_id','request_key','route','platform_price','price_mode','agreed_price','notes'],['manual_reason']);
  const r=route(v.route),platform=price(v.platform_price),agreed=price(v.agreed_price);
  if(!['manual','platform'].includes(v.price_mode)||(!v.notes && v.notes!==null))fail('INVALID_PRICE_MODE_OR_NOTES');
  if(v.price_mode==='platform'&&(agreed!==platform||v.manual_reason!==undefined))fail('PLATFORM_PRICE_MUST_MATCH');
  if(v.price_mode==='manual'&&(r.vehicle==='comfort'||!Number.isInteger(agreed)||agreed>100000))fail('MANUAL_PRICE_NOT_ALLOWED');
  return {customer_id:id(v.customer_id),request_key:id(v.request_key),route:r,platform_price:platform,price_mode:v.price_mode,agreed_price:agreed,notes:v.notes===null?null:s(v.notes,1,500),...(v.price_mode==='manual'?{manual_reason:s(v.manual_reason,3,240)}:{})};
}
export function stable(v) {
  if (Array.isArray(v))return '['+v.map(stable).join(',')+']';
  if (obj(v))return '{'+Object.keys(v).sort().map(k=>JSON.stringify(k)+':'+stable(v[k])).join(',')+'}';
  if(v===undefined||typeof v==='function'||(typeof v==='number'&&!Number.isFinite(v)))fail('INVALID_JSON');return JSON.stringify(v);
}
const serverPrice=(v)=>price(v);
function requireQuoteMatch(q,f,quoteId) {
  if(!obj(q)||!UUID.test(q.id??'')||(quoteId&&q.id!==quoteId)||q.customer_id!==f.customer_id||q.request_key!==f.request_key||q.service_code!=='passenger'||q.vehicle_category_code!==f.route.vehicle||q.passenger_count!==f.route.passenger_count||q.care_immediate_v2!==true||!eqPoint(q.origin_point,f.route.origin)||!eqPoint(q.destination_point,f.route.destination)||q.origin_text!==f.route.origin.label||q.destination_text!==f.route.destination.label||(q.notes??null)!==f.notes||q.price_mode!==f.price_mode||serverPrice(q.expected_price)!==f.agreed_price) fail('SAVED_QUOTE_FACTS_CHANGED');
  if(f.price_mode==='manual'&&(serverPrice(q.platform_price)!==f.platform_price||q.manual_reason!==f.manual_reason))fail('MANUAL_QUOTE_FACTS_CHANGED');
  if(f.price_mode==='platform'&&q.platform_price!=null&&serverPrice(q.platform_price)!==f.platform_price)fail('PLATFORM_QUOTE_FACTS_CHANGED');
  return q;
}
const quoteSummary=q=>({id:q.id,request_key:q.request_key,customer_id:q.customer_id,status:q.status,from:q.origin_text,to:q.destination_text,origin_point:q.origin_point,destination_point:q.destination_point,vehicle:q.vehicle_category_code,passenger_count:q.passenger_count,price_mode:q.price_mode,agreed_price:price(q.expected_price),platform_price:q.platform_price==null?null:price(q.platform_price),manual_reason:q.manual_reason??null,notes:q.notes??null,expires_at:q.quote_expires_at,care_immediate_v2:q.care_immediate_v2===true});
function customerSummary(row,p) {
  if(!obj(row)||row.phone!==p||typeof row.found!=='boolean')fail('CUSTOMER_LOOKUP_MISMATCH');
  if(!row.found&&!row.created&&!row.customer)return {found:false,phone:p};
  if(!obj(row.customer)||row.customer.whatsapp_phone!==p||!UUID.test(row.customer.id??''))fail('CUSTOMER_IDENTITY_MISMATCH');
  return {found:true,created:row.created===true,customer:{id:id(row.customer.id),display_name:s(row.customer.display_name,2,200),whatsapp_phone:p}};
}

/** @param {{actorId:string,projectId:string,accessToken:string,publishableKey:string}} config @param {typeof fetch} fetchImpl */
export function createOpsEngine({t,actorId,transportMode,authorize}) {
  const actor=id(actorId);
  async function gate(r,manual=false) {
    if(await t.rpc('admin_marketplace_care_attested_confirmation_ready')!==true)fail('CARE_IMMEDIATE_V2_NOT_READY');
    if(manual&&await t.rpc('admin_marketplace_care_manual_price_ready')!==true)fail('MANUAL_PRICE_NOT_READY');
    if(r?.vehicle==='comfort') {
      if(transportMode==='delegated-v1')fail('DELEGATED_COMFORT_NOT_AVAILABLE');
      const settings=await t.rpc('admin_get_marketplace_comfort_settings');const modalities=await t.rpc('list_marketplace_published_modalities_v2');
      if(!isPublishedCareComfort(settings,modalities))fail('CARE_COMFORT_UNAVAILABLE');
    }
  }
  const slimPoint=({lat,lon})=>({lat,lon});
  async function routeQuote(r) {
    const root=await t.gateway('route_quote',{...(r.vehicle==='comfort'?{comfort_client_capable:true}:{}),origin:slimPoint(r.origin),destination:slimPoint(r.destination),pricing:{service_code:'passenger',vehicle_category_code:r.vehicle,passenger_count:r.passenger_count,cargo_weight_kg:null,stop_count:0}});
    const fare=root?.prices?.passenger_by_category?.[r.vehicle];
    if(r.vehicle==='comfort'&&!isExactComfortPrice(fare))fail('CARE_COMFORT_PRICE_MISMATCH');
    if(!Number.isFinite(Number(root?.distance_km))||Number(root.distance_km)<=0||!Number.isFinite(Number(root?.duration_seconds))||Number(root.duration_seconds)<=0)fail('ROUTE_UNAVAILABLE');
    return {distance_km:Number(root.distance_km),duration_seconds:Number(root.duration_seconds),platform_price:serverPrice(fare?.recommended_price),currency:'CUP',route:r};
  }
  async function proof(f,ownerReference) {
    // Do not substitute a stored/stale fare or a different route. Requote and verify now.
    const quoted=await routeQuote(f.route);if(quoted.platform_price!==f.platform_price)fail('CARE_PRICE_CHANGED');
    const p=await t.gateway('care_route_verify_v2',{target_service_code:'passenger',target_vehicle_category_code:f.route.vehicle,target_origin_point:slimPoint(f.route.origin),target_destination_point:slimPoint(f.route.destination),target_cargo_weight_kg:null,target_passenger_count:f.route.passenger_count},ownerReference);
    if(p?.care_immediate_v2!==true||!UUID.test(p?.verified_route_id??'')||serverPrice(p.recommended_price)!==f.platform_price||p.passenger_count!==f.route.passenger_count||!Number.isFinite(Number(p.distance_km))||Number(p.distance_km)<=0||!Number.isFinite(Number(p.duration_seconds))||Number(p.duration_seconds)<=0)fail('CARE_ROUTE_VERIFICATION_FAILED');
    if(f.route.vehicle==='comfort'&&!isExactComfortProof(p,f.route.passenger_count))fail('CARE_COMFORT_PROOF_MISMATCH');
    return id(p.verified_route_id);
  }
  async function loadQuote(quoteId) {
    const rows=await t.rpc('admin_list_marketplace_whatsapp_quotes');if(!Array.isArray(rows))fail('INVALID_SERVER_RESPONSE');
    const q=rows.find(row=>row?.id===quoteId);
    // The canonical query only returns 30 current unpublished quotes. An absent
    // row does NOT imply a failed publish. Reconcile by reference or Admin first.
    if(!q)fail('QUOTE_NOT_CURRENT_RECONCILE_REFERENCE');return q;
  }
  async function job(jobId,f) {
    const r=await t.rpc('admin_get_marketplace_job_detail',{target_job_id:id(jobId)});
    if(r?.job?.job_id!==jobId)fail('JOB_ID_MISMATCH');
    const sr=r.service_request??{};
    if(f&&(serverPrice(r.job.final_price)!==f.agreed_price||sr.customer_id!==f.customer_id||sr.origin_text!==f.route.origin.label||sr.destination_text!==f.route.destination.label||sr.passenger_count!==f.route.passenger_count||r.job.currency!=='CUP'))fail('JOB_FACTS_MISMATCH');
    return {job_id:r.job.job_id,status:r.job.status,final_price:price(r.job.final_price),currency:r.job.currency,expires_at:r.job.expires_at,driver_user_id:r.assignment?.driver_user_id??null,vehicle_id:r.assignment?.vehicle_id??null,scheduled_for:sr.scheduled_for??null,passenger_count:sr.passenger_count??null,origin:sr.origin_text??null,destination:sr.destination_text??null,commission_reserved:r.financial?.amount??null,commission_status:r.financial?.reservation_status??null};
  }
  async function execute(op, input={}, authorization) {
    if(!READS.has(op)&&!WRITES.has(op))fail('OPERATION_NOT_ALLOWLISTED');
    if(!obj(input))fail('INVALID_INPUT_FIELDS');
    // Snapshot before hashing/awaiting, avoiding mutable caller input TOCTOU.
    input=JSON.parse(stable(input));
    if(WRITES.has(op))authorize(authorization,actor,op,input);
    await t.verifyActor();
    if(phase2Reads.includes(op)||phase2Writes.includes(op))return executePhase2(op,input,{t,keys,id,s,phone,point,eqPoint,fail,obj,PROJECT_ID,ownerReference:authorization?.source_reference});
    if(op==='identify'){keys(input,[]);return {actor_id:actor,project_id:PROJECT_ID};}
    if(op==='lookup-customer'||op==='register-customer'){
      keys(input,op==='lookup-customer'?['phone']:['phone','display_name']);
      const p=phone(input.phone);const existing=customerSummary(await t.rpc('admin_lookup_marketplace_care_customer',{target_phone:p}),p);
      if(op==='lookup-customer'||existing.found)return existing;const name=s(input.display_name,2,120);
      const result=await t.rpc('admin_register_marketplace_care_customer',{target_phone:p,target_display_name:name},undefined,authorization?.source_reference);
      try{return customerSummary(result,p);}catch{fail('WRITE_OUTCOME_UNKNOWN_RECONCILE_FIRST',{uncertain:true});}
    }
    if(op==='geocode'){
      keys(input,['query']);if(transportMode==='delegated-v1')await gate(null);const rows=await t.gateway('geocode',{query:s(input.query,3,500)});if(!Array.isArray(rows))fail('INVALID_SERVER_RESPONSE');
      return {candidates:rows.flatMap(row=>{try{if(row?.lat==null||row?.lon==null||row.lat===''||row.lon==='')return [];return [point({lat:Number(row.lat),lon:Number(row.lon),label:row.label})];}catch{return [];}}).slice(0,5),selection_required:true};
    }
    if(op==='route-quote') {keys(input,['route']);const r=route(input.route);await gate(r);return routeQuote(r);}
    if(op==='quote-status') {keys(input,['quote_id']);return quoteSummary(await loadQuote(id(input.quote_id)));}
    if(op==='recover-quote') {keys(input,['facts']);const f=facts(input.facts);const rows=await t.rpc('admin_list_marketplace_whatsapp_quotes');if(!Array.isArray(rows))fail('INVALID_SERVER_RESPONSE');const q=rows.find(row=>row?.request_key===f.request_key);if(!q)fail('QUOTE_NOT_CURRENT_RECONCILE_REFERENCE');return quoteSummary(requireQuoteMatch(q,f));}
    if(op==='direct-drivers'||op==='direct-assign'){
      keys(input,op==='direct-drivers'?['job_id']:['job_id','driver_id','vehicle_id','expected_price','channel','driver_confirmation_evidence','driver_confirmed','request_key']);
      const jid=id(input.job_id);
      if(await t.rpc('admin_marketplace_direct_assignment_ready_v1')!==true)fail('DIRECT_ASSIGNMENT_NOT_READY');
      const before=await job(jid);
      if(before.status!=='published'||before.driver_user_id!==null||before.scheduled_for!==null)fail('DIRECT_JOB_NOT_AVAILABLE');
      const candidates=await t.rpc('admin_list_marketplace_direct_assignment_drivers_v1',{target_job_id:jid});
      if(!Array.isArray(candidates))fail('INVALID_SERVER_RESPONSE');
      if(op==='direct-drivers')return {job:before,candidates:candidates.map(c=>({driver_id:id(c.driver_id),vehicle_id:s(c.vehicle_id,1,240),display_name:s(c.display_name,1,200),vehicle_label:c.vehicle_label??null}))};
      const driver=id(input.driver_id),vehicle=s(input.vehicle_id,1,240),expected=price(input.expected_price),key=id(input.request_key);
      if(expected!==before.final_price||input.driver_confirmed!==true||!['phone','whatsapp','in_person'].includes(input.channel)||!candidates.some(c=>c.driver_id===driver&&c.vehicle_id===vehicle))fail('DIRECT_DRIVER_OR_PRICE_NOT_CONFIRMED');
      const evidence=s(input.driver_confirmation_evidence,12,240);
      const saved=await t.rpc('admin_assign_marketplace_job_attested_v1',{target_job_id:jid,target_driver_user_id:driver,target_vehicle_id:vehicle,target_expected_price:expected,target_confirmation_channel:input.channel,target_confirmation_evidence:evidence,target_driver_confirmed:true,target_idempotency_key:key},key,authorization?.source_reference);
      try{if(saved?.job_id!==jid||saved.driver_user_id!==driver||saved.vehicle_id!==vehicle||price(saved.final_price)!==expected)fail('DIRECT_RESULT_MISMATCH');const checked=await job(jid);if(checked.driver_user_id!==driver||checked.vehicle_id!==vehicle||checked.final_price!==expected||checked.status==='published')fail('DIRECT_RESULT_MISMATCH');return checked;}catch{fail('WRITE_OUTCOME_UNKNOWN_RECONCILE_FIRST',{uncertain:true,requestKey:key});}
    }
    if(op==='job-status') {keys(input,['job_id']);return job(id(input.job_id));}
    if(op==='reference-status') {
      keys(input,['reference']);if(!/^TUK-[2-9A-HJ-NP-Z]{5}$/.test(input.reference))fail('INVALID_REFERENCE');
      if(await t.rpc('admin_marketplace_dispatch_references_ready')!==true)fail('REFERENCE_LOOKUP_NOT_READY');
      const m=await t.rpc('admin_lookup_marketplace_dispatch_reference',{target_reference:input.reference});
      if(m===null)return null;
      if(m?.reference!==input.reference||!UUID.test(m.entity_id??'')||!['quote','open_offer','assignment','job','request'].includes(m.entity_kind)||(m.job_id!=null&&!UUID.test(m.job_id)))fail('REFERENCE_MISMATCH');
      return {reference:m.reference,entity_kind:m.entity_kind,entity_id:m.entity_id,job_id:m.job_id??null};
    }
    if(op==='ensure-reference') {keys(input,['entity_kind','entity_id']);if(!['quote','open_offer','assignment','job','request'].includes(input.entity_kind))fail('INVALID_REFERENCE_KIND');if(await t.rpc('admin_marketplace_dispatch_references_ready')!==true)fail('REFERENCE_LOOKUP_NOT_READY');const r=await t.rpc('admin_get_marketplace_dispatch_reference',{target_entity_kind:input.entity_kind,target_entity_id:id(input.entity_id)});if(r!==null&&!/^TUK-[2-9A-HJ-NP-Z]{5}$/.test(r))fail('REFERENCE_MISMATCH');return r;}
    if(op==='reservation-status'||op==='reservation-drivers') {
      keys(input,op==='reservation-status'?['reservation_id']:['vehicle']);
      if(await t.rpc('admin_marketplace_scheduled_assignments_ready')!==true)fail('SCHEDULED_ASSIGNMENTS_NOT_READY');
      if(op==='reservation-drivers'){
        if(!VEHICLES.slice(0,4).includes(input.vehicle))fail('INVALID_VEHICLE');const rows=await t.rpc('admin_list_marketplace_scheduled_drivers',{p_vehicle_code:input.vehicle});
        if(!Array.isArray(rows))fail('INVALID_SERVER_RESPONSE');return rows.map(({driver_user_id,display_name,id,vehicle_code})=>({driver_user_id:driver_user_id??id,display_name,vehicle_code:vehicle_code??input.vehicle}));
      }
      const rid=id(input.reservation_id);const rows=await t.rpc('admin_list_marketplace_scheduled_assignments');if(!Array.isArray(rows))fail('INVALID_SERVER_RESPONSE');const r=rows.find(row=>row?.id===rid);if(!r)fail('RESERVATION_NOT_IN_RESULTS');
      return {id:r.id,status:r.status,driver_user_id:r.driver_id,driver_display_name:r.driver_display_name,customer_id:r.customer_id,market_job_id:r.market_job_id??null,pickup_at:r.pickup_at,pickup_local:r.pickup_local,price_cup:r.price_cup,origin_text:r.origin_text,destination_text:r.destination_text,route_verified:r.route_verified,customer_confirmed:r.customer_confirmed};
    }
    if(op==='overview'){keys(input,[]);return t.rpc('admin_get_marketplace_overview');}
    if(op==='radar'){keys(input,['job_id']);return t.rpc('admin_get_marketplace_job_radar_analysis',{target_job_id:id(input.job_id)});}
    if(op==='company-profile'){keys(input,['company_id']);const company=id(input.company_id);const r=await t.rpc('admin_tuktuk_company_profile_v2',{p_company:company});if(r?.company_id!==company)fail('COMPANY_ID_MISMATCH');return r;}
    // All writes below bind the exact confirmed facts, request key and (where appropriate) prior quote.
    if(op==='prepare-quote'||op==='correct-quote') {
      keys(input,op==='correct-quote'?['facts','old_quote_id','reason']:['facts']);const f=facts(input.facts),manual=f.price_mode==='manual';
      await gate(f.route,manual);
      const routeId=await proof(f,authorization?.source_reference), args={target_customer_id:f.customer_id,target_request_key:f.request_key,target_verified_route_id:routeId,target_expected_price:f.platform_price,target_origin_text:f.route.origin.label,target_destination_text:f.route.destination.label,target_notes:f.notes};
      let name;
      if(op==='correct-quote') {name='admin_prepare_marketplace_care_corrected_quote';const old=id(input.old_quote_id);const prior=await loadQuote(old);if(prior.customer_id!==f.customer_id||prior.request_key===f.request_key)fail('CORRECTION_CUSTOMER_OR_KEY_MISMATCH');Object.assign(args,{target_old_quote_id:old,target_price_mode:f.price_mode,target_manual_price:manual?f.agreed_price:null,target_manual_reason:manual?f.manual_reason:null,target_reason:s(input.reason,3,240)});}
      else {name=manual?'admin_prepare_marketplace_care_manual_quote':'admin_prepare_marketplace_whatsapp_quote';if(manual)Object.assign(args,{target_manual_price:f.agreed_price,target_manual_reason:f.manual_reason});}
      const saved=await t.rpc(name,args,f.request_key,authorization?.source_reference);
      try{return quoteSummary(requireQuoteMatch(saved,f));}catch{fail('WRITE_OUTCOME_UNKNOWN_RECONCILE_FIRST',{uncertain:true,requestKey:f.request_key});}
    }
    keys(input,op==='mark-sent'?['quote_id','facts','delivery_evidence']:op==='confirm-quote'?['quote_id','facts','confirmation_channel','confirmation_evidence','confirmed_facts']:['quote_id','facts']);
    const f=facts(input.facts),quoteId=id(input.quote_id),manual=f.price_mode==='manual';await gate(f.route,manual);
    const q=requireQuoteMatch(await loadQuote(quoteId),f,quoteId);
    if(op==='mark-sent') {
      s(input.delivery_evidence,5,240); // external delivery must be independently verified; this is not a send.
      if(q.status!=='quoted')fail('QUOTE_NOT_QUOTED');
      const saved=await t.rpc('admin_mark_marketplace_whatsapp_quote_sent',{target_quote_id:quoteId},f.request_key,authorization?.source_reference);
      try{requireQuoteMatch(saved,f,quoteId);if(saved.status!=='sent')fail('QUOTE_TRANSITION_MISMATCH');return quoteSummary(saved);}catch{fail('WRITE_OUTCOME_UNKNOWN_RECONCILE_FIRST',{uncertain:true,requestKey:f.request_key});}
    }
    if(op==='confirm-quote') {
      if(!['quoted','sent'].includes(q.status)||input.confirmed_facts!==true||!['phone','whatsapp','in_person'].includes(input.confirmation_channel))fail('ATTESTED_ACCEPTANCE_REQUIRED');
      const evidence=s(input.confirmation_evidence,5,240);
      if(evidence.toUpperCase().replace(/[^\p{L}\p{N}]/gu,'')==='ACEPTO'&&(input.confirmation_channel!=='whatsapp'||q.status!=='sent'))fail('CARE_BARE_ACCEPTANCE_REQUIRES_WHATSAPP_SENT');
      const saved=await t.rpc('admin_confirm_marketplace_care_quote_attested',{target_quote_id:quoteId,target_confirmation_channel:input.confirmation_channel,target_confirmation_evidence:evidence,target_confirmed_facts:true},f.request_key,authorization?.source_reference);
      try{requireQuoteMatch(saved,f,quoteId);if(saved.status!=='accepted')fail('QUOTE_TRANSITION_MISMATCH');return quoteSummary(saved);}catch{fail('WRITE_OUTCOME_UNKNOWN_RECONCILE_FIRST',{uncertain:true,requestKey:f.request_key});}
    }
    if(op==='publish-quote') {
      if(q.status!=='accepted')fail('QUOTE_NOT_ACCEPTED');
      const proofId=await proof(f,authorization?.source_reference);
      const saved=await t.rpc(manual?'admin_publish_marketplace_care_manual_job':'admin_publish_marketplace_whatsapp_accepted_job',{target_quote_id:quoteId,target_verified_route_id:proofId},f.request_key,authorization?.source_reference);
      try{
        if(!obj(saved)||!UUID.test(saved.job_id??'')||saved.customer_id!==f.customer_id||(saved.repeated!==true&&serverPrice(saved.final_price)!==f.agreed_price))fail('PUBLISH_RESPONSE_MISMATCH');
        const checked=await job(id(saved.job_id),f);return {...checked,repeated:saved.repeated===true};
      }catch{fail('WRITE_OUTCOME_UNKNOWN_RECONCILE_FIRST',{uncertain:true,requestKey:f.request_key});}
    }
    fail('OPERATION_NOT_ALLOWLISTED');
  }
  return Object.freeze({execute});
}
