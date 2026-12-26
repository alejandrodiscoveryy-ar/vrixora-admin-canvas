import assert from "node:assert/strict";
import {createRequire} from "node:module";
const req=createRequire(process.env.CARE_PLAYWRIGHT_PACKAGE);
const {chromium}=req("playwright");
const browser=await chromium.launch({headless:true});
const origin="http://127.0.0.1:4179";
async function eventually(fn,label){
 for(let i=0;i<100;i++){if(await fn())return;await new Promise(r=>setTimeout(r,100));}
 throw new Error("Timeout: "+label);
}
const context=await browser.newContext({viewport:{width:412,height:915}});
const external=[];
await context.route("**/*",route=>{
 if(route.request().url().startsWith(origin+"/"))return route.continue();
 external.push(route.request().url());return route.abort();
});
const page=await context.newPage();
page.on("dialog",dialog=>dialog.accept());
const publish=()=>page.getByRole("button",{name:"Publicar carrera real",exact:true});
async function fillRoute(){
 await page.getByLabel("Teléfono del cliente").fill("50000000");
 await page.getByText("Cliente identificado",{exact:true}).waitFor();
 await page.getByLabel("Origen de recogida").fill("Origen fixture");
 await page.getByRole("button",{name:"Origen fixture",exact:true}).click();
 await page.locator("#care-destination").fill("Destino fixture");
 await page.getByRole("button",{name:"Destino fixture",exact:true}).click();
 await eventually(async()=> (await page.getByText("1.975 CUP",{exact:true}).count())>0 ||
   (await page.getByText("1975 CUP",{exact:true}).count())>0 ||
   (await page.getByText(/1[,\s.]975 CUP/).count())>0,"calculated platform fare");
}
async function acceptQuote(price){
 const prepare=page.getByRole("button",{name:"Preparar cotización para WhatsApp"});
 await eventually(()=>prepare.isEnabled(),"prepare enabled");
 await prepare.click();
 const message=page.getByLabel("Texto de cotización para enviar al cliente");
 await message.waitFor();
 assert.match((await message.inputValue()).replace(/[,.\s]/g,""),new RegExp("Preciototal:"+price+"CUP"));
 await page.getByRole("button",{name:"He enviado la cotización"}).click();
 await page.getByLabel("Respuesta de aceptación recibida en WhatsApp").fill("ACEPTO "+price+" referencia fixture");
 await page.getByLabel(/He revisado personalmente que esta respuesta/).check();
 await page.getByRole("button",{name:"Registrar aceptación del cliente"}).click();
 await eventually(()=>publish().isEnabled(),"publish enabled after acceptance");
}
try{
 await page.goto(origin+"/");
 await page.getByText("Atención al cliente",{exact:true}).waitFor();
 await page.getByRole("radio",{name:"Precio manual autorizado"}).waitFor();
 assert.equal(await page.getByRole("radio",{name:"Precio calculado por la plataforma"}).isChecked(),true);
 await fillRoute();
 await page.getByRole("radio",{name:"Precio manual autorizado"}).check();
 assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth <= window.innerWidth+2),true,"mobile page should not overflow");
 await page.getByLabel("Precio total (CUP sin centavos)").fill("2500.5");
 await page.getByLabel("Motivo del precio manual (privado)").fill("Acuerdo especial fixture");
 assert.equal(await page.getByRole("button",{name:"Preparar cotización para WhatsApp"}).isDisabled(),true);
 await page.getByLabel("Precio total (CUP sin centavos)").fill("2500");
 assert.equal(await publish().isDisabled(),true);
 await acceptQuote(2500);
 // Changing the accepted price invalidates the selected quote before publication.
 await page.getByLabel("Precio total (CUP sin centavos)").fill("2600");
 assert.equal(await publish().isDisabled(),true);
 await page.getByLabel("Precio total (CUP sin centavos)").fill("2500");
 await acceptQuote(2500);
 await publish().click();
 await page.getByText("Carrera publicada correctamente",{exact:true}).waitFor();
 let db=await page.evaluate(async()=>fetch("/__fixture/status").then(r=>r.json()));
 assert.equal(db.jobs.length,1);assert.equal(Number(db.jobs[0].final_price),2500);
 assert.equal(Number(db.jobs[0].recommended_price),1975);
 assert.equal(Number(db.jobs[0].commission_rate_snapshot),.15);
 assert.equal(Number(db.offers[0].final_price),2500);
 assert.equal(db.quotes.filter(q=>q.status==="published" && q.price_mode==="manual").length,1);
 console.log("Manual UI → real SQL fixture: 2500 CUP, official 1975, commission snapshot preserved");

 await page.setViewportSize({width:1440,height:900});
 await page.getByRole("button",{name:"Nueva solicitud",exact:true}).click();
 assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth <= window.innerWidth+2),true,"desktop page should not overflow");
 assert.equal(await page.getByRole("radio",{name:"Precio calculado por la plataforma"}).isChecked(),true);
 await fillRoute();
 await acceptQuote(1975);
 await publish().click();
 await page.getByText("Carrera publicada correctamente",{exact:true}).waitFor();
 db=await page.evaluate(async()=>fetch("/__fixture/status").then(r=>r.json()));
 assert.equal(db.jobs.length,2);assert.ok(db.jobs.some(j=>Number(j.final_price)===1975));
 assert.equal(db.quotes.filter(q=>q.status==="published" && q.price_mode==="platform").length,1);
 console.log("Automatic UI → SQL fixture: 1975 CUP remains official");

 await Promise.all([page.waitForResponse(r=>r.url().includes("/__fixture/rpc") && r.request().postData()?.includes("admin_marketplace_care_manual_price_ready")),page.goto(origin+"/?role=support")]);
 await page.getByText("Atención al cliente",{exact:true}).waitFor();
 assert.equal(await page.getByRole("radio",{name:"Precio manual autorizado"}).count(),0);
 assert.deepEqual(external,[]);
 console.log("Support UI denied manual price; zero external browser requests");
}finally{await browser.close();}
