import {createClient} from "https://esm.sh/@supabase/supabase-js@2.110.8";
import {buildProof,type Ports,type Ids} from "./planner.ts";
import {loadHavanaOpenIndex} from "./geocoder.ts";
import {loadHavanaRoadGraph} from "./road.ts";
const allowed=new Set(["https://www.vrixora.com","https://vrixora.com","https://admin.vrixora.com"]);
const known=new Set(["INVALID_REQUEST","PLAN_LIMIT","DEPARTURE_PENDING","CAPACITY_PENDING","LOCATION_PENDING","NO_MAPPED_ROUTE","UNMAPPED_ROAD","ROUTE_BOUND"]);
Deno.serve(async req=>{
 const origin=req.headers.get("origin"),headers:Record<string,string>={"Cache-Control":"no-store","Content-Type":"application/json","Vary":"Origin"};
 if(origin&&allowed.has(origin)){headers["Access-Control-Allow-Origin"]=origin;headers["Access-Control-Allow-Headers"]="authorization, apikey, x-client-info, content-type";headers["Access-Control-Allow-Methods"]="POST, OPTIONS"}
 if(req.method==="OPTIONS")return new Response(null,{status:origin&&allowed.has(origin)?204:403,headers});
 const reply=(data:unknown,status:number)=>new Response(JSON.stringify(data),{status,headers});
 if(origin&&!allowed.has(origin))return reply({error:"FORBIDDEN"},403);
 if(req.method!=="POST")return reply({error:"METHOD"},405);
 if(Deno.env.get("TUKTUK_COMPANY_OSM_PROOF_ENABLED")!=="true")return reply({error:"DISABLED"},503);
 try{
  const token=/^Bearer ([^\s]{10,8192})$/.exec(req.headers.get("authorization")||"")?.[1];
  if(!token)return reply({error:"AUTH_REQUIRED"},401);
  const url=Deno.env.get("SUPABASE_URL"),key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");if(!url||!key)throw Error("CONFIGURATION");
  const client=createClient(url,key,{auth:{autoRefreshToken:false,persistSession:false}});
  const {data,error}=await client.auth.getUser(token);const user=data.user;
  if(error||!user||!user.email_confirmed_at||user.is_anonymous)return reply({error:"FORBIDDEN"},403);
  const reader=req.body?.getReader();if(!reader)throw Error("INVALID_REQUEST");
  let n=0;const chunks:Uint8Array[]=[];
  try{for(;;){const r=await reader.read();if(r.done)break;n+=r.value.length;if(n>4096){await reader.cancel();throw Error("INVALID_REQUEST")}chunks.push(r.value)}}finally{reader.releaseLock()}
  const body=new Uint8Array(n);let at=0;for(const c of chunks){body.set(c,at);at+=c.length}
  const v=JSON.parse(new TextDecoder().decode(body));
  if(!v||Array.isArray(v)||Object.keys(v).length!==3||!["company","order","plan"].every(k=>typeof v[k]==="string"))throw Error("INVALID_REQUEST");
  const ids:Ids={p_actor:user.id,p_company:v.company,p_order:v.order,p_plan:v.plan};
  const rpc=async<T>(name:string,params:Record<string,unknown>,nullable=false):Promise<T>=>{
   const {data,error}=await client.rpc(name,params);if(error||(!nullable&&data==null))throw Error("RPC_UNAVAILABLE");return data as T;
  };
  const ports:Ports={
    input:i=>rpc("service_tuktuk_company_osm_input_v4",i),
    capacity:i=>rpc("service_tuktuk_company_osm_capacity_refs_v4",i),
    existing:i=>rpc("service_tuktuk_company_existing_osm_proof_v4",i,true),
    recordGeocodes:(i,pickup,parcels,indexHash,graphHash)=>rpc("service_tuktuk_company_record_osm_geocodes_v4",{...i,p_pickup:pickup,p_parcels:parcels,p_index_sha:indexHash,p_graph_sha:graphHash}),
    bundle:(i,batch)=>rpc("service_tuktuk_company_route_bundle",{...i,p_batch:batch}),
    recordProof:(i,batch,results)=>rpc("service_tuktuk_company_record_osm_route_proof_v4",{...i,p_batch:batch,p_results:results}),
    index:loadHavanaOpenIndex,graph:loadHavanaRoadGraph,
  };
  const proof=await buildProof(ports,ids);
  return reply({proof_id:proof},200);
 }catch(e){const code=e instanceof Error&&known.has(e.message)?e.message:"PROOF_UNAVAILABLE";return reply({error:code},409)}
});
