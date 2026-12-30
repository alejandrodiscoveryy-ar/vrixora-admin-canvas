import { createClient } from "@supabase/supabase-js";
import { COMPANY_ACCESS_AUTH_STORAGE_KEY, accessPilotEnabled, syntheticVisualPlan, invitationId, type Actor, type Company, type Delivery, type Vehicle, type RoutePlan, type OrderSummary, type OrderDetail, type Quote, type ReviewSummary, reviewSummary, validPlan } from "./portal-model";
import {parseIntake,intakePayload,type IntakeAPI} from "./company-intake-model";
export interface PortalAPI {
  readonly realIntake?: IntakeAPI;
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
function createCompanyIntakeAPI(client:ReturnType<typeof createClient>,requireAccess:(company:Company)=>Promise<void>):IntakeAPI {
 return {async list(company:Company){await requireAccess(company);const {data,error}=await client.rpc("tuktuk_company_portal_intake_list_v3",{p_company:company.id,p_limit:25});if(error||!Array.isArray(data)||data.length>50)throw Error("INTAKE");return data.map(x=>parseIntake(x,company))},async submit(company:Company,deliveries:Delivery[],key:string){await requireAccess(company);if(!invitationId(key))throw Error("INTAKE");const {data,error}=await client.rpc("tuktuk_company_portal_intake_submit_v3",{p_company:company.id,p_key:key,p_deliveries:intakePayload(deliveries)});if(error)throw Error("INTAKE");return parseIntake(data,company)}};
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
  ...(intakeEnabled?{realIntake:createCompanyIntakeAPI(client,requireAccess)}:{}),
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
