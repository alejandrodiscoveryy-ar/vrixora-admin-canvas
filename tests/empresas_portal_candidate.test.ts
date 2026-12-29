import {test,expect} from "bun:test";
import { stagingPortalEnabled, accessPilotEnabled, syntheticVisualPlan, invitationId, ownCompanies, validDelivery, validPlan, customerQuote, validPhone, TUKTUK_PRODUCTION_REF } from "../src/features/empresas-candidate/portal-model";
import {readFileSync} from "node:fs";
const file=(p:string)=>readFileSync(new URL("../"+p,import.meta.url),"utf8");
test("explicit isolated staging only, production always forbidden",()=>{
 const ref="abcdefghijklmnopqrst";expect(stagingPortalEnabled("true","https://"+ref+".supabase.co",ref)).toBe(true);
 for(const [flag,url,r] of [
  [undefined,"https://"+ref+".supabase.co",ref],["true","https://"+TUKTUK_PRODUCTION_REF+".supabase.co",TUKTUK_PRODUCTION_REF],
  ["true","https://"+ref+".supabase.co.evil.test",ref],["true","https://"+ref+".supabase.co/path",ref],
  ["true","https://"+ref+".supabase.co?fake=1",ref],["true","https://"+ref+".supabase.co",undefined]
 ])expect(stagingPortalEnabled(flag,url,r)).toBe(false);
});
test("own memberships only, including a dual-role actor",()=>{
 const a={id:"user-a",email:"fake@example.test"}, cs=[{id:"a",project_id:"p",name:"A"},{id:"b",project_id:"p",name:"B"}];
 const m=[{company_id:"a",project_id:"p",user_id:"user-a",role:"empresa",active:true},{company_id:"b",project_id:"p",user_id:"user-b",role:"empresa",active:true},{company_id:"b",project_id:"p",user_id:"user-a",role:"empresa",active:false}];
 expect(ownCompanies(a,m,cs)).toEqual([cs[0]]);
 expect(ownCompanies({...a,id:"unknown"},m,cs)).toEqual([]);
});
test("strict invitation, contact, plan membership, no financial leaks",()=>{
 expect(invitationId("https://evil.test/foo")).toBe(null);expect(validPhone("+53 0000 0000")).toBe("+5300000000");
 const d={key:"one",address:"Prueba",phone:"00000000",reference:"Esquina",kg:3,length:30,width:20,height:10,from:"10:00",until:"12:00"};
 expect(validDelivery(d)).toBe(true);expect(validDelivery({...d,phone:""})).toBe(false);expect(validDelivery({...d,reference:""})).toBe(false);expect(validDelivery({...d,until:"09:00"})).toBe(false);
 const p={proofId:"11111111-1111-4111-8111-111111111111",status:"verified" as const,routes:[{vehicle:"triciclo" as const,keys:["one"]}],points:[{key:"one",x:20,y:20}]};
 expect(validPlan(p,[d])).toBe(true);expect(validPlan({...p,routes:[{vehicle:"triciclo",keys:["one","one"]}]},[d])).toBe(false);expect(validPlan(p,[d,{...d,key:"two"}])).toBe(false);
 const raw={quote_id:p.proofId,order_id:"22222222-2222-4222-8222-222222222222",cup_cents:1512500,delivery_count:5,route_count:1,accepted_at:null,commission_bps:1500,driver_net_cup_cents:1285625,helper_gross_cup_cents:300000};
 const q=customerQuote(raw);expect(q.totalCupCents).toBe(1512500);expect(Object.keys(q).sort()).toEqual(["acceptedAt","deliveries","id","orderId","routes","totalCupCents"].sort());expect(()=>customerQuote({...raw,cup_cents:-2})).toThrow();
});
test("real adapter is staging-auth-only and never creates or dispatches an order",()=>{
 const a=file("src/features/empresas-candidate/portal-api.ts"), route=file("src/routes/empresas.tsx"), root=file("src/routes/__root.tsx");
 expect(a).toContain("stagingPortalEnabled");expect(a).toContain("COMPANY_AUTH_STORAGE_KEY");expect(a).toContain("client.auth.getUser()");expect(a).toContain('scope:"local"');expect(a).toContain('.eq("user_id",actor.id)');
 for(const forbidden of [/from\(["']profiles/,/\.rpc\(["']tuktuk_company_create_order/,/\.rpc\(["']tuktuk_company_accept_quote/,/SupabaseAuthProvider/,/admin-push/,/service_role/])expect(a).not.toMatch(forbidden);
 expect(route).toContain("createFileRoute(\"/empresas\")");expect(route).toContain("Acceso empresarial aún no habilitado");expect(root).toContain("!companyCandidate");
});

test("access-only pilot exact explicit origin/project/company gate and non-verified local route",()=>{
 const prod="https://"+TUKTUK_PRODUCTION_REF+".supabase.co",c="11111111-1111-4111-8111-111111111111";
 expect(accessPilotEnabled("true",prod,TUKTUK_PRODUCTION_REF,c,"https://admin.vrixora.com")).toBe(true);
 for(const [flag,url,ref,company,origin] of [[undefined,prod,TUKTUK_PRODUCTION_REF,c,"https://admin.vrixora.com"],["true",prod,TUKTUK_PRODUCTION_REF,c,"https://evil.test"],["true",prod,TUKTUK_PRODUCTION_REF,"fake","https://admin.vrixora.com"],["true",prod+"/path",TUKTUK_PRODUCTION_REF,c,"https://admin.vrixora.com"],["true",prod,"abcdefghijklmnopqrst",c,"https://admin.vrixora.com"]])expect(accessPilotEnabled(flag,url,ref,company,origin!)).toBe(false);
 const d={key:"fixture-1",address:"Ficticio",phone:"00000000",reference:"Ficticio",kg:1,length:10,width:10,height:10,from:"",until:""};
 const plan=syntheticVisualPlan([d],"triciclo");expect(plan.status).toBe("synthetic");expect(validPlan(plan,[d],true)).toBe(true);expect(validPlan(plan,[d])).toBe(false);
 const a=file("src/features/empresas-candidate/portal-api.ts").split("export function createAccessPilotAPI")[1];expect(a).toContain("tuktuk_company_access_pilot_context");expect(a).toContain("tuktuk_company_access_pilot_claim");expect(a).toContain("COMPANY_ACCESS_AUTH_STORAGE_KEY");
 expect(a).not.toMatch(/\.from\(|submit\s*\(|accept\s*\(|service_role|tuktuk_company_orders|tuktuk_company_parcels|tuktuk_company_routes|mapbox/);
});
