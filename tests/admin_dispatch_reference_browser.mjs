import assert from "node:assert/strict";
import {createRequire} from "node:module";
const {chromium}=createRequire(process.env.DISPATCH_PLAYWRIGHT_PACKAGE)("playwright");
const browser=await chromium.launch({headless:true});
const origin="http://127.0.0.1:4181";
const context=await browser.newContext({viewport:{width:412,height:915}});
const external=[];
await context.route("**/*",route=>{
 if(route.request().url().startsWith(origin+"/"))return route.continue();
 external.push(route.request().url());return route.abort();
});
await context.addInitScript(()=>{window.__copied=[];Object.defineProperty(navigator,"clipboard",{value:{writeText:async text=>window.__copied.push(text)},configurable:true});});
const page=await context.newPage();
const errors=[];page.on("pageerror",e=>errors.push(e.message));
const ref=/TUK-[2-9A-HJ-NP-Z]{5}/;
try{
 await page.goto(origin+"/");
 const job=page.getByRole("region",{name:"Carrera seleccionada"}),offer=page.getByRole("region",{name:"Oferta abierta"});
 await job.getByTestId("dispatch-reference").waitFor();
 await offer.getByTestId("dispatch-reference").waitFor();
 const jobCode=(await job.getByTestId("dispatch-reference").innerText()).match(ref)[0];
 const offerCode=(await offer.getByTestId("dispatch-reference").innerText()).match(ref)[0];
 assert.notEqual(jobCode,offerCode);
 const trigger=page.getByRole("button",{name:"Buscar referencia de servicio",exact:true});
 await trigger.waitFor();
 for (const width of [320,360,412,768,1280]) {
   await page.setViewportSize({width,height:915});
   assert.equal(await page.getByLabel("Buscar por referencia de servicio",{exact:true}).count(),0);
   const buttonBox=await trigger.boundingBox();
   assert.ok(buttonBox.width<140 && buttonBox.width<width*.46,"compact reference button");
   for (const label of ["Buscar clientes","Buscar pagos"]) {
     const field=page.getByLabel(label,{exact:true});
     const bounds=await field.boundingBox();
     assert.ok(bounds.width<=210 && bounds.width<Math.min(width*.65,240) && bounds.height>=44,"compact labeled search");
     await field.fill("Ana");
     assert.equal(await field.inputValue(),"Ana");
     await field.fill("");
   }
   await trigger.click();
   const panel=page.getByRole("region",{name:"Buscar referencia de servicio"});
   await panel.waitFor();
   const panelBox=await panel.boundingBox();
   assert.ok(panelBox.x>=0 && panelBox.x+panelBox.width<=width+1,"no viewport overflow");
   await page.keyboard.press("Escape");
   await panel.waitFor({state:"hidden"});
 }
 await page.setViewportSize({width:412,height:915});
 await trigger.click();
 await page.getByLabel("Buscar por referencia de servicio",{exact:true}).fill("YO "+jobCode);
 await page.getByRole("button",{name:"Buscar",exact:true}).click();
 await page.getByRole("button",{name:"Ver carrera",exact:true}).click();
 assert.equal(await page.getByTestId("opened-record").innerText(),"50000000-0000-0000-0000-000000000002");
 await trigger.click();
 await page.getByLabel("Buscar por referencia de servicio",{exact:true}).fill(offerCode);
 await page.getByRole("button",{name:"Buscar",exact:true}).click();
 await page.getByRole("button",{name:"Ver en Atención al cliente",exact:true}).click();
 assert.equal(await page.getByTestId("opened-record").innerText(),"70000000-0000-0000-0000-000000000002");
 await job.getByRole("button",{name:"Copiar para WhatsApp"}).click();
 const message=page.getByLabel("Vista previa del mensaje");
 await message.waitFor();
 const jobMessage=await message.inputValue();
 assert.match(jobMessage,new RegExp("YO "+jobCode));assert.match(jobMessage,/Entra en TukTuk Conductor/);assert.doesNotMatch(jobMessage,/50000000|customer_id/);
 await page.getByRole("checkbox").check();
 await page.getByRole("button",{name:"Copiar mensaje"}).click();
 await page.waitForFunction(()=>window.__copied.length===1);
 assert.equal(await page.evaluate(()=>window.__copied[0]),jobMessage);
 await offer.getByRole("button",{name:"Copiar para WhatsApp"}).click();
 await message.waitFor();
 const offerMessage=await message.inputValue();
 assert.match(offerMessage,new RegExp("YO "+offerCode));assert.match(offerMessage,/Playa/);assert.match(offerMessage,/Centro Habana/);assert.match(offerMessage,/4/);assert.doesNotMatch(offerMessage,/70000000|customer_id|privad[oa] .*dirección/i);
 await page.getByRole("checkbox").check();
 await page.evaluate(()=>fetch("/__fixture/expire",{method:"POST"}));
 await page.getByRole("button",{name:"Copiar mensaje"}).click();
 await page.getByRole("alert").waitFor();
 assert.equal(await page.evaluate(()=>window.__copied.length),1);
 assert.equal(await message.count(),0);
 await page.goto(origin+"/?actor=operator");
 await page.getByRole("heading",{name:/Administración/}).waitFor();
 // Readiness from the actual SQL rejects the operator; no references or search.
 await page.waitForTimeout(500);
 assert.equal(await page.getByTestId("dispatch-reference").count(),0);
 assert.equal(await page.getByRole("region",{name:"Buscar referencia de servicio"}).count(),0);
 assert.equal(await page.getByRole("button",{name:"Buscar referencia de servicio",exact:true}).count(),0);
 assert.deepEqual(errors,[]);assert.deepEqual(external,[]);
 console.log("Actual UI copy/search + disposable SQL references + stale offer + role isolation passed");
}finally{await browser.close();}
