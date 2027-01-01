// Narrow wrappers for checked RPC contracts. All execution passes the SDK actor and approval gates.
export const phase2Reads=['company-contract-history','company-journals','driver-summary','driver-wallet','server-time'];
export const phase2Writes=['company-rename','company-contact','company-contract-terms','company-manual-terms','company-adjust-journal','company-record-journal','reservation-create','reservation-verify-route','reservation-confirm-customer'];
export async function executePhase2(op,input,{t,keys,id,s,phone,point,eqPoint,fail,obj,PROJECT_ID,ownerReference}) {
  const integer=(n,min,max=Number.MAX_SAFE_INTEGER)=>{if(!Number.isSafeInteger(n)||n<min||n>max)fail('INVALID_INTEGER');return n;};
  const nullable=(n,min,max)=>n===null?null:integer(n,min,max);
  const readProfile=async(company)=>{const p=await t.rpc('admin_tuktuk_company_profile_v2',{p_company:company});if(p?.company_id!==company)fail('COMPANY_ID_MISMATCH');return p;};
  const rows=async(name,body)=>{const r=await t.rpc(name,body);if(!Array.isArray(r))fail('INVALID_SERVER_RESPONSE');return r;};
  const unknown=(key)=>fail('WRITE_OUTCOME_UNKNOWN_RECONCILE_FIRST',{uncertain:true,requestKey:key});
  const after=async(fn,key)=>{try{return await fn();}catch{unknown(key);}};
  const same=(a,b)=>a===b;
  const versions=(val,expected)=>{if(val!==expected)fail('STALE_VERSION');};
  // No workstation wall clock: same conservative server-clock window as Admin UI.
  async function serverTime(){
    const start=performance.now(),value=await t.rpc('marketplace_server_time_v1'),end=performance.now(),rtt=end-start;
    if(typeof value!=='string'||!/^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d+)?(?:Z|[+-]\d\d:\d\d)$/.test(value)||!Number.isFinite(Date.parse(value))||!Number.isFinite(rtt)||rtt<0||rtt>5000)fail('SERVER_CLOCK_UNAVAILABLE');
    return {server_time:value,upper_bound_ms:Date.parse(value)+rtt,received:end};
  }
  function havanaLocal(ms) {
    // IANA 2026f extended interval matches existing scheduled-assignment projection.
    if(ms>=Date.parse('2026-11-01T05:00:00Z')&&ms<Date.parse('2027-11-07T05:00:00Z'))return new Date(ms-4*3600000).toISOString().slice(0,16);
    const parts=Object.fromEntries(new Intl.DateTimeFormat('en-CA',{timeZone:'America/Havana',year:'numeric',month:'2-digit',day:'2-digit',hour:'2-digit',minute:'2-digit',hourCycle:'h23'}).formatToParts(ms).map(({type,value})=>[type,value]));
    return parts.year+'-'+parts.month+'-'+parts.day+'T'+parts.hour+':'+parts.minute;
  }
  function pickup(input){
    const iso=s(input.pickup_at,20,30),local=s(input.pickup_local,16,16);
    if(!/^\d{4}-\d\d-\d\dT\d\d:\d\d:00(?:\.0{1,3})?(?:Z|[+-]\d\d:\d\d)$/.test(iso)||!/^\d{4}-\d\d-\d\dT\d\d:\d\d$/.test(local)||!Number.isFinite(Date.parse(iso))||havanaLocal(Date.parse(iso))!==local)fail('HAVANA_PICKUP_MISMATCH');
    return new Date(iso).toISOString();
  }
  async function future(iso){const c=await serverTime();const now=c.upper_bound_ms+performance.now()-c.received;
    if(Date.parse(iso)<=now||Date.parse(iso)>now+180*86400000)fail('SCHEDULED_PICKUP_NOT_FUTURE');}
  if(op==='server-time'){keys(input,[]);const c=await serverTime();return {server_time:c.server_time,havana_local:havanaLocal(c.upper_bound_ms)};}
  if(op==='driver-summary'||op==='driver-wallet'){
    keys(input,['driver_id']);const driver=id(input.driver_id);
    const r=await t.rpc('admin_get_marketplace_driver_360',{target_driver_user_id:driver});
    if(r?.driver?.user_id!==driver||r.driver.project_id!==PROJECT_ID||r.account?.id!==driver)fail('DRIVER_ID_MISMATCH');
    if(op==='driver-summary')return {driver_id:driver,display_name:r.account.display_name,status:r.driver.status,jobs_summary:r.jobs_summary,ratings:r.ratings,incidents:r.incidents};
    // Existing payments.manage gate is mandatory; never grant it automatically.
    const result=await t.rpc('admin_get_marketplace_driver_financial_360',{target_driver_user_id:driver});
    const wallet=result?.wallet;if(!obj(wallet))fail('INVALID_SERVER_RESPONSE');
    const fields=['real_balance','promotional_balance','real_reserved_balance','promotional_reserved_balance','real_available_balance','promotional_available_balance'];
    if(fields.some(k=>wallet[k]===null||wallet[k]===undefined||!Number.isFinite(Number(wallet[k]))))fail('INVALID_SERVER_RESPONSE');
    return {driver_id:driver,currency:'CUP',wallet:Object.fromEntries(fields.map(k=>[k,Number(wallet[k])])),credit_debt_not_available_in_projection:true};
  }
  if(op.startsWith('company-')){
    const company=id(input.company_id);
    const profile=await readProfile(company);
    const body={p_company:company};
    const journalRows=async()=>rows('tuktuk_company_manual_days_v1',body);
    const history=async()=>rows('tuktuk_company_contract_history',body);
    if(op==='company-contract-history'){keys(input,['company_id']);return {company_id:company,contracts:await history()};}
    if(op==='company-journals'){keys(input,['company_id'],['journal_id']);const data=await journalRows();if(input.journal_id){const r=data.find(x=>x.id===id(input.journal_id));if(!r)fail('JOURNAL_NOT_IN_RESULTS');return {company_id:company,journals:[r],may_be_truncated:true};}return {company_id:company,journals:data,may_be_truncated:true};}
    if(op==='company-rename'||op==='company-contact'||op==='company-contract-terms'||op==='company-manual-terms'){
      const expected=integer(input.expected_version,0);let rpc,args,match,key;const base={...body,p_expected:expected};
      if(op==='company-rename'){
        keys(input,['company_id','expected_version','name']);versions(profile.contract_version,expected);const name=s(input.name,1,70);
        rpc='admin_tuktuk_company_profile_rename_v2';args={...base,p_name:name};match=p=>p.name===name&&[expected,expected+1].includes(p.contract_version);
      }else if(op==='company-contact'){
        keys(input,['company_id','expected_version','email','phone']);versions(profile.contact?.version??0,expected);const email=s(input.email,3,320).toLowerCase(),p=phone(input.phone);if(!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email))fail('INVALID_EMAIL');
        rpc='admin_tuktuk_company_profile_contact_v2';args={...base,p_email:email,p_phone:p};match=x=>x.contact?.email===email&&x.contact?.whatsapp===p&&[expected,expected+1].includes(x.contact?.version);
      }else if(op==='company-contract-terms'){
        keys(input,['company_id','expected_version','gross_usd_cents','commission_bps','helper_cup_cents']);versions(profile.contract_version,expected);if(profile.manual_terms||profile.access?.enabled===true)fail('USE_MANUAL_TERMS_OR_ACTIVE_AGREEMENT');
        const g=integer(input.gross_usd_cents,1,1000000),b=integer(input.commission_bps,0,10000),h=integer(input.helper_cup_cents,0,100000000);
        rpc='admin_tuktuk_company_contract_terms_v2';args={...base,p_gross:g,p_commission:b,p_helper:h};match=async p=>{const c=(await history())[0];return [expected,expected+1].includes(p.contract_version)&&c?.version===p.contract_version&&c.usd_cents===g&&c.commission_bps===b&&c.helper_cup_cents===h;};
      }else{
        keys(input,['company_id','expected_version','request_key','driver_usd_cents','agency_usd_cents','helper_cup_cents','reason']);versions(profile.manual_terms?.version,expected);key=id(input.request_key);
        const d=integer(input.driver_usd_cents,1,1000000),a=integer(input.agency_usd_cents,0,1000000),h=integer(input.helper_cup_cents,0,100000000);if(d+a>1000000)fail('INVALID_AMOUNT');
        rpc='admin_tuktuk_company_manual_terms_v2';args={...base,p_key:key,p_driver:d,p_agency:a,p_helper:h,p_reason:s(input.reason,8,300)};match=p=>[expected,expected+1].includes(p.manual_terms?.version)&&p.manual_terms.driver_usd_cents===d&&p.manual_terms.agency_usd_cents===a&&p.manual_terms.helper_cup_cents===h;
      }
      const saved=await t.rpc(rpc,args,key,ownerReference);
      return after(async()=>{if(saved?.company_id!==company||![expected,expected+1].includes(saved.version))fail('SAVE_MISMATCH');const p=await readProfile(company);if(!await match(p)||(op==='company-contact'?p.contact?.version:op==='company-manual-terms'?p.manual_terms?.version:p.contract_version)!==saved.version)fail('SAVE_MISMATCH');return p;},key);
    }
    // Journals: exact day and revision; manual register only, never transfers.
    const adj=op==='company-adjust-journal';
    keys(input,adj?['company_id','journal_id','expected_version','request_key','assigned','reason']:['company_id','journal_id','expected_version','request_key','delivered','not_performed','closed','agency_received_usd_cents','driver_paid_usd_cents','helper_paid_cup_cents','note','financial_evidence']);
    const day=id(input.journal_id),key=id(input.request_key),expected=integer(input.expected_version,0);
    const before=(await journalRows()).find(x=>x.id===day);if(!before)fail('JOURNAL_NOT_IN_RESULTS');versions(before.version,expected);if(before.cancelled)fail('JOURNAL_CANCELLED');
    const base={...body,p_day:day,p_key:key,p_expected:expected};let args,match;
    if(adj){
      const assigned=integer(input.assigned,1,500);if(before.closed||assigned<(before.delivered??0)+(before.not_performed??0))fail('JOURNAL_ASSIGNMENT_INVALID');
      args={...base,p_assigned:assigned,p_reason:s(input.reason,8,300)};
      match=x=>x.assigned===assigned&&x.assigned_original===(before.assigned_original??before.assigned)&&x.assignment_confirmed===true&&['delivered','not_performed','closed','agency_received_usd_cents','driver_paid_usd_cents','helper_paid_cup_cents'].every(k=>same(x[k],before[k]));
    }else{
      const d=nullable(input.delivered,0,500),m=nullable(input.not_performed,0,500),closed=input.closed;
      if(typeof closed!=='boolean'||(d??0)+(m??0)>before.assigned||(closed&&(d===null||m===null||d+m!==before.assigned))||(before.closed&&(!closed||before.delivered!==d||before.not_performed!==m)))fail('JOURNAL_COUNTS_OR_CLOSED');
      const a=nullable(input.agency_received_usd_cents,0,(d??0)*before.agency_usd_cents),r=nullable(input.driver_paid_usd_cents,0,(d??0)*before.driver_usd_cents),h=nullable(input.helper_paid_cup_cents,0,before.helper_cup_cents);
      const paymentChanged=a!==before.agency_received_usd_cents||r!==before.driver_paid_usd_cents||h!==before.helper_paid_cup_cents;
      const note=s(input.note,0,300);if(paymentChanged){s(input.financial_evidence,5,240);if(!note)fail('FINANCIAL_AUDIT_NOTE_REQUIRED');}else if(input.financial_evidence!==null)fail('UNEXPECTED_FINANCIAL_EVIDENCE');
      args={...base,p_delivered:d,p_not_performed:m,p_closed:closed,p_agency:a,p_driver:r,p_helper:h,p_note:note};
      match=x=>x.assigned===before.assigned&&x.delivered===d&&x.not_performed===m&&x.closed===closed&&x.agency_received_usd_cents===a&&x.driver_paid_usd_cents===r&&x.helper_paid_cup_cents===h;
    }
    const saved=await t.rpc(adj?'tuktuk_company_manual_adjust_assignment_v1':'tuktuk_company_manual_record_v1',args,key,ownerReference);
    return after(async()=>{const x=(await journalRows()).find(x=>x.id===day);if(saved!==expected+1||x?.version!==saved||!match(x))fail('SAVE_MISMATCH');return x;},key);
  }
  if(op.startsWith('reservation-')){
    if(await t.rpc('admin_marketplace_scheduled_assignments_ready')!==true)fail('SCHEDULED_ASSIGNMENTS_NOT_READY');
    const list=async()=>rows('admin_list_marketplace_scheduled_assignments',{}),load=async(rid)=>{const r=(await list()).find(x=>x.id===rid);if(!r||r.project_id!==PROJECT_ID)fail('RESERVATION_NOT_IN_RESULTS');return r;};
    const match=(r,f)=>r.customer_id===f.customer_id&&r.driver_id===f.driver_id&&r.vehicle_code===f.vehicle&&r.price_cup===f.price_cup&&Date.parse(r.pickup_at)===Date.parse(f.pickup_at)&&r.pickup_local===f.pickup_local.replace('T',' ')&&r.origin_text===f.origin.label&&r.destination_text===f.destination.label&&Number(r.origin_lat)===f.origin.lat&&Number(r.origin_lng)===f.origin.lon&&Number(r.destination_lat)===f.destination.lat&&Number(r.destination_lng)===f.destination.lon&&r.duration_minutes===f.duration_minutes&&(r.notes??null)===f.notes;
    const facts=(f)=>{keys(f,['customer_id','driver_id','vehicle','pickup_at','pickup_local','price_cup','origin','destination','duration_minutes','notes','points_reviewed']);const a=point(f.origin),b=point(f.destination);
      if(f.points_reviewed!==true||eqPoint(a,b)||!['motorcycle','bicitaxi','tricycle','light_car'].includes(f.vehicle))fail('INVALID_RESERVATION_ROUTE');
      for(const p of [a,b])if(p.lat<18||p.lat>24.5||p.lon< -85.5||p.lon> -73||p.label.length>240)fail('INVALID_RESERVATION_ROUTE');
      return {...f,customer_id:id(f.customer_id),driver_id:id(f.driver_id),origin:a,destination:b,pickup_at:pickup(f),price_cup:integer(f.price_cup,1,100000),duration_minutes:integer(f.duration_minutes,5,720),notes:f.notes===null?null:s(f.notes,1,500)};};
    if(op==='reservation-create'){
      keys(input,['facts','request_key']);const f=facts(input.facts),key=id(input.request_key);
      // Private scheduled API has no passenger_count; notes must carry any passenger details. Never call it for immediate service.
      const eligible=await rows('admin_list_marketplace_scheduled_drivers',{p_vehicle_code:f.vehicle});if(!eligible.some(x=>x.id===f.driver_id))fail('DRIVER_NOT_ELIGIBLE');
      await future(f.pickup_at);
      const saved=await t.rpc('admin_create_marketplace_scheduled_assignment',{p_customer_id:f.customer_id,p_driver_id:f.driver_id,p_origin_text:f.origin.label,p_origin_lat:f.origin.lat,p_origin_lng:f.origin.lon,p_destination_text:f.destination.label,p_destination_lat:f.destination.lat,p_destination_lng:f.destination.lon,p_vehicle_code:f.vehicle,p_pickup_at:f.pickup_at,p_duration_minutes:f.duration_minutes,p_price_cup:f.price_cup,p_notes:f.notes,p_idempotency_key:key},key,ownerReference);
      return after(async()=>{const r=await load(id(saved?.id));if(!match(r,f)||r.status!=='pending')fail('SAVE_MISMATCH');return r;},key);
    }
    const isConfirm=op==='reservation-confirm-customer';
    keys(input,['reservation_id','facts',...(isConfirm?['channel','confirmation_evidence']:[])]);
    const rid=id(input.reservation_id),f=facts(input.facts),r=await load(rid);if(!match(r,f))fail('RESERVATION_FACTS_CHANGED');
    if(r.status!=='pending'||r.market_job_id!=null)fail('RESERVATION_NOT_PENDING');
    await future(f.pickup_at);
    if(isConfirm){
      if(r.route_verified!==true||r.customer_confirmed!==false||!['phone','whatsapp','sms','in_person'].includes(input.channel))fail('RESERVATION_CONFIRMATION_NOT_READY');s(input.confirmation_evidence,5,240);
      const saved=await t.rpc('admin_record_marketplace_scheduled_customer_confirmation',{p_reservation_id:rid,p_price_cup:f.price_cup,p_pickup_at:f.pickup_at,p_channel:input.channel},undefined,ownerReference);
      return after(async()=>{const x=await load(rid);if(saved?.reservation_id!==rid||saved.channel!==input.channel||!match(x,f)||x.customer_confirmed!==true)fail('SAVE_MISMATCH');return x;});
    }
    if(r.route_verified!==false)fail('RESERVATION_VERIFICATION_NOT_READY');
    const saved=await t.gateway('care_scheduled_route_verify_v1',{reservation_id:rid},ownerReference);
    return after(async()=>{id(saved?.verified_route_id);const x=await load(rid);if(!match(x,f)||x.route_verified!==true)fail('SAVE_MISMATCH');return x;});
  }
  fail('OPERATION_NOT_ALLOWLISTED');
}
