import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";
import tailwind from "@tailwindcss/vite";
import { fileURLToPath } from "node:url";
import { dirname, resolve } from "node:path";
import { execFileSync } from "node:child_process";

const here=dirname(fileURLToPath(import.meta.url));
const root=resolve(here,"..");
const fixture=resolve(here,"fixtures/care-browser");
const container=process.env.CARE_PG_CONTAINER;
if (!container || !/^[0-9a-f]{12,64}$/.test(container)) throw new Error("Requires disposable CI postgres container");
const project="00000000-0000-4000-8000-000000000001";
const customer="00000000-0000-4000-8000-000000000002";
const owner="00000000-0000-4000-8000-000000000003";
const support="00000000-0000-4000-8000-000000000004";
const origin={lat:23.1,lon:-82.4,label:"Origen fixture"};
const destination={lat:23.11,lon:-82.42,label:"Destino fixture"};
const literal=(value,type) => value==null ? "null::"+type :
 "'"+String(value).replaceAll("'","''")+"'::"+type;
function sql(query) {
 return execFileSync("docker",["exec","-i",container,"psql","-X","-qAt","-U","postgres","-d","care_fixture","-v","ON_ERROR_STOP=1","-c",query],{encoding:"utf8",timeout:10000}).trim();
}
function actorSQL(actor, query) {
 if (![owner,support].includes(actor)) throw new Error("Unexpected fixture actor");
 return sql("begin; set local role authenticated; set local \"request.jwt.claim.sub\" = "+literal(actor,"text").replace("::text","")+"; "+query+"; commit;");
}
const signatures={
 admin_marketplace_dispatch_references_ready:[["target_project_id","uuid"]],
 admin_get_marketplace_dispatch_reference:[["target_project_id","uuid"],["target_entity_kind","text"],["target_entity_id","uuid"]],
 admin_lookup_marketplace_dispatch_reference:[["target_project_id","uuid"],["target_reference","text"]],
 admin_marketplace_care_manual_price_ready:[["target_project_id","uuid"]],
 admin_marketplace_care_attested_confirmation_ready:[["target_project_id","uuid"]],
 admin_confirm_marketplace_care_quote_attested:[["target_project_id","uuid"],["target_quote_id","uuid"],["target_confirmation_channel","text"],["target_confirmation_evidence","text"],["target_confirmed_facts","boolean"]],
 admin_prepare_marketplace_care_corrected_quote:[["target_project_id","uuid"],["target_customer_id","uuid"],["target_request_key","uuid"],["target_verified_route_id","uuid"],["target_expected_price","numeric"],["target_origin_text","text"],["target_destination_text","text"],["target_notes","text"],["target_old_quote_id","uuid"],["target_price_mode","text"],["target_manual_price","numeric"],["target_manual_reason","text"],["target_reason","text"]],
 admin_list_marketplace_whatsapp_quotes:[["target_project_id","uuid"]],
 admin_prepare_marketplace_whatsapp_quote:[["target_project_id","uuid"],["target_customer_id","uuid"],["target_request_key","uuid"],["target_verified_route_id","uuid"],["target_expected_price","numeric"],["target_origin_text","text"],["target_destination_text","text"],["target_notes","text"]],
 admin_prepare_marketplace_care_manual_quote:[["target_project_id","uuid"],["target_customer_id","uuid"],["target_request_key","uuid"],["target_verified_route_id","uuid"],["target_expected_price","numeric"],["target_origin_text","text"],["target_destination_text","text"],["target_manual_price","numeric"],["target_manual_reason","text"],["target_notes","text"]],
 admin_mark_marketplace_whatsapp_quote_sent:[["target_project_id","uuid"],["target_quote_id","uuid"]],
 admin_confirm_marketplace_whatsapp_quote:[["target_project_id","uuid"],["target_quote_id","uuid"],["target_acceptance_excerpt","text"]],
 admin_publish_marketplace_whatsapp_accepted_job:[["target_project_id","uuid"],["target_quote_id","uuid"],["target_verified_route_id","uuid"]],
 admin_publish_marketplace_care_manual_job:[["target_project_id","uuid"],["target_quote_id","uuid"],["target_verified_route_id","uuid"]],
 admin_publish_marketplace_care_job:[["target_project_id","uuid"],["target_customer_id","uuid"],["target_idempotency_key","uuid"],["target_service_code","text"],["target_vehicle_category_code","text"],["target_origin_text","text"],["target_destination_text","text"],["target_origin_point","jsonb"],["target_destination_point","jsonb"],["target_distance_km","numeric"],["target_route_duration_seconds","integer"],["target_expected_price","numeric"],["target_notes","text"],["target_cargo_weight_kg","numeric"],["target_contact_preference","text"],["target_verified_route_id","uuid"]],
};
function gateway(actor, body) {
 if (body.operation==="geocode") return {data:{data:[body.query.toLowerCase().includes("origen")?origin:destination]}};
 if (body.operation==="reverse_geocode") return {data:{data:{label:body.point.lat===origin.lat?origin.label:destination.label}}};
 if (body.operation==="route_quote") return {data:{data:{distance_km:3.8,duration_seconds:660,
 route_points:[origin,destination],prices:{passenger_by_category:{tricycle:{recommended_price:1975}}}}}};
 if (body.operation==="care_route_verify_v1" || body.operation==="care_route_verify_v2") {
  const v2=body.operation==="care_route_verify_v2";
  const count=v2?body.target_passenger_count:null;
  if(v2 && (!Number.isInteger(count)||count<1||count>64))throw new Error("bad actual count");
  if(v2 && actorSQL(actor,"select public.admin_marketplace_care_attested_confirmation_ready("+literal(project,"uuid")+")")!=="t")throw new Error("not authorized");
  if (body.project_id!==project || body.target_service_code!=="passenger" || body.target_vehicle_category_code!=="tricycle"
   || body.target_origin_point.lat!==origin.lat || body.target_destination_point.lat!==destination.lat)
      throw new Error("Invalid fixture route");
  const id=sql("insert into public.marketplace_admin_care_verified_routes(project_id,actor_user_id,service_code,vehicle_category_code,origin_point,destination_point,distance_km,duration_seconds,recommended_price,care_immediate_v2,passenger_count) values("+literal(project,"uuid")+","+literal(actor,"uuid")+",'passenger','tricycle',"+
   literal(JSON.stringify({lat:origin.lat,lon:origin.lon}),"jsonb")+","+literal(JSON.stringify({lat:destination.lat,lon:destination.lon}),"jsonb")+",3.8,660,1975,"+(v2?"true":"false")+","+literal(count,"integer")+") returning id");
  return {data:{data:{verified_route_id:id,recommended_price:1975,distance_km:3.8,duration_seconds:660,...(v2?{passenger_count:count,care_immediate_v2:true}:{})}}};
 }
 throw new Error("Unexpected fixture operation");
}
function bridge() {
 return {name:"care-disposable-postgres-bridge",configureServer(server){
  sql("insert into public.projects values("+literal(project,"uuid")+",'tuktuk-control'); insert into public.project_members values("+literal(project,"uuid")+","+literal(owner,"uuid")+",'owner'),("+literal(project,"uuid")+","+literal(support,"uuid")+",'support'); insert into public.customers values("+literal(project,"uuid")+","+literal(customer,"uuid")+",'Cliente fixture','+5350000000'); insert into app_private.marketplace_care_immediate_v2_policy values("+literal(project,"uuid")+",true); insert into app_private.marketplace_dispatch_reference_policy values("+literal(project,"uuid")+",true);");
  server.middlewares.use("/__fixture",async(req,res)=>{
   res.setHeader("Content-Type","application/json");
   try{
    if(req.method==="GET" && req.url==="/status"){
     const result=sql("select jsonb_build_object('jobs',coalesce((select jsonb_agg(to_jsonb(j) order by published_at) from public.jobs j),'[]'::jsonb),'offers',coalesce((select jsonb_agg(to_jsonb(o)) from public.fixture_offers o),'[]'::jsonb),'quotes',coalesce((select jsonb_agg(to_jsonb(q) order by created_at) from public.marketplace_admin_whatsapp_quotes q),'[]'::jsonb),'requests',coalesce((select jsonb_agg(to_jsonb(s)) from public.service_requests s),'[]'::jsonb))");
     res.end(result);return;
    }
    if(req.method==="POST" && ["/disable-v2","/enable-v2"].includes(req.url)){
     sql("update app_private.marketplace_care_immediate_v2_policy set enabled="+(req.url==="/enable-v2"?"true":"false"));
     res.end(JSON.stringify({ok:true}));return;
    }
    if(req.method!=="POST") throw new Error("Unexpected fixture method");
    let raw="";for await(const chunk of req)raw+=chunk;
    const {actor,name,args,body}=JSON.parse(raw);
    if (![owner,support].includes(actor)) throw new Error("Invalid fixture actor");
    if(req.url==="/gateway"){res.end(JSON.stringify(gateway(actor,body)));return;}
    if(req.url!=="/rpc")throw new Error("Unexpected fixture path");
    if(name==="admin_lookup_marketplace_care_customer"){
      res.end(JSON.stringify({data:{found:true,phone:args.target_phone,customer:{id:customer,display_name:"Cliente fixture",whatsapp_phone:"+5350000000"}}})); return;
    }
    if(name==="admin_marketplace_scheduled_assignments_ready"){res.end(JSON.stringify({data:false}));return;}
    if(!Object.hasOwn(signatures,name)) throw new Error("Unexpected fixture RPC "+name);
    const params=signatures[name].map(([key,type])=>literal(type==="jsonb" && args[key]!=null?JSON.stringify(args[key]):args[key],type)).join(",");
    const result=actorSQL(actor,"select coalesce(to_jsonb(public."+name+"("+params+")),\'null\'::jsonb)");
    res.end(JSON.stringify({data:JSON.parse(result)}));
   }catch(e){console.error("Fixture RPC/gateway failed:",e.stderr?.toString().trim()||e.message);res.end(JSON.stringify({error:{message:e.stderr?.toString().trim()||e.message}}));}
  });
 }};
}
const stub=resolve(fixture,"stub.tsx");
export default defineConfig({
 root:fixture, plugins:[react(),tailwind(),bridge()],
 resolve:{alias:[
  {find:"@/lib/supabase-auth",replacement:stub},
  {find:"@/lib/supabase",replacement:stub},
  {find:"@/lib/marketplace-map",replacement:stub},
  {find:"@/features/admin/MarketplaceTestRouteMap",replacement:stub},
  {find:"@/features/admin/MarketplaceScheduledAssignmentPanel",replacement:stub},
  {find:"@/features/admin/MarketplaceLiteContactCard",replacement:stub},
  {find:"@/features/admin/AdminWhatsAppOpenChooser",replacement:stub},
  {find:"@",replacement:resolve(root,"src")},
 ]},
 define:{"import.meta.env.VITE_ENABLE_SCHEDULED_ASSIGNMENTS":JSON.stringify("false"),"import.meta.env.VITE_ENABLE_OPEN_SCHEDULED_OFFERS":JSON.stringify("false"),"import.meta.env.VITE_ENABLE_CARE_IMMEDIATE_PASSENGERS":JSON.stringify("true"),"import.meta.env.VITE_ENABLE_MARKETPLACE_DISPATCH_REFERENCES":JSON.stringify("true")},
 server:{host:"127.0.0.1",port:4179,strictPort:true,fs:{allow:[root]}},
 cacheDir:resolve(root,"node_modules/.vite-care-fixture"),
});
