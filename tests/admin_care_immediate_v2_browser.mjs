import assert from "node:assert/strict";
import {createRequire} from "node:module";
const {chromium}=createRequire(process.env.CARE_PLAYWRIGHT_PACKAGE)("playwright");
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
const prepare=()=>page.getByRole("button",{name:"Preparar cotización",exact:true});
const count=()=>page.getByLabel("Cantidad de pasajeros",{exact:true});
const status=()=>page.evaluate(async()=>fetch("/__fixture/status").then(r=>r.json()));
const serviceCodePattern=/TUK-[2-9A-HJ-NP-Z]{5}/;
async function displayedServiceReference(){
 await page.getByTestId("dispatch-reference").first().waitFor();
 const label=await page.getByTestId("dispatch-reference").first().innerText();
 const found=label.match(serviceCodePattern);
 assert.ok(found,"public service code missing");return found[0];
}
const gate=enabled=>page.evaluate(async enabled=>fetch("/__fixture/"+(enabled?"enable-v2":"disable-v2"),{method:"POST"}).then(r=>r.json()),enabled);
async function fillRoute(passengers){
 if(passengers!==undefined){await count().waitFor(); await count().fill(String(passengers));}
 await page.getByLabel("Teléfono del cliente").fill("50000000");
 await page.getByText("Cliente identificado",{exact:true}).waitFor();
 await page.getByLabel("Origen de recogida").fill("Origen fixture");
 await page.getByRole("button",{name:"Origen fixture",exact:true}).click();
 await page.locator("#care-destination").fill("Destino fixture");
 await page.getByRole("button",{name:"Destino fixture",exact:true}).click();
 await eventually(async()=> (await page.getByText(/1[,\s.]975 CUP/).count())>0 || (await page.getByText("1975 CUP",{exact:true}).count())>0,"calculated fare");
}
async function attest(channel,evidence){
 await eventually(()=>prepare().isEnabled(),"prepare enabled");
 await prepare().click();
 await page.getByLabel("Vía de confirmación").waitFor();
 await page.getByLabel("Vía de confirmación").selectOption(channel);
 await page.getByLabel("Evidencia real (nota privada del operador)").fill(evidence);
 const confirm=page.getByRole("button",{name:"Registrar confirmación del cliente",exact:true});
 assert.equal(await confirm.isDisabled(),true);
 await page.locator("#care-confirmed-facts").check();
 await confirm.click();
 await eventually(()=>publish().isEnabled(),"publish enabled after actual attestation");
}
try {
 await page.goto(origin+"/");
 await page.getByText("Atención al cliente",{exact:true}).waitFor();
 await page.getByRole("radio",{name:"Precio manual autorizado"}).waitFor();
 await fillRoute(3);
 await page.getByRole("radio",{name:"Precio manual autorizado"}).check();
 await page.getByLabel("Precio total (CUP sin centavos)").fill("2500");
 await page.getByLabel("Motivo del precio manual (privado)").fill("Acuerdo comunicado fixture");
 assert.equal(await publish().isDisabled(),true);
 await attest("phone","Cliente confirma tres personas y 2500 por teléfono.");
 const firstServiceRef=await displayedServiceReference();
 let db=await status();
 assert.equal(db.jobs.length,0);assert.equal(db.quotes.length,1);
 const old=db.quotes[0];assert.equal(old.passenger_count,3);assert.equal(old.confirmation_channel,"phone");
 assert.equal(old.sent_at,null);assert.equal(old.acceptance_excerpt,null);
 assert.notEqual(firstServiceRef,old.id.slice(0,8).toUpperCase());
 await page.getByText("Referencia privada de cotización "+old.id.slice(0,8).toUpperCase(),{exact:true}).waitFor();
 await count().fill("4");
 assert.equal(await publish().isDisabled(),true);
 await page.getByText(/Se sustituirá la referencia anterior/).waitFor();
 await attest("whatsapp","Cliente corrigió a cuatro y confirmó el mismo importe de 2500.");
 db=await status();
 assert.equal(db.jobs.length,0);assert.equal(db.quotes.length,2);
 const corrected=db.quotes.find(q=>q.status==="accepted");
 assert.equal(db.quotes.find(q=>q.id===old.id).status,"superseded");
 assert.equal(corrected.passenger_count,4);assert.equal(Number(corrected.expected_price),2500);
 assert.equal(corrected.acceptance_facts.passenger_count,4);
 assert.equal(corrected.sent_at,null);assert.equal(corrected.acceptance_excerpt,null);
 assert.notEqual(corrected.id,old.id);
 assert.equal(await displayedServiceReference(),firstServiceRef,"correction preserves the same driver-facing reference");
 await page.reload();
 await page.getByText(/Solicitudes en espera \(1\)/).click();
 await page.getByRole("button",{name:/Cliente fixture.*4 pasajeros.*Aceptada/}).click();
 await eventually(()=>publish().isEnabled(),"recovered accepted quote");
 assert.equal(await count().inputValue(),"4");
 assert.equal(await displayedServiceReference(),firstServiceRef);
 const clientQuote=await page.getByLabel("Texto de cotización para enviar al cliente").inputValue();
 assert.match(clientQuote,/Pasajeros: 4/);
 assert.ok(clientQuote.includes(corrected.id.slice(0,8).toUpperCase()));
 assert.ok(!clientQuote.includes(firstServiceRef),"driver-facing reference must not replace customer private acceptance reference");
 assert.ok(!clientQuote.includes("Cliente corrigió"),"operator evidence stays private");
 await gate(false);
 await Promise.all([page.waitForResponse(r=>r.url().includes("/__fixture/rpc") && r.request().postData()?.includes("admin_marketplace_care_attested_confirmation_ready")),publish().click()]);
 await eventually(()=>publish().isEnabled(),"failed readiness returned without publish");
 assert.equal((await status()).jobs.length,0,"started v2 must not fall back to one passenger");
 await gate(true);
 await publish().click();
 await page.getByText("Carrera publicada correctamente",{exact:true}).waitFor();
 db=await status();
 assert.equal(db.jobs.length,1);assert.equal(db.requests.length,1);
 assert.equal(db.requests[0].passenger_count,4);
 assert.equal(Number(db.jobs[0].final_price),2500);
 assert.equal(Number(db.jobs[0].recommended_price),1975);
 assert.equal(Number(db.offers[0].commission_rate),.15);
 await eventually(async()=> (await page.getByTestId("dispatch-reference").count())>=2,"quote and published job share reference");
 assert.ok((await page.getByTestId("dispatch-reference").allTextContents()).every(label=>label.includes(firstServiceRef)));
 console.log("UI manual correction 3→4 same fare → atomic supersession → reopen → exact passenger count persisted");
 await page.setViewportSize({width:1440,height:900});
 await page.getByRole("button",{name:"Nueva solicitud",exact:true}).click();
 await fillRoute(3);
 assert.equal(await page.getByRole("radio",{name:"Precio calculado por la plataforma"}).isChecked(),true);
 await attest("in_person","Cliente confirma tres pasajeros y 1975 en persona.");
 const secondServiceRef=await displayedServiceReference();assert.notEqual(secondServiceRef,firstServiceRef);
 await publish().click();
 await page.getByText("Carrera publicada correctamente",{exact:true}).waitFor();
 db=await status();
 assert.equal(db.jobs.length,2);
 assert.ok(db.requests.some(r=>r.passenger_count===3));
 assert.ok(db.jobs.some(j=>Number(j.final_price)===1975));
 assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth+2),true);
 await page.goto(origin+"/?role=support");
 await page.getByText("Atención al cliente",{exact:true}).waitFor();
 assert.equal(await publish().isDisabled(),true);
 assert.equal(await page.getByRole("radio",{name:"Precio manual autorizado"}).count(),0);
 // Support retains pre-existing legacy automatic capability, no v2 UI.
 await fillRoute();
 assert.equal(await count().count(),0);
 await eventually(()=>publish().isEnabled(),"legacy support automatic publish");
 assert.equal(await page.getByText(/No está disponible la verificación de solicitudes inmediatas/).count(),0,"enabled legacy support must not receive outage warning");
 await publish().click();
 await page.getByText("Carrera publicada correctamente",{exact:true}).waitFor();
 // Explicitly dormant policy for an owner also keeps fresh legacy operation.
 await gate(false);
 await page.goto(origin+"/");
 await page.getByText("Atención al cliente",{exact:true}).waitFor();
 await fillRoute();
 assert.equal(await count().count(),0);
 await eventually(()=>publish().isEnabled(),"legacy owner automatic publish with policy dormant");
 assert.equal(await page.getByText(/No está disponible la verificación de solicitudes inmediatas/).count(),0,"explicit dormant policy must not show false outage warning");
 await publish().click();
 await page.getByText("Carrera publicada correctamente",{exact:true}).waitFor();
 db=await status();
 assert.equal(db.jobs.length,4);
 assert.equal(db.requests.filter(r=>r.passenger_count===1).length,2);
 assert.deepEqual(external,[]);
 console.log("UI official fare + actual evidence; policy off retains fresh legacy, no v2 downgrade, support legacy allowed; no external requests");
 console.log("Real v2 correction 3→4 preserves public TUK reference, private quote ID and evidence isolated; published job matches; independent request differs");
} finally {await browser.close();}
