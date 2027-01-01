import { createPortalTenantScope } from "./portal-tenant-scope";
import {havanaTrackingDay,parseTrackingSnapshot,parseTrackingPosition,type TrackingSnapshot,type TrackingGPS,type TrackingRoute} from "./company-tracking-model";
import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import { COMPANY_ACCESS_AUTH_STORAGE_KEY, accessPilotEnabled, neutralAccessEnabled, familiarizationReady, portalOptionalFeatures, syntheticVisualPlan, invitationId, type Actor, type Company, type Delivery, type Vehicle, type RoutePlan, type OrderSummary, type OrderDetail, type Quote, type ReviewSummary, reviewSummary, validPlan } from "./portal-model";
import {parseIntakeDraftSnapshot,type IntakeDraftValue} from "./company-intake-draft-model";
import {DraftAccessError,DraftConflictError,type DraftScope,type ServerDraftAPI} from "./company-intake-server-draft";
import {parseIntake,intakePayload,intakeContentsPayload,parseCompanyReceipts,parseIntakeDetail,type IntakeAPI,type IntakeSummary} from "./company-intake-model";
export interface PortalAPI {
  readonly realIntake?: IntakeAPI;
  tracking?(company:Company):Promise<TrackingSnapshot>;
  trackingPosition?(company:Company,route:TrackingRoute):Promise<TrackingGPS|null>;
  readonly mode: "access-pilot" | "fixture";
  currentActor(): Promise<Actor|null>;
  subscribe(fn:()=>void): ()=>void;
  signIn(): Promise<void>;
  signOut(): Promise<void>;
  claim(invite: string): Promise<void>;
  companies(actor: Actor): Promise<Company[]>;
  orders(company: Company): Promise<OrderSummary[]>;
  detail(company: Company, orderId: string): Promise<OrderDetail>;
  // Only the synthetic local plan is implemented by the access pilot. Fixture can exercise remaining UI safely.
  propose?(company: Company, deliveries: Delivery[], vehicle: Vehicle): Promise<RoutePlan>;
  reviewList?(company:Company): Promise<ReviewSummary[]>;
  reviewSubmit?(company:Company,deliveries:Delivery[],plan:RoutePlan,key:string): Promise<ReviewSummary>;
  submit?(company: Company, deliveries: Delivery[], plan: RoutePlan, request: string, quoteRequest: string): Promise<Quote>;
  accept?(company: Company, quote: Quote, request: string): Promise<Quote>;
}
const uuid = (id:string)=> { if(!invitationId(id)) throw new Error("INVALID_ID"); return id; };
// Dedicated company request-only API. No dispatch, quote, job or payment endpoints.
async function stableRequest(parts:string[]){
 const bytes=new Uint8Array(await crypto.subtle.digest("SHA-256",new TextEncoder().encode(JSON.stringify(parts))));
 const h=[...bytes].map(x=>x.toString(16).padStart(2,"0")).join("");
 return h.slice(0,8)+"-"+h.slice(8,12)+"-8"+h.slice(13,16)+"-8"+h.slice(17,20)+"-"+h.slice(20,32);
}
function createServerDraftAPI(client:SupabaseClient,company:Company,requireAccess:(company:Company,expectedActor?:string)=>Promise<string>):ServerDraftAPI<IntakeDraftValue>{
 async function call(scope:DraftScope,name:string,args:Record<string,unknown>){
  if(scope.companyId!==company.id||!scope.actorId)throw new DraftAccessError();
  try{const actor=await requireAccess(company,scope.actorId);if(actor!==scope.actorId)throw new DraftAccessError()}catch{throw new DraftAccessError()}
  const {data,error}=await client.rpc(name,{p_company:company.id,...args});
  if(error){if(error.code==="42501"||error.code==="PGRST301")throw new DraftAccessError();if(error.code==="40001"||error.message==="DRAFT_KEY_CONFLICT"||error.message==="DRAFT_CLOSED")throw new DraftConflictError();throw Error("DRAFT_UNAVAILABLE")}
  try{const actor=await requireAccess(company,scope.actorId);if(actor!==scope.actorId)throw new DraftAccessError()}catch{throw new DraftAccessError()}
  return parseIntakeDraftSnapshot(data,company.id);
 }
 return {
  open:(scope,key)=>call(scope,"tuktuk_company_intake_draft_open_v1",{p_key:uuid(key)}),
  read:(scope,draftId)=>call(scope,"tuktuk_company_intake_draft_read_v1",{p_draft:uuid(draftId)}),
  apply:(scope,request)=>call(scope,"tuktuk_company_intake_draft_apply_v1",{p_draft:uuid(request.draftId),p_expected_revision:request.expectedRevision,p_key:uuid(request.key),p_action:request.action,p_payload:request.payload}),
  submit:(scope,request)=>call(scope,"tuktuk_company_intake_draft_submit_v1",{p_draft:uuid(request.draftId),p_expected_revision:request.expectedRevision,p_key:uuid(request.key)})
 };
}
function createCompanyIntakeAPI(client:SupabaseClient,requireAccess:(company:Company,expectedActor?:string)=>Promise<string>,operations:boolean,mediaConfig?:{url:string;key:string},contentsEnabled=false,detailEnabled=false,draftEnabled=false):IntakeAPI {
 const list=async(company:Company,expectedActor?:string):Promise<IntakeSummary[]>=>{const actor=await requireAccess(company,expectedActor);const {data,error}=await client.rpc(operations?"tuktuk_company_portal_progress_v5":"tuktuk_company_portal_intake_list_v3",{p_company:company.id,p_limit:25});if(error||!Array.isArray(data)||data.length>50)throw Error("INTAKE");await requireAccess(company,actor);return data.map((x:unknown)=>parseIntake(x,company))};
 const action=async(company:Company,row:IntakeSummary,action:string,target:string,expectedActor:string)=>{
   const actor=await requireAccess(company,expectedActor);
   const key=await stableRequest(["company-intake-v5",company.id,row.id,action,target]);
   await requireAccess(company,actor);
   const {data,error}=await client.rpc("tuktuk_company_portal_quote_action_v5",{p_company:company.id,p_intake:row.id,p_action:action,p_target:uuid(target),p_key:key});
   if(error||!data||typeof data.cup_cents!=="number"||!Number.isSafeInteger(data.cup_cents)||data.cup_cents<=0)throw Error("INTAKE_QUOTE");
   if(action==="quote"&&!invitationId(data.quote_id))throw Error("INTAKE_QUOTE");
   if(action==="accept_quote"&&(data.quote_id!==target||data.accepted!==true))throw Error("INTAKE_QUOTE");
   if(action==="accept_revision"&&(data.revision_id!==target||data.accepted!==true))throw Error("INTAKE_QUOTE");
   await requireAccess(company,actor);
 };

 const listReceipts=async(company:Company,row:IntakeSummary,expectedActor?:string)=>{
   const actor=await requireAccess(company,expectedActor);
   const {data,error}=await client.rpc("tuktuk_company_portal_receipts_v5",{p_company:company.id,p_intake:uuid(row.id)});
   if(error)throw Error("RECEIPTS");await requireAccess(company,actor);return parseCompanyReceipts(data);
 };
 return {list,...(draftEnabled&&contentsEnabled?{serverDraft:(company:Company)=>createServerDraftAPI(client,company,requireAccess)}:{}),async submit(company,deliveries,key){const actor=await requireAccess(company);if(!invitationId(key))throw Error("INTAKE");const {data,error}=await client.rpc("tuktuk_company_portal_intake_submit_v3",{p_company:company.id,p_key:key,p_deliveries:intakePayload(deliveries)});if(error)throw Error("INTAKE");await requireAccess(company,actor);return parseIntake(data,company)},
 ...(contentsEnabled?{async submitContents(company,deliveries,key,contents,preferredVehicles){const actor=await requireAccess(company);if(!invitationId(key))throw Error("INTAKE");const {data,error}=await client.rpc("tuktuk_company_portal_intake_submit_v4",{p_company:company.id,p_key:key,p_deliveries:intakePayload(deliveries),p_contents:intakeContentsPayload(deliveries,contents,preferredVehicles),p_preferred_vehicles:preferredVehicles});if(error)throw Error("INTAKE");await requireAccess(company,actor);return parseIntake(data,company)}}:{}),
 ...(detailEnabled?{async intakeDetail(company,row){const actor=await requireAccess(company);const current=(await list(company,actor)).find(x=>x.id===row.id);if(!current||current.company_id!==company.id||current.deliveries!==row.deliveries)throw Error("DETAIL_SCOPE");const {data,error}=await client.rpc("tuktuk_company_portal_intake_detail_v4",{p_company:company.id,p_intake:uuid(row.id)});if(error)throw Error("DETAIL");await requireAccess(company,actor);const latest=(await list(company,actor)).find(x=>x.id===row.id);if(!latest||latest.company_id!==company.id||latest.deliveries!==current.deliveries)throw Error("DETAIL_SCOPE");return parseIntakeDetail(data,company,latest)}}:{}),
 ...(operations?{
 listReceipts,
 async receiptMedia(company:Company,row:IntakeSummary,receipt:string,kind:"signature"|"photo"){
   const actor=await requireAccess(company);
   if(!mediaConfig||!["signature","photo"].includes(kind)||!(await listReceipts(company,row,actor)).some(r=>r.receipt_id===receipt))throw Error("RECEIPT");
   await requireAccess(company,actor);const {data:{session}}=await client.auth.getSession();if(!session||session.user.id!==actor)throw Error("AUTH");
   const response=await fetch(mediaConfig.url+"/functions/v1/company-delivery-media",{method:"POST",cache:"no-store",redirect:"error",signal:AbortSignal.timeout(30000),
    headers:{Authorization:"Bearer "+session.access_token,apikey:mediaConfig.key,"Content-Type":"application/json","X-Entrega-Operacion":"read"},
    body:JSON.stringify({receipt,kind})});
   const expected=kind==="signature"?"image/png":"image/jpeg";
   if(!response.ok||response.headers.get("content-type")?.split(";")[0]!==expected)throw Error("RECEIPT");
   const blob=await response.blob();if(blob.size<=0||blob.size>(kind==="signature"?1048576:5242880))throw Error("RECEIPT");
   await requireAccess(company,actor);
   if(!(await listReceipts(company,row,actor)).some(r=>r.receipt_id===receipt))throw Error("RECEIPT");
   return blob;
 },
 async prepareQuote(company:Company,intake:IntakeSummary){
   const actor=await requireAccess(company);
   const row=(await list(company,actor)).find(x=>x.id===intake.id);
   if(!row||!["route_draft_ready","plan_confirmed"].includes(row.state))throw Error("INTAKE");
   let order=row.order_id,plan=row.plan_id;
   if(!order||!plan){
     if(!row.draft_id)throw Error("INTAKE");
     const key=await stableRequest(["company-intake-v4",company.id,row.id,row.draft_id]);
     await requireAccess(company,actor);
     const {data,error}=await client.rpc("tuktuk_company_materialize_latest_draft_v4",{p_company:company.id,p_intake:row.id,p_draft:row.draft_id,p_key:key});
     if(error||!data||!invitationId(data.order_id)||!invitationId(data.plan_id))throw Error("INTAKE");
     order=String(data.order_id);plan=String(data.plan_id);
   }
   await requireAccess(company,actor);
   const {data,error}=await client.functions.invoke("company-osm-proof",{body:{company:company.id,order,plan}});
   if(error||!data||!invitationId(data.proof_id))throw Error("INTAKE_PROOF");
   await action(company,row,"quote",String(data.proof_id),actor);
   const readback=(await list(company,actor)).find(x=>x.id===row.id);
   if(!readback||readback.state!=="quote_ready"||readback.order_id!==order||readback.plan_id!==plan)throw Error("INTAKE_QUOTE");
 },
 async acceptPrice(company:Company,intake:IntakeSummary){
   const actor=await requireAccess(company);
   const row=(await list(company,actor)).find(x=>x.id===intake.id);
   if(!row||row.state!==intake.state)throw Error("INTAKE_CHANGED");
   if(row.state==="quote_ready"&&row.quote_id&&row.quote_id===intake.quote_id&&row.quote_cup_cents===intake.quote_cup_cents)await action(company,row,"accept_quote",row.quote_id,actor);
   else if(row.state==="revision_ready"&&row.revision_id&&row.revision_id===intake.revision_id&&row.revision_cup_cents===intake.revision_cup_cents)await action(company,row,"accept_revision",row.revision_id,actor);
   else throw Error("INTAKE_CHANGED");
   const readback=(await list(company,actor)).find(x=>x.id===row.id);
   if(!readback||!(row.state==="quote_ready"?["quote_accepted","revision_ready","revision_accepted"]:["revision_accepted","assigned","in_service","completed"]).includes(readback.state))throw Error("INTAKE_CONFIRM");
 }
 }:{} )
 };
}
// Production access-only pilot: explicitly gated and separate from staging/operational adapters.
// This adapter knows only the private pilot RPCs and an in-memory synthetic visual plan.
// No generic table reads, order submission, quote acceptance, geocoding, payments or job APIs.
export function createAccessPilotAPI(): PortalAPI|null {
 const env=import.meta.env;
 if(typeof window==="undefined"||!env.VITE_SUPABASE_PUBLISHABLE_KEY)return null;
 const familiarization=env.VITE_EMPRESAS_ACCESS_ONLY_FAMILIARIZATION_ENABLED==="true";
 if(familiarization&&!familiarizationReady(env,window.location.origin))return null;
 const neutralRequested=env.VITE_EMPRESAS_NEUTRAL_ACCESS_ENABLED==="true";
 const neutral=neutralAccessEnabled(env.VITE_EMPRESAS_ACCESS_PILOT_ENABLED,env.VITE_EMPRESAS_NEUTRAL_ACCESS_ENABLED,env.VITE_SUPABASE_URL,env.VITE_EMPRESAS_ACCESS_PILOT_PROJECT_REF,window.location.origin);
 if(neutralRequested?!neutral:!accessPilotEnabled(env.VITE_EMPRESAS_ACCESS_PILOT_ENABLED,env.VITE_SUPABASE_URL,env.VITE_EMPRESAS_ACCESS_PILOT_PROJECT_REF,env.VITE_EMPRESAS_ACCESS_PILOT_COMPANY_ID,window.location.origin))return null;
 const companyId=neutral?null:uuid(env.VITE_EMPRESAS_ACCESS_PILOT_COMPANY_ID);
 const {review:reviewEnabled,intake:intakeEnabled,tracking:trackingEnabled}=portalOptionalFeatures(env);
 const client=createClient(env.VITE_SUPABASE_URL,env.VITE_SUPABASE_PUBLISHABLE_KEY,{auth:{storageKey:COMPANY_ACCESS_AUTH_STORAGE_KEY,flowType:"pkce",persistSession:true,autoRefreshToken:true,detectSessionInUrl:true}});
 async function currentActor():Promise<Actor|null>{
  const {data:cached}=await client.auth.getSession();if(!cached.session)return null;
  const {data,error}=await client.auth.getUser();if(error)throw new Error("AUTH_UNVERIFIED");
  const u=data.user;if(!u||!u.id||!u.email||!u.email_confirmed_at||u.is_anonymous)return null;
  return {id:u.id,email:u.email};
 }
 const scope=createPortalTenantScope({currentActor,fixedCompany:companyId,
   async loadDiscovery(){
    const result=neutral
      ? await client.rpc("tuktuk_company_access_pilot_companies_v2")
      : await client.rpc("tuktuk_company_access_pilot_context",{p_company:companyId});
    if(result.error)throw Error("PILOT_ACCESS_UNAVAILABLE");
    return neutral?result.data:result.data===null?[]:[result.data];
   },
   async loadContext(company){
    const {data,error}=await client.rpc("tuktuk_company_access_pilot_context",{p_company:uuid(company)});
    if(error)throw Error("PILOT_ACCESS_UNAVAILABLE");
    return data;
   }
 });
 const {companies,requireAccess,inScope,invalidate}=scope;
 return {
  mode:"access-pilot",
  ...(trackingEnabled?{async tracking(company:Company){
    const actor=await requireAccess(company);
    const {data,error}=await client.rpc("tuktuk_company_portal_tracking_v1",{p_company:company.id,p_day:havanaTrackingDay()}).abortSignal(AbortSignal.timeout(15000));
    if(error)throw Error("TRACKING");
    await requireAccess(company,actor);
    return parseTrackingSnapshot(data,company.id);
  },async trackingPosition(company:Company,route:TrackingRoute){
    if(route.company_id!==company.id||route.state!=="in_service")throw Error("TRACKING_SCOPE");
    // The narrow RPC re-authorizes the actor, tenant and current active execution.
    // No full list or getUser round-trip every eight seconds.
    const epoch=scope.epoch(),{data:before}=await client.auth.getSession();if(!before.session||!inScope(company,before.session.user.id))throw Error("AUTH");
    const {data,error}=await client.rpc("tuktuk_company_portal_tracking_position_v1",{p_company:company.id,p_execution:uuid(route.id),p_day:havanaTrackingDay()}).abortSignal(AbortSignal.timeout(6500));
    const {data:after}=await client.auth.getSession();
    if(error||!after.session||after.session.user.id!==before.session.user.id||!inScope(company,after.session.user.id)||scope.epoch()!==epoch)throw Error("TRACKING_SCOPE");
    return parseTrackingPosition(data,company.id,route.id);
  }}:{}),
  ...(intakeEnabled?{realIntake:createCompanyIntakeAPI(client,requireAccess,env.VITE_EMPRESAS_DIRECT_ENABLED==="true",{url:env.VITE_SUPABASE_URL,key:env.VITE_SUPABASE_PUBLISHABLE_KEY},env.VITE_EMPRESAS_INTAKE_CONTENTS_ENABLED==="true",env.VITE_EMPRESAS_INTAKE_DETAIL_ENABLED==="true",env.VITE_EMPRESAS_INTAKE_DRAFT_ENABLED==="true")}:{}),
  ...(reviewEnabled?{async reviewList(company:Company){const actor=await requireAccess(company);const {data,error}=await client.rpc("tuktuk_company_review_list",{p_company:company.id});if(error||!Array.isArray(data))throw new Error("REVIEW_UNAVAILABLE");await requireAccess(company,actor);return data.map(x=>reviewSummary(x,company.id))},async reviewSubmit(company:Company,deliveries:Delivery[],plan:RoutePlan,key:string){const actor=await requireAccess(company);if(!validPlan(plan,deliveries,true)||!invitationId(key)||plan.routes.some(r=>r.vehicle!==plan.routes[0].vehicle))throw new Error("REVIEW_INVALID");const {data,error}=await client.rpc("tuktuk_company_review_submit",{p_company:company.id,p_key:key,p_deliveries:deliveries.length,p_vehicle:plan.routes[0].vehicle,p_route_counts:plan.routes.map(r=>r.keys.length)});if(error)throw new Error("REVIEW_UNAVAILABLE");await requireAccess(company,actor);return reviewSummary(data,company.id)}}:{}),
  currentActor,
  subscribe(fn){let timer:ReturnType<typeof setTimeout>|undefined;const {data}=client.auth.onAuthStateChange(()=>{invalidate();clearTimeout(timer);timer=setTimeout(fn,0)});return()=>{clearTimeout(timer);data.subscription.unsubscribe()}},
  async signIn(){const {error}=await client.auth.signInWithOAuth({provider:"google",options:{redirectTo:window.location.origin+"/empresas",queryParams:{prompt:"select_account"}}});if(error)throw new Error("AUTH_FAILED")},
  async signOut(){invalidate();const {error}=await client.auth.signOut({scope:"local"});if(error)throw new Error("SIGNOUT_FAILED")},
  async claim(invite){const actor=await currentActor();if(!actor)throw Error("AUTH_REQUIRED");
   const {data,error}=neutral?await client.rpc("tuktuk_company_access_pilot_claim_v2",{p_invitation:uuid(invite)}):await client.rpc("tuktuk_company_access_pilot_claim",{p_company:companyId,p_invitation:uuid(invite)});
   if(error||!invitationId(data)||!neutral&&data!==companyId||(await currentActor())?.id!==actor.id)throw Error("INVITATION_INVALID");
   invalidate();
  },
  companies,
  async orders(company){await requireAccess(company);return []},
  async detail(){throw new Error("PILOT_NO_REAL_ORDERS")},
  async propose(company,deliveries,vehicle){await requireAccess(company);return syntheticVisualPlan(deliveries,vehicle)}
 };
}
