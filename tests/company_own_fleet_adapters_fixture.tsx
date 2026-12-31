import React from "react";
import {createRoot} from "react-dom/client";
import {OwnFleetPortal} from "../src/features/empresas-candidate/OwnFleetPortal";
import {createFleetDataAPI,createFleetAdminAPI,FLEET_PROJECT,type FleetPortalAPI} from "../src/features/empresas-candidate/own-fleet-api";
import {CompanyOwnFleetAdminPanel} from "../src/features/admin/CompanyOwnFleetAdmin";
const a="00000000-0000-0000-0000-000000000301",b="00000000-0000-0000-0000-000000000302",u="00000000-0000-0000-0000-000000000202",id="00000000-0000-0000-0000-000000000601",rev="00000000-0000-0000-0000-000000000701",vehicle="00000000-0000-0000-0000-000000000501";
const params=new URLSearchParams(location.search),role=params.get("role")||"manager",admin=params.get("admin")==="1",preselect=params.get("preselection")==="1";
const vehicle2="00000000-0000-0000-0000-000000000502",driver2="00000000-0000-0000-0000-000000000206",driver1="00000000-0000-0000-0000-000000000204";
const ctx={org_id:a,project_id:FLEET_PROJECT,name:"Ficticia A",role,service:"own_fleet"},other={...ctx,org_id:b,name:"Ficticia B"};
let actor={id:u,email:"fixture@example.test"} as {id:string;email:string}|null,listener=()=>{};
let rows:any[]=[],parcels:any[]=[],orderContents:any[]=[],latest:any=null,journeySnapshot:any=null,orgs:any[]=[],preparedVehicles:any[]=[],preparedStaff=0;
const review="00000000-0000-0000-0000-000000000901",proof="00000000-0000-0000-0000-000000000999";let evidenceState="location_pending";let checkedSegments=0;const loadId="00000000-0000-0000-0000-000000000A03";let recordedParcels:any=null,recordedVehicles:any=null;
let selected:any=null,physical:any=null;
const car=(id:string,vehicle_code:string)=>({id,vehicle_code,category:"triciclo",max_weight_g:100000,cargo_length_mm:1000,cargo_width_mm:1000,cargo_height_mm:1000});
if(preselect){
 const deliveries=["one","two"];parcels=deliveries.map((parcel_key,i)=>({parcel_key,recipient_name:"Ficticia "+(i+1),address:"Esquina "+i,phone:"5000000"+i,alternate_phone:null,reference:"Portal",weight_g:1000,length_mm:100,width_mm:100,height_mm:100,window_from:null,window_until:null}));
 latest={id:rev,batch_id:id,revision:1,pickup:"Origen ficticio",depart_local:"2026-12-31T08:00",state:"draft_unverified",routes:[vehicle,vehicle2].map((vehicle_id,i)=>({ordinal:i+1,category:"triciclo",vehicle_id,parcel_keys:[deliveries[i]]}))};
 rows=[{id,created_at:"2026-12-30T00:00:00Z",deliveries:2,unknown_load:0,latest_draft_id:rev}];
 orgs=[{org_id:a,transport_company_id:null,name:"Ficticia A",active:true,own_fleet_enabled:false,staff_active:2,vehicles_active:2}];
 preparedVehicles=[{...car(vehicle,"A1"),status:"prepared"},{...car(vehicle2,"A2"),status:"active"}];
}
const calls:string[]=[];(window as any).calls=calls;
const client={async rpc(name:string,args:Record<string,any>){calls.push(name);let data:unknown=null;const op=name.replace("tuktuk_fleet_","").replace(/_v[12]$/,"");
 switch(op){
 case "contexts":data=role==="none"?[]:role==="manager"?[ctx,other]:[ctx];break;
 case "context":data=args.p_org===a?ctx:args.p_org===b&&role==="manager"?other:null;break;
 case "list_batches":data=args.p_org===a?rows:[];break;
 case "batch_details":data=parcels;break;
 case "order_contents_read":data=orderContents;break;
 case "roster":if(preselect){data=[car(vehicle,"A1"),car(vehicle2,"A2")];break;}data=[{id:vehicle,vehicle_code:"A1",category:"triciclo",max_weight_g:null,cargo_length_mm:null,cargo_width_mm:null,cargo_height_mm:null}];break;
 case "latest_draft":data=latest;break;
 case "journey_segments_read":data=journeySnapshot;break;
 case "prepare_journey_segments":{
  const journeys=args.p_plan.map((p:any,i:number)=>{const r=latest.routes[i];let offset=0;return {route_ordinal:r.ordinal,vehicle_id:r.vehicle_id,segments:p.segment_counts.map((count:number,j:number)=>{const seg={ordinal:j+1,offset,parcel_keys:r.parcel_keys.slice(offset,offset+count)};offset+=count;return seg})}});
  journeySnapshot={id:rev,draft_id:latest.id,state:"segmented_draft_only",journeys};data=rev;break;
 }
 case "submit_order_batch":orderContents=args.p_contents;
 case "submit_batch":parcels=args.p_deliveries;rows=[{id,created_at:"2026-12-30T00:00:00Z",deliveries:parcels.length,unknown_load:parcels.length,latest_draft_id:null}];data=id;break;
 case "save_draft":journeySnapshot=null;latest={id:rev,batch_id:id,revision:1,pickup:args.p_pickup,depart_local:args.p_depart_local,state:"draft_unverified",routes:args.p_routes.map((r:any,i:number)=>({...r,ordinal:i+1}))};rows[0].latest_draft_id=rev;data=rev;break;
 case "review_locations":evidenceState="network_pending";data=review;break;
 case "evidence_status":data={draft_id:rev,review_id:evidenceState==="location_pending"?null:review,proof_id:evidenceState==="network_checked_only"?proof:null,state:evidenceState};break;
 case "load_input":data={draft_id:rev,proof_id:evidenceState==="network_checked_only"?proof:null,source_digest:"b".repeat(64),load_review_id:recordedParcels?loadId:null,recorded_parcels:recordedParcels,recorded_vehicles:recordedVehicles,state:evidenceState!=="network_checked_only"?"network_pending":recordedParcels?"load_reviewed_only":"measurements_pending",routes:latest.routes.map((r:any,i:number)=>({ordinal:i+1,category:r.category,vehicle_id:r.vehicle_id,vehicle_active:!!r.vehicle_id,vehicle:r.vehicle_id?{weight_g:null,length_mm:null,width_mm:null,height_mm:null}:null,parcels:r.parcel_keys.map((k:string)=>{const p=parcels.find(x=>x.parcel_key===k);return {parcel_key:k,weight_g:p.weight_g,length_mm:p.length_mm,width_mm:p.width_mm,height_mm:p.height_mm}})}))};break;
 case "review_load":if(!args.p_attested||!args.p_parcels||!args.p_vehicles)throw Error("LOAD");recordedParcels=args.p_parcels;recordedVehicles=args.p_vehicles;data=loadId;break;
 case "physical_lookup":data={vehicle_id:args.p_vehicle,registration_key:args.p_registration,native_vehicle_id:null,identity_id:physical?.registration===args.p_registration?physical.id:null,state:physical?.registration===args.p_registration?"recorded_current":"independent_candidate"};break;
 case "prepare_physical_identity":if(!args.p_attested||args.p_native_id!==null)throw Error("PHYSICAL");physical={registration:args.p_registration,id:review};data=review;break;
 case "preselection_input":data={draft_id:latest.id,journey_id:rev,journey_digest:"a".repeat(64),load_review_id:loadId,proof_id:proof,departure:latest.depart_local,routes:latest.routes.map((r:any,i:number)=>({route_ordinal:r.ordinal,vehicle_id:r.vehicle_id,vehicle_code:"A"+(i+1),identity_id:r.vehicle_id,physical_ready:true})),drivers:[driver1,driver2].map((driver_id,i)=>({driver_id,label:"fixture"+i+"@example.test",activated_at:"2026-12-30T00:00:00Z"})),state:selected?"preselected_only":"preselection_ready",source_digest:"b".repeat(64),preselection_id:selected?review:null,selection:selected};break;
 case "prepare_preselection":if(!args.p_confirmed||args.p_source!=="b".repeat(64))throw Error("SELECTION");selected=args.p_assignments.map((x:any,i:number)=>({...x,vehicle_id:latest.routes[i].vehicle_id,identity_id:latest.routes[i].vehicle_id}));data=review;break;
 case "admin_orgs":data=orgs;break;
 case "transport_choices":data=orgs.length?[]:[{id:b,name:"Transporte ficticio"}];break;
 case "prepare_org":orgs=[{org_id:a,transport_company_id:args.p_transport_company,name:args.p_own_name||"Transporte ficticio",active:true,own_fleet_enabled:false,staff_active:0,vehicles_active:0}];data=a;break;
 case "admin_detail":data={org_id:a,staff_prepared:preparedStaff,vehicles:preparedVehicles};break;
 case "prepare_staff":preparedStaff++;data=u;break;
 case "prepare_vehicle":preparedVehicles=[{id:vehicle,vehicle_code:args.p_code,category:args.p_category,max_weight_g:args.p_weight_g,cargo_length_mm:args.p_length_mm,cargo_width_mm:args.p_width_mm,cargo_height_mm:args.p_height_mm,status:"prepared"}];data=vehicle;break;
 default:throw Error("UNEXPECTED "+name)
 }return {data,error:null}}};
const currentActor=async()=>actor;
const api:FleetPortalAPI={...createFleetDataAPI(client,currentActor,async()=>{calls.push("edge_network");evidenceState="network_checked_only";return {proof_id:proof,state:evidenceState}},async body=>{
 if(body.operation==="segment"){calls.push("edge_segment");checkedSegments++;return {state:"segment_checked_only",route:body.route,segment:body.segment}}
 if(body.operation==="finalize"){if(checkedSegments!==journeySnapshot.journeys.reduce((n:number,j:any)=>n+j.segments.length,0))throw Error("INCOMPLETE");calls.push("edge_finalize");evidenceState="network_checked_only";return {proof_id:proof,state:evidenceState}}
 throw Error("unexpected segment operation")
}),currentActor,subscribe(fn){listener=fn;return ()=>{}},async signIn(){},async signOut(){actor=null;listener()}};
createRoot(document.getElementById("root")!).render(admin?<CompanyOwnFleetAdminPanel api={createFleetAdminAPI(client,async()=>{})}/>:<OwnFleetPortal api={api} logoUrl="data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg'/%3E"/>);
