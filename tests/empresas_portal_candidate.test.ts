import {test,expect} from "bun:test";
import { accessPilotEnabled, neutralAccessEnabled, parsePilotCompanies, portalAccessReady, familiarizationReady, portalOptionalFeatures, PRINT_MARKET_FAMILIARIZATION_COMPANY_ID, syntheticVisualPlan, invitationId, ownCompanies, validDelivery, validPlan, customerQuote, validPhone, TUKTUK_PRODUCTION_REF, reviewSummary } from "../src/features/empresas-candidate/portal-model";
import {createPortalTenantScope} from "../src/features/empresas-candidate/portal-tenant-scope";
import {readFileSync} from "node:fs";
const file=(p:string)=>readFileSync(new URL("../"+p,import.meta.url),"utf8");
test("own memberships only, including a dual-role actor",()=>{
 const a={id:"user-a",email:"fake@example.test"}, cs=[{id:"a",project_id:"p",name:"A"},{id:"b",project_id:"p",name:"B"}];
 const m=[{company_id:"a",project_id:"p",user_id:"user-a",role:"empresa",active:true},{company_id:"b",project_id:"p",user_id:"user-b",role:"empresa",active:true},{company_id:"b",project_id:"p",user_id:"user-a",role:"empresa",active:false}];
 expect(ownCompanies(a,m,cs)).toEqual([cs[0]]);
 expect(ownCompanies({...a,id:"unknown"},m,cs)).toEqual([]);
});
test("strict invitation, contact, plan membership, no financial leaks",()=>{
 expect(invitationId("https://evil.test/foo")).toBe(null);expect(validPhone("+53 0000 0000")).toBe("+5300000000");
 const d={key:"one",recipientName:"Receptor de prueba",address:"Prueba",phone:"00000000",alternatePhone:"",reference:"Esquina",kg:3,length:30,width:20,height:10,from:"10:00",until:"12:00"};
 expect(validDelivery(d)).toBe(true);expect(validDelivery({...d,phone:""})).toBe(false);expect(validDelivery({...d,recipientName:""})).toBe(false);expect(validDelivery({...d,alternatePhone:"incorrecto"})).toBe(false);expect(validDelivery({...d,alternatePhone:"+5351234567"})).toBe(true);expect(validDelivery({...d,kg:null,length:null,width:null,height:null})).toBe(true);expect(validDelivery({...d,reference:""})).toBe(false);expect(validDelivery({...d,until:"09:00"})).toBe(false);
 const p={proofId:"11111111-1111-4111-8111-111111111111",status:"verified" as const,routes:[{vehicle:"triciclo" as const,keys:["one"]}],points:[{key:"one",x:20,y:20}]};
 expect(validPlan(p,[d])).toBe(true);expect(validPlan({...p,routes:[{vehicle:"triciclo",keys:["one","one"]}]},[d])).toBe(false);expect(validPlan(p,[d,{...d,key:"two"}])).toBe(false);
 const raw={quote_id:p.proofId,order_id:"22222222-2222-4222-8222-222222222222",cup_cents:1512500,delivery_count:5,route_count:1,accepted_at:null,commission_bps:1500,driver_net_cup_cents:1285625,helper_gross_cup_cents:300000};
 const q=customerQuote(raw);expect(q.totalCupCents).toBe(1512500);expect(Object.keys(q).sort()).toEqual(["acceptedAt","deliveries","id","orderId","routes","totalCupCents"].sort());expect(()=>customerQuote({...raw,cup_cents:-2})).toThrow();
});
test("minimal release contains only the access pilot adapter, no operational or admin client",()=>{
 const a=file("src/features/empresas-candidate/portal-api.ts"), route=file("src/routes/empresas.tsx"), root=file("src/routes/__root.tsx"),ui=file("src/features/empresas-candidate/CompanyPortal.tsx");
 expect(a).toContain("accessPilotEnabled");expect(a).toContain("COMPANY_ACCESS_AUTH_STORAGE_KEY");expect(a).toContain("client.auth.getUser()");expect(a).toContain('scope:"local"');
 for(const forbidden of [/createStagingPortalAPI/,/\.from\(/,/tuktuk_company_create_order/,/tuktuk_company_accept_quote/,/SupabaseAuthProvider/,/admin-push/,/service_role/])expect(a).not.toMatch(forbidden);
 expect(route).toContain('createFileRoute("/empresas")');expect(route).toContain("Acceso empresarial aún no habilitado");expect(root).toContain("!companyCandidate");expect(ui).toContain("CompanyProcedureManual");expect(file("src/features/empresas-candidate/CompanyProcedureManual.tsx")).toContain("Manual de procedimiento");
});
test("access-only pilot exact explicit origin/project/company gate and non-verified local route",()=>{
 const prod="https://"+TUKTUK_PRODUCTION_REF+".supabase.co",c="11111111-1111-4111-8111-111111111111";
 expect(accessPilotEnabled("true",prod,TUKTUK_PRODUCTION_REF,c,"https://admin.vrixora.com")).toBe(true);
 for(const [flag,url,ref,company,origin] of [[undefined,prod,TUKTUK_PRODUCTION_REF,c,"https://admin.vrixora.com"],["true",prod,TUKTUK_PRODUCTION_REF,c,"https://evil.test"],["true",prod,TUKTUK_PRODUCTION_REF,"fake","https://admin.vrixora.com"],["true",prod+"/path",TUKTUK_PRODUCTION_REF,c,"https://admin.vrixora.com"],["true",prod,"abcdefghijklmnopqrst",c,"https://admin.vrixora.com"]])expect(accessPilotEnabled(flag,url,ref,company,origin!)).toBe(false);
 const d={key:"fixture-1",recipientName:"Receptor ficticio",address:"Ficticio",phone:"00000000",alternatePhone:"",reference:"Ficticio",kg:1,length:10,width:10,height:10,from:"",until:""};
 const plan=syntheticVisualPlan([d],"triciclo");expect(plan.status).toBe("synthetic");expect(validPlan(plan,[d],true)).toBe(true);expect(validPlan(plan,[d])).toBe(false);
 const a=file("src/features/empresas-candidate/portal-api.ts").split("export function createAccessPilotAPI")[1];expect(a).toContain("tuktuk_company_access_pilot_context");expect(a).toContain("tuktuk_company_access_pilot_claim");expect(a).toContain("COMPANY_ACCESS_AUTH_STORAGE_KEY");
 expect(a).not.toMatch(/\.from\(|submit\s*\(|accept\s*\(|service_role|tuktuk_company_orders|tuktuk_company_parcels|tuktuk_company_routes|mapbox/);
});

test("admin provisioning is isolated, explicit and verified",()=>{
 const a=file("src/features/admin/CompanyAccessProvisioning.tsx"),s=file("src/features/admin/EmpresasPilotSection.tsx"),sql=file("docs/security/tuktuk-company-access-pilot-candidate.sql");
 expect(a).toContain('permissions.includes("members.manage")');expect(a).toContain('client.auth.getUser()');expect(a).toContain('VITE_EMPRESAS_ACCESS_PROVISIONING_ENABLED==="true"');expect(a).toContain("TUKTUK_PRODUCTION_REF");expect(a).toContain("p_enabled:true");expect(a).toContain("!confirm");
 expect(a).toContain("Generar enlace privado (48 h)");expect(a).toContain("No se ha enviado");expect(a).not.toMatch(/service_role|sendEmail|\.from\(|localStorage|sessionStorage/);
 expect(s).toContain("<CompanyAccessProvisioning projectId={projectId} companyId={companyId} onUpdated={onUpdated}/>");
 expect(a).toContain('if(!user||!permissions.includes("members.manage"))return null');
 expect(a).toContain('if(!statusOK(result)||result.company_id!==companyId)throw new Error("PILOT_CONTRACT_CONFLICT")');
 expect(file("src/features/admin/CompanyManualRegister.tsx")).toContain("legacyAccess={selectedIsPrintMarket&&accessDetails?(onUpdated)=>accessDetails(selected.id,onUpdated):undefined}");
 expect(file("src/features/admin/CompanyProfileDetails.tsx")).toContain("{profile.access&&legacyAccess?.(refresh)}");expect(s).not.toMatch(/<iframe|srcDoc|demoDocument/);
 expect(sql).toContain("revoke select on public.tuktuk_company_accounts");expect(sql).toContain("revoke execute on function app_private.tuktuk_company_claim");
});
test("pilot review summary whitelist and independently gated paths",()=>{
 const c="11111111-1111-4111-8111-111111111111",raw={id:c,company_id:c,delivery_count:5,vehicle:"triciclo",route_counts:[3,2],state:"pending",reason:null,created_at:"2026-12-29",decided_at:null,phone:"fake",amount:123,driver_id:"fake",company_name:"Print Market"};
 const r=reviewSummary(raw,c);expect(r.route_counts).toEqual([3,2]);expect(r).not.toHaveProperty("phone");expect(r).not.toHaveProperty("amount");expect(r).not.toHaveProperty("driver_id");expect(r).not.toHaveProperty("company_name");expect(()=>reviewSummary({...raw,route_counts:[5,1]},c)).toThrow();expect(()=>reviewSummary({...raw,company_id:"22222222-2222-4222-8222-222222222222"},c)).toThrow();
 const a=file("src/features/admin/CompanyReviewInbox.tsx"),p=file("src/features/empresas-candidate/portal-api.ts"),m=file("src/features/admin/TuktukManualSection.tsx");
 expect(a).toContain('permissions.includes("members.manage")');expect(a).toContain("client.auth.getUser()");expect(a).toContain("VITE_EMPRESAS_REVIEW_PILOT_ENABLED");expect(p).toContain("p_route_counts:plan.routes.map");expect(p).not.toMatch(/p_address|p_phone|p_reference/);expect(m).toContain("CompanyProcedureManual");expect(m).toContain(">Empresas</button>");
});
test("synthetic route intentions and business contacts stay outside company projection",()=>{
 const c="11111111-1111-4111-8111-111111111111",raw={id:c,company_id:c,delivery_count:4,vehicle:"triciclo",route_counts:[2,2],state:"reviewed",reason:null,created_at:"2026-12-29",decided_at:"2026-12-29",company_name:"Print Market",pilot_assignments:[{route_ordinal:1,synthetic_slot:2,driver_id:"fake"}]};
 const r=reviewSummary(raw,c);expect(r).not.toHaveProperty("pilot_assignments");expect(reviewSummary(raw,undefined,true).pilot_assignments).toEqual([{route_ordinal:1,synthetic_slot:2}]);
 expect(()=>reviewSummary({...raw,pilot_assignments:[{route_ordinal:3,synthetic_slot:1}]},undefined,true)).toThrow();
 const i=file("src/features/admin/CompanyReviewInbox.tsx"),p=file("src/features/admin/CompanyContactAdmin.tsx"),cfile=file("src/features/admin/CompanyContactPanel.tsx");expect(i).toContain("Guardar intención");expect(i).toContain("Selección sintética");expect(i).not.toMatch(/marketplace_jobs|driver_id|sendWhatsApp|dispatch/);
 expect(p).toContain('permissions.includes("members.manage")');expect(cfile).toContain("admin_tuktuk_company_print_market_contact_save");expect(cfile).toContain("No requiere habilitar Google");expect(cfile).not.toContain("tuktuk_company_prepare_print_market");
});

test("real intake is independent, opt-in and restricted to baseline and independently gated contents/operations",()=>{
 const p=file("src/features/empresas-candidate/portal-api.ts"), [adapter,access]=p.split("export function createAccessPilotAPI");
 expect(access).toContain("portalOptionalFeatures(env)");expect(portalOptionalFeatures({VITE_EMPRESAS_REAL_INTAKE_ENABLED:"true"}).intake).toBe(true);expect(portalOptionalFeatures({VITE_EMPRESAS_REAL_INTAKE_ENABLED:"true",VITE_EMPRESAS_REVIEW_PILOT_ENABLED:"true"}).intake).toBe(false);expect(access).toContain('intakeEnabled?{realIntake:createCompanyIntakeAPI(client,requireAccess,env.VITE_EMPRESAS_DIRECT_ENABLED==="true",{url:env.VITE_SUPABASE_URL,key:env.VITE_SUPABASE_PUBLISHABLE_KEY},env.VITE_EMPRESAS_INTAKE_CONTENTS_ENABLED==="true",env.VITE_EMPRESAS_INTAKE_DETAIL_ENABLED==="true",env.VITE_EMPRESAS_INTAKE_DRAFT_ENABLED==="true")}:{}');
 const only=adapter.split("function createCompanyIntakeAPI")[1].split("// Production access-only pilot:")[0];
 expect(only).toContain('const list=async(company:Company,expectedActor?:string):Promise<IntakeSummary[]>=>{const actor=await requireAccess(company,expectedActor);const {data,error}=await client.rpc(operations?"tuktuk_company_portal_progress_v5":"tuktuk_company_portal_intake_list_v3",{p_company:company.id,p_limit:25})');
 expect(only).toContain('async submit(company,deliveries,key){const actor=await requireAccess(company);');
 expect(only).toContain('client.rpc("tuktuk_company_portal_intake_submit_v3"');
 expect(only).toContain('...(operations?{');
 expect(only).toContain('client.rpc("tuktuk_company_portal_quote_action_v5"');
 expect(only).toContain('client.rpc("tuktuk_company_portal_receipts_v5"');
 expect(only).toContain('client.rpc("tuktuk_company_materialize_latest_draft_v4"');
 expect(only).toContain('...(contentsEnabled?{async submitContents(');expect(only).toContain('client.rpc("tuktuk_company_portal_intake_submit_v4"');expect(only).toContain('...(detailEnabled?{async intakeDetail(');expect(only).toContain('client.rpc("tuktuk_company_portal_intake_detail_v4"');expect(only).toContain('draftEnabled&&contentsEnabled?{serverDraft:');expect((only.match(/client\.rpc\(/g)||[]).length).toBe(7);
 const draftAdapter=adapter.split("function createServerDraftAPI")[1].split("function createCompanyIntakeAPI")[0];for(const method of ["open","read","apply","submit"])expect(draftAdapter).toContain('"tuktuk_company_intake_draft_'+method+'_v1"');expect((draftAdapter.match(/client\.rpc\(/g)||[]).length).toBe(1);expect(draftAdapter).toContain("requireAccess(company,scope.actorId)");
 expect(only).not.toMatch(/\.from\(|accept\s*\(|service_role|marketplace_jobs|wallet|mapbox|admin_tuktuk/);
 expect(only).toContain('await requireAccess(company)');expect(only).toContain('await requireAccess(company,actor)');
 expect(only).toContain('parseIntake(x,company)');
 expect(only).toContain('p_company:company.id');
 expect(only).toContain('if(!row||row.state!==intake.state)throw Error("INTAKE_CHANGED")');
 expect(only).toContain('if(!(await listReceipts(company,row,actor)).some(r=>r.receipt_id===receipt))throw Error("RECEIPT")');
 const q=file("docs/security/tuktuk-company-portal-intake-candidate.sql");expect(q).toContain("tuktuk_company_access_pilot_context");expect(q).toContain("tuktuk_company_intake_policy_v3");expect(q).not.toMatch(/grant execute/i);
});


test("neutral gate is independently gated and ignores company config while retaining exact host/ref",()=>{
 const origin="https://admin.vrixora.com",url="https://"+TUKTUK_PRODUCTION_REF+".supabase.co",id="11111111-1111-4111-8111-111111111111";
 expect(neutralAccessEnabled("true","true",url,TUKTUK_PRODUCTION_REF,origin)).toBe(true);
 for(const [g,n,u,r,o] of [["true",undefined,url,TUKTUK_PRODUCTION_REF,origin],[undefined,"true",url,TUKTUK_PRODUCTION_REF,origin],["true","true",url,"wrong",origin],["true","true",url+"/path",TUKTUK_PRODUCTION_REF,origin],["true","true",url,TUKTUK_PRODUCTION_REF,"https://evil.test"]])expect(neutralAccessEnabled(g,n,u,r,o!)).toBe(false);
 const env={VITE_EMPRESAS_ACCESS_PILOT_ENABLED:"true",VITE_EMPRESAS_NEUTRAL_ACCESS_ENABLED:"true",VITE_EMPRESAS_ACCESS_PILOT_PROJECT_REF:TUKTUK_PRODUCTION_REF,VITE_SUPABASE_URL:url};
 expect(portalAccessReady(env,origin,id)).toBe(true);
 expect(portalAccessReady({...env,VITE_EMPRESAS_NEUTRAL_ACCESS_ENABLED:"false"},origin,id)).toBe(false);
 expect(portalAccessReady({...env,VITE_EMPRESAS_NEUTRAL_ACCESS_ENABLED:"false",VITE_EMPRESAS_ACCESS_PILOT_COMPANY_ID:id},origin,id)).toBe(true);
 expect(portalAccessReady(env,origin,"fake")).toBe(false);
});
test("neutral discovery rejects extras, invalid IDs, duplicates, and oversized lists",()=>{
 const c={id:"11111111-1111-4111-8111-111111111111",project_id:"33333333-3333-4333-8333-333333333333",name:"Empresa A"};
 expect(parsePilotCompanies([c])).toEqual([c]);
 for(const raw of [c,null,[c,c],[{...c,owner:"secret"}],[{...c,id:"invalid"}],Array(101).fill(c)])expect(()=>parsePilotCompanies(raw)).toThrow();
});
test("tenant scope checks actor, exact company and project; revoked and stale responses fail closed",async()=>{
 const a={id:"actor-a",email:"a@example.test"},b={id:"actor-b",email:"b@example.test"};
 const c={id:"11111111-1111-4111-8111-111111111111",project_id:"33333333-3333-4333-8333-333333333333",name:"Empresa A"},d={...c,id:"22222222-2222-4222-8222-222222222222",name:"Empresa B"};
 let actor=a,available=[c,d],resolveContext:((x:unknown)=>void)|null=null,resolveDiscovery:((x:unknown)=>void)|null=null;
 let holdContext=false,holdDiscovery=false;
 const scope=createPortalTenantScope({fixedCompany:null,currentActor:async()=>actor,loadDiscovery:async()=>holdDiscovery?new Promise(r=>resolveDiscovery=r):available,loadContext:async id=>holdContext?new Promise(r=>resolveContext=r):available.find(x=>x.id===id)||null});
 expect(scope.inScope(c,a.id)).toBe(false);
 expect(await scope.companies(a)).toEqual([c,d]);
 expect(await scope.requireAccess(d)).toBe(a.id);
 await expect(scope.requireAccess({...d,project_id:c.id})).rejects.toThrow();
 available=[c];await expect(scope.requireAccess(d)).rejects.toThrow();
 expect(await scope.companies(a)).toEqual([c]);expect(scope.inScope(d,a.id)).toBe(false);
 holdContext=true;const old=scope.requireAccess(c);await Promise.resolve();await Promise.resolve();
 actor=b;scope.invalidate();resolveContext!(c);await expect(old).rejects.toThrow();
 expect(scope.inScope(c,a.id)).toBe(false);
 holdContext=false;holdDiscovery=true;const oldDiscovery=scope.companies(b);await Promise.resolve();await Promise.resolve();
 actor=a;scope.invalidate();resolveDiscovery!([d]);await expect(oldDiscovery).rejects.toThrow();
 expect(scope.inScope(d,a.id)).toBe(false);
 holdDiscovery=false;expect(await scope.companies(a)).toEqual([c]);await expect(scope.requireAccess(c,b.id)).rejects.toThrow();
});

test("production Print Market familiarization is exact and cannot widen with other feature flags",()=>{
 const raw=file(".env.production"),env=Object.fromEntries(raw.split("\n").filter(l=>l.startsWith("VITE_")).map(l=>l.split("=")));
 const origin="https://admin.vrixora.com",company=PRINT_MARKET_FAMILIARIZATION_COMPANY_ID;
 const configured={...env,VITE_SUPABASE_URL:"https://"+TUKTUK_PRODUCTION_REF+".supabase.co"};
 expect(familiarizationReady(configured,origin)).toBe(true);
 expect(portalAccessReady(configured,origin,company)).toBe(true);
 expect(portalAccessReady(configured,origin,"11111111-1111-4111-8111-111111111111")).toBe(false);
 for(const bad of [{VITE_EMPRESAS_NEUTRAL_ACCESS_ENABLED:"true"},{VITE_EMPRESAS_ACCESS_PILOT_COMPANY_ID:"11111111-1111-4111-8111-111111111111"},{VITE_EMPRESAS_ACCESS_PILOT_ENABLED:"false"},{VITE_EMPRESAS_ACCESS_PILOT_PROJECT_REF:"wrong"}])expect(familiarizationReady({...configured,...bad},origin)).toBe(false);
 expect(familiarizationReady(configured,"https://evil.test")).toBe(false);
 expect(env.VITE_EMPRESAS_ACCESS_PROVISIONING_ENABLED).toBe("true");
 expect(env.VITE_EMPRESAS_OWN_FLEET_PORTAL_ENABLED).toBe("false");
 const api=file("src/features/empresas-candidate/portal-api.ts");
 expect(api).toContain("if(familiarization&&!familiarizationReady(env,window.location.origin))return null");
 expect(portalOptionalFeatures({...configured,VITE_EMPRESAS_REAL_INTAKE_ENABLED:"true",VITE_EMPRESAS_REVIEW_PILOT_ENABLED:"true",VITE_EMPRESAS_TRACKING_V1_ENABLED:"true"})).toEqual({review:false,intake:false,tracking:false});
 expect(api).toContain("portalOptionalFeatures(env)");
 expect(file("src/features/empresas-candidate/own-fleet-api.ts")).toContain('if(env.VITE_EMPRESAS_ACCESS_ONLY_FAMILIARIZATION_ENABLED==="true"||typeof window===');
 expect(api).toContain('tuktuk_company_access_pilot_claim",{p_company:companyId');
});

test("manual distinguishes universal future delivery workflow from local visual practice",()=>{
 const manual=file("src/features/empresas-candidate/CompanyProcedureManual.tsx");
 for(const term of ["datos ficticios","no registra ni envía pedidos","varios productos, cantidades, observaciones","Cuballama es solo un ejemplo","uno, dos o tres vehículos","conductores verificados","flota propia se gestiona por separado"])expect(manual).toContain(term);
 expect(file("src/features/empresas-candidate/CompanyPortal.tsx")).toContain("<CompanyProcedureManual reviewPilot={reviewPilot}/>");
});
