import { createRoot } from "react-dom/client";
import { CompanyContactPanel } from "../src/features/admin/CompanyContactPanel";
import { CompanyPortal } from "../src/features/empresas-candidate/CompanyPortal";
import { createPortalTenantScope } from "../src/features/empresas-candidate/portal-tenant-scope";
import type { PortalAPI } from "../src/features/empresas-candidate/portal-api";
import { syntheticVisualPlan } from "../src/features/empresas-candidate/portal-model";
import type { Actor, Company, OrderDetail, OrderSummary, Quote, ReviewSummary } from "../src/features/empresas-candidate/portal-model";
const root=document.getElementById("root")!;
const one:Company={id:"11111111-1111-4111-8111-111111111111",project_id:"33333333-3333-4333-8333-333333333333",name:"Print Market de prueba"};
const two:Company={id:"22222222-2222-4222-8222-222222222222",project_id:one.project_id,name:"Otra empresa de prueba"};
const quoteId="44444444-4444-4444-8444-444444444444",orderId="55555555-5555-4555-8555-555555555555",proofId="66666666-6666-4666-8666-666666666666", invite="77777777-7777-4777-8777-777777777777";
let a:Actor|null=null, authorized=false;const listeners=new Set<()=>void>();const orders:Record<string,OrderSummary[]>={[one.id]:[],[two.id]:[]};
const detail:Record<string,OrderDetail>={};const api:PortalAPI={
 mode:"fixture",async currentActor(){return a},subscribe(fn){listeners.add(fn);return()=>listeners.delete(fn)},
 async signIn(){a={id:"user-test",email:"empresa@example.test"};listeners.forEach(f=>f())},async signOut(){a=null;listeners.forEach(f=>f())},
 async claim(i){if(!a||i!==invite)throw Error("INVITE");authorized=true;},
 async companies(actor){return authorized&&a?.id===actor.id?[one,two]:[]},
 async orders(c){if(!a||!authorized||!(c.id in orders))throw Error("FORBIDDEN");return orders[c.id]},
 async detail(c,id){if(!a||!authorized||detail[id]?.order.company_id!==c.id)throw Error("FORBIDDEN");return detail[id]},
 async propose(c,ds,vehicle){if(!authorized||!ds.length)throw Error("PLAN");return{proofId,status:"verified",routes:[{keys:ds.map(d=>d.key),vehicle}],points:ds.map((d,i)=>({key:d.key,x:20+i*10,y:30+i*10}))}},
 async submit(c,ds,p,_request,_quoteRequest){if(!a||!authorized||c.id!==one.id)throw Error("FORBIDDEN");const summary={id:orderId,company_id:c.id,created_at:"2026-12-29T12:00:00Z"};const q:Quote={id:quoteId,orderId,totalCupCents:ds.length*242500+p.routes.length*300000,deliveries:ds.length,routes:p.routes.length,acceptedAt:null};orders[c.id]=[summary];detail[orderId]={order:summary,contacts:ds.map(d=>({id:d.key,recipient_name:d.recipientName,address:d.address,phone:d.phone,alternate_phone:d.alternatePhone||null,reference:d.reference})),routes:p.routes.map((r,i)=>({id:String(i),vehicle_type:r.vehicle,ordinal:i+1})),quotes:[q]};return q},
 async accept(c,q){if(!a||detail[q.orderId]?.order.company_id!==c.id)throw Error("FORBIDDEN");const v={...q,acceptedAt:"2026-12-29T12:01:00Z"};detail[q.orderId].quotes=[v];return v}
};
const accessPilot:PortalAPI={...api,mode:"access-pilot",async companies(actor){return authorized&&a?.id===actor.id?[one]:[]},async orders(c){if(!a||!authorized||c.id!==one.id)throw Error("FORBIDDEN");return []},async detail(){throw Error("PILOT_NO_REAL_ORDERS")},async propose(c,deliveries,vehicle){if(!a||!authorized||c.id!==one.id)throw Error("FORBIDDEN");return syntheticVisualPlan(deliveries,vehicle)},submit:undefined,accept:undefined};
const neutralRows=[one,two];let neutralRevoked=false;
const neutralScope=createPortalTenantScope({fixedCompany:null,currentActor:async()=>a,
 loadDiscovery:async()=>authorized&&a?(neutralRevoked?[one]:neutralRows):[],
 loadContext:async(id)=>authorized&&a?(neutralRevoked?[one]:neutralRows).find(c=>c.id===id)||null:null});
const neutralPilot:PortalAPI={...accessPilot,companies:neutralScope.companies,
 subscribe(fn){const f=()=>{neutralScope.invalidate();fn()};listeners.add(f);return()=>listeners.delete(f)},
 async claim(i){await api.claim(i);neutralScope.invalidate()},
 async orders(c){await neutralScope.requireAccess(c);return []},
 async propose(c,ds,v){await neutralScope.requireAccess(c);return syntheticVisualPlan(ds,v)}};
const reviewRows:ReviewSummary[]=[];
const reviewPilot:PortalAPI={...accessPilot,async reviewList(c){if(!a||!authorized||c.id!==one.id)throw Error("FORBIDDEN");return [...reviewRows]},async reviewSubmit(c,ds,p,_key){if(!a||!authorized||c.id!==one.id)throw Error("FORBIDDEN");const r:ReviewSummary={id:crypto.randomUUID(),company_id:c.id,delivery_count:ds.length,vehicle:p.routes[0].vehicle,route_counts:p.routes.map(r=>r.keys.length),state:"pending",reason:null,created_at:new Date().toISOString(),decided_at:null};reviewRows.push(r);return r}};
const mode=new URL(location.href).searchParams.get("mode");let savedContact:unknown=null;
const contactRPC=async(name:string,args:Record<string,unknown>)=>{
 if(name==="admin_tuktuk_company_print_market_contact_get")return savedContact;
 if(name==="admin_tuktuk_company_print_market_contact_save"){savedContact={company_id:one.id,version:1,email:args.p_email,whatsapp:args.p_whatsapp};return savedContact}
 throw Error("Unexpected RPC");
};
createRoot(root).render(mode==="neutral"?<><button onClick={()=>{neutralRevoked=true;listeners.forEach(f=>f())}}>Revocar selección ficticia</button><CompanyPortal api={neutralPilot}/></>:mode==="contact"?<CompanyContactPanel projectId={one.project_id} rpc={contactRPC}/>:<CompanyPortal api={mode==="review"?reviewPilot:mode==="access"?accessPilot:api}/>);
