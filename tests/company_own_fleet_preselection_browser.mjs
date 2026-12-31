import assert from "node:assert/strict";
import {createRequire} from "node:module";
const {chromium}=createRequire(process.env.EMPRESAS_PLAYWRIGHT_PACKAGE)("playwright");
const browser=await chromium.launch({headless:true,args:["--no-sandbox"]});
try{
 for(const width of [390,1280]){
  const page=await browser.newPage({viewport:{width,height:960}});const errors=[];page.on("pageerror",e=>errors.push(e.message));
  await page.route("**/*",r=>r.request().url().startsWith("http://127.0.0.1:8929/")||r.request().url().startsWith("data:")?r.continue():r.abort());
  await page.goto("http://127.0.0.1:8929/?preselection=1");
  await page.getByRole("combobox",{name:"Empresa",exact:true}).selectOption("00000000-0000-0000-0000-000000000301");
  await page.getByRole("button",{name:/2 entregas/}).click();
  await page.getByRole("button",{name:"Comprobar preselección",exact:true}).click();
  const section=page.getByLabel("Preselección de flota propia");await section.getByText("Lista para preseleccionar").waitFor();
  const s1=section.getByLabel("Conductor de jornada 1"),s2=section.getByLabel("Conductor de jornada 2");
  await s1.selectOption("00000000-0000-0000-0000-000000000204");assert.equal(await s2.locator('option[value="00000000-0000-0000-0000-000000000204"]').count(),0);
  await s2.selectOption("00000000-0000-0000-0000-000000000206");const save=section.getByRole("button",{name:"Guardar preselección"});assert.equal(await save.isEnabled(),false);
  await section.getByRole("checkbox").check();await save.click();await section.getByText("Preselección guardada · no asignada").waitFor();
  assert.equal((await page.evaluate(()=>window.calls)).filter(s=>s==="tuktuk_fleet_prepare_preselection_v1").length,1);
  await page.getByRole("combobox",{name:"Empresa",exact:true}).selectOption("00000000-0000-0000-0000-000000000302");await section.waitFor({state:"detached"});
  await page.goto("http://127.0.0.1:8929/?preselection=1&admin=1");await page.getByRole("button",{name:"Gestionar flota propia"}).click();
  await page.getByRole("button",{name:/Ficticia A/}).click();
  await page.getByText("Identidad física",{exact:true}).first().click();
  const field=page.getByLabel("Matrícula").first();await field.fill("P-12345");
  await page.getByRole("button",{name:"Comprobar matrícula"}).first().click();
  await page.getByText("Sin coincidencia nativa · P12345").waitFor();
  const register=page.getByRole("button",{name:"Registrar identidad física"}).first();assert.equal(await register.isEnabled(),false);
  await page.getByRole("checkbox",{name:/Confirmo la matrícula/}).first().check();await register.click();
  await page.getByText("Identidad registrada · P12345").waitFor();
  assert.equal((await page.evaluate(()=>window.calls)).filter(s=>s==="tuktuk_fleet_prepare_physical_identity_v1").length,1);
  assert.equal(errors.length,0,errors.join(";"));await page.close();console.log("PASS source-only owner identity / manager preselection "+width);
 }
}finally{await browser.close()}
