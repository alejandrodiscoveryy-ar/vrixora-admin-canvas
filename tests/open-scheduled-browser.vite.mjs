import {defineConfig} from "vite";
import react from "@vitejs/plugin-react";
import tailwind from "@tailwindcss/vite";
import {fileURLToPath} from "node:url";
import {dirname,resolve} from "node:path";
import {execFileSync} from "node:child_process";
const here=dirname(fileURLToPath(import.meta.url)),root=resolve(here,".."),fixture=resolve(here,"fixtures/open-scheduled-browser");
const container=process.env.OPEN_PG_CONTAINER;
if(!container||!/^([0-9a-f]{12,64})$/.test(container))throw Error("Requires disposable fixture container");
const project="00000000-0000-4000-8000-000000000001",customer="00000000-0000-4000-8000-000000000022",
 owner="00000000-0000-4000-8000-000000000010",support="00000000-0000-4000-8000-000000000011";
const points={origin:{lat:23.1,lon:-82.4,label:"Origen visual"},stop:{lat:23.11,lon:-82.41,label:"Parada visual"},destination:{lat:23.12,lon:-82.42,label:"Destino visual"}};
const val=(x,t)=>x==null?"null::"+t:"'"+(typeof x==="object"?JSON.stringify(x):String(x)).replaceAll("'","''")+"'::"+t;
function sql(query){return execFileSync("docker",["exec","-i",container,"psql","-X","-qAt","-U","postgres","-d","open_fixture","-v","ON_ERROR_STOP=1","-c",query],{encoding:"utf8",timeout:10000}).trim();}
function asActor(actor,fn,params,service=false){
 if(![owner,support].includes(actor))throw Error("Unknown fixture actor");
 const role=service?"service_role":"authenticated";
 const statement="begin; set local role "+role+"; set local \"request.jwt.claim.sub\" = '"+actor+"'; select to_jsonb(public."+fn+"("+params.join(",")+"));commit;";
 return JSON.parse(sql(statement));
}
const signatures={
 marketplace_server_time_v1:[],
 admin_get_open_scheduled_android_policy:[["p_project_id","uuid"]],
 admin_set_open_scheduled_android_policy:[["p_project_id","uuid"],["p_mode","text"],["p_expected_revision","integer"],["p_reason","text"]],
 admin_marketplace_open_scheduled_ready:[["p_project_id","uuid"]],
 admin_list_marketplace_open_scheduled_offers:[["p_project_id","uuid"]],
 admin_prepare_marketplace_open_scheduled_offer:[["p_project_id","uuid"],["p_customer_id","uuid"],["p_request_key","uuid"],
  ["p_route_proof_id","uuid"],["p_origin_area","text"],["p_destination_area","text"],["p_duration_minutes","integer"],["p_claim_deadline","timestamptz"],
  ["p_price_mode","text"],["p_expected_official_price","integer"],["p_manual_price","integer"],["p_manual_reason","text"],["p_notes","text"]],
 admin_publish_marketplace_open_scheduled_offer:[["p_project_id","uuid"],["p_offer_id","uuid"],["p_accepted_price","integer"],["p_accepted_pickup","timestamptz"],["p_channel","text"],["p_acceptance_excerpt","text"]],
 admin_cancel_marketplace_open_scheduled_offer:[["p_project_id","uuid"],["p_offer_id","uuid"]],
};
function gateway(actor,body){
 if(body.operation==="geocode"){
  const point=body.query.toLowerCase().includes("parada")?points.stop:body.query.toLowerCase().includes("origen")?points.origin:points.destination;
  return {data:{data:[point]}};
 }
 if(body.operation==="reverse_geocode")return {data:{data:{label:"Punto fixture"}}};
 if(body.operation==="care_open_scheduled_route_verify_v1"){
  const params=[val(project,"uuid"),val(actor,"uuid"),val(body.pickup_at,"timestamptz"),val(body.vehicle_code,"text"),
    val(body.passenger_count,"integer"),val(body.origin,"jsonb"),val(body.destination,"jsonb"),val(body.waypoints,"jsonb"),val(3800,"integer"),val(660,"integer")];
  return {data:{data:asActor(actor,"service_record_marketplace_open_scheduled_route",params,true)}};
 }
 throw Error("Unexpected fixture operation "+body.operation);
}
function bridge(){return {name:"open-scheduled-disposable-bridge",configureServer(server){
 server.middlewares.use("/__fixture",async(req,res)=>{
  res.setHeader("Content-Type","application/json");
  try{
   if(req.method==="GET"&&req.url==="/status"){
    res.end(sql("select jsonb_build_object('jobs',(select count(*) from public.jobs),'offers',coalesce((select jsonb_agg(jsonb_build_object('id',o.id,'status',o.status,'price_cup',o.price_cup,'official_price',o.official_price,'price_mode',o.price_mode,'passengers',o.passenger_count,'pickup_at',o.pickup_at,'stops',jsonb_array_length(p.waypoints))) from app_private.marketplace_open_scheduled_offers o join app_private.marketplace_open_scheduled_route_proofs p on p.id=o.route_proof_id),'[]'::jsonb))"));return;
   }
   let raw="";for await(const chunk of req)raw+=chunk;
   const {actor,name,args,body}=JSON.parse(raw);
   if(![owner,support].includes(actor))throw Error("Invalid fixture actor");
   if(req.url==="/gateway"){res.end(JSON.stringify(gateway(actor,body)));return;}
   if(req.url!=="/rpc")throw Error("Invalid fixture path");
   if(name==="admin_lookup_marketplace_care_customer"){
     res.end(JSON.stringify({data:{found:true,phone:args.target_phone,customer:{id:customer,display_name:"Cliente fixture C",whatsapp_phone:"+5350000002"}}}));return;
   }
   if(name==="admin_marketplace_care_manual_price_ready"){res.end(JSON.stringify({data:actor===owner}));return;}
   if(name==="admin_marketplace_scheduled_assignments_ready"){res.end(JSON.stringify({data:false}));return;}
   if(!Object.hasOwn(signatures,name))throw Error("Unexpected RPC "+name);
   const data=asActor(actor,name,signatures[name].map(([key,type])=>val(args[key],type)));
   res.end(JSON.stringify({data}));
  }catch(e){console.error("Fixture open bridge:",e.stderr?.toString().trim()||e.message);res.end(JSON.stringify({error:{message:e.stderr?.toString().trim()||e.message}}));}
 });
}};}
const stub=resolve(fixture,"stub.tsx");
export default defineConfig({
 root:fixture,plugins:[react(),tailwind(),bridge()],
 resolve:{alias:[
 {find:"@/lib/supabase-auth",replacement:stub},{find:"@/lib/supabase",replacement:stub},
 {find:"@/lib/marketplace-map",replacement:stub},{find:"@/features/admin/MarketplaceTestRouteMap",replacement:stub},
 {find:"@/features/admin/MarketplaceScheduledAssignmentPanel",replacement:stub},{find:"@/features/admin/MarketplaceLiteContactCard",replacement:stub},
 {find:"@/features/admin/AdminWhatsAppOpenChooser",replacement:stub},{find:"@",replacement:resolve(root,"src")}
 ]},
 define:{"import.meta.env.VITE_ENABLE_SCHEDULED_ASSIGNMENTS":JSON.stringify("false"),"import.meta.env.VITE_ENABLE_OPEN_SCHEDULED_OFFERS":JSON.stringify("true")},
 server:{host:"127.0.0.1",port:4180,strictPort:true,fs:{allow:[root]}},cacheDir:resolve(root,"node_modules/.vite-open-fixture")
});
