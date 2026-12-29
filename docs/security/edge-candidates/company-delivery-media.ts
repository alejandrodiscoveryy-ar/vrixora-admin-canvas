// NON-DEPLOYABLE adapter contract, no Deno.serve and no environment or service credentials.
// Inject server-side Auth + scoped SQL + Storage API + tested image decoder. The default build has no handler.
export type Kind = "signature" | "photo";
export type Actor = { id:string; emailConfirmed:boolean; anonymous:boolean };
export type Prepare = { intent_id:string; expires_at:string; bucket:string; signature_path:string; photo_path:string };
export type Asset = { bucket:string; path:string };
export type VerifiedAsset = Asset & { object_id:string; sha256:string; byte_size:number; mime_type:string };
export type Stored = { objectId:string; bytes:Uint8Array };
export type NormalizedImage = { bytes:Uint8Array; mime:"image/png"|"image/jpeg"; width:number;height:number; inkPixels:number; metadataStripped:boolean };
export interface DeliveryPorts {
  authenticate(bearer:string):Promise<Actor|null>; // auth.getUser(token), never decode unverified claims
  prepare(actor:string,execution:string,parcel:string,key:string):Promise<Prepare>;
  // Actual implementation uses trusted decoder/normalizer, never client hashes or declared MIME as proof.
  normalize(kind:Kind,bytes:Uint8Array):Promise<NormalizedImage>;
  // exact authorized path, no upsert, invoke existing private marketplace-media Storage API.
  // If same object exists after a retry, return actual stored bytes, never overwrite.
  putOrReadExact(asset:Asset,mime:string,bytes:Uint8Array):Promise<Stored>;
  recordVerified(actor:string,intent:string,kind:Kind,objectId:string,mime:string,size:number,sha:string):Promise<boolean>;
  receiptAsset(actor:string,receipt:string,kind:Kind):Promise<VerifiedAsset>;
  readExact(asset:Asset):Promise<Stored>;
}
const MAX = {signature:1048576, photo:5242880};
const MIME = {signature:"image/png",photo:"image/jpeg"} as const;
const uuid=(x:unknown):x is string=>typeof x==="string"&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(x);
const kindValue=(x:unknown):x is Kind=>x==="signature"||x==="photo";
const goodPath=(path:string,kind:Kind,intent?:string)=>(()=>{
    const segments=path.split("/");
    return segments.length===7 && segments[0]==="empresas" && segments.slice(1,6).every(uuid) &&
      (!intent||segments[5].toLowerCase()===intent.toLowerCase()) && segments[6]===(kind==="signature"?"signature.png":"photo.jpg");
  })();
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
function preparedAsset(p:Prepare,kind:Kind,intent?:string,parcel?:string):Asset{
  if(!uuid(p.intent_id)||p.bucket!=="marketplace-media"||(intent&&intent!==p.intent_id)||!Number.isFinite(Date.parse(p.expires_at))||Date.parse(p.expires_at)<=Date.now())throw new Denied();
  const path=kind==="photo"?p.photo_path:p.signature_path;
  if(typeof path!=="string"||!goodPath(path,kind,p.intent_id)||(parcel&&path.split('/')[4]!==parcel))throw new Denied();
  return {bucket:p.bucket,path};
}
export function companyDeliveryMediaCandidate(ports:DeliveryPorts) {
 return async (req:Request):Promise<Response>=>{
   try {
     if(req.method!=="POST")return err(405,"METHOD_NOT_ALLOWED");
     const header=req.headers.get("Authorization")||"", token=/^Bearer ([^\s]{10,8192})$/.exec(header)?.[1];
     if(!token)return err(401,"AUTH_REQUIRED");
     const actor=await ports.authenticate(token);
     if(!actor||!uuid(actor.id)||!actor.emailConfirmed||actor.anonymous)return err(403,"FORBIDDEN");
     const url=new URL(req.url);if([...url.searchParams.keys()].some(k=>k!=="op")||url.searchParams.getAll("op").length!==1)throw new BadRequest();const op=url.searchParams.get("op");
     if(op==="prepare") {
       if(req.headers.get("Content-Type")?.split(";")[0]!=="application/json")throw new BadRequest();
       const v=jsonObject(await bounded(req,4096));
       if(!only(v,["execution","parcel","request"])||!uuid(v.execution)||!uuid(v.parcel)||!uuid(v.request))throw new BadRequest();
       const p=await ports.prepare(actor.id,v.execution,v.parcel,v.request);
       preparedAsset(p,"signature");preparedAsset(p,"photo");
       return ok({intent_id:p.intent_id,expires_at:p.expires_at});
     }
     if(op==="upload") {
       const e=req.headers.get("X-Entrega-Ejecucion"),parcel=req.headers.get("X-Entrega-Paquete"),key=req.headers.get("X-Entrega-Solicitud"),intent=req.headers.get("X-Entrega-Intento"),kind=req.headers.get("X-Entrega-Evidencia");
       if(!uuid(e)||!uuid(parcel)||!uuid(key)||!uuid(intent)||!kindValue(kind)||req.headers.get("Content-Type")?.split(";")[0]!==MIME[kind])throw new BadRequest();
       // authorize first, before reading or decoding up to 5 MB.
       const p=await ports.prepare(actor.id,e,parcel,key),asset=preparedAsset(p,kind,intent,parcel);
       const raw=await bounded(req,MAX[kind]);if(!magic(kind,raw))throw new BadRequest();
       const normalized=await ports.normalize(kind,raw);if(!validNormalized(kind,normalized))throw new BadRequest();
       const digest=await sha256(normalized.bytes);
       // Recheck assignment and intent after decoding and immediately before touch of private Storage.
       const refreshed=await ports.prepare(actor.id,e,parcel,key),authorized=preparedAsset(refreshed,kind,intent,parcel);
       if(authorized.path!==asset.path)throw new Denied();
       const stored=await ports.putOrReadExact(authorized,normalized.mime,normalized.bytes);
       if(!uuid(stored.objectId)||stored.bytes.length!==normalized.bytes.length||await sha256(stored.bytes)!==digest)throw new Denied();
       if(!await ports.recordVerified(actor.id,intent,kind,stored.objectId,normalized.mime,stored.bytes.length,digest))throw new Denied();
       return ok({intent_id:intent,evidence:kind,verified:true});
     }
     if(op==="read") {
       if(req.headers.get("Content-Type")?.split(";")[0]!=="application/json")throw new BadRequest();
       const v=jsonObject(await bounded(req,4096));
       if(!only(v,["receipt","kind"])||!uuid(v.receipt)||!kindValue(v.kind))throw new BadRequest();
       const asset=await ports.receiptAsset(actor.id,v.receipt,v.kind);
       if(asset.bucket!=="marketplace-media"||!goodPath(asset.path,v.kind)||!uuid(asset.object_id)||asset.mime_type!==MIME[v.kind]||!Number.isSafeInteger(asset.byte_size)||asset.byte_size<=0||asset.byte_size>MAX[v.kind]||!/^[0-9a-f]{64}$/.test(asset.sha256))throw new Denied();
       const stored=await ports.readExact(asset);
       if(stored.objectId!==asset.object_id||stored.bytes.length!==asset.byte_size||!magic(v.kind,stored.bytes)||await sha256(stored.bytes)!==asset.sha256)throw new Denied();
       // Reauthorize immediately before sending; no signed bearer URL or caching.
       const current=await ports.receiptAsset(actor.id,v.receipt,v.kind);
       if(current.bucket!==asset.bucket||current.path!==asset.path||current.object_id!==asset.object_id||current.sha256!==asset.sha256||current.byte_size!==asset.byte_size||current.mime_type!==asset.mime_type)throw new Denied();
       return new Response(new Uint8Array(stored.bytes),{headers:{"Content-Type":MIME[v.kind],"Cache-Control":"private, no-store, max-age=0","Pragma":"no-cache","X-Content-Type-Options":"nosniff","Content-Security-Policy":"default-src 'none'","Referrer-Policy":"no-referrer"}});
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
