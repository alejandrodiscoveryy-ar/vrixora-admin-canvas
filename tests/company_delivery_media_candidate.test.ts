import {test,expect} from "bun:test";
import {companyDeliveryMediaCandidate,type DeliveryPorts,type Kind,type Asset,type Stored} from "../docs/security/edge-candidates/company-delivery-media";
const actor="10000000-0000-4000-8000-000000000001",companyActor="10000000-0000-4000-8000-000000000002";
const execution="20000000-0000-4000-8000-000000000001",parcel="20000000-0000-4000-8000-000000000002",request="20000000-0000-4000-8000-000000000003",intent="20000000-0000-4000-8000-000000000004",receipt="20000000-0000-4000-8000-000000000005";
const prefix="empresas/30000000-0000-4000-8000-000000000001/30000000-0000-4000-8000-000000000002/30000000-0000-4000-8000-000000000003/"+parcel+"/"+intent+"/";
const objectId="40000000-0000-4000-8000-000000000001";
const signature=Uint8Array.from([137,80,78,71,13,10,26,10,...new Array(24).fill(11)]);
const photo=Uint8Array.from([255,216,255,...new Array(20).fill(11),255,217]);
async function hash(b:Uint8Array){return Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",new Uint8Array(b).buffer))).map(n=>n.toString(16).padStart(2,"0")).join("")}
function fixture() {
  let prep=0, writes=0, normalized=0, verified=0, reads=0, access=0;
  const data=new Map<string,Stored>(); let revoke=false;
  const ports:DeliveryPorts={
    async authenticate(token){return token==="driver-example-token"?{id:actor,emailConfirmed:true,anonymous:false}:token==="company-example-token"?{id:companyActor,emailConfirmed:true,anonymous:false}:null},
    async prepare(a,e,p,r){prep++;if(a!==actor||e!==execution||p!==parcel||r!==request)throw Error("unauthorized");return {intent_id:intent,expires_at:new Date(Date.now()+60_000).toISOString(),bucket:"marketplace-media",signature_path:prefix+"signature.png",photo_path:prefix+"photo.jpg"}},
    // SYNTHETIC normalizer for handler control flow only. Not a real decoder or genuine photo/signature.
    async normalize(k,b){normalized++;return {bytes:b,mime:k==="photo"?"image/jpeg":"image/png",width:100,height:100,inkPixels:20,metadataStripped:true}},
    async putOrReadExact(a,m,b){writes++;let old=data.get(a.path);if(!old){old={objectId,bytes:b};data.set(a.path,old)}return old},
    async recordVerified(a,i,k,o,m,size,sha){verified++;return a===actor&&i===intent&&o===objectId&&sha===await hash(data.get(prefix+(k==="signature"?"signature.png":"photo.jpg"))!.bytes)},
    async receiptAsset(a,r,k){access++;if(a!==companyActor||r!==receipt||revoke&&access>1)throw Error("forbidden");const b=k==="signature"?signature:photo;return {bucket:"marketplace-media",path:prefix+(k==="signature"?"signature.png":"photo.jpg"),object_id:objectId,sha256:await hash(b),byte_size:b.length,mime_type:k==="signature"?"image/png":"image/jpeg"}},
    async readExact(a){reads++;return {objectId,bytes:a.path.endsWith(".png")?signature:photo}}
  };
  return {ports,counts:()=>({prep,writes,normalized,verified,reads,access}),revoke:()=>{revoke=true}};
}
const json=(op:string,body:unknown,token="driver-example-token")=>new Request("https://example.test/?op="+op,{method:"POST",headers:{"Authorization":"Bearer "+token,"Content-Type":"application/json"},body:JSON.stringify(body)});
const upload=(k:Kind,bytes:Uint8Array,extra:Record<string,string>={})=>new Request("https://example.test/?op=upload",{method:"POST",headers:{"Authorization":"Bearer driver-example-token","Content-Type":k==="signature"?"image/png":"image/jpeg","X-Entrega-Ejecucion":execution,"X-Entrega-Paquete":parcel,"X-Entrega-Solicitud":request,"X-Entrega-Intento":intent,"X-Entrega-Evidencia":k,...extra},body:new Uint8Array(bytes)});
test("auth, scoped intent, no private path or caller selected actor",async()=>{
 const f=fixture(),handle=companyDeliveryMediaCandidate(f.ports);
 expect((await handle(json("prepare",{execution,parcel,request},"bad"))).status).toBe(401);
 expect((await handle(json("prepare",{execution,parcel,request,actor}))).status).toBe(400);
 const result=await handle(json("prepare",{execution,parcel,request}));expect(result.status).toBe(200);
 const response=await result.json();expect(Object.keys(response).sort()).toEqual(["expires_at","intent_id"]);expect(response.intent_id).toBe(intent);
 const denied=await handle(json("prepare",{execution,parcel:"20000000-0000-4000-8000-000000000099",request}));expect(denied.status).toBe(409);
});
test("authorize before upload, reject malformed or oversized input, fail closed on invalid decoder",async()=>{
 const f=fixture(),handle=companyDeliveryMediaCandidate(f.ports);
 expect((await handle(upload("signature",signature,{"X-Entrega-Paquete":"20000000-0000-4000-8000-000000000099"}))).status).toBe(409);
 expect(f.counts().normalized).toBe(0);expect(f.counts().writes).toBe(0);
 expect((await handle(upload("signature",signature,{"Content-Length":"2000000"}))).status).toBe(413);
 expect((await handle(upload("photo",signature))).status).toBe(400);
 f.ports.normalize=async(_,b)=>({bytes:b,mime:"image/png",width:100,height:100,inkPixels:0,metadataStripped:true});
 expect((await handle(upload("signature",signature))).status).toBe(400);expect(f.counts().writes).toBe(0);
});
test("validated bytes hashed by server, idempotent exact retry, changed bytes never recorded",async()=>{
 const f=fixture(),handle=companyDeliveryMediaCandidate(f.ports);
 let response=await handle(upload("signature",signature));expect(response.status).toBe(200);expect(await response.json()).toEqual({intent_id:intent,evidence:"signature",verified:true});
 response=await handle(upload("signature",signature));expect(response.status).toBe(200);expect(f.counts().verified).toBe(2);
 const altered=new Uint8Array(signature);altered[20]=12;response=await handle(upload("signature",altered));expect(response.status).toBe(403);expect(f.counts().verified).toBe(2);
 response=await handle(upload("photo",photo));expect(response.status).toBe(200);
});
test("company-only read reauthorizes, checks bytes against verified hash and never emits public URL",async()=>{
 const f=fixture(),handle=companyDeliveryMediaCandidate(f.ports);
 expect((await handle(json("read",{receipt,kind:"signature"}))).status).toBe(409);expect(f.counts().reads).toBe(0);
 const result=await handle(json("read",{receipt,kind:"signature"},"company-example-token"));expect(result.status).toBe(200);expect(result.headers.get("Cache-Control")).toContain("no-store");expect(result.headers.get("Location")).toBe(null);expect(new Uint8Array(await result.arrayBuffer())).toEqual(signature);
 const changed=fixture();changed.ports.readExact=async()=>({objectId,bytes:photo});expect((await companyDeliveryMediaCandidate(changed.ports)(json("read",{receipt,kind:"signature"},"company-example-token"))).status).toBe(403);
 const revoked=fixture();revoked.revoke();expect((await companyDeliveryMediaCandidate(revoked.ports)(json("read",{receipt,kind:"signature"},"company-example-token"))).status).toBe(409);expect(revoked.counts().access).toBe(2);
});
