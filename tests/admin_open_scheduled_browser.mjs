import assert from "node:assert/strict";
import {createRequire} from "node:module";
const {chromium}=createRequire(process.env.OPEN_PLAYWRIGHT_PACKAGE)("playwright");
const browser=await chromium.launch({headless:true});
const origin="http://127.0.0.1:4180";
const context=await browser.newContext({viewport:{width:412,height:915}});
const external=[];await context.route("**/*",route=>{
 if(route.request().url().startsWith(origin+"/"))return route.continue();
 external.push(route.request().url());return route.abort();
});
const page=await context.newPage();page.on("dialog",d=>d.accept());
page.on("pageerror",e=>console.error("Browser error:",e.message));
async function eventually(fn,label){for(let i=0;i<100;i++){if(await fn())return;await new Promise(r=>setTimeout(r,100));}throw Error("Timeout: "+label);}
async function db(){return page.evaluate(()=>fetch("/__fixture/status").then(r=>r.json()));}
const cubaFuture=hours=>new Date(Date.now()+(hours-4)*3600000).toISOString().slice(0,16);
async function fillOffer(hours){
 await page.getByLabel("Teléfono del cliente").fill("50000002");
 await page.getByText("Cliente identificado",{exact:true}).waitFor();
 await page.getByLabel("Origen de recogida").fill("Origen visual");
 await page.getByRole("button",{name:"Origen visual",exact:true}).click();
 await page.locator("#care-destination").fill("Destino visual");
 await page.getByRole("button",{name:"Destino visual",exact:true}).click();
 await page.getByLabel("Recogida (hora de Cuba)").fill(cubaFuture(hours));
 await page.getByLabel("Pasajeros",{exact:true}).fill("3");
 await page.getByLabel("Municipio de origen (visible en oferta)").selectOption("Centro Habana");
 await page.getByLabel("Municipio de destino (visible en oferta)").selectOption("Plaza de la Revolución");
 await page.getByLabel("Duración prevista (min, incluye espera)").fill("20");
 await page.getByRole("button",{name:"Añadir parada"}).click();
 await page.getByLabel("Parada 1",{exact:true}).fill("Parada visual");
 const verify=page.getByRole("button",{name:"Verificar ruta y calcular tarifa para la hora programada"});
 assert.equal(await verify.isDisabled(),true);
 await page.getByRole("button",{name:"Buscar ubicación"}).click();
 await page.getByRole("button",{name:"Parada visual",exact:true}).click();
 await verify.click();
 await page.getByText(/Tarifa oficial: 1[,.\s]?975 CUP/).waitFor();
}
async function publishOffer(expected){
 const save=page.getByRole("button",{name:"Preparar cotización programada"});
 await eventually(()=>save.isEnabled(),"prepare");
 await save.click();
 const quote=page.getByLabel("Cotización programada para el cliente");
 await quote.waitFor();
 const message=await quote.inputValue();
 assert.match(message,/Parada 1: Parada visual/);
 assert.match(message,/Pasajeros: 3/);
 assert.match(message.replace(/[,.\s]/g,""),new RegExp("Preciototal:"+expected+"CUP"));
 const publish=page.getByRole("button",{name:"Publicar oferta a compatibles"});
 assert.equal(await publish.isDisabled(),true);
 await page.getByLabel("Evidencia de aceptación del precio, ruta y hora").fill("ACEPTO "+expected+" e itinerario fixture");
 await page.getByLabel(/Confirmé personalmente/).check();
 await publish.click();
 await quote.waitFor({state:"hidden"});
 await eventually(async()=> (await db()).offers.some(o=>o.status==="open"&&o.price_cup===expected&&o.passengers===3&&o.stops===1),"offer committed");
}
try{
 await page.goto(origin+"/");
 await page.getByRole("button",{name:"Programar y ofrecer",exact:true}).click();
 await page.getByRole("heading",{name:/Programar y ofrecer/}).waitFor();
 assert.equal(await page.getByRole("button",{name:"Publicar carrera real",exact:true}).count(),0);
 assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth+2),true,"mobile overflow");
 const before=(await db()).jobs;
 await fillOffer(8);
 await page.getByRole("radio",{name:"Precio manual autorizado"}).check();
 await page.getByLabel("Importe (CUP sin centavos)").fill("2500");
 await page.getByLabel("Motivo privado del importe manual").fill("Acuerdo fixture visual");
 await publishOffer(2500);
 let after=await db();assert.equal(after.jobs,before,"open offer created immediate job");
 assert.ok(after.offers.some(o=>o.status==="open"&&o.price_mode==="manual"&&o.price_cup===2500&&o.official_price===1975));
 console.log("Admin open UI manual: 3 passengers, ordered waypoint, future time, accepted 2500/ref1975; no immediate job");
 await page.setViewportSize({width:1440,height:900});
 await page.getByRole("button",{name:"Preparar otro tramo"}).click();
 assert.equal(await page.getByRole("radio",{name:"Precio de plataforma"}).isChecked(),true);
 assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth+2),true,"desktop overflow");
 await fillOffer(10);
 await publishOffer(1975);
 after=await db();assert.equal(after.jobs,before);
 assert.ok(after.offers.some(o=>o.status==="open"&&o.price_mode==="platform"&&o.price_cup===1975));
 console.log("Admin open UI automatic: official 1975, no immediate job");
 await Promise.all([page.waitForResponse(r=>r.url().includes("/__fixture/rpc")&&r.request().postData()?.includes("admin_marketplace_open_scheduled_ready")),page.goto(origin+"/?role=support")]);
 await page.getByText("Atención al cliente",{exact:true}).waitFor();
 assert.equal(await page.getByRole("button",{name:"Programar y ofrecer",exact:true}).count(),0);
 assert.deepEqual(external,[]);
 console.log("Admin open UI denies support; no external requests");
}finally{await browser.close();}
