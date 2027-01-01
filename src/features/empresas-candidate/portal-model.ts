// Candidate only. No networking, contracts, payments or app-account provisioning.
export const TUKTUK_PRODUCTION_REF = "vvxvnywzgtqhlaqpxyqh";
export const COMPANY_ACCESS_AUTH_STORAGE_KEY = "vrixora-empresa-auth-access-pilot-v1";
export type Actor = { id: string; email: string };
export type Company = { id: string; project_id: string; name: string };
export type Membership = { company_id: string; project_id: string; user_id: string; role: string; active: boolean };
export type Delivery = { key: string; recipientName: string; address: string; phone: string; alternatePhone: string; reference: string; kg: number|null; length: number|null; width: number|null; height: number|null; from: string; until: string };
export type Vehicle = "triciclo" | "moto" | "furgoneta" | "camion";
export type RoutePlan = { proofId: string; status: "verified" | "synthetic"; routes: { keys: string[]; vehicle: Vehicle }[]; points: { key: string; x: number; y: number }[] };
export type OrderSummary = { id: string; company_id: string; created_at: string };
export type Quote = { id: string; orderId: string; totalCupCents: number; deliveries: number; routes: number; acceptedAt: string | null };
export type OrderDetail = { order: OrderSummary; contacts: { id: string; recipient_name: string; address: string; phone: string; alternate_phone: string|null; reference: string }[]; routes: { id: string; vehicle_type: string; ordinal: number }[]; quotes: Quote[] };
// Exact owner-approved access-only profile. No manager identity or private invitation belongs in build config.
export const PRINT_MARKET_FAMILIARIZATION_COMPANY_ID="1ea809b2-104a-4f41-bacc-f07ccb7ef3fe";
export function familiarizationReady(env:Record<string,unknown>,origin:string):boolean {
  return env.VITE_EMPRESAS_ACCESS_ONLY_FAMILIARIZATION_ENABLED==="true"&&
    env.VITE_EMPRESAS_NEUTRAL_ACCESS_ENABLED!=="true"&&
    env.VITE_EMPRESAS_ACCESS_PILOT_COMPANY_ID===PRINT_MARKET_FAMILIARIZATION_COMPANY_ID&&
    accessPilotEnabled(env.VITE_EMPRESAS_ACCESS_PILOT_ENABLED as string,env.VITE_SUPABASE_URL as string,env.VITE_EMPRESAS_ACCESS_PILOT_PROJECT_REF as string,PRINT_MARKET_FAMILIARIZATION_COMPANY_ID,origin);
}
export function portalOptionalFeatures(env:Record<string,unknown>){
 const familiarization=env.VITE_EMPRESAS_ACCESS_ONLY_FAMILIARIZATION_ENABLED==="true";
 const review=!familiarization&&env.VITE_EMPRESAS_REVIEW_PILOT_ENABLED==="true";
 return {review,intake:!familiarization&&env.VITE_EMPRESAS_REAL_INTAKE_ENABLED==="true"&&!review,tracking:!familiarization&&env.VITE_EMPRESAS_TRACKING_V1_ENABLED==="true"};
}
// Strict separate production access-only gate. Default disabled, exact origin/ref/company.
export function accessPilotEnabled(enabled:string|undefined,url:string|undefined,expectedRef:string|undefined,companyId:string|undefined,origin:string):boolean {
  if(enabled!=="true"||expectedRef!==TUKTUK_PRODUCTION_REF||!invitationId(companyId)||origin!=="https://admin.vrixora.com")return false;
  try { const p=new URL(url||"");return p.href==="https://"+TUKTUK_PRODUCTION_REF+".supabase.co/"; }catch{return false;}
}
// Neutral discovery is an independent opt-in. Never accepts a tenant from URL/browser config.
export function neutralAccessEnabled(enabled:unknown,neutral:unknown,url:unknown,expectedRef:unknown,origin:string):boolean {
  if(enabled!=="true"||neutral!=="true"||expectedRef!==TUKTUK_PRODUCTION_REF||origin!=="https://admin.vrixora.com"||typeof url!=="string")return false;
  try{return new URL(url).href==="https://"+TUKTUK_PRODUCTION_REF+".supabase.co/"}catch{return false}
}
export function portalAccessReady(env:Record<string,unknown>,origin:string,companyId:string):boolean {
  if(!invitationId(companyId))return false;
  if(env.VITE_EMPRESAS_ACCESS_ONLY_FAMILIARIZATION_ENABLED==="true")return companyId===PRINT_MARKET_FAMILIARIZATION_COMPANY_ID&&familiarizationReady(env,origin);
  // If neutral is requested but misconfigured, never silently fall back to the fixed-company pilot.
  if(env.VITE_EMPRESAS_NEUTRAL_ACCESS_ENABLED==="true")return neutralAccessEnabled(env.VITE_EMPRESAS_ACCESS_PILOT_ENABLED,env.VITE_EMPRESAS_NEUTRAL_ACCESS_ENABLED,env.VITE_SUPABASE_URL,env.VITE_EMPRESAS_ACCESS_PILOT_PROJECT_REF,origin);
  return env.VITE_EMPRESAS_ACCESS_PILOT_COMPANY_ID===companyId&&accessPilotEnabled(env.VITE_EMPRESAS_ACCESS_PILOT_ENABLED as string,env.VITE_SUPABASE_URL as string,env.VITE_EMPRESAS_ACCESS_PILOT_PROJECT_REF as string,companyId,origin);
}
export function parsePilotCompanies(data:unknown):Company[]{
  if(!Array.isArray(data)||data.length>100)throw Error("PILOT_ACCESS_UNAVAILABLE");
  const seen=new Set<string>();
  return data.map(x=>{
    if(!x||typeof x!=="object"||Array.isArray(x)||Object.keys(x).some(k=>!["id","project_id","name"].includes(k)))throw Error("PILOT_ACCESS_UNAVAILABLE");
    const r=x as Record<string,unknown>,id=invitationId(r.id),project=invitationId(r.project_id);
    if(!id||!project||seen.has(id)||typeof r.name!=="string"||!r.name.trim()||r.name.length>200)throw Error("PILOT_ACCESS_UNAVAILABLE");
    seen.add(id);
    return {id,project_id:project,name:r.name};
  });
}
export function invitationId(value: unknown): string | null {
  return typeof value === "string" && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value) ? value.toLowerCase() : null;
}
export function ownCompanies(actor: Actor, members: Membership[], companies: Company[]): Company[] {
  return companies.filter(c => members.some(m => m.active && m.role === "empresa" && m.user_id === actor.id && m.company_id === c.id && m.project_id === c.project_id));
}
export function validPhone(value: string) { const normalized = value.trim().replace(/[\s().-]/g, ""); return /^\+?[0-9]{8,15}$/.test(normalized) ? normalized : null; }
export function validDelivery(d: Delivery): boolean {
  const time = (v: string) => /^(?:[01]\d|2[0-3]):[0-5]\d$/.test(v);
  const exactUnit=(n:number|null,scale:number)=>n===null||(Number.isFinite(n)&&n>0&&n<=300&&Math.round(n*scale)>=1&&Math.abs(n*scale-Math.round(n*scale))<1e-7);
  return !!d.key && !!d.recipientName.trim() && d.recipientName.trim().length <= 120 && (!d.alternatePhone.trim() || !!validPhone(d.alternatePhone)) && !!d.address.trim() && d.address.trim().length <= 300 && !!d.reference.trim() && d.reference.trim().length <= 300 &&
    !!validPhone(d.phone) && exactUnit(d.kg,1000) && [d.length,d.width,d.height].every(n=>exactUnit(n,10)) &&
    ((!d.from && !d.until) || (time(d.from) && time(d.until) && d.from < d.until));
}
export function hasMeasuredLoad(d:Delivery):boolean { return [d.kg,d.length,d.width,d.height].every(n=>typeof n==="number"&&Number.isFinite(n)&&n>0); }
export function validPlan(plan: RoutePlan, deliveries: Delivery[], localOnly=false): boolean {
  if (plan.status !== (localOnly?"synthetic":"verified") || !invitationId(plan.proofId) || !deliveries.length || deliveries.length > 500 || !deliveries.every(d=>validDelivery(d)&&hasMeasuredLoad(d)) || !plan.routes.length || plan.routes.length > deliveries.length) return false;
  const ids = new Set(deliveries.map(d=>d.key)), seen = new Set<string>(), points = new Set<string>();
  for (const r of plan.routes) {
    if (!["triciclo","moto","furgoneta","camion"].includes(r.vehicle) || !r.keys.length) return false;
    for(const k of r.keys) { if(!ids.has(k) || seen.has(k)) return false; seen.add(k); }
  }
  for (const p of plan.points) { if(!ids.has(p.key)||points.has(p.key)||![p.x,p.y].every(Number.isFinite)||p.x<0||p.x>100||p.y<0||p.y>100) return false; points.add(p.key); }
  return ids.size===deliveries.length && seen.size===ids.size && points.size===ids.size;
}
// Visual planning only: no geocoding, distance, optimization, quote, or persisted location.
export function syntheticVisualPlan(deliveries:Delivery[],vehicle:Vehicle):RoutePlan{
 if(!deliveries.length||deliveries.length>20||!deliveries.every(d=>validDelivery(d)&&hasMeasuredLoad(d)))throw new Error("DEMO_PLAN_INVALID");
 const limit={moto:5,triciclo:10,furgoneta:20,camion:20}[vehicle];
 if(!limit)throw new Error("DEMO_PLAN_INVALID");
 const routes:RoutePlan["routes"]=[];for(let i=0;i<deliveries.length;i+=limit)routes.push({keys:deliveries.slice(i,i+limit).map(d=>d.key),vehicle});
 return {proofId:crypto.randomUUID(),status:"synthetic",routes,points:deliveries.map((d,i)=>({key:d.key,x:12+(i%5)*19,y:14+Math.floor(i/5)*22}))};
}
// Whitelist returned fields; do not pass internal commission or driver accounting into the company UI.
export function customerQuote(raw: unknown): Quote {
  const q = raw as Record<string, unknown>, ints = [q?.cup_cents,q?.delivery_count,q?.route_count];
  if (!q || !invitationId(q.quote_id) || !invitationId(q.order_id) || !ints.every(n=>Number.isSafeInteger(n)&&Number(n)>=0) || Number(q.delivery_count)<1 || Number(q.route_count)<1 || Number(q.route_count)>Number(q.delivery_count)) throw new Error("INVALID_QUOTE");
  if(q.accepted_at !== null && q.accepted_at !== undefined && (typeof q.accepted_at!=="string" || !Number.isFinite(Date.parse(q.accepted_at)))) throw new Error("INVALID_QUOTE");
  return { id: String(q.quote_id),orderId:String(q.order_id),totalCupCents:Number(q.cup_cents),deliveries:Number(q.delivery_count),routes:Number(q.route_count),acceptedAt:typeof q.accepted_at==="string"?q.accepted_at:null };
}
export function cup(cents: number) { return (cents/100).toLocaleString("es-ES",{minimumFractionDigits:2,maximumFractionDigits:2})+" CUP"; }

export type ReviewState = "pending"|"reviewed"|"returned";
export type ReviewReason = "datos"|"capacidad"|"horario"|"otro";
export type ReviewSummary = {id:string;company_id:string;delivery_count:number;vehicle:Vehicle;route_counts:number[];state:ReviewState;reason:ReviewReason|null;created_at:string;decided_at:string|null;company_name?:string;pilot_assignments?:{route_ordinal:number;synthetic_slot:number}[]};
export function reviewSummary(raw:unknown,company?:string,admin=false):ReviewSummary{
 const r=raw as ReviewSummary;
 if(!r||!invitationId(r.id)||!invitationId(r.company_id)||(company&&r.company_id!==company)||!Number.isInteger(r.delivery_count)||r.delivery_count<1||r.delivery_count>20||!["moto","triciclo","furgoneta","camion"].includes(r.vehicle)||!Array.isArray(r.route_counts)||!r.route_counts.length||r.route_counts.some(n=>!Number.isInteger(n)||n<1||n>{moto:5,triciclo:10,furgoneta:20,camion:20}[r.vehicle])||r.route_counts.reduce((a,b)=>a+b,0)!==r.delivery_count||!["pending","reviewed","returned"].includes(r.state)||(r.state==="returned"?!["datos","capacidad","horario","otro"].includes(r.reason||""):r.reason!==null)||((r.state==="pending")!==(r.decided_at===null))||!Number.isFinite(Date.parse(r.created_at))||(r.decided_at!==null&&!Number.isFinite(Date.parse(r.decided_at)))||(admin&&(typeof r.company_name!=="string"||!r.company_name.trim()||!Array.isArray(r.pilot_assignments)||r.pilot_assignments.some(a=>!Number.isInteger(a.route_ordinal)||a.route_ordinal<1||a.route_ordinal>r.route_counts.length||!Number.isInteger(a.synthetic_slot)||a.synthetic_slot<1||a.synthetic_slot>20))))throw new Error("REVIEW_RESPONSE_INVALID");
 return {id:r.id,company_id:r.company_id,delivery_count:r.delivery_count,vehicle:r.vehicle,route_counts:[...r.route_counts],state:r.state,reason:r.reason,created_at:r.created_at,decided_at:r.decided_at,...(admin?{company_name:r.company_name,pilot_assignments:r.pilot_assignments!.map(a=>({route_ordinal:a.route_ordinal,synthetic_slot:a.synthetic_slot}))}:{})};
}
export const reviewLabels:Record<ReviewState,string>={pending:"Pendiente de revisión",reviewed:"Prueba revisada",returned:"Devuelta"};
export const reviewReasons:Record<ReviewReason,string>={datos:"Completar datos",capacidad:"Revisar capacidad",horario:"Revisar horario",otro:"Revisar propuesta"};
