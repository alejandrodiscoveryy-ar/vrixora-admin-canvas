import {createRequire} from "node:module";
import assert from "node:assert/strict";
const {chromium}=createRequire(process.env.EMPRESAS_PLAYWRIGHT_PACKAGE)("playwright");
const browser=await chromium.launch({headless:true});
const root="http://127.0.0.1:8924/company_intake_mobile_fixture.html";
async function assertLayout(page){
 const result=await page.evaluate(()=>{
  const header=document.querySelector("header[aria-label]"),back=header?.querySelector("button[aria-label='Volver a Empresas']"),refresh=header?.querySelector("button[aria-label='Actualizar']");
  const r=back?.getBoundingClientRect(),rr=refresh?.getBoundingClientRect(),hr=header?.getBoundingClientRect();
  return {width:innerWidth,scroll:document.documentElement.scrollWidth,display:header&&getComputedStyle(header).display,back:r&&[r.width,r.height,r.top],refresh:rr&&[rr.width,rr.height,rr.top],height:hr?.height,background:getComputedStyle(document.body).backgroundColor};
 });
 assert.equal(result.display,"flex","actual Tailwind flex absent");assert.ok(result.back[0]>=43&&result.back[1]>=43,"back target too small");assert.ok(result.refresh[0]>=43&&result.refresh[1]>=43,"refresh target too small");
 assert.ok(Math.abs(result.back[2]-result.refresh[2])<2,"header wraps");assert.ok(result.height<=50,"header too tall");
 assert.ok(result.scroll<=result.width+1,`horizontal overflow ${JSON.stringify(result)}`);return result;
}
try{
 for(const width of [360,390,430,945,1345])for(const dark of [false,true]){
  const page=await browser.newPage({viewport:{width,height:900}}),errors=[];
  page.on("pageerror",e=>errors.push(e.message));await page.route("**/*",route=>route.request().url().startsWith("http://127.0.0.1:8924/")?route.continue():route.abort());
  await page.goto(root+`?root=true&empty=true&dark=${dark}`);
  await page.getByText("No hay solicitudes reales registradas.",{exact:true}).waitFor();const empty=await assertLayout(page);
  assert.equal(await page.getByRole("button",{name:"Cerrar",exact:true}).count(),0);assert.equal(await page.getByRole("button",{name:"Consultar solicitudes",exact:true}).count(),0);
  await page.getByRole("button",{name:"Actualizar",exact:true}).click();await page.getByText("No hay solicitudes reales registradas.",{exact:true}).waitFor();
  await page.getByRole("button",{name:"Volver a Empresas",exact:true}).click();await page.getByText("Directorio ficticio").waitFor();
  await page.goto(root+`?root=true&dark=${dark}`);await page.getByRole("button",{name:/Empresa ficticia/}).click();
  await page.getByText("Receptor ficticio",{exact:true}).waitFor();await assertLayout(page);
  await page.getByText("3 kg · Producto ficticio",{exact:true}).waitFor();await page.getByText("Horario: 10:00–13:30",{exact:true}).waitFor();
  await page.getByLabel("PK1 Peso (kg)").fill("2.5");await page.getByLabel("PK1 Ancho (cm)").fill("20");await page.getByLabel("PK1 Alto (cm)").fill("15");
  await page.getByRole("button",{name:"Guardar revisión de carga"}).click();await page.getByText("Medidas revisadas y guardadas. Pendiente planificar el recorrido.",{exact:true}).waitFor();
  await page.getByLabel("Vehículos a planificar").waitFor();assert.equal(await page.getByLabel("Vehículos a planificar").inputValue(),"3");await assertLayout(page);
  await page.goto(root+`?root=true&mode=distribution&empty=true&dark=${dark}`);await page.getByText("No hay pedidos revisados para distribuir.",{exact:true}).waitFor();await assertLayout(page);
  await page.goto(root+`?root=true&mode=distribution&dark=${dark}`);await page.getByRole("button",{name:/Empresa ficticia/}).click();await page.getByLabel("Vehículos a planificar").waitFor();await assertLayout(page);
  assert.deepEqual(errors,[]);console.log(`${width}px ${dark?"dark":"light"} actual CSS ${JSON.stringify(empty)}; empty, filled, review, distribution, navigation PASS`);
  await page.screenshot({path:`${process.env.EMPRESAS_MOBILE_SCREENSHOTS}/distribution-${width}-${dark?"dark":"light"}.png`,fullPage:true});await page.close();
 }
}finally{await browser.close()}
