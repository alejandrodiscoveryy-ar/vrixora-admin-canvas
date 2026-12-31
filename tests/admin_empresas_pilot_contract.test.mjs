import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import { createHash } from 'node:crypto';
import assert from 'node:assert/strict';
const read = p => readFileSync(new URL('../'+p,import.meta.url),'utf8');
test('Empresas demo only in TukTuk and behind existing settings.manage permission',()=>{
  const route=read('src/routes/admin.proyectos.$id.$section.tsx');
  const nav=read('src/lib/admin-navigation.ts');
  const admin=read('src/routes/admin.tsx');
  assert.match(route,/empresas: "settings.manage"/);
  assert.match(route,/case "empresas":\s*return project.slug === "tuktuk-control" \? <EmpresasPilotSection/);
  assert.match(route,/permissions.includes\(requiredPermission\)/);
  assert.match(nav,/slug: "empresas", label: "Empresas", icon: Building2, permission: "settings.manage"/);
  assert.match(admin,/item.slug === "empresas" && project.slug !== "tuktuk-control"/);
});
test('demo frame cannot access parent origin or network, no storage or operations',()=>{
  const component=read('src/features/admin/EmpresasPilotSection.tsx');
  const demo=read('src/features/admin/empresas-pilot/demo.html');
  assert.doesNotMatch(component,/<iframe|demoDocument|srcDoc/);
  assert.doesNotMatch(component,/allow-same-origin|allow-top-navigation|useSupabase|fetch\(/);
  assert.match(demo,/default-src 'none'/);
  assert.match(demo,/connect-src 'none'/);
  assert.match(demo,/form-action 'none'/);
  assert.match(demo,/base-uri 'none'/);
  assert.doesNotMatch(demo,/\bfetch\s*\(|XMLHttpRequest|WebSocket|localStorage|sessionStorage|indexedDB|https?:\/\//);
  assert.match(demo,/Datos simulados/);
});

test('Empresas se integra en la cabecera y ajusta su altura sin scroll anidado',()=>{
  const component=read('src/features/admin/EmpresasPilotSection.tsx');
  const demo=read('src/features/admin/empresas-pilot/demo.html');
  const admin=read('src/routes/admin.tsx');
  const mark=read('src/features/admin/empresas-pilot/wordmark.svg');
  assert.match(admin,/empresas=\{compactEmpresas && currentProject\?\.slug === "tuktuk-control"\}/);
  assert.match(admin,/src=\{empresasWordmark\}/);
  assert.match(mark,/#FFFFFF/);assert.match(mark,/#E5A84E/);
  assert.match(component,/<CompanyManualRegister/);
  assert.doesNotMatch(component,/<iframe|srcDoc/);
  assert.doesNotMatch(component,/65dvh|100dvh/);
  assert.match(demo,/body\[data-embedded\] > header\{display:none\}/);
  assert.match(demo,/ResizeObserver/);
  assert.match(demo,/parent\.postMessage\(\{kind:'TUKTUK_EMPRESAS_HEIGHT',height:h\}/);
  assert.doesNotMatch(demo,/max-height:360px;overflow:auto/);
});

test('Empresas reuses the read-only elTOQUE integration without changing the iframe network boundary',()=>{const component=read('src/features/admin/EmpresasPilotSection.tsx'),demo=read('src/features/admin/empresas-pilot/demo.html');assert.match(component,/getElToqueIntegration\(projectId\)/);assert.match(component,/rateSource !== "elTOQUE"/);assert.match(component,/lastAutoSyncStatus !== "ok"/);assert.match(component,/havanaDay\(updated\)/);assert.match(component,/fxRate=\{rate\}/);assert.doesNotMatch(component,/saveElToqueIntegration|syncElToqueNow/);assert.doesNotMatch(demo,/id="agreementFx"/);assert.match(demo,/id="agreementCommission"/);assert.match(demo,/id="agreementName"/);assert.match(demo,/Nueva empresa/);});

test('Cada entrega exige contacto, dirección, referencia, nombre, firma y foto en la demo',()=>{const d=read('src/features/admin/empresas-pilot/demo.html');assert.match(d,/name="phone"[^>]+required/);assert.match(d,/name="recipientName"[^>]+required/);assert.doesNotMatch(d,/name="alternatePhone"[^>]+required/);assert.match(d,/Solicitar revisión manual \(demo\)/);assert.match(d,/name="address"[^>]+required/);assert.match(d,/name="reference"[^>]+required/);assert.match(d,/id="photo"[^>]+required/);assert.match(d,/!o\|\|!name\|\|!drawn\|\|!photoURL/);assert.match(d,/Print Market/);assert.doesNotMatch(d,/Conuco/);});

test('Ayudante por conductor suma al total y comparte la comisión; no es una tarifa global',()=>{const d=read('src/features/admin/empresas-pilot/demo.html');assert.match(d,/helperCupCents:300000/);assert.match(d,/id="agreementHelper"/);assert.match(d,/totalCents=deliveryCents\+helperCents/);assert.match(d,/commissionCents=Math.round\(totalCents\*rate\/10000\)/);assert.match(d,/El conductor recibe el neto completo y gestiona el pago del ayudante/);assert.match(d,/Importe a recibir por el servicio/);assert.doesNotMatch(d,/Neto ayudante/);});

test('Empresas sin marca de agua decorativa; conserva marca oficial en cabecera',()=>{const d=read('src/features/admin/empresas-pilot/demo.html');assert.doesNotMatch(d,/workspaceWatermark|company-premium-watermark|companyHeaderMark|data-watermark/);assert.match(d,/<header><strong class="brand" aria-label="TukTuk Empresas">/);assert.match(d,/class="brand-name"/);assert.match(d,/class="brand-section"/);});

test('Empresas usa la firma aprobada: flecha oficial, nombre y descriptor sin red',()=>{
  const mark=read('src/features/admin/empresas-pilot/wordmark.svg');
  const portal=read('src/routes/empresas.tsx');
  assert.match(portal,/empresas-pilot\/wordmark\.svg/);
  assert.match(portal,/logoUrl=\{empresasWordmark\}/);
  assert.match(mark,/viewBox="0 0 1050 328"/);
  assert.match(mark,/<svg x="0" y="0" width="260" height="328" viewBox="467 238 892 1128"/);
  assert.match(mark,/<svg x="315" y="57\.5" width="735" height="213"/);
  assert.match(mark,/<title>EMPRESAS<\/title>/);
  assert.match(mark,/#D0D6DC/);
  const raster=mark.match(/xlink:href="data:image\/png;base64,([^"]+)"/);
  assert.ok(raster);
  assert.equal(createHash('sha256').update(Buffer.from(raster[1], 'base64')).digest('hex'),'b3b583683eb93fee10174638424480785614120d2980b4624a525c4a85277d67');
  assert.doesNotMatch(mark,/<script|<foreignObject|(?:xlink:)?href="https?:/i);
});

test("El ejercicio de distribución es privado, sin adaptador de operación y no depende del cambio monetario",()=>{
 const section=read("src/features/admin/EmpresasPilotSection.tsx");
 const owner=read("src/features/admin/CompanyFleetPlanningOwner.tsx");
 const example=read("src/features/admin/CompanyFleetPlanningExample.tsx");
 const planner=read("src/features/admin/CompanyRouteDraftPanel.tsx");
 const addresses=read("src/features/admin/company-fleet-example.ts");
 assert.match(section,/view==="distribution"\?<><CompanyIntakeInbox/);assert.match(section,/<details className="mt-3[^>]*><summary[^>]*>Herramientas internas de planificación<\/summary>.*<CompanyFleetPlanningOwner projectId=\{projectId\}\/>/);assert.doesNotMatch(section,/Vista de planificación y procedimientos/);
 assert.match(owner,/window.location.origin!=="https:\/\/admin.vrixora.com"/);
 assert.match(owner,/TUKTUK_PRODUCTION_REF/);
 assert.match(owner,/client\.auth\.getUser\(\)/);
 assert.match(owner,/auth\.user\?\.id!==user\?\.id\|\|!auth\.user\?\.email_confirmed_at\|\|auth\.user\.is_anonymous/);
 assert.match(owner,/permissions.includes\("settings.manage"\).*permissions.includes\("marketplace.manage"\)/);
 assert.match(owner,/\.select\("slug, owner_id"\)/);
 assert.match(owner,/identity\.data\?\.owner_id!==user\?\.id/);
 assert.match(example,/<CompanyRouteDraftPanel key=\{revision\} mode="example" examplePickup=\{fleetPickup\} parcels=\{fleetParcels\} canReview\/>/);
 assert.doesNotMatch(example,/getSupabase|rpc=|localStorage|sessionStorage|fetch\(|elTOQUE/);
 assert.match(planner,/rpc=example\?null:props\.rpc/);
 assert.match(planner,/if\(example\|\|!rpc\|\|!intakeId\|\|locked.current/);
 assert.match(planner,/!example&&rpc&&intakeId&&canReview&&draft/);
 assert.match(planner,/\{!example&&<Button[^>]*onClick=\{\(\)=>void save\(\)\}/);
 assert.doesNotMatch(addresses,/#\d|\+53\d/);
});


test("El recálculo de pendientes solo aparece en el ejemplo del propietario y no modifica el borrador",()=>{
 const planner=read("src/features/admin/CompanyRouteDraftPanel.tsx"),replan=read("src/features/admin/CompanyPendingRouteExample.tsx");
 assert.match(planner,/example&&estimates\?\.length===routes.length&&estimates.every\(r=>r.legs\)&&<CompanyPendingRouteExample/);
 assert.match(replan,/proposePendingRoute/);
 assert.match(replan,/source:"operator_confirmed"/);
 assert.match(replan,/key=\{routeIndex\}/);
 assert.doesNotMatch(replan,/getSupabase|navigator\.geolocation|localStorage|sessionStorage|fetch\(|\brpc\b|\bassignDriver\b|\bsaveRoute\b/);
});


test("La importación CSV revisa en memoria y no envía solicitudes ni usa servicios externos",()=>{
 const example=read("src/features/admin/CompanyFleetPlanningExample.tsx");
 const importer=read("src/features/empresas-candidate/CompanySpreadsheetImport.tsx");
 const parser=read("src/features/empresas-candidate/company-delivery-import.ts");
 const portal=read("src/features/empresas-candidate/CompanyIntakeRequestPanel.tsx");
 assert.match(example,/<CompanySpreadsheetImport existing=\{items\} example onAdd=/);
 assert.match(portal,/<CompanySpreadsheetImport existing=\{items\} onAdd=\{addImported\} disabled=\{busy\}/);
 assert.match(importer,/file.arrayBuffer\(\)/);
 assert.match(importer,/new TextDecoder\("utf-8",\{fatal:true\}\)/);
 assert.match(importer,/!ignoredAccepted/);
 assert.match(importer,/onAdd\(rows\)/);
 assert.doesNotMatch(importer+parser,/fetch\(|XMLHttpRequest|localStorage|sessionStorage|indexedDB|supabase\.rpc|api.submit|dangerouslySetInnerHTML/);
});


test("Direct contracts appear in the real shared directory, not a second company list",()=>{const component=read("src/features/admin/CompanyManualRegister.tsx"),section=read("src/features/admin/EmpresasPilotSection.tsx");assert.match(component,/aria-label="Empresas registradas"/);assert.match(component,/shownCompanies\.map/);assert.doesNotMatch(component,/Abrir ficha…/);assert.match(component,/companies\.length>10/);assert.doesNotMatch(component,/companies\.filter\(c=>c\.manual\)/);assert.match(component,/c\.manual&&<span[^>]+>Contratación directa/);assert.match(component,/day\.note&&/);assert.match(component,/day\.assigned\} previstas/);assert.match(section,/commercialDetails=<|commercialDetails=\{<CompanyContactAdmin/);assert.match(section,/directoryActions=/);assert.doesNotMatch(section,/demoDocument|<iframe/);assert.match(section,/view==="inbox"\?<><CompanyIntakeInbox[^>]*><CompanyReviewInbox/);assert.match(component,/aria-label=\{"Ficha 360 de "/);assert.match(component,/Volver al listado/);assert.match(component,/Vista del cliente/);assert.match(component,/tuktuk_company_contract_history/)});
