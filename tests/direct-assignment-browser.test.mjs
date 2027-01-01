import assert from "node:assert/strict";
import {createRequire} from "node:module";
const require=createRequire(import.meta.url);
const {chromium}=require(process.env.PLAYWRIGHT_MODULE??"playwright");
const browser=await chromium.launch({headless:true,...(process.env.CHROMIUM_PATH?{executablePath:process.env.CHROMIUM_PATH}:{})});
const context=await browser.newContext({viewport:{width:390,height:844}});
const origin="http://127.0.0.1:4194";
const external=[];
await context.route("**/*",route=>{if(route.request().url().startsWith(origin+"/"))return route.continue();external.push(route.request().url());return route.abort()});
try{
 for(const theme of ["light","dark"]){
  const page=await context.newPage();await page.goto(origin+"/?theme="+theme);
  await page.getByRole("button",{name:"Asignar conductor",exact:true}).click();
  const dialog=page.getByRole("dialog");await dialog.waitFor();
  assert.match(await dialog.innerText(),/Origen de prueba → Destino de prueba/);
  const submit=dialog.getByRole("button",{name:"Asignar ahora",exact:true});
  assert.equal(await submit.isDisabled(),true);
  await page.getByRole("option",{name:"Conductor prueba · Triciclo"}).waitFor({state:"attached"});
  await page.getByLabel("Conductor y vehículo compatible").selectOption({label:"Conductor prueba · Triciclo"});
  await page.getByLabel("Canal de aceptación del conductor").selectOption("whatsapp");
  await page.getByLabel("Constancia del acuerdo (12–240 caracteres)").fill("Confirmación sintética para probar");
  assert.equal(await submit.isDisabled(),true);
  await page.locator("#direct-assignment-confirm").click();
  assert.equal(await submit.isEnabled(),true);
  assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),true);
  await submit.click();await dialog.waitFor({state:"hidden"});
  const calls=await page.evaluate(()=>window.assignmentFixture.calls);
  const assigned=calls.filter(c=>c.name==="admin_assign_marketplace_job_attested_v1");
  assert.equal(assigned.length,1);assert.equal(assigned[0].args.target_driver_confirmed,true);assert.equal(assigned[0].args.target_expected_price,4089);assert.equal(assigned[0].args.target_job_id,"job-fixture");assert.equal(assigned[0].args.target_driver_user_id,"driver-fixture");assert.equal(assigned[0].args.target_confirmation_channel,"whatsapp");assert.match(assigned[0].args.target_idempotency_key,/^[a-f0-9-]{36}$/);
  await page.close();
 }
 for(const query of ["denied","status=cancelled_by_customer","scheduled","gate=off"]){
  const page=await context.newPage();await page.goto(origin+"/?"+query);await page.getByText("Operaciones",{exact:true}).waitFor();await page.waitForTimeout(150);assert.equal(await page.getByRole("button",{name:"Asignar conductor"}).count(),0);await page.close();
 }
 assert.deepEqual(external,[]);console.log("PASS: real Operations button, light/dark mobile, consent, exact RPC and no release while disabled; synthetic data only.");
}finally{await browser.close()}
