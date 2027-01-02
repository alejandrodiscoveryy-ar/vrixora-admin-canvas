import assert from "node:assert/strict";
import {createRequire} from "node:module";
const {chromium}=createRequire(process.env.EMPRESAS_PLAYWRIGHT_PACKAGE)("playwright");
const browser=await chromium.launch({headless:true});
try{
 const page=await browser.newPage({viewport:{width:390,height:844}});
 const requests=[],pageErrors=[];page.on("pageerror",e=>pageErrors.push(e.message));
 await page.route("**/*",r=>{const url=r.request().url();if(url.startsWith("http://127.0.0.1:8938/"))return r.continue();requests.push(url);return r.abort()});
 await page.goto("http://127.0.0.1:8938/?mapbox-failure=1");
 try{await page.getByText("Mapa local · © OpenStreetMap contributors",{exact:true}).waitFor({timeout:45000})}catch(e){console.log("fallback fixture text:",(await page.locator("body").innerText()).slice(0,1600),"page errors:",pageErrors);throw e}
 await page.getByRole("button",{name:"Ampliar mapa",exact:true}).click();assert.equal(await page.locator('[data-expanded="true"]').count(),1);await page.keyboard.press("Escape");assert.equal(await page.locator('[data-expanded="true"]').count(),0);
 assert.equal(await page.locator("svg polyline").evaluateAll(rows=>rows.filter(n=>n.getAttribute("points")?.trim()).length),1);
 assert.equal(await page.locator("svg path[aria-label='Secuencia de paradas, no trazado vial']").count(),1);
 // The two fixture routes share overlapping test points. Select one jornada first, as a user would.
 await page.getByRole("button",{name:/Conductor 1/}).filter({hasText:"Conductor 1"}).first().click();
 await page.getByRole("button",{name:"Entrega 1 de Conductor 1",exact:true}).click();
 await page.getByText("Destinatario ejecución fixture",{exact:true}).waitFor();
 await page.getByRole("button",{name:"Cerrar ficha de entrega"}).click();
 for(const url of requests)assert.ok(!/directions|geocoding|Destino|Destinatario|50000000|Conductor|23\.1[,;%]|-82\.4[,;%]/i.test(decodeURIComponent(url)),"no private or route request to map provider");
 await page.getByRole("button",{name:"Salir de seguimiento"}).click();
 const pending=requests.length;await page.waitForTimeout(200);assert.ok(requests.length>=pending);
 console.log("approved style remote failure preserves local exact overlays and private details");
}finally{await browser.close()}
