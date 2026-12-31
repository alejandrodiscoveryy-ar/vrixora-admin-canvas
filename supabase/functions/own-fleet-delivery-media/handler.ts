// Scoped delivery media handler. The entrypoint is disabled by default.
// Inject server-side Auth + scoped SQL + Storage API + tested image decoder. The default build has no handler.
export type Kind = "signature" | "photo";
export type Actor = { id:string; emailConfirmed:boolean; anonymous:boolean };
export type Prepare = { intent_id:string; expires_at:string; bucket:string; signature_path:string; photo_path:string };
export type Asset = { bucket:string; path:string };
export type VerifiedAsset = Asset & { object_id:string; sha256:string; byte_size:number; mime_type:string };
export type ReceiptSummary={receipt_id:string;receiver_name:string;verified_at:string;signature:boolean;photo:boolean};
export type Stored = { objectId:string; bytes:Uint8Array };
export type NormalizedImage = { bytes:Uint8Array; mime:"image/png"|"image/jpeg"; width:number;height:number; inkPixels:number; metadataStripped:boolean };
export interface DeliveryPorts {
  authenticate(bearer:string):Promise<Actor|null>; // auth.getUser(token), never decode unverified claims
  prepare(actor:string,execution:string,stop:number,key:string):Promise<Prepare>;
  // Actual implementation uses trusted decoder/normalizer, never client hashes or declared MIME as proof.
  normalize(kind:Kind,bytes:Uint8Array):Promise<NormalizedImage>;
  // exact authorized path, no upsert, invoke existing private marketplace-media Storage API.
  // If same object exists after a retry, return actual stored bytes, never overwrite.
  putOrReadExact(asset:Asset,mime:string,bytes:Uint8Array):Promise<Stored>;
  recordVerified(actor:string,intent:string,kind:Kind,objectId:string,mime:string,size:number,sha:string):Promise<boolean>;
  inspect(actor:string,execution:string,stop:number,key:string,intent:string):Promise<Record<Kind,VerifiedAsset>>;
  finalize(actor:string,execution:string,stop:number,key:string,intent:string,name:string,signatureSha:string,photoSha:string):Promise<{receipt_id:string,event_id:string}>;
  readCurrent(actor:string,execution:string,stop:number,kind:Kind|"summary"):Promise<VerifiedAsset|ReceiptSummary>;
  readExact(asset:Asset):Promise<Stored>;
}
const MAX = {signature:1048576, photo:5242880};
const MIME = {signature:"image/png",photo:"image/jpeg"} as const;
const uuid=(x:unknown):x is string=>typeof x==="string"&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(x);
const kindValue=(x:unknown):x is Kind=>x==="signature"||x==="photo";
const stopValue=(x:unknown):x is number=>typeof x==="number"&&Number.isSafeInteger(x)&&x>=1&&x<=50;
const headerStop=(x:string|null)=>x&&/^(?:[1-9]|[1-4][0-9]|50)$/.test(x)?Number(x):null;
const goodPath=(path:string,kind:Kind,execution:string,stop:number,key:string)=>path===`own-fleet/${execution.toLowerCase()}/${stop}/${key.toLowerCase()}/${kind==="signature"?"signature.png":"photo.jpg"}`;
const err=(status:number,message:string)=>new Response(JSON.stringify({error:message}),{status,headers:{"Content-Type":"application/json","Cache-Control":"no-store","X-Content-Type-Options":"nosniff"}});
const ok=(value:unknown)=>new Response(JSON.stringify(value),{headers:{"Content-Type":"application/json","Cache-Control":"no-store","X-Content-Type-Options":"nosniff"}});
class BadRequest extends Error{}
class TooLarge extends Error{}
class Denied extends Error{}
async function bounded(req:Request,max:number):Promise<Uint8Array> {
  const len=req.headers.get("Content-Length");
  if(len!==null && (!/^\d+$/.test(len)||Number(len)>max)) throw new TooLarge();
  const reader=req.body?.getReader();if(!reader)throw new BadRequest();
  const pieces:Uint8Array[]=[];let total=0;
  try { for(;;){const next=await reader.read();if(next.done)break;total+=next.value.length;if(total>max){await reader.cancel();throw new TooLarge()}pieces.push(next.value);} }
  finally {reader.releaseLock()}
  if(!total)throw new BadRequest();
  const out=new Uint8Array(total);let p=0;for(const a of pieces){out.set(a,p);p+=a.length;}return out;
}
function jsonObject(bytes:Uint8Array):Record<string,unknown>{
  try{const v=JSON.parse(new TextDecoder("utf-8",{fatal:true}).decode(bytes));if(!v||typeof v!=="object"||Array.isArray(v))throw Error();return v as Record<string,unknown>}catch{throw new BadRequest()}
}
const only=(v:Record<string,unknown>,keys:string[])=> Object.keys(v).length===keys.length&&keys.every(k=>Object.hasOwn(v,k));
function magic(kind:Kind,b:Uint8Array) { return kind==="signature"?b.length>24&&[137,80,78,71,13,10,26,10].every((n,i)=>b[i]===n):b.length>16&&b[0]===255&&b[1]===216&&b[2]===255&&b[b.length-2]===255&&b[b.length-1]===217; }
function validNormalized(kind:Kind,n:NormalizedImage){
  return n.mime===MIME[kind]&&n.metadataStripped===true&&n.bytes instanceof Uint8Array&&n.bytes.length<=MAX[kind]&&magic(kind,n.bytes)
    && Number.isSafeInteger(n.width)&&Number.isSafeInteger(n.height)&&n.width>=16&&n.height>=16&&n.width<=4096&&n.height<=4096&&n.width*n.height<=12_000_000 &&
    (kind!=="signature"||Number.isSafeInteger(n.inkPixels)&&n.inkPixels>=12&&n.inkPixels<=n.width*n.height);
}
async function sha256(b:Uint8Array){const copy=new Uint8Array(b);return Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",copy.buffer))).map(n=>n.toString(16).padStart(2,"0")).join("")}
function preparedAsset(p:Prepare,kind:Kind,e:string,stop:number,key:string,intent?:string):Asset{
  if(!uuid(p.intent_id)||p.bucket!=="marketplace-media"||(intent&&intent!==p.intent_id)||!Number.isFinite(Date.parse(p.expires_at))||Date.parse(p.expires_at)<=Date.now())throw new Denied();
  const path=kind==="photo"?p.photo_path:p.signature_path;
  if(typeof path!=="string"||!goodPath(path,kind,e,stop,key))throw new Denied();
  return {bucket:p.bucket,path};
}
export function ownFleetDeliveryMediaCandidate(ports:DeliveryPorts) {
 return async (req:Request):Promise<Response>=>{
   try {
     if(req.method!=="POST")return err(405,"METHOD_NOT_ALLOWED");
     const header=req.headers.get("Authorization")||"", token=/^Bearer ([^\s]{10,8192})$/.exec(header)?.[1];
     if(!token)return err(401,"AUTH_REQUIRED");
     const actor=await ports.authenticate(token);
     if(!actor||!uuid(actor.id)||!actor.emailConfirmed||actor.anonymous)return err(403,"FORBIDDEN");
     const url=new URL(req.url);if([...url.searchParams.keys()].length)throw new BadRequest();const op=req.headers.get('X-Entrega-Operacion');
     if(op==="prepare") {
       if(req.headers.get("Content-Type")?.split(";")[0]!=="application/json")throw new BadRequest();
       const v=jsonObject(await bounded(req,4096));
       if(!only(v,["execution","stop","request"])||!uuid(v.execution)||!stopValue(v.stop)||!uuid(v.request))throw new BadRequest();
       const p=await ports.prepare(actor.id,v.execution,v.stop,v.request);
       preparedAsset(p,"signature",v.execution,v.stop,v.request);preparedAsset(p,"photo",v.execution,v.stop,v.request);
       return ok({intent_id:p.intent_id,expires_at:p.expires_at});
     }
     if(op==="upload") {
       const e=req.headers.get("X-Entrega-Ejecucion"),stop=headerStop(req.headers.get("X-Entrega-Parada")),key=req.headers.get("X-Entrega-Solicitud"),intent=req.headers.get("X-Entrega-Intento"),kind=req.headers.get("X-Entrega-Evidencia");
       if(!uuid(e)||!stopValue(stop)||!uuid(key)||!uuid(intent)||!kindValue(kind)||req.headers.get("Content-Type")?.split(";")[0]!==MIME[kind])throw new BadRequest();
       // authorize first, before reading or decoding up to 5 MB.
       const p=await ports.prepare(actor.id,e,stop,key),asset=preparedAsset(p,kind,e,stop,key,intent);
       const raw=await bounded(req,MAX[kind]);if(!magic(kind,raw))throw new BadRequest();
       const normalized=await ports.normalize(kind,raw);if(!validNormalized(kind,normalized))throw new BadRequest();
       const digest=await sha256(normalized.bytes);
       // Recheck assignment and intent after decoding and immediately before touch of private Storage.
       const refreshed=await ports.prepare(actor.id,e,stop,key),authorized=preparedAsset(refreshed,kind,e,stop,key,intent);
       if(authorized.path!==asset.path)throw new Denied();
       const stored=await ports.putOrReadExact(authorized,normalized.mime,normalized.bytes);
       if(!uuid(stored.objectId)||stored.bytes.length!==normalized.bytes.length||await sha256(stored.bytes)!==digest)throw new Denied();
       if(!await ports.recordVerified(actor.id,intent,kind,stored.objectId,normalized.mime,stored.bytes.length,digest))throw new Denied();
       return ok({intent_id:intent,evidence:kind,verified:true});
     }
     if(op==="finalize") {
       if(req.headers.get("Content-Type")?.split(";")[0]!=="application/json")throw new BadRequest();
       const v=jsonObject(await bounded(req,4096));
       if(!only(v,["execution","stop","request","intent","name","confirmed"])||!uuid(v.execution)||!stopValue(v.stop)||!uuid(v.request)||!uuid(v.intent)||typeof v.name!=="string"||v.name.trim().length<1||v.name.trim().length>120||v.confirmed!==true)throw new BadRequest();
       const assets=await ports.inspect(actor.id,v.execution,v.stop,v.request,v.intent);
       for(const k of ["signature","photo"] as const) {
         const a=assets[k];
         if(!a||a.bucket!=="marketplace-media"||!goodPath(a.path,k,v.execution,v.stop,v.request)||!uuid(a.object_id)||a.mime_type!==MIME[k]||!Number.isSafeInteger(a.byte_size)||a.byte_size<=0||a.byte_size>MAX[k]||!/^[0-9a-f]{64}$/.test(a.sha256))throw new Denied();
         const stored=await ports.readExact(a);
         if(stored.objectId!==a.object_id||stored.bytes.length!==a.byte_size||!magic(k,stored.bytes)||await sha256(stored.bytes)!==a.sha256)throw new Denied();
       }
       const result=await ports.finalize(actor.id,v.execution,v.stop,v.request,v.intent,v.name.trim(),assets.signature.sha256,assets.photo.sha256);
       if(!uuid(result.receipt_id)||!uuid(result.event_id))throw new Denied();
       return ok(result);
     }
     if(op==="read") {
       if(req.headers.get("Content-Type")?.split(";")[0]!=="application/json")throw new BadRequest();
       const v=jsonObject(await bounded(req,4096));
       if(!only(v,["execution","stop","kind"])||!uuid(v.execution)||!stopValue(v.stop)||(v.kind!=="summary"&&!kindValue(v.kind)))throw new BadRequest();
       const raw=await ports.readCurrent(actor.id,v.execution,v.stop,v.kind);
       if(v.kind==="summary"){
         const s=raw as ReceiptSummary;
         if(!uuid(s.receipt_id)||typeof s.receiver_name!=="string"||s.receiver_name.trim().length<1||s.receiver_name.length>120||!Number.isFinite(Date.parse(s.verified_at))||s.signature!==true||s.photo!==true)throw new Denied();
         return ok({receipt_id:s.receipt_id,receiver_name:s.receiver_name,verified_at:s.verified_at,signature:true,photo:true});
       }
       const a=raw as VerifiedAsset,k=v.kind;
       const key=typeof a.path==="string"?a.path.split("/")[3]:null;
       if(!uuid(key)||a.bucket!=="marketplace-media"||!goodPath(a.path,k,v.execution,v.stop,key)||!uuid(a.object_id)||a.mime_type!==MIME[k]||!Number.isSafeInteger(a.byte_size)||a.byte_size<=0||a.byte_size>MAX[k]||!/^[0-9a-f]{64}$/.test(a.sha256))throw new Denied();
       const stored=await ports.readExact(a);
       if(stored.objectId!==a.object_id||stored.bytes.length!==a.byte_size||!magic(k,stored.bytes)||await sha256(stored.bytes)!==a.sha256)throw new Denied();
       const current=await ports.readCurrent(actor.id,v.execution,v.stop,k) as VerifiedAsset;
       if(current.bucket!==a.bucket||current.path!==a.path||current.object_id!==a.object_id||current.sha256!==a.sha256||current.byte_size!==a.byte_size||current.mime_type!==a.mime_type)throw new Denied();
       return new Response(new Uint8Array(stored.bytes),{headers:{"Content-Type":MIME[k],"Cache-Control":"private, no-store, max-age=0","Pragma":"no-cache","X-Content-Type-Options":"nosniff","Content-Security-Policy":"default-src 'none'","Referrer-Policy":"no-referrer"}});
     }
     throw new BadRequest();
   } catch(e) {
     if(e instanceof TooLarge)return err(413,"TOO_LARGE");
     if(e instanceof BadRequest)return err(400,"INVALID_REQUEST");
     if(e instanceof Denied)return err(403,"FORBIDDEN");
     // Never log request bodies, recipient data, JWTs, object paths or provider error payloads.
     return err(409,"EVIDENCE_UNAVAILABLE");
   }
 }
}
