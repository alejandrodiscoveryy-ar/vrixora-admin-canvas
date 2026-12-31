// @deno-types="npm:@types/pngjs@6.0.5"
import { PNG } from "npm:pngjs@7.0.0";
import jpeg from "npm:jpeg-js@0.4.4";
import { Buffer } from "node:buffer";
import {normalizeImage} from "../company-delivery-media/normalize.ts";
import {ownFleetDeliveryMediaCandidate,type DeliveryPorts,type Kind} from "./handler.ts";
function check(x:unknown,m="assertion"){if(!x)throw Error(m)}
const id="10000000-0000-4000-8000-000000000001",parcel="10000000-0000-4000-8000-000000000002",intent="10000000-0000-4000-8000-000000000003";
function signature(ink=true) {
 const p=new PNG({width:128,height:64});p.data.fill(255);
 if(ink)for(let i=16;i<80;i++){const off=(16*128+i)*4;p.data[off]=p.data[off+1]=p.data[off+2]=0;}
 return Uint8Array.from(PNG.sync.write(p));
}
function photo(){const data=Buffer.alloc(32*32*4,255);data[0]=0;return Uint8Array.from(jpeg.encode({data,width:32,height:32},80).data)}
function rejects(f:()=>unknown){try{f()}catch{return}throw Error("expected rejection")}
Deno.test("normalizes photos and signature, rejects blank, corrupt and oversized images",()=>{
 check(normalizeImage("signature",signature()).inkPixels===64);
 check(normalizeImage("photo",photo()).mime==="image/jpeg");
 rejects(()=>normalizeImage("signature",signature(false)));
 const bad=signature();bad[16]=255;rejects(()=>normalizeImage("signature",bad));
 rejects(()=>normalizeImage("photo",photo().slice(0,-2)));
 rejects(()=>normalizeImage("photo",signature()));
});

Deno.test("exact authenticated uploads, immutable retry, pair reread before finalize",async()=>{
 const folder="own-fleet/"+id+"/13/"+parcel+"/";
 const stored=new Map<string,Uint8Array>();const verified=new Map<Kind,any>();let permitted=true,commits=0;
 const ports:DeliveryPorts={
  authenticate:async token=>token==="legitimate-token"?{id,emailConfirmed:true,anonymous:false}:null,
  prepare:async(actor,e,s,k)=>{if(!permitted||actor!==id||e!==id||s!==13||k!==parcel)throw Error();return {intent_id:intent,expires_at:new Date(Date.now()+600000).toISOString(),bucket:"marketplace-media",signature_path:folder+"signature.png",photo_path:folder+"photo.jpg"}},
  normalize:async(k,b)=>normalizeImage(k,b),
  putOrReadExact:async(a,_m,b)=>{if(!stored.has(a.path))stored.set(a.path,b);return {objectId:id,bytes:stored.get(a.path)!}},
  recordVerified:async(_actor,_i,k,object,mime,size,sha)=>{verified.set(k,{bucket:"marketplace-media",path:folder+(k==="signature"?"signature.png":"photo.jpg"),object_id:object,mime_type:mime,byte_size:size,sha256:sha});return true},
  inspect:async()=>{if(!permitted||verified.size!==2)throw Error();return {signature:verified.get("signature"),photo:verified.get("photo")}},
  finalize:async(_a,e,s,k,i,n,sig,pic)=>{check(e===id&&s===13&&k===parcel&&i===intent&&n==="Ficticio"&&sig===verified.get("signature").sha256&&pic===verified.get("photo").sha256);commits++;return {receipt_id:id,event_id:parcel}},
  readCurrent:async(_a,e,s,k)=>{if(!permitted||e!==id||s!==13||commits===0)throw Error();return k==="summary"?{receipt_id:id,receiver_name:"Ficticio",verified_at:new Date().toISOString(),signature:true,photo:true}:verified.get(k)},
  readExact:async a=>({objectId:id,bytes:stored.get(a.path)!}),
 };
 const fn=ownFleetDeliveryMediaCandidate(ports);
 const upload=(k:Kind,bytes:Uint8Array,token="legitimate-token",stop="13")=>new Request("https://example.invalid",{method:"POST",headers:{Authorization:"Bearer "+token,"Content-Type":k==="signature"?"image/png":"image/jpeg","X-Entrega-Operacion":"upload","X-Entrega-Ejecucion":id,"X-Entrega-Parada":stop,"X-Entrega-Solicitud":parcel,"X-Entrega-Intento":intent,"X-Entrega-Evidencia":k},body:new Uint8Array(bytes)});
 const finalize=()=>new Request("https://example.invalid",{method:"POST",headers:{Authorization:"Bearer legitimate-token","Content-Type":"application/json","X-Entrega-Operacion":"finalize"},body:JSON.stringify({execution:id,stop:13,request:parcel,intent,name:"Ficticio",confirmed:true})});
 check((await fn(upload("signature",signature(),"invalid-token"))).status===403);check(stored.size===0);
 check((await fn(upload("signature",signature(),"legitimate-token","14"))).status!==200);
 check((await fn(upload("signature",signature()))).status===200);
 check((await fn(upload("signature",signature()))).status===200);
 check((await fn(finalize())).status!==200&&commits===0);
 check((await fn(upload("photo",photo()))).status===200);
 check((await fn(finalize())).status===200&&commits===1);
 const read=(kind:string,stop=13)=>new Request("https://example.invalid",{method:"POST",headers:{Authorization:"Bearer legitimate-token","Content-Type":"application/json","X-Entrega-Operacion":"read"},body:JSON.stringify({execution:id,stop,kind})});
 const sum=await fn(read("summary"));check(sum.status===200&&!(await sum.text()).includes("path"));
 const asset=await fn(read("photo"));check(asset.status===200&&asset.headers.get("Cache-Control")?.includes("no-store"));
 check((await fn(read("photo",14))).status!==200);
 const img=stored.get(folder+"photo.jpg")!;const bad=new Uint8Array(img);bad[8]^=1;stored.set(folder+"photo.jpg",bad);
 check((await fn(finalize())).status!==200&&commits===1);
 check((await fn(read("photo"))).status!==200);
 check((await fn(upload("photo",photo()))).status!==200);
 permitted=false;check((await fn(finalize())).status!==200&&commits===1);check((await fn(read("signature"))).status!==200);
});
