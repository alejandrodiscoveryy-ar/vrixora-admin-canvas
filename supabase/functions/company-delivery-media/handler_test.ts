// @deno-types="npm:@types/pngjs@6.0.5"
import { PNG } from "npm:pngjs@7.0.0";
import jpeg from "npm:jpeg-js@0.4.4";
import { Buffer } from "node:buffer";
import {normalizeImage} from "./normalize.ts";
import {companyDeliveryMediaCandidate,type DeliveryPorts,type Kind} from "./handler.ts";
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
Deno.test("authenticated exact delivery uploads, no client checksum, immutable retries",async()=>{
 const base="empresas/"+[id,id,id,parcel,intent].join("/")+"/";
 const stored=new Map<string,Uint8Array>();let permitted=true,verified=0;
 const ports:DeliveryPorts={
  authenticate:async token=>token==="legitimate-token"?{id,emailConfirmed:true,anonymous:false}:null,
  prepare:async(actor,e,p,k)=>{if(!permitted||actor!==id||e!==id||p!==parcel||k!==id)throw Error();return {intent_id:intent,expires_at:new Date(Date.now()+600000).toISOString(),bucket:"marketplace-media",signature_path:base+"signature.png",photo_path:base+"photo.jpg"}},
  normalize:async(k,b)=>normalizeImage(k,b),
  putOrReadExact:async(a,m,b)=>{if(!stored.has(a.path))stored.set(a.path,b);return {objectId:id,bytes:stored.get(a.path)!}},
  recordVerified:async()=>{verified++;return true},
  receiptAsset:async()=>{throw Error()},
  readExact:async()=>{throw Error()},
 };
 const fn=companyDeliveryMediaCandidate(ports);
 const request=(kind:Kind,bytes:Uint8Array,token="legitimate-token")=>new Request("https://example.invalid",{method:"POST",headers:{Authorization:"Bearer "+token,"Content-Type":kind==="signature"?"image/png":"image/jpeg","X-Entrega-Operacion":"upload","X-Entrega-Ejecucion":id,"X-Entrega-Paquete":parcel,"X-Entrega-Solicitud":id,"X-Entrega-Intento":intent,"X-Entrega-Evidencia":kind},body:new Uint8Array(bytes)});
 check((await fn(request("signature",signature(),"other-invalid"))).status===403);check(!stored.size);
 check((await fn(request("signature",signature()))).status===200);check(verified===1);
 check((await fn(request("photo",photo()))).status===200);check(verified===2);
 check((await fn(request("signature",signature()))).status===200);check(verified===3);
 permitted=false;check((await fn(request("photo",photo()))).status!==200);check(verified===3);
});
