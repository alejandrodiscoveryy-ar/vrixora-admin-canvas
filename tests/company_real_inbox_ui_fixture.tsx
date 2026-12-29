import {createRoot} from "react-dom/client";
import {CompanyRealInbox} from "../src/features/empresas-candidate/CompanyRealInbox";
import {companyRealInboxAPI} from "../src/features/empresas-candidate/admin-real-inbox-api";
import type {VerifiedRequest,RouteSummary} from "../src/features/empresas-candidate/CompanyRealInbox";
const uid=(n:number)=>"00000000-0000-4000-8000-"+String(n).padStart(12,"0");
const project=uid(100),order=uid(200),company=uid(300),revision=uid(900);
const record:VerifiedRequest={order_id:order,company_id:company,company_name:"Empresa de prueba",submitted_at:"2026-12-29T23:00:00Z",departure_at:"2026-12-30T18:00:00Z",delivery_count:5,route_count:2,v1_total_cup_cents:1500000,revision_id:null,revision_number:null,revision_total_cup_cents:null,revision_accepted_at:null,approved_routes:0,selected_routes:0,proof_time_current:true,requires_native_recheck:true,state:"pending_review"};
const routes:RouteSummary[]=[1,2].map(i=>({route_id:uid(400+i),ordinal:i,category:"tricycle",delivery_count:i===1?3:2,distance_m:3200,load_weight_g:4000,load_volume_mm3:5000,completion_at:"2026-12-30T20:00:00Z",approval_id:null,proposed_driver_id:null,proposed_vehicle_id:null,selected_driver_id:null,selected_vehicle_id:null,net_cup_cents:null,helper_cup_cents:null}));
const drivers=[{driver_id:uid(701),display_name:"Conductor Uno",vehicle_id:"veh-1",category_code:"tricycle"},{driver_id:uid(702),display_name:"Conductor Dos",vehicle_id:"veh-2",category_code:"tricycle"}];
const requests:string[]=[];
const rpc=async(name:string,args:Record<string,unknown>):Promise<unknown>=>{
 if(args.p_project!==project)throw Error("PROJECT");
 requests.push(name);
 if(name==="admin_tuktuk_company_verified_requests")return {candidate_only:true,more:false,requests:[{...record}]};
 if(name==="admin_tuktuk_company_verified_request_routes")return {candidate_only:true,order_id:order,routes:routes.map(r=>({...r}))};
 if(name==="admin_tuktuk_company_review_route"){const r=routes.find(r=>r.route_id===args.p_route);if(!r||args.p_order!==order||r.approval_id)throw Error("ROUTE");r.approval_id=uid(500+r.ordinal);record.approved_routes++;if(record.approved_routes===2)record.state="pending_revision";return r.approval_id;}
 if(name==="admin_tuktuk_company_review_roster")return {approval_id:args.p_approval,candidates:drivers.map(d=>({...d})),truncated:false};
 if(name==="admin_tuktuk_company_propose_revision"){const a=args.p_inputs as {approval_id:string;driver_id:string;vehicle_id:string}[];if(a.length!==2||a[0].driver_id===a[1].driver_id||args.p_order!==order)throw Error("INPUT");for(const input of a){const r=routes.find(r=>r.approval_id===input.approval_id)!;r.proposed_driver_id=input.driver_id;r.proposed_vehicle_id=input.vehicle_id;r.net_cup_cents=600000;r.helper_cup_cents=300000;}record.state="pending_revision_acceptance";record.revision_id=revision;record.revision_number=1;record.revision_total_cup_cents=1600000;return {revision_id:revision};}
 if(name==="admin_tuktuk_company_select_revision"){if(args.p_revision!==revision||record.state!=="ready_for_selection_recheck")throw Error("ACCEPT");for(const r of routes){r.selected_driver_id=r.proposed_driver_id;r.selected_vehicle_id=r.proposed_vehicle_id}record.state="selection_candidate";record.selected_routes=2;return revision;}
 throw Error("Unexpected operation");
};
const root=document.getElementById("root")!;
createRoot(root).render(<><button type="button" onClick={()=>{if(record.state!=="pending_revision_acceptance")throw Error("fixture acceptance");record.state="ready_for_selection_recheck";record.revision_accepted_at="2026-12-29T23:20:00Z";}}>Fixture: aceptación de empresa</button><CompanyRealInbox api={companyRealInboxAPI(project,rpc)}/></>);
