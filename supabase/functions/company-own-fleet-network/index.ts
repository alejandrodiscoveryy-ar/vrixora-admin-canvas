import {createClient} from "https://esm.sh/@supabase/supabase-js@2.110.8";
import {buildNetworkEvidence,type Ports,type Ids} from "./planner.ts";
import {buildSegmentEvidence,assertSegmentIdentity,type SegmentPorts,type SegmentIds} from "./planner-segment.ts";
import {loadHavanaOpenIndex} from "../company-osm-proof/geocoder.ts";
import {loadHavanaRoadGraph} from "../company-osm-proof/road.ts";
const originAllowed="https://admin.vrixora.com";
const known=new Set(["INVALID_REQUEST","INVALID_INPUT","LOCATION_PENDING","LOCATION_CHANGED","WINDOW","ROUTE_BOUND","INVALID_ROUTE","NO_MAPPED_ROUTE","UNMAPPED_ROAD"]);
Deno.serve(async req=>{
 const origin=req.headers.get("origin"),headers:Record<string,string>={"Cache-Control":"no-store","Content-Type":"application/json","Vary":"Origin"};
 if(origin===originAllowed){headers["Access-Control-Allow-Origin"]=originAllowed;headers["Access-Control-Allow-Headers"]="authorization, apikey, x-client-info, content-type";headers["Access-Control-Allow-Methods"]="POST, OPTIONS"}
 if(req.method==="OPTIONS")return new Response(null,{status:origin===originAllowed?204:403,headers});
 const reply=(data:unknown,status:number)=>new Response(JSON.stringify(data),{status,headers});
 if(origin&&origin!==originAllowed)return reply({error:"FORBIDDEN"},403);if(req.method!=="POST")return reply({error:"METHOD"},405);
 if(Deno.env.get("TUKTUK_OWN_FLEET_NETWORK_ENABLED")!=="true")return reply({error:"DISABLED"},503);
 try{
  const token=/^Bearer ([^\s]{10,8192})$/.exec(req.headers.get("authorization")||"")?.[1];if(!token)return reply({error:"AUTH_REQUIRED"},401);
  const url=Deno.env.get("SUPABASE_URL"),key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");if(!url||!key)throw Error("CONFIGURATION");
  const client=createClient(url,key,{auth:{autoRefreshToken:false,persistSession:false}}),{data,error}=await client.auth.getUser(token);const u=data.user;
  if(error||!u||!u.email_confirmed_at||u.is_anonymous)return reply({error:"FORBIDDEN"},403);
  const reader=req.body?.getReader();if(!reader)throw Error("INVALID_REQUEST");let len=0;const chunks:Uint8Array[]=[];
  try{for(;;){const x=await reader.read();if(x.done)break;len+=x.value.length;if(len>4096){await reader.cancel();throw Error("INVALID_REQUEST")}chunks.push(x.value)}}finally{reader.releaseLock()}
  const bytes=new Uint8Array(len);let at=0;for(const c of chunks){bytes.set(c,at);at+=c.length}const b=JSON.parse(new TextDecoder().decode(bytes));
  if(!b||typeof b!=="object"||Array.isArray(b)||!["project","org","review"].every(k=>typeof b[k]==="string")||b.project!=="dfb41cea-a812-46f2-b511-7a60bd3d78af")throw Error("INVALID_REQUEST");
  const ids:Ids={p_project:b.project,p_org:b.org,p_actor:u.id,p_review:b.review};
  const rpc=async<T>(name:string,args:Record<string,unknown>):Promise<T>=>{const {data,error}=await client.rpc(name,args);if(error||data==null)throw Error("EVIDENCE_UNAVAILABLE");return data as T};
  if(b.operation==="segment"){
   if(Object.keys(b).length!==7||typeof b.journey!=="string"||typeof b.route!=="number"||typeof b.segment!=="number")throw Error("INVALID_REQUEST");
   const segmentIds:SegmentIds={...ids,p_journey:b.journey,p_route:b.route,p_segment:b.segment};
   const segmentPorts:SegmentPorts={input:i=>rpc("service_tuktuk_fleet_segment_input_v2",i),record:(i,digest,indexHash,graphHash,legs)=>rpc("service_tuktuk_fleet_segment_record_v2",{...i,p_digest:digest,p_index_sha:indexHash,p_graph_sha:graphHash,p_legs:legs}),index:loadHavanaOpenIndex,graph:loadHavanaRoadGraph};
   await buildSegmentEvidence(segmentPorts,segmentIds);
   return reply({state:"segment_checked_only",route:b.route,segment:b.segment},200);
  }
  if(b.operation==="finalize"){
   if(Object.keys(b).length!==5||typeof b.journey!=="string")throw Error("INVALID_REQUEST");
   assertSegmentIdentity({...ids,p_journey:b.journey,p_route:1,p_segment:1});
   const proof_id=await rpc<string>("service_tuktuk_fleet_segment_finalize_v2",{...ids,p_journey:b.journey});
   return reply({proof_id,state:"network_checked_only"},200);
  }
  if(Object.keys(b).length!==3)throw Error("INVALID_REQUEST");
  const ports:Ports={input:i=>rpc("service_tuktuk_fleet_evidence_input_v1",i),record:(i,digest,indexHash,graphHash,routes)=>rpc("service_tuktuk_fleet_record_network_v1",{...i,p_digest:digest,p_index_sha:indexHash,p_graph_sha:graphHash,p_routes:routes}),index:loadHavanaOpenIndex,graph:loadHavanaRoadGraph};
  const proof_id=await buildNetworkEvidence(ports,ids);return reply({proof_id,state:"network_checked_only"},200);
 }catch(e){return reply({error:e instanceof Error&&known.has(e.message)?e.message:"EVIDENCE_UNAVAILABLE"},409)}
});
