import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {runInNewContext} from 'node:vm';
import {interpretManualWhatsAppMessage} from '../../src/lib/marketplace-whatsapp-manual.mjs';

const source = readFileSync(new URL('../../src/features/admin/MarketplaceCustomerCareWorkspace.tsx',import.meta.url),'utf8');
const ownHandler = name => {
  // Execute exact small UI callback bodies, not an imitation of their state changes.
  // Test-only extraction: if Admin refactors the callbacks, fail and review this fixture.
  const start = source.indexOf('  const '+name+' = ');
  const body = source.indexOf('=> {',start)+4;
  const end = source.indexOf('\n  };',body);
  assert.ok(start>=0 && body>start && end>body);
  return source.slice(body,end);
};
const handset={shopId:'test-whatsapp-tuktuk',channel:'whatsapp',kind:'direct',sender:'+5350000001',
  chatId:'test-chat-1',messageId:'test-message-1',text:'Origen: Punto A\nDestino: Punto B\nServicio: triciclo'};
const phone=/^\+535\d{7}$/;
const id=/^[a-zA-Z0-9_-]{1,128}$/;

function fixture(){
  const seen=new Map(),state={},scope='test-whatsapp-tuktuk';
  const set=k=>v=>{state[k]=v;};
  const ctx={interpretManualWhatsAppMessage,toast:{info(){},error(){throw Error('unexpected toast');}},
    onPhone:set('phone'),editStop:(kind,v)=>set(kind)(v),invalidateRequest(){state.invalidated=true;},
    parsePoint:(p)=>p,setClientPhone:set('phone'),setOrigin:set('origin'),setDestination:set('destination'),
    setPoint(){},pointVersion:{current:{origin:0,destination:0}}};
  const fields={ClientName:'name',Notes:'notes',Service:'service',Vehicle:'vehicle',
    PreferredContact:'preferredContact',WhatsappMode:'whatsappMode',Registered:'registered',
    OriginPoint:'originPoint',DestinationPoint:'destinationPoint',CargoWeight:'weight',
    Suggestions:'suggestions',Quote:'routeQuote',QuoteError:'routeError',Published:'publishedState',
    WhatsappQuote:'savedQuote',RequestKey:'quoteKey',WhatsappOpened:'opened',
    AcceptanceExcerpt:'excerpt',AcceptanceReviewed:'reviewed'};
  for (const [name,key] of Object.entries(fields)) ctx['set'+name]=set(key);
  function receive(envelope){
    const {shopId,channel,kind,sender,chatId,messageId,text}=envelope;
    if(shopId!==scope || channel!=='whatsapp' || kind!=='direct' || !phone.test(sender ?? '') ||
      !id.test(chatId ?? '') || !id.test(messageId ?? '') || typeof text!=='string' ||
      !text.trim() || text.length>2000) throw Error('ENVELOPE_DENIED');
    const parsed=interpretManualWhatsAppMessage(text);
    if(parsed.clientPhone && parsed.clientPhone!==sender) throw Error('CONTACT_REQUIRES_REVIEW');
    if(seen.has(messageId)) return {duplicate:true};
    // Simulate the operator opening Asistencia, seeding the verified sender and using
    // “Mensaje recibido” → Detectar datos. No phone lookup or write occurs here.
    runInNewContext('(function () { onPhone(verifiedSender); '+ownHandler('extractWhatsAppMessage')+' })()',
      {...ctx,verifiedSender:sender,whatsappRawMessage:text});
    seen.set(messageId,{sender,chatId});
    return {duplicate:false};
  }
  function resume({operatorSelected,context,quote,expectedQuoteId,expectedRequestKey}){
    const original=seen.get(context.messageId);
    // Synthetic association only: the operator selects the saved quote; an actual provider
    // message ID is not in the current quote schema and cannot prove this binding by itself.
    if(operatorSelected!==true || context.shopId!==scope || !original ||
       context.chatId!==original.chatId || context.sender!==original.sender ||
       quote.whatsapp_phone!==original.sender || quote.id!==expectedQuoteId || quote.request_key!==expectedRequestKey) {
      throw Error('QUOTE_LINK_REQUIRES_REVIEW');
    }
    runInNewContext('(function () {'+ownHandler('recoverWhatsAppQuote')+'})()', {...ctx,saved:quote});
  }
  return {state,receive,resume};
}

test('one-shop direct synthetic payload reaches existing Asistencia form; duplicates do not reset it',()=>{
  const x=fixture();
  assert.deepEqual(x.receive(handset),{duplicate:false});
  assert.equal(x.state.phone,handset.sender);
  assert.equal(x.state.service,'passenger');
  assert.equal(x.state.vehicle,'tricycle');
  assert.equal(x.state.origin,'Punto A');
  assert.equal(x.state.destination,'Punto B');
  assert.equal(x.state.preferredContact,'whatsapp');
  assert.equal(x.state.savedQuote,undefined);
  x.state.origin='Confirmado por operador';
  assert.deepEqual(x.receive({...handset,text:'Origen: intentaría sobrescribir'}),{duplicate:true});
  assert.equal(x.state.origin,'Confirmado por operador');
});

test('groups, wrong shop, missing id and another contact are blocked before form changes',()=>{
  const x=fixture();
  for(const wrong of [{shopId:'another-shop'},{kind:'group'},{messageId:''},{text:''}]){
    assert.throws(()=>x.receive({...handset,...wrong}),/ENVELOPE_DENIED/);
  }
  assert.throws(()=>x.receive({...handset,text:handset.text+'\nContacto: +5350000002'}),/CONTACT_REQUIRES_REVIEW/);
  assert.deepEqual(x.state,{});
});

test('operator can resume the exact saved quote and existing form reuses its id and request key',()=>{
  const x=fixture();x.receive(handset);
  const quote={id:'quote-a',request_key:'request-a',whatsapp_phone:handset.sender,expected_price:357,
    status:'sent',service_code:'passenger',vehicle_category_code:'tricycle',origin_text:'A confirmado',
    destination_text:'B confirmado',origin_point:{lat:23.1,lon:-82.3},destination_point:{lat:23.2,lon:-82.4}};
  const selection={operatorSelected:true,context:handset,quote,expectedQuoteId:'quote-a',expectedRequestKey:'request-a'};
  for (const wrong of [{operatorSelected:false},{context:{...handset,chatId:'wrong'}},
    {quote:{...quote,id:'other'}},{quote:{...quote,request_key:'other'}},
    {quote:{...quote,whatsapp_phone:'+5350000002'}}]) {
    assert.throws(()=>x.resume({...selection,...wrong}),/QUOTE_LINK_REQUIRES_REVIEW/);
  }
  x.resume(selection);
  assert.equal(x.state.savedQuote,quote);
  assert.equal(x.state.quoteKey,'request-a');
  assert.equal(x.state.savedQuote.expected_price,357);
  assert.equal(x.state.origin,'A confirmado');
  assert.equal(x.state.destination,'B confirmado');
  assert.equal(x.state.routeQuote,null); // existing UI will verify geometry/tariff again where needed
});
