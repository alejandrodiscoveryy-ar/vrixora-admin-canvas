// Candidate only. No networking, contracts, payments or app-account provisioning.
export const TUKTUK_PRODUCTION_REF = "vvxvnywzgtqhlaqpxyqh";
export const COMPANY_AUTH_STORAGE_KEY = "vrixora-empresa-auth-staging-v1";
export const COMPANY_ACCESS_AUTH_STORAGE_KEY = "vrixora-empresa-auth-access-pilot-v1";
export type Actor = { id: string; email: string };
export type Company = { id: string; project_id: string; name: string };
export type Membership = { company_id: string; project_id: string; user_id: string; role: string; active: boolean };
export type Delivery = { key: string; address: string; phone: string; reference: string; kg: number; length: number; width: number; height: number; from: string; until: string };
export type Vehicle = "triciclo" | "moto" | "furgoneta" | "camion";
export type RoutePlan = { proofId: string; status: "verified" | "synthetic"; routes: { keys: string[]; vehicle: Vehicle }[]; points: { key: string; x: number; y: number }[] };
export type OrderSummary = { id: string; company_id: string; created_at: string };
export type Quote = { id: string; orderId: string; totalCupCents: number; deliveries: number; routes: number; acceptedAt: string | null };
export type OrderDetail = { order: OrderSummary; contacts: { id: string; address: string; phone: string; reference: string }[]; routes: { id: string; vehicle_type: string; ordinal: number }[]; quotes: Quote[] };
export function stagingPortalEnabled(enabled: string | undefined, url: string | undefined, expectedRef: string | undefined): boolean {
  if (enabled !== "true" || !expectedRef || expectedRef === TUKTUK_PRODUCTION_REF || !/^[a-z0-9]{20}$/.test(expectedRef)) return false;
  try { const parsed = new URL(url || ""); return parsed.protocol === "https:" && parsed.hostname === expectedRef + ".supabase.co" && parsed.port === "" && parsed.pathname === "/" && !parsed.username && !parsed.password && !parsed.search && !parsed.hash; } catch { return false; }
}
// Strict separate production access-only gate. Default disabled, exact origin/ref/company.
export function accessPilotEnabled(enabled:string|undefined,url:string|undefined,expectedRef:string|undefined,companyId:string|undefined,origin:string):boolean {
  if(enabled!=="true"||expectedRef!==TUKTUK_PRODUCTION_REF||!invitationId(companyId)||origin!=="https://admin.vrixora.com")return false;
  try { const p=new URL(url||"");return p.href==="https://"+TUKTUK_PRODUCTION_REF+".supabase.co/"; }catch{return false;}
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
  return !!d.key && !!d.address.trim() && d.address.trim().length <= 300 && !!d.reference.trim() && d.reference.trim().length <= 300 &&
    !!validPhone(d.phone) && [d.kg,d.length,d.width,d.height].every(n => Number.isFinite(n) && n > 0 && n <= 300) &&
    ((!d.from && !d.until) || (time(d.from) && time(d.until) && d.from <= d.until));
}
export function validPlan(plan: RoutePlan, deliveries: Delivery[], localOnly=false): boolean {
  if (plan.status !== (localOnly?"synthetic":"verified") || !invitationId(plan.proofId) || !deliveries.length || deliveries.length > 500 || !deliveries.every(validDelivery) || !plan.routes.length || plan.routes.length > deliveries.length) return false;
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
 if(!deliveries.length||deliveries.length>20||!deliveries.every(validDelivery))throw new Error("DEMO_PLAN_INVALID");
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
