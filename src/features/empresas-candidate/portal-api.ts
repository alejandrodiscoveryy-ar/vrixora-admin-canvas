import {havanaTrackingDay,parseTrackingSnapshot,parseTrackingPosition,type TrackingSnapshot,type TrackingGPS,type TrackingRoute} from "./company-tracking-model";
import { createClient } from "@supabase/supabase-js";
import { COMPANY_ACCESS_AUTH_STORAGE_KEY, accessPilotEnabled, syntheticVisualPlan, invitationId, type Actor, type Company, type Delivery, type Vehicle, type RoutePlan, type OrderSummary, type OrderDetail, type Quote, type ReviewSummary, reviewSummary, validPlan } from "./portal-model";
import {parseIntake,intakePayload,parseCompanyReceipts,type IntakeAPI,type IntakeSummary} from "./company-intake-model";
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
function createCompanyIntakeAPI(client:ReturnType<typeof createClient>,requireAccess:(company:Company)=>Promise<void>,operations:boolean,mediaConfig?:{url:string;key:string}):IntakeAPI {
 const list=async(company:Company)=>{await requireAccess(company);const {data,error}=await client.rpc(operations?"tuktuk_company_portal_progress_v5":"tuktuk_company_portal_intake_list_v3",{p_company:company.id,p_limit:25});if(error||!Array.isArray(data)||data.length>50)throw Error("INTAKE");return data.map(x=>parseIntake(x,company))};
 const action=async(company:Company,row:IntakeSummary,action:string,target:string)=>{
   await requireAccess(company);
   const key=await stableRequest(["company-intake-v5",company.id,row.id,action,target]);
   const {data,error}=await client.rpc("tuktuk_company_portal_quote_action_v5",{p_company:company.id,p_intake:row.id,p_action:action,p_target:uuid(target),p_key:key});
   if(error||!data||typeof data.cup_cents!=="number"||!Number.isSafeInteger(data.cup_cents)||data.cup_cents<=0)throw Error("INTAKE_QUOTE");
   if(action==="quote"&&!invitationId(data.quote_id))throw Error("INTAKE_QUOTE");
   if(action==="accept_quote"&&(data.quote_id!==target||data.accepted!==true))throw Error("INTAKE_QUOTE");
   if(action==="accept_revision"&&(data.revision_id!==target||data.accepted!==true))throw Error("INTAKE_QUOTE");
 };

 const listReceipts=async(company:Company,row:IntakeSummary)=>{
   await requireAccess(company);
   const {data,error}=await client.rpc("tuktuk_company_portal_receipts_v5",{p_company:company.id,p_intake:uuid(row.id)});
   if(error)throw Error("RECEIPTS");return parseCompanyReceipts(data);
 };
 return {list,async submit(company,deliveries,key){await requireAccess(company);if(!invitationId(key))throw Error("INTAKE");const {data,error}=await client.rpc("tuktuk_company_portal_intake_submit_v3",{p_company:company.id,p_key:key,p_deliveries:intakePayload(deliveries)});if(error)throw Error("INTAKE");return parseIntake(data,company)},
 ...(operations?{
 listReceipts,
 async receiptMedia(company:Company,row:IntakeSummary,receipt:string,kind:"signature"|"photo"){
   if(!mediaConfig||!["signature","photo"].includes(kind)||!(await listReceipts(company,row)).some(r=>r.receipt_id===receipt))throw Error("RECEIPT");
   await requireAccess(company);const {data:{session}}=await client.auth.getSession();if(!session)throw Error("AUTH");
   const response=await fetch(mediaConfig.url+"/functions/v1/company-delivery-media",{method:"POST",cache:"no-store",redirect:"error",signal:AbortSignal.timeout(30000),
    headers:{Authorization:"Bearer "+session.access_token,apikey:mediaConfig.key,"Content-Type":"application/json","X-Entrega-Operacion":"read"},
    body:JSON.stringify({receipt,kind})});
   const expected=kind==="signature"?"image/png":"image/jpeg";
   if(!response.ok||response.headers.get("content-type")?.split(";")[0]!==expected)throw Error("RECEIPT");
   const blob=await response.blob();if(blob.size<=0||blob.size>(kind==="signature"?1048576:5242880))throw Error("RECEIPT");
   await requireAccess(company);
   if(!(await listReceipts(company,row)).some(r=>r.receipt_id===receipt))throw Error("RECEIPT");
   return blob;
 },
 async prepareQuote(company:Company,intake:IntakeSummary){
   await requireAccess(company);
   const row=(await list(company)).find(x=>x.id===intake.id);
   if(!row||!["route_draft_ready","plan_confirmed"].includes(row.state))throw Error("INTAKE");
   let order=row.order_id,plan=row.plan_id;
   if(!order||!plan){
     if(!row.draft_id)throw Error("INTAKE");
     const key=await stableRequest(["company-intake-v4",company.id,row.id,row.draft_id]);
     const {data,error}=await client.rpc("tuktuk_company_materialize_latest_draft_v4",{p_company:company.id,p_intake:row.id,p_draft:row.draft_id,p_key:key});
     if(error||!data||!invitationId(data.order_id)||!invitationId(data.plan_id))throw Error("INTAKE");
     order=String(data.order_id);plan=String(data.plan_id);
   }
   await requireAccess(company);
   const {data,error}=await client.functions.invoke("company-osm-proof",{body:{company:company.id,order,plan}});
   if(error||!data||!invitationId(data.proof_id))throw Error("INTAKE_PROOF");
   await action(company,row,"quote",String(data.proof_id));
   const readback=(await list(company)).find(x=>x.id===row.id);
   if(!readback||readback.state!=="quote_ready"||readback.order_id!==order||readback.plan_id!==plan)throw Error("INTAKE_QUOTE");
 },
 async acceptPrice(company:Company,intake:IntakeSummary){
   await requireAccess(company);
   const row=(await list(company)).find(x=>x.id===intake.id);
   if(!row||row.state!==intake.state)throw Error("INTAKE_CHANGED");
   if(row.state==="quote_ready"&&row.quote_id&&row.quote_id===intake.quote_id&&row.quote_cup_cents===intake.quote_cup_cents)await action(company,row,"accept_quote",row.quote_id);
   else if(row.state==="revision_ready"&&row.revision_id&&row.revision_id===intake.revision_id&&row.revision_cup_cents===intake.revision_cup_cents)await action(company,row,"accept_revision",row.revision_id);
   else throw Error("INTAKE_CHANGED");
   const readback=(await list(company)).find(x=>x.id===row.id);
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
 if(typeof window==="undefined"||!accessPilotEnabled(env.VITE_EMPRESAS_ACCESS_PILOT_ENABLED,env.VITE_SUPABASE_URL,env.VITE_EMPRESAS_ACCESS_PILOT_PROJECT_REF,env.VITE_EMPRESAS_ACCESS_PILOT_COMPANY_ID,window.location.origin)||!env.VITE_SUPABASE_PUBLISHABLE_KEY)return null;
 const companyId=uuid(env.VITE_EMPRESAS_ACCESS_PILOT_COMPANY_ID);
 const reviewEnabled=env.VITE_EMPRESAS_REVIEW_PILOT_ENABLED==="true";
 const intakeEnabled=env.VITE_EMPRESAS_REAL_INTAKE_ENABLED==="true"&&!reviewEnabled;
 const client=createClient(env.VITE_SUPABASE_URL,env.VITE_SUPABASE_PUBLISHABLE_KEY,{auth:{storageKey:COMPANY_ACCESS_AUTH_STORAGE_KEY,flowType:"pkce",persistSession:true,autoRefreshToken:true,detectSessionInUrl:true}});
 async function currentActor():Promise<Actor|null>{
  const {data:cached}=await client.auth.getSession();if(!cached.session)return null;
  const {data,error}=await client.auth.getUser();if(error)throw new Error("AUTH_UNVERIFIED");
  const u=data.user;if(!u||!u.id||!u.email||!u.email_confirmed_at||u.is_anonymous)return null;
  return {id:u.id,email:u.email};
 }
 async function companies(actor:Actor):Promise<Company[]>{
  if((await currentActor())?.id!==actor.id)throw new Error("AUTH_CHANGED");
  const {data,error}=await client.rpc("tuktuk_company_access_pilot_context",{p_company:companyId});
  if(error)throw new Error("PILOT_ACCESS_UNAVAILABLE");
  if(data===null)return [];
  if(!data||data.id!==companyId||!invitationId(data.project_id)||typeof data.name!=="string"||!data.name.trim())throw new Error("PILOT_ACCESS_UNAVAILABLE");
  return [{id:companyId,project_id:data.project_id,name:data.name}];
 }
 async function requireAccess(company:Company){
  const actor=await currentActor();if(!actor||company.id!==companyId||!(await companies(actor)).some(c=>c.id===company.id&&c.project_id===company.project_id))throw new Error("PILOT_ACCESS_UNAVAILABLE");
 }
 return {
  mode:"access-pilot",
  ...(intakeEnabled&&env.VITE_EMPRESAS_TRACKING_V1_ENABLED==="true"?{async tracking(company:Company){
    await requireAccess(company);
    const {data,error}=await client.rpc("tuktuk_company_portal_tracking_v1",{p_company:company.id,p_day:havanaTrackingDay()}).abortSignal(AbortSignal.timeout(15000));
    if(error)throw Error("TRACKING");
    await requireAccess(company);
    return parseTrackingSnapshot(data,company.id);
  },async trackingPosition(company:Company,route:TrackingRoute){
    if(company.id!==companyId||route.company_id!==company.id||route.state!=="in_service")throw Error("TRACKING_SCOPE");
    // The narrow RPC re-authorizes the actor, tenant and current active execution.
    // No full list or getUser round-trip every eight seconds.
    const {data:before}=await client.auth.getSession();if(!before.session)throw Error("AUTH");
    const {data,error}=await client.rpc("tuktuk_company_portal_tracking_position_v1",{p_company:company.id,p_execution:uuid(route.id),p_day:havanaTrackingDay()}).abortSignal(AbortSignal.timeout(6500));
    const {data:after}=await client.auth.getSession();
    if(error||!after.session||after.session.user.id!==before.session.user.id)throw Error("TRACKING_SCOPE");
    return parseTrackingPosition(data,company.id,route.id);
  }}:{}),
  ...(intakeEnabled?{realIntake:createCompanyIntakeAPI(client,requireAccess,env.VITE_EMPRESAS_DIRECT_ENABLED==="true",{url:env.VITE_SUPABASE_URL,key:env.VITE_SUPABASE_PUBLISHABLE_KEY})}:{}),
  ...(reviewEnabled?{async reviewList(company:Company){await requireAccess(company);const {data,error}=await client.rpc("tuktuk_company_review_list",{p_company:company.id});if(error||!Array.isArray(data))throw new Error("REVIEW_UNAVAILABLE");return data.map(x=>reviewSummary(x,company.id))},async reviewSubmit(company:Company,deliveries:Delivery[],plan:RoutePlan,key:string){await requireAccess(company);if(!validPlan(plan,deliveries,true)||!invitationId(key)||plan.routes.some(r=>r.vehicle!==plan.routes[0].vehicle))throw new Error("REVIEW_INVALID");const {data,error}=await client.rpc("tuktuk_company_review_submit",{p_company:company.id,p_key:key,p_deliveries:deliveries.length,p_vehicle:plan.routes[0].vehicle,p_route_counts:plan.routes.map(r=>r.keys.length)});if(error)throw new Error("REVIEW_UNAVAILABLE");return reviewSummary(data,company.id)}}:{}),
  currentActor,
  subscribe(fn){let timer:ReturnType<typeof setTimeout>|undefined;const {data}=client.auth.onAuthStateChange(()=>{clearTimeout(timer);timer=setTimeout(fn,0)});return()=>{clearTimeout(timer);data.subscription.unsubscribe()}},
  async signIn(){const {error}=await client.auth.signInWithOAuth({provider:"google",options:{redirectTo:window.location.origin+"/empresas",queryParams:{prompt:"select_account"}}});if(error)throw new Error("AUTH_FAILED")},
  async signOut(){const {error}=await client.auth.signOut({scope:"local"});if(error)throw new Error("SIGNOUT_FAILED")},
  async claim(invite){if(!await currentActor())throw new Error("AUTH_REQUIRED");const {data,error}=await client.rpc("tuktuk_company_access_pilot_claim",{p_company:companyId,p_invitation:uuid(invite)});if(error||data!==companyId)throw new Error("INVITATION_INVALID")},
  companies,
  async orders(company){await requireAccess(company);return []},
  async detail(){throw new Error("PILOT_NO_REAL_ORDERS")},
  async propose(company,deliveries,vehicle){await requireAccess(company);return syntheticVisualPlan(deliveries,vehicle)}
 };
}
