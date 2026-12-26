import {defineConfig} from "vite";
import react from "@vitejs/plugin-react";
import tailwind from "@tailwindcss/vite";
import {fileURLToPath} from "node:url";
import {dirname,resolve} from "node:path";
import {execFileSync} from "node:child_process";
const here=dirname(fileURLToPath(import.meta.url)),root=resolve(here,".."),fixture=resolve(here,"fixtures/dispatch-reference-browser");
const container=process.env.DISPATCH_PG_CONTAINER;
if(!container||!/^([0-9a-f]{12,64})$/.test(container))throw Error("Requires disposable fixture container");
const project="10000000-0000-0000-0000-000000000001",owner="20000000-0000-0000-0000-000000000001",operator="20000000-0000-0000-0000-000000000002";
const job="50000000-0000-0000-0000-000000000002",offer="70000000-0000-0000-0000-000000000002";
const val=(x,t)=>x==null?"null::"+t:"'"+String(x).replaceAll("'","''")+"'::"+t;
function sql(query){return execFileSync("docker",["exec","-i",container,"psql","-X","-qAt","-U","postgres","-d","dispatch_fixture","-v","ON_ERROR_STOP=1","-c",query],{encoding:"utf8",timeout:10000}).trim();}
const signatures={
 admin_marketplace_dispatch_references_ready:[["target_project_id","uuid"]],
 admin_get_marketplace_dispatch_reference:[["target_project_id","uuid"],["target_entity_kind","text"],["target_entity_id","uuid"]],
 admin_lookup_marketplace_dispatch_reference:[["target_project_id","uuid"],["target_reference","text"]],
 admin_get_marketplace_open_offer_whatsapp_payload:[["target_project_id","uuid"],["target_offer_id","uuid"]],
};
let jobAvailable=true;
function bridge(){return {name:"dispatch-ref-disposable-bridge",configureServer(server){
 server.middlewares.use("/__fixture",async(req,res)=>{
  res.setHeader("Content-Type","application/json");
  try{
   if(req.method==="POST"&&req.url==="/expire"){
     sql("update app_private.marketplace_open_scheduled_offers set claim_deadline=clock_timestamp()-interval '1 minute' where id='"+offer+"'");
     res.end(JSON.stringify({ok:true}));return;
   }
   if(req.method==="POST"&&req.url==="/close-job"){jobAvailable=false;res.end(JSON.stringify({ok:true}));return;}
   if(req.method!=="POST"||req.url!=="/rpc")throw Error("Unexpected fixture request");
   let raw="";for await(const chunk of req)raw+=chunk;
   const {actor,name,args}=JSON.parse(raw);
   if(![owner,operator].includes(actor))throw Error("Unauthorized fixture actor");
   if(name==="admin_get_marketplace_job_whatsapp_payload"){
     // Existing production eligibility RPC is covered by its own SQL fixture;
     // this stub intentionally models revalidation, while new references use real SQL below.
     if(!jobAvailable||actor!==owner||args.target_project_id!==project||args.target_job_id!==job)throw Error("JOB_NOT_SHAREABLE");
     res.end(JSON.stringify({data:{serviceCode:"passenger",origin:"Zona origen",destination:"Zona destino",vehicleCategory:"tricycle",price:2200,currency:"CUP",passengers:3}}));return;
   }
   if(!Object.hasOwn(signatures,name))throw Error("Unexpected RPC "+name);
   const params=signatures[name].map(([key,type])=>val(args[key],type));
   const statement="begin; set local role authenticated; set local \"request.jwt.claim.sub\"='"+actor+"'; select coalesce(to_jsonb(public."+name+"("+params.join(",")+")),'null'::jsonb);commit;";
   const data=JSON.parse(sql(statement));res.end(JSON.stringify({data}));
  }catch(e){res.end(JSON.stringify({error:{message:e.stderr?.toString().trim()||e.message}}));}
 });
}};}
const stub=resolve(fixture,"stub.tsx");
export default defineConfig({root:fixture,plugins:[react(),tailwind(),bridge()],resolve:{alias:[
 {find:"@/lib/supabase-auth",replacement:stub},{find:"@/lib/supabase",replacement:stub},{find:"@",replacement:resolve(root,"src")}
]},define:{"import.meta.env.VITE_ENABLE_MARKETPLACE_DISPATCH_REFERENCES":JSON.stringify("true")},
 server:{host:"127.0.0.1",port:4181,strictPort:true,fs:{allow:[root]}}});
