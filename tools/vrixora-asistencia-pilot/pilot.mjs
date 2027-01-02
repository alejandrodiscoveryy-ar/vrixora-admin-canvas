import {interpretManualWhatsAppMessage} from '../../src/lib/marketplace-whatsapp-manual.mjs';

// Dormant synthetic pilot only. No imports for database, messaging, or network.
const phone = /^\+535\d{7}$/;
const services = new Set(['passenger','courier','cargo']);
const vehicles = new Set(['motorcycle','bicitaxi','tricycle','light_car']);
const point = p => Number.isFinite(p?.lat) && p.lat >= 18 && p.lat <= 24.5 &&
  Number.isFinite(p?.lon) && p.lon >= -85.5 && p.lon <= -73;
const same = (a,b) => a.lat === b.lat && a.lon === b.lon;
const opaque = value => typeof value === 'string' && /^[\w-]{1,128}$/.test(value);

export function createSyntheticAsistencia({
  environment, projectId, operator, ports, clock = Date.now,
} = {}) {
  if (environment !== 'synthetic' || !opaque(projectId) || !opaque(operator?.id) ||
      operator.projectId !== projectId || !Array.isArray(operator.capabilities) ||
      !operator.capabilities.includes('asistencia.pilot') || !ports) throw Error('PILOT_DENIED');
  const scope = Object.freeze({projectId,operatorId:operator.id});
  const canCreate = operator.capabilities.includes('asistencia.customer.create');
  let session, customer, quote, sentAt, preparedAt, operations, busy=false;
  const active = () => {
    if (!session) throw Error('INTAKE_REQUIRED');
    return session;
  };
  const guard = fn => async (...args) => {
    if (busy) throw Error('ACTION_IN_PROGRESS');
    busy=true;
    try { return await fn(...args); } finally { busy=false; }
  };
  const usableCustomer = record => record && opaque(record.id) && record.phone === active().sender;
  const current = status => {
    if (!quote || quote.status !== status || quote.expiresAt <= clock()) throw Error('QUOTE_STALE_OR_WRONG_STATE');
    return quote;
  };
  const safeQuote = q => ({status:q.status,reference:q.reference,priceCup:q.priceCup,expiresAt:q.expiresAt});

  return Object.freeze({
    intake:guard(async ({raw,sender,chatId})=>{
      if (session || !phone.test(sender ?? '') || !opaque(chatId) || typeof raw !== 'string' ||
          raw.length < 1 || raw.length > 2000) throw Error('INVALID_INTAKE');
      const {origin,destination,service,vehicle,clientName,clientPhone}=interpretManualWhatsAppMessage(raw);
      if (clientPhone && clientPhone !== sender) throw Error('CONTACT_REQUIRES_MANUAL_REVIEW');
      const missing = Object.entries({origin,destination,service,vehicle})
        .filter(([,value])=>!value).map(([name])=>name);
      if (service === 'cargo') missing.push('cargoWeightKg');
      // The message yields hints only; verified pins and chosen service are required separately.
      session = {origin,destination,service,vehicle,clientName,sender,chatId};
      return {origin,destination,service,vehicle,missing,next:'confirm_route_and_customer'};
    }),
    lookupCustomer:guard(async ()=>{
      const record=await ports.lookupCustomer(scope,{phone:active().sender});
      if (record && !usableCustomer(record)) throw Error('CUSTOMER_SCOPE_MISMATCH');
      customer=record || undefined;
      return {found:!!customer};
    }),
    createCustomer:guard(async ({confirmed,name=active().clientName}={})=>{
      if (!canCreate || confirmed !== true || typeof name !== 'string' ||
          name.trim().length < 2 || name.trim().length > 100 || customer) throw Error('CUSTOMER_CREATE_DENIED');
      const record=await ports.registerCustomer(scope,{phone:active().sender,name:name.trim()});
      if (!usableCustomer(record)) throw Error('CUSTOMER_SCOPE_MISMATCH');
      customer=record;
      return {found:true};
    }),
    prepare:guard(async ({confirmed,origin,destination,service,vehicle,cargoWeightKg,requestKey}={})=>{
      if (!customer || quote || confirmed !== true || !opaque(requestKey)
          || !services.has(service) || !vehicles.has(vehicle)
          || !point(origin?.point) || !point(destination?.point) || same(origin.point,destination.point)
          || [origin.label,destination.label].some(x=>typeof x !== 'string' || !x.trim() || x.length > 240)
          || (service==='cargo' && (!Number.isFinite(cargoWeightKg) || cargoWeightKg <= 0 || cargoWeightKg > 10000))) {
        throw Error('CONFIRM_ROUTE_AND_CUSTOMER');
      }
      const route=await ports.verifyRoute(scope,{origin:origin.point,destination:destination.point,service,vehicle,
        cargoWeightKg:service==='cargo'?cargoWeightKg:null});
      if (!opaque(route?.id) || !Number.isFinite(route.distanceKm) || route.distanceKm <= 0 ||
          !Number.isFinite(route.priceCup) || route.priceCup <= 0) throw Error('OFFICIAL_ROUTE_OR_PRICE_UNAVAILABLE');
      const draft=await ports.prepareQuote(scope,{customerId:customer.id,requestKey,routeProofId:route.id,
        expectedPriceCup:route.priceCup,origin:origin.label,destination:destination.label});
      if (!opaque(draft?.id) || !opaque(draft.reference) || draft.status !== 'quoted' ||
          draft.priceCup !== route.priceCup || !Number.isFinite(draft.expiresAt) || draft.expiresAt <= clock()) {
        throw Error('QUOTE_NOT_VERIFIED');
      }
      quote={...safeQuote(draft),id:draft.id};
      preparedAt=clock();
      operations={customerId:customer.id,origin:origin.label,destination:destination.label,
        service,vehicle,routeProofId:route.id,distanceKm:route.distanceKm};
      return {...safeQuote(quote),distanceKm:route.distanceKm};
    }),
    markSent:guard(async ({approved,evidenceId}={})=>{
      const q=current('quoted');
      if (approved !== true || !opaque(evidenceId)) throw Error('OUTBOUND_EVIDENCE_REQUIRED');
      const e=await ports.observeMessage(scope,evidenceId);
      if (e?.channel !== 'whatsapp' || e.direction !== 'outbound' ||
          e.chatId !== active().chatId || e.counterparty !== active().sender ||
          e.reference !== q.reference || e.priceCup !== q.priceCup || !Number.isFinite(e.at) ||
          e.at < preparedAt || e.at > clock() || e.at >= q.expiresAt || e.id !== evidenceId) throw Error('OUTBOUND_EVIDENCE_MISMATCH');
      current('quoted');
      const result=await ports.markQuoteSent(scope,{quoteId:q.id});
      if (result?.id !== q.id || result.status !== 'sent') throw Error('SEND_NOT_RECORDED');
      sentAt=e.at;
      quote={...q,status:'sent'};
      return safeQuote(quote);
    }),
    accept:guard(async ({evidenceId}={})=>{
      const q=current('sent');
      if (!opaque(evidenceId)) throw Error('ACCEPTANCE_EVIDENCE_REQUIRED');
      const e=await ports.observeMessage(scope,evidenceId);
      // Only explicit acceptance of the exact reference and official amount, from the verified same chat.
      const text='ACEPTO '+q.reference+' '+q.priceCup+' CUP';
      if (e?.channel !== 'whatsapp' || e.direction !== 'inbound' ||
          e.chatId !== active().chatId || e.counterparty !== active().sender ||
          e.text?.trim() !== text || !Number.isFinite(e.at) || e.at <= sentAt ||
          e.at > clock() || e.at >= q.expiresAt || e.id !== evidenceId) throw Error('ACCEPTANCE_EVIDENCE_MISMATCH');
      current('sent');
      const result=await ports.confirmQuote(scope,{quoteId:q.id,excerpt:text});
      if (result?.id !== q.id || result.status !== 'accepted') throw Error('ACCEPTANCE_NOT_RECORDED');
      quote={...q,status:'accepted'};
      return {...safeQuote(quote),readyForExistingPublish:{...operations,quoteId:q.id,reference:q.reference,priceCup:q.priceCup}};
    }),
  });
}
