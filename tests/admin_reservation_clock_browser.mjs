import assert from "node:assert/strict";
import {createRequire} from "node:module";
const {chromium}=createRequire(process.env.CLOCK_PLAYWRIGHT_PACKAGE??import.meta.url)("playwright");
const browser=await chromium.launch({headless:true,...(process.env.CLOCK_CHROMIUM_PATH?{executablePath:process.env.CLOCK_CHROMIUM_PATH}:{})});
const host="http://127.0.0.1:4187",errors=[];
async function contextWithSkew(offset,fail=false){
 const context=await browser.newContext({viewport:{width:412,height:915}});
 await context.addInitScript(ms=>{Date.now=()=>Date.parse("2027-01-01T14:25:20Z")+performance.now()+ms;},offset);
 await context.route("**/*",route=>route.request().url().startsWith(host+"/")?route.continue():route.abort());
 const page=await context.newPage();
 page.on("pageerror",e=>errors.push(e.message));
 page.on("dialog",d=>d.accept());
 await page.goto(host+(fail?"/?clock=fail":"/"));
 return {context,page};
}
async function identifyAndRoute(page){
 await page.getByLabel("Teléfono del cliente").fill("50000002");
 await page.getByText("Cliente identificado",{exact:true}).waitFor();
 await page.getByLabel("Origen de recogida").fill("Origen prueba");
 await page.getByRole("button",{name:"Origen prueba",exact:true}).click();
 await page.locator("#care-destination").fill("Destino prueba");
 await page.getByRole("button",{name:"Destino prueba",exact:true}).click();
}
async function untilEnabled(locator){
 for(let i=0;i<50;i++){
  if(await locator.isEnabled())return;
  await new Promise(r=>setTimeout(r,100));
 }
 throw Error("Button remained disabled");
}
try {
 for(const skew of [-3600000,3600000]){
  const {context,page}=await contextWithSkew(skew);
  await page.getByRole("button",{name:"Programar y asignar",exact:true}).click();
  const panel=page.getByRole("region",{name:/Programar y asignar/});
  await page.getByText(/Hora de Cuba verificada: 2027-01-01 · 10:25/).waitFor();
  await identifyAndRoute(page);
  await panel.getByLabel("Precio del tramo (CUP)").fill("4089");
  await panel.getByLabel(/Conductor ·/).selectOption({label:"Conductor fixture"});
  await panel.getByLabel("Recogida (hora de Cuba)").fill("2027-01-01T10:24");
  const save=panel.getByRole("button",{name:"Guardar reserva para el conductor"});
  assert.equal(await save.isDisabled(),true,"expired according to server rejected");
  await panel.getByLabel("Recogida (hora de Cuba)").fill("2027-01-01T10:28");
  await untilEnabled(save);
  await save.click();
  await panel.getByText("Reserva guardada. Revisa su estado abajo.").waitFor();
  const writes=await page.evaluate(()=>window.clockFixtureCalls.filter(c=>c.name==="admin_create_marketplace_scheduled_assignment"));
  assert.equal(writes.length,1);
  assert.equal(writes[0].args.p_pickup_at,"2027-01-01T14:28:00.000Z");
  assert.equal(writes[0].args.p_price_cup,4089);
  assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth+2),true);
  console.log("Private scheduling UI, device skew",skew,": valid time saved exactly; expired rejected.");
  await context.close();
 }
 const {context,page}=await contextWithSkew(3600000,true);
 await page.getByRole("button",{name:"Programar y ofrecer",exact:true}).click();
 await page.getByText("No se pudo comprobar la hora del servidor. Actualízala para programar.").waitFor();
 await identifyAndRoute(page);
 await page.getByLabel("Recogida (hora de Cuba)").fill("2027-01-01T10:35");
 const verify=page.getByRole("button",{name:"Verificar ruta y calcular tarifa para la hora programada"});
 assert.equal(await verify.isDisabled(),true,"unverified clock must block open flow");
 await page.getByRole("button",{name:"Actualizar hora",exact:true}).click();
 await page.getByText(/Hora de Cuba verificada: 2027-01-01 · 10:25/).waitFor();
 await untilEnabled(verify);
 await verify.click();
 await page.getByText(/Tarifa oficial: 1[,\.\s]?500 CUP/).waitFor();
 const routes=await page.evaluate(()=>window.clockFixtureCalls.filter(c=>c.name==="fixture_route_verify"));
 assert.equal(routes.length,1);
 assert.equal(routes[0].args.pickup_at,"2027-01-01T14:35:00.000Z");
 assert.deepEqual(errors,[]);
 await context.close();
 console.log("Open scheduling UI: fail-closed disconnected clock, retry and verified server time.");
}finally{await browser.close();}
