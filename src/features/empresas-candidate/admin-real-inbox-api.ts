import type {CompanyRealInboxAPI,VerifiedRequest,RouteSummary,DriverChoice,RequestState} from "./CompanyRealInbox";
const uuid=(v:unknown):v is string=>typeof v==="string"&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(v);
const iso=(v:unknown):v is string=>typeof v==="string"&&Number.isFinite(Date.parse(v));
const int=(v:unknown):v is number=>typeof v==="number"&&Number.isSafeInteger(v)&&v>=0;
const text=(v:unknown):v is string=>typeof v==="string"&&v.length>0&&v.length<=240;
const obj=(v:unknown):Record<string,unknown>=>{if(!v||typeof v!=="object"||Array.isArray(v))throw Error("INBOX_RESPONSE");return v as Record<string,unknown>};
const nullable=(v:unknown,f:(x:unknown)=>boolean)=>v===null||f(v);
const states=new Set<RequestState>(["access_unavailable","selection_candidate","proof_time_expired","pending_review","pending_revision","pending_revision_acceptance","ready_for_selection_recheck"]);
function request(value:unknown):VerifiedRequest{
 const v=obj(value);
 if(!uuid(v.order_id)||!uuid(v.company_id)||!text(v.company_name)||!iso(v.submitted_at)||!iso(v.departure_at)||![v.delivery_count,v.route_count,v.v1_total_cup_cents,v.approved_routes,v.selected_routes].every(int)||!nullable(v.revision_id,uuid)||!nullable(v.revision_number,int)||!nullable(v.revision_total_cup_cents,int)||!nullable(v.revision_accepted_at,iso)||typeof v.proof_time_current!=="boolean"||v.requires_native_recheck!==true||!states.has(v.state as RequestState))throw Error("INBOX_RESPONSE");
 return {order_id:v.order_id,company_id:v.company_id,company_name:v.company_name,submitted_at:v.submitted_at,departure_at:v.departure_at,delivery_count:v.delivery_count as number,route_count:v.route_count as number,v1_total_cup_cents:v.v1_total_cup_cents as number,approved_routes:v.approved_routes as number,selected_routes:v.selected_routes as number,revision_id:v.revision_id as string|null,revision_number:v.revision_number as number|null,revision_total_cup_cents:v.revision_total_cup_cents as number|null,revision_accepted_at:v.revision_accepted_at as string|null,proof_time_current:v.proof_time_current,requires_native_recheck:true,state:v.state as RequestState};
}
function route(value:unknown):RouteSummary{
 const v=obj(value);
 if(!uuid(v.route_id)||![v.ordinal,v.delivery_count,v.distance_m,v.load_weight_g,v.load_volume_mm3].every(int)||!text(v.category)||!iso(v.completion_at)||![v.approval_id,v.proposed_driver_id,v.selected_driver_id].every(x=>nullable(x,uuid))||![v.proposed_vehicle_id,v.selected_vehicle_id].every(x=>nullable(x,text))||![v.net_cup_cents,v.helper_cup_cents].every(x=>nullable(x,int)))throw Error("INBOX_RESPONSE");
 return {route_id:v.route_id,ordinal:v.ordinal as number,category:v.category,delivery_count:v.delivery_count as number,distance_m:v.distance_m as number,load_weight_g:v.load_weight_g as number,load_volume_mm3:v.load_volume_mm3 as number,completion_at:v.completion_at,approval_id:v.approval_id as string|null,proposed_driver_id:v.proposed_driver_id as string|null,proposed_vehicle_id:v.proposed_vehicle_id as string|null,selected_driver_id:v.selected_driver_id as string|null,selected_vehicle_id:v.selected_vehicle_id as string|null,net_cup_cents:v.net_cup_cents as number|null,helper_cup_cents:v.helper_cup_cents as number|null};
}
function driver(value:unknown):DriverChoice{const v=obj(value);if(!uuid(v.driver_id)||!text(v.display_name)||!text(v.vehicle_id)||!text(v.category_code))throw Error("INBOX_RESPONSE");return {driver_id:v.driver_id,display_name:v.display_name,vehicle_id:v.vehicle_id,category_code:v.category_code};}
// Candidate adapter. Callers must inject the authenticated admin transport; never mount in production before reviewed grant.
export function companyRealInboxAPI(projectId:string,rpc:(name:string,args:Record<string,unknown>)=>Promise<unknown>):CompanyRealInboxAPI{
 if(!uuid(projectId))throw Error("PROJECT");
 const call=(name:string,args:Record<string,unknown>)=>rpc(name,{p_project:projectId,...args});
 return {
 async requests(cursor){const r=obj(await call("admin_tuktuk_company_verified_requests",{p_limit:25,p_before:cursor?.before??null,p_before_order:cursor?.beforeOrder??null}));if(r.candidate_only!==true||typeof r.more!=="boolean"||!Array.isArray(r.requests)||r.requests.length>25)throw Error("INBOX_RESPONSE");return {candidate_only:true,more:r.more,requests:r.requests.map(request)}},
 async routes(order){if(!uuid(order))throw Error("ORDER");const r=obj(await call("admin_tuktuk_company_verified_request_routes",{p_order:order}));if(r.candidate_only!==true||r.order_id!==order||!Array.isArray(r.routes)||r.routes.length>20)throw Error("INBOX_RESPONSE");return {candidate_only:true,order_id:order,routes:r.routes.map(route)}},
 async approve(order,routeId,key){if(![order,routeId,key].every(uuid))throw Error("ROUTE");const r=await call("admin_tuktuk_company_review_route",{p_order:order,p_route:routeId,p_key:key});if(!uuid(r))throw Error("INBOX_RESPONSE");return r},
 async roster(approval,prefix){if(!uuid(approval)||prefix.length>80)throw Error("APPROVAL");const r=obj(await call("admin_tuktuk_company_review_roster",{p_approval:approval,p_prefix:prefix}));if(r.approval_id!==approval||!Array.isArray(r.candidates)||r.candidates.length>20||typeof r.truncated!=="boolean")throw Error("INBOX_RESPONSE");return {candidates:r.candidates.map(driver),truncated:r.truncated}},
 async propose(order,inputs,key){if(!uuid(order)||!uuid(key)||inputs.length<1||inputs.length>20||inputs.some(i=>!uuid(i.approval_id)||!uuid(i.driver_id)||!text(i.vehicle_id)))throw Error("PROPOSAL");return call("admin_tuktuk_company_propose_revision",{p_order:order,p_inputs:inputs,p_key:key})},
 async select(revision,key){if(!uuid(revision)||!uuid(key))throw Error("REVISION");const r=await call("admin_tuktuk_company_select_revision",{p_revision:revision,p_key:key});if(r!==revision)throw Error("INBOX_RESPONSE");return revision},
 };
}
