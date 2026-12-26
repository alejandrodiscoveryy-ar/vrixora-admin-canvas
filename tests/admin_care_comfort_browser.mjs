import assert from "node:assert/strict";
import {createRequire} from "node:module";
const require=createRequire(import.meta.url);
const {chromium}=require(process.env.PLAYWRIGHT_MODULE ?? "playwright");
const browser=await chromium.launch({headless:true,...(process.env.CHROMIUM_PATH?{executablePath:process.env.CHROMIUM_PATH}:{})});
const origin="http://127.0.0.1:4187";
const context=await browser.newContext({viewport:{width:412,height:915}});
const external=[];
await context.route("**/*",route=>{if(route.request().url().startsWith(origin+"/"))return route.continue();external.push(route.request().url());return route.abort();});
const open=async(query="")=>{const page=await context.newPage();page.on("dialog",d=>d.accept());await page.goto(origin+"/?"+query);await page.getByText("Atención al cliente",{exact:true}).waitFor();return page;};
const data=page=>page.evaluate(()=>window.careComfortFixture);
const publish=page=>page.getByRole("button",{name:"Publicar carrera real",exact:true});
const prepare=page=>page.getByRole("button",{name:"Preparar cotización",exact:true});
async function wait(predicate,label) {
 for(let i=0;i<80;i++){if(await predicate())return;await new Promise(r=>setTimeout(r,100));}
 throw Error("Timeout: "+label);
}
async function chooseComfort(page){
 await page.getByRole("option",{name:"Auto Confort",exact:true}).waitFor({state:"attached"});
 await page.getByLabel("Vehículo",{exact:true}).selectOption("comfort");
 await page.getByLabel("Cantidad de pasajeros",{exact:true}).fill("3");
}
async function fillRoute(page){
 await page.getByLabel("Teléfono del cliente").fill("50000000");
 await page.getByText("Cliente identificado",{exact:true}).waitFor();
 await page.getByLabel("Origen de recogida").fill("Origen fixture");
 await page.getByRole("button",{name:"Origen fixture",exact:true}).click();
 await page.locator("#care-destination").fill("Destino fixture");
 await page.getByRole("button",{name:"Destino fixture",exact:true}).click();
}
try {
 const page=await open();
 await chooseComfort(page); await fillRoute(page);
 await wait(()=>prepare(page).isEnabled(),"Confort quote ready");
 assert.equal(await publish(page).isDisabled(),true);
 assert.equal(await page.getByRole("radio",{name:"Precio manual autorizado"}).isDisabled(),true);
 assert.equal(await page.getByRole("button",{name:"Programar y asignar",exact:true}).isDisabled(),true);
 assert.equal(await page.getByRole("button",{name:"Programar y ofrecer",exact:true}).isDisabled(),true);
 const route=(await data(page)).calls.find(c=>c.name==="route_quote"&&c.args.pricing.vehicle_category_code==="comfort");
 assert.equal(route.args.comfort_client_capable,true);
 await prepare(page).click();
 await page.getByLabel("Vía de confirmación").waitFor();
 const quote=await page.getByLabel("Texto de cotización para enviar al cliente").inputValue();
 assert.match(quote,/Vehículo: Auto Confort/);
 assert.match(quote,/Pasajeros: 3/);
 assert.equal((await data(page)).quotes[0].vehicle_category_code,"comfort");
 assert.equal((await data(page)).quotes[0].expected_price,3100);
 await page.getByLabel("Vía de confirmación").selectOption("phone");
 await page.getByLabel("Evidencia real (nota privada del operador)").fill("Cliente confirmó Auto Confort, ruta y tarifa ficticia.");
 await page.locator("#care-confirmed-facts").check();
 await page.getByRole("button",{name:"Registrar confirmación del cliente",exact:true}).click();
 await wait(()=>publish(page).isEnabled(),"accepted explicit Confort quote");
 await page.evaluate(()=>{window.careComfortFixture.enabled=false;});
 await publish(page).click();
 await page.getByText(/Auto Confort no está disponible para esta solicitud/).waitFor();
 assert.equal((await data(page)).jobs.length,0);
 assert.equal((await data(page)).calls.some(c=>c.name==="admin_publish_marketplace_care_job"),false);
 await page.evaluate(()=>{window.careComfortFixture.enabled=true;});
 await publish(page).click();
 await page.getByText("Carrera publicada correctamente",{exact:true}).waitFor();
 const result=(await data(page)).jobs[0];
 assert.equal(result.category,"comfort");
 assert.equal(result.passengers,3);
 assert.equal(result.final_price,3100);
 assert.equal(result.status,"published");
 await page.getByText(/no confirma por sí solo la asignación de conductor/).waitFor();
 await page.close();

 for(const [query,attemptProof] of [["price=wrong",false],["proof=wrong",true]]){
  const wrong=await open(query);
  await chooseComfort(wrong);await fillRoute(wrong);
  if(attemptProof){
   await wait(()=>prepare(wrong).isEnabled(),"authoritative preview ready");
   await prepare(wrong).click();
   await wrong.getByText(/ruta verificada no corresponde a Auto Confort/).waitFor();
  } else {
   await wrong.getByText(/tarifa verificada no corresponde a Auto Confort/).waitFor();
   assert.equal(await prepare(wrong).isDisabled(),true);
  }
  assert.equal((await data(wrong)).quotes.length,0);
  assert.equal((await data(wrong)).jobs.length,0);
  await wrong.close();
 }
 const off=await open("gate=off");
 await wait(async()=>(await data(off)).calls.some(c=>c.name==="list_marketplace_published_modalities_v2"),"disabled catalog consulted");
 assert.equal(await off.getByRole("option",{name:"Auto Confort",exact:true}).count(),0);
 await off.getByLabel("Vehículo",{exact:true}).selectOption("light_car");
 await off.getByLabel("Cantidad de pasajeros",{exact:true}).fill("2");
 await fillRoute(off);
 await wait(()=>prepare(off).isEnabled(),"ordinary Auto unchanged while comfort dark");
 assert.equal((await data(off)).calls.find(c=>c.name==="route_quote")?.args.comfort_client_capable,undefined);
 assert.deepEqual(external,[]);
 await off.close();
 console.log("Actual Asistencia component: Comfort exact preview and proof, accepted quote, gate loss prevents publication, real published state separated from assignment, bad category rejected, no scheduled/manual/legacy fallback, Auto unaffected; synthetic fixture only.");
}finally{await browser.close();}
