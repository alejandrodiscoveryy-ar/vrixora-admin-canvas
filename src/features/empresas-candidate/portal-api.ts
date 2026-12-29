import { createClient } from "@supabase/supabase-js";
import { COMPANY_AUTH_STORAGE_KEY, COMPANY_ACCESS_AUTH_STORAGE_KEY, accessPilotEnabled, syntheticVisualPlan, stagingPortalEnabled, invitationId, ownCompanies, customerQuote, type Actor, type Company, type Membership, type Delivery, type Vehicle, type RoutePlan, type OrderSummary, type OrderDetail, type Quote } from "./portal-model";
export interface PortalAPI {
  readonly mode: "staging-readonly" | "access-pilot" | "fixture";
  currentActor(): Promise<Actor|null>;
  subscribe(fn:()=>void): ()=>void;
  signIn(): Promise<void>;
  signOut(): Promise<void>;
  claim(invite: string): Promise<void>;
  companies(actor: Actor): Promise<Company[]>;
  orders(company: Company): Promise<OrderSummary[]>;
  detail(company: Company, orderId: string): Promise<OrderDetail>;
  // These remain absent on the staging adapter until real server-side route proof, geometry,
  // capacity and PII retention/cancellation have been reviewed. The fixture can exercise UI safely.
  propose?(company: Company, deliveries: Delivery[], vehicle: Vehicle): Promise<RoutePlan>;
  submit?(company: Company, deliveries: Delivery[], plan: RoutePlan, request: string, quoteRequest: string): Promise<Quote>;
  accept?(company: Company, quote: Quote, request: string): Promise<Quote>;
}
const uuid = (id:string)=> { if(!invitationId(id)) throw new Error("INVALID_ID"); return id; };
export function createStagingPortalAPI(): PortalAPI | null {
  const env = import.meta.env;
  if (typeof window === "undefined" || !stagingPortalEnabled(env.VITE_EMPRESAS_PORTAL_STAGING_ENABLED, env.VITE_SUPABASE_URL, env.VITE_EMPRESAS_PORTAL_STAGING_PROJECT_REF) || !env.VITE_SUPABASE_PUBLISHABLE_KEY) return null;
  const client = createClient(env.VITE_SUPABASE_URL,env.VITE_SUPABASE_PUBLISHABLE_KEY,{
    auth:{storageKey: COMPANY_AUTH_STORAGE_KEY,flowType:"pkce",persistSession:true,autoRefreshToken:true,detectSessionInUrl:true}
  });
  async function currentActor(): Promise<Actor|null> {
    const { data: cached } = await client.auth.getSession();
    if (!cached.session) return null;
    const { data, error } = await client.auth.getUser();
    if(error) throw new Error("AUTH_UNVERIFIED");
    const u=data.user;
    if (!u || !u.id || !u.email || !u.email_confirmed_at || u.is_anonymous) return null;
    return {id:u.id,email:u.email};
  }
  async function companies(actor:Actor):Promise<Company[]> {
    if((await currentActor())?.id!==actor.id) throw new Error("AUTH_CHANGED");
    const memberships=await client.from("tuktuk_company_memberships").select("company_id,project_id,user_id,role,active").eq("user_id",actor.id).eq("role","empresa").eq("active",true).limit(100);
    if(memberships.error) throw new Error("COMPANY_ACCESS_UNAVAILABLE");
    const m=(memberships.data||[]) as Membership[];
    if(!m.length) return [];
    const c=await client.from("tuktuk_company_accounts").select("id,project_id,name").in("id",m.map(x=>x.company_id)).eq("active",true).limit(100);
    if(c.error) throw new Error("COMPANY_ACCESS_UNAVAILABLE");
    return ownCompanies(actor,m,(c.data||[]) as Company[]);
  }
  async function requireMembership(company:Company) {
    const a=await currentActor();
    if(!a || !(await companies(a)).some(c=>c.id===company.id && c.project_id===company.project_id)) throw new Error("COMPANY_ACCESS_UNAVAILABLE");
  }
  return {
    mode:"staging-readonly",
    currentActor,
    subscribe(fn) { let timer: ReturnType<typeof setTimeout>|undefined; const { data }=client.auth.onAuthStateChange(()=>{clearTimeout(timer);timer=setTimeout(fn,0);}); return ()=>{clearTimeout(timer);data.subscription.unsubscribe()}; },
    async signIn() {
      // The staging-only redirect must be allowlisted explicitly before any OAuth test.
      const {error}=await client.auth.signInWithOAuth({provider:"google",options:{redirectTo:window.location.origin+"/empresas",queryParams:{prompt:"select_account"}}});
      if(error) throw new Error("AUTH_FAILED");
    },
    async signOut() { const {error}=await client.auth.signOut({scope:"local"}); if(error) throw new Error("SIGNOUT_FAILED"); },
    async claim(invite) {
      if(!await currentActor()) throw new Error("AUTH_REQUIRED");
      const {error}=await client.rpc("tuktuk_company_claim",{p_invitation:uuid(invite)});
      if(error) throw new Error("INVITATION_INVALID");
    },
    companies,
    async orders(company) {
      await requireMembership(company);
      const {data,error}=await client.from("tuktuk_company_orders").select("id,company_id,created_at").eq("company_id",uuid(company.id)).eq("project_id",uuid(company.project_id)).order("created_at",{ascending:false}).limit(50);
      if(error) throw new Error("ORDERS_UNAVAILABLE"); return (data||[]) as OrderSummary[];
    },
    async detail(company,orderId) {
      await requireMembership(company); uuid(orderId);
      const [o,p,r,q]=await Promise.all([
        client.from("tuktuk_company_orders").select("id,company_id,created_at").eq("company_id",company.id).eq("project_id",company.project_id).eq("id",orderId).maybeSingle(),
        client.from("tuktuk_company_parcels").select("id,address,phone,reference").eq("company_id",company.id).eq("project_id",company.project_id).eq("order_id",orderId).limit(500),
        client.from("tuktuk_company_routes").select("id,vehicle_type,ordinal").eq("company_id",company.id).eq("project_id",company.project_id).eq("order_id",orderId).order("ordinal").limit(500),
        client.rpc("tuktuk_company_order_quote_history",{p_company:company.id,p_order:orderId})
      ]);
      if(o.error || p.error || r.error || q.error || !o.data || o.data.company_id!==company.id) throw new Error("ORDER_UNAVAILABLE");
      return {order:o.data as OrderSummary,contacts:p.data||[],routes:r.data||[],quotes:(Array.isArray(q.data)?q.data:[]).map(customerQuote).filter(x=>x.orderId===orderId)};
    }
  };
}

// Production access-only pilot: explicitly gated and separate from staging/operational adapters.
// This adapter knows only the private pilot RPCs and an in-memory synthetic visual plan.
// No generic table reads, order submission, quote acceptance, geocoding, payments or job APIs.
export function createAccessPilotAPI(): PortalAPI|null {
 const env=import.meta.env;
 if(typeof window==="undefined"||!accessPilotEnabled(env.VITE_EMPRESAS_ACCESS_PILOT_ENABLED,env.VITE_SUPABASE_URL,env.VITE_EMPRESAS_ACCESS_PILOT_PROJECT_REF,env.VITE_EMPRESAS_ACCESS_PILOT_COMPANY_ID,window.location.origin)||!env.VITE_SUPABASE_PUBLISHABLE_KEY)return null;
 const companyId=uuid(env.VITE_EMPRESAS_ACCESS_PILOT_COMPANY_ID);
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
