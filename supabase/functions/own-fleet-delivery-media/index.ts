import {createClient} from "https://esm.sh/@supabase/supabase-js@2.110.8";
import {ownFleetDeliveryMediaCandidate,type Asset,type VerifiedAsset,type Prepare,type Kind,type ReceiptSummary} from "./handler.ts";
import {normalizeImage} from "../company-delivery-media/normalize.ts";
const origins=new Set(["https://www.vrixora.com","https://vrixora.com","https://admin.vrixora.com"]);
const allowedHeaders="authorization, apikey, x-client-info, content-type, x-entrega-operacion, x-entrega-ejecucion, x-entrega-parada, x-entrega-solicitud, x-entrega-intento, x-entrega-evidencia";
Deno.serve(async req=>{
 const origin=req.headers.get("Origin");
 const cors:Record<string,string>={Vary:"Origin"};
 if(origin&&origins.has(origin)){cors["Access-Control-Allow-Origin"]=origin;cors["Access-Control-Allow-Headers"]=allowedHeaders;cors["Access-Control-Allow-Methods"]="POST, OPTIONS";}
 if(req.method==="OPTIONS")return new Response(null,{status:origin&&origins.has(origin)?204:403,headers:cors});
 if(origin&&!origins.has(origin))return new Response(null,{status:403,headers:cors});
 if(Deno.env.get("TUKTUK_OWN_FLEET_DELIVERY_MEDIA_ENABLED")!=="true")return new Response(JSON.stringify({error:"DISABLED"}),{status:503,headers:{...cors,"Content-Type":"application/json","Cache-Control":"no-store"}});
 try {
  const url=Deno.env.get("SUPABASE_URL"),key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");if(!url||!key)throw Error("CONFIGURATION");
  const client=createClient(url,key,{auth:{autoRefreshToken:false,persistSession:false}});
  async function rpc<T>(fn:string,params:Record<string,unknown>):Promise<T>{
    const {data,error}=await client.rpc(fn,params);if(error||data==null)throw Error("RPC");return data as T;
  }
  async function readExact(asset:Asset) {
    const storage=client.storage.from(asset.bucket),idx=asset.path.lastIndexOf("/");
    const folder=asset.path.slice(0,idx),filename=asset.path.slice(idx+1);
    const {data:list,error:listError}=await storage.list(folder,{limit:10,search:filename});if(listError||!list)throw Error("STORAGE");
    const exact=list.filter(x=>x.name===filename&&x.id);
    if(exact.length!==1||typeof exact[0].id!=="string")throw Error("STORAGE");
    const objectId=exact[0].id;
    const {data,error}=await storage.download(asset.path);if(error||!data||data.size<=0||data.size>5242880)throw Error("STORAGE");
    return {objectId,bytes:new Uint8Array(await data.arrayBuffer())};
  }
  const handle=ownFleetDeliveryMediaCandidate({
    authenticate:async bearer=>{const {data,error}=await client.auth.getUser(bearer);const u=data.user;if(error||!u)return null;return {id:u.id,emailConfirmed:!!u.email_confirmed_at,anonymous:!!u.is_anonymous}},
    prepare:(actor,execution,stop,request)=>rpc<Prepare>("service_tuktuk_fleet_media_prepare_v1",{p_actor:actor,p_execution:execution,p_stop:stop,p_request:request}),
    normalize:async(kind,bytes)=>normalizeImage(kind,bytes),
    putOrReadExact:async(asset,mime,bytes)=>{
      const {error}=await client.storage.from(asset.bucket).upload(asset.path,new Uint8Array(bytes),{contentType:mime,upsert:false,cacheControl:"0"});
      // Re-read exact scoped object even after duplicate response. Handler verifies byte equality.
      if(error&&!(["409","Duplicate","ResourceAlreadyExists"].includes(String((error as {statusCode?:string}).statusCode??""))||/already exists|duplicate/i.test(error.message)))throw Error("STORAGE");
      return readExact(asset);
    },
    recordVerified:(actor,intent,kind,object,mime,size,sha)=>rpc<boolean>("service_tuktuk_fleet_media_verify_v1",{p_actor:actor,p_intent:intent,p_kind:kind,p_object:object,p_mime:mime,p_size:size,p_sha:sha}),
    inspect:(actor,execution,stop,key,intent)=>rpc<Record<Kind,VerifiedAsset>>("service_tuktuk_fleet_media_inspect_v1",{p_actor:actor,p_execution:execution,p_stop:stop,p_request:key,p_intent:intent}),
    finalize:(actor,execution,stop,key,intent,name,signatureSha,photoSha)=>rpc<{receipt_id:string,event_id:string}>("service_tuktuk_fleet_media_finalize_v1",{p_actor:actor,p_execution:execution,p_stop:stop,p_request:key,p_intent:intent,p_name:name,p_signature_sha:signatureSha,p_photo_sha:photoSha,p_confirmed:true}),
    readCurrent:(actor,execution,stop,kind)=>rpc<VerifiedAsset|ReceiptSummary>("service_tuktuk_fleet_media_read_current_v1",{p_actor:actor,p_execution:execution,p_stop:stop,p_kind:kind}),
    readExact,
  });
  const response=await handle(req);
  return new Response(response.body,{status:response.status,headers:{...Object.fromEntries(response.headers),...cors}});
 }catch{return new Response(JSON.stringify({error:"EVIDENCE_UNAVAILABLE"}),{status:409,headers:{...cors,"Content-Type":"application/json","Cache-Control":"no-store"}})}
});
