import {createRoot} from "react-dom/client";
import {CompanyRealInbox,type VerifiedRequest,type RouteSummary} from "../src/features/empresas-candidate/CompanyRealInbox";
import {CompanyIntakeRequestPanel} from "../src/features/empresas-candidate/CompanyIntakeRequestPanel";
import {intakePayload,intakeContentsPayload,parseIntakeDetail,type IntakeSummary} from "../src/features/empresas-candidate/company-intake-model";
const company={id:"11111111-1111-4111-8111-111111111111",project_id:"33333333-3333-4333-8333-333333333333",name:"Empresa ficticia"};
let result:IntakeSummary[]=[];
const recovery=new URL(location.href).searchParams.get("recovery");
const order="aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa",route="bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb",approval="cccccccc-cccc-4ccc-8ccc-cccccccccccc",offer="dddddddd-dddd-4ddd-8ddd-dddddddddddd";
let cancelled=false;
const root=createRoot(document.getElementById("root")!);
const request=():VerifiedRequest=>({order_id:order,company_id:company.id,company_name:company.name,submitted_at:"2026-12-30T00:00:00Z",departure_at:"2026-12-30T01:00:00Z",delivery_count:1,route_count:1,v1_total_cup_cents:100000,revision_id:null,revision_number:null,revision_total_cup_cents:100000,revision_accepted_at:null,approved_routes:1,selected_routes:1,proof_time_current:true,requires_native_recheck:true,state:cancelled?"cancelled":"selection_candidate"});
const routeDetail=():RouteSummary=>({route_id:route,ordinal:1,category:"tricycle",delivery_count:1,distance_m:1000,load_weight_g:1000,load_volume_mm3:1000000,completion_at:"2026-12-30T02:00:00Z",approval_id:approval,proposed_driver_id:null,proposed_vehicle_id:null,selected_driver_id:"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee",selected_vehicle_id:"fixture",net_cup_cents:85000,helper_cup_cents:0,offer_id:offer,offer_status:cancelled?"cancelled":"declined"});
if(recovery==="admin"){
 root.render(<CompanyRealInbox api={{async requests(){return {candidate_only:true,more:false,requests:[request()]}},async routes(id){if(id!==order)throw Error("ORDER");return {candidate_only:true,order_id:order,routes:[routeDetail()]}},async approve(){throw Error("FORBIDDEN")},async roster(){throw Error("FORBIDDEN")},async propose(){throw Error("FORBIDDEN")},async select(){throw Error("FORBIDDEN")},async issue(){throw Error("FORBIDDEN")},async cancel(id,reason,key){if(id!==order||reason!=="Rechazó el conductor"||!key)throw Error("CANCEL");cancelled=true;return order}}}/>);
}else if(recovery==="company"){
 root.render(<CompanyIntakeRequestPanel company={company} api={{async list(){return [{id:order,company_id:company.id,created_at:"2026-12-30T00:00:00Z",deliveries:1,state:"cancelled",route_count:1,delivered_count:0}]},async submit(){throw Error("No live submit")}}}/>);
}else if(new URL(location.href).searchParams.get("history")==="1"){
 const ids=["11111111-aaaa-4aaa-8aaa-aaaaaaaaaaaa","22222222-aaaa-4aaa-8aaa-aaaaaaaaaaaa","33333333-aaaa-4aaa-8aaa-aaaaaaaaaaaa"];
 const rows=ids.map(id=>({id,company_id:company.id,created_at:"2026-12-30T00:00:00Z",deliveries:1,state:"pending_load_review" as const}));
 const raw=(id:string,legacy:boolean)=>({intake_id:id,company_id:company.id,preferred_vehicles:legacy?null:2,deliveries:[{parcel_key:"fixture-parcel",recipient_name:legacy?"Receptor histórico":"Receptor privado",address:"Dirección ficticia",phone:"50000000",alternate_phone:null,reference:"Referencia ficticia",weight_g:null,length_mm:null,width_mm:null,height_mm:null,window_from:"10:00",window_until:"13:30",order_ref:legacy?null:"FICTICIO",package_count:legacy?null:3,products:legacy?null:[{name:"Producto reservado",quantity:"2",unit:"kg"}],observations:legacy?null:"Observación reservada",supplier:legacy?null:"Proveedor reservado"}]});
 root.render(<CompanyIntakeRequestPanel company={company} api={{async list(c){if(c.id!==company.id)throw Error("TENANT");return rows},async submit(){throw Error("DISABLED")},async intakeDetail(c,row){return parseIntakeDetail(raw(row.id===ids[2]?ids[0]:row.id,row.id===ids[1]),c,{...row,state:row.id===ids[0]?"in_service":row.state})}}}/>);
}else if(new URL(location.href).searchParams.get("suppliers")==="1"){
 root.render(<CompanyIntakeRequestPanel company={company} api={{async list(c){if(c.id!==company.id)throw Error("TENANT");return result},async submit(){throw Error("LEGACY")},async submitContents(c,d,key,contents,preferred){const p=intakePayload(d),x=intakeContentsPayload(d,contents,preferred);if(c.id!==company.id||p.length!==2||p[0].address===p[1].address||new Set(p.map(q=>q.parcel_key)).size!==2||preferred!==1||x[0].order_ref!=="IGUAL"||x[1].order_ref!=="IGUAL"||x[0].supplier!=="Proveedor A"||x[1].supplier!=="Proveedor B")throw Error("CROSS_PROVIDER");result=[{id:key,company_id:c.id,created_at:"2026-12-30T00:00:00Z",deliveries:2,state:"pending_load_review"}];return result[0]}}}/>);
}else if(new URL(location.href).searchParams.get("contents")==="1"){
 root.render(<CompanyIntakeRequestPanel company={company} api={{async list(c){if(c.id!==company.id)throw Error("TENANT");return result},async submit(){throw Error("LEGACY")},async submitContents(c,d,key,contents,preferred){const p=intakePayload(d),x=intakeContentsPayload(d,contents,preferred);if(c.id!==company.id||p.length!==1||p[0].window_from!=="10:00"||p[0].window_until!=="13:30"||p[0].address!=="Calle ficticia, Reparto ficticio, Municipio ficticio"||x[0].supplier!=="Proveedor ficticio A"||x[0].observations!=="Observación ficticia"||preferred!==2||x[0].order_ref!=="FICTICIO-1"||x[0].package_count!==3||JSON.stringify(x[0].products)!==JSON.stringify([{name:"Producto A",quantity:"2",unit:"kg"},{name:"Producto B",quantity:null,unit:null}]))throw Error("CONTENTS");result=[{id:key,company_id:c.id,created_at:"2026-12-30T00:00:00Z",deliveries:1,state:"pending_load_review"}];return result[0]}}}/>);
}else if(new URL(location.href).searchParams.get("import")==="1"){
 root.render(<CompanyIntakeRequestPanel company={company} api={{
  async list(c){if(c.id!==company.id)throw Error("TENANT");return result},
  async submit(c,d,k){
   const payload=intakePayload(d);
   if(c.id!==company.id||!k||payload.length!==2||new Set(payload.map(x=>x.parcel_key)).size!==2)throw Error("PAYLOAD");
   if(payload[0].recipient_name!=="Entrega ficticia A"||payload[0].phone!=="+5350000000"||payload[0].weight_g!==1500||payload[0].length_mm!==null||payload[0].address!=="Calle A, Palatino, Cerro")throw Error("IMPORT A");
   if(payload[1].recipient_name!=="Entrega ficticia B"||payload[1].phone!=="50000001"||payload[1].weight_g!==null)throw Error("IMPORT B");
   result=[{id:k,company_id:c.id,created_at:"2026-12-30T00:00:00Z",deliveries:2,state:"pending_load_review"}];return result[0]
  }
 }}/>);
}else {
root.render(<CompanyIntakeRequestPanel company={company} api={{async list(c){if(c.id!==company.id)throw Error("TENANT");if(result.length&&result[0].state==='pending_load_review'&&new URL(location.href).searchParams.get('direct')==='1'){result=[{...result[0],state:'route_draft_ready',draft_id:'55555555-5555-4555-8555-555555555555',route_count:1}]}return result},async submit(c,d,k){const p=intakePayload(d);if(c.id!==company.id||!k||p.length!==1||p[0].recipient_name!=="Persona de prueba"||p[0].phone!=="50000000"||p[0].alternate_phone!==null||p[0].weight_g!==null||p[0].length_mm!==null||p[0].window_from!=="10:00"||p[0].window_until!=="13:30")throw Error("PAYLOAD");const row:IntakeSummary={id:k,company_id:c.id,created_at:"2026-12-30T00:00:00Z",deliveries:1,state:"pending_load_review"};result=[row];return row},async prepareQuote(c,r){if(c.id!==company.id||r.state!=="route_draft_ready")throw Error("TENANT");result=[{...r,state:"quote_ready",quote_id:"44444444-4444-4444-8444-444444444444",quote_cup_cents:120000}]},async acceptPrice(c,r){if(c.id!==company.id||r.state!=="quote_ready"||r.quote_cup_cents!==120000)throw Error("QUOTE");result=[{...r,state:"quote_accepted"}]}}}/>);

}
