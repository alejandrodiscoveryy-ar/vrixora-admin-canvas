import assert from "node:assert/strict";
import {createRequire} from "node:module";
const {chromium}=createRequire(process.env.CARE_PLAYWRIGHT_PACKAGE)("playwright");
const browser=await chromium.launch({headless:true,executablePath:process.env.CARE_CHROMIUM_PATH||undefined});
try {
 for (const width of [390,945]) {
  const page=await browser.newPage({viewport:{width,height:width===390?844:2048}});
  await page.goto("http://127.0.0.1:4180/?map=error");
  await page.waitForFunction(()=>window.__mapFixture?.sources["tuktuk-live-routes"]?.features.length===4,{},{timeout:40000});
  assert.equal(await page.evaluate(()=>window.__mapFixture.localAttempts),1);
  assert.equal(await page.evaluate(()=>window.__mapFixture.pins.length),7);
  assert.equal(await page.getByText(/Mapa local de La Habana · posiciones/).count(),1);
  assert.doesNotMatch(await page.locator("body").innerText(),/FIXTURE_SECRET|access_token|api\.mapbox\.com/);
  const button=page.getByRole("button",{name:"Volver al mapa habitual"});const b=await button.boundingBox();assert.ok(b.x>=0&&b.x+b.width<=width);
  await page.evaluate(()=>{window.__mapFixture.mode="partial-delayed"});await button.click();await page.getByRole("button",{name:"Recuperando mapa habitual…"}).waitFor();assert.equal(await page.getByText(/Mapa local de La Habana · posiciones/).count(),1);assert.equal(await page.evaluate(()=>window.__mapFixture.pins.length),7);await page.waitForFunction(()=>window.__mapFixture.attempts===2&&window.__mapFixture.styleChanges===1&&window.__mapFixture.sources["tuktuk-live-routes"]?.features.length===4);await page.getByText(/Mapa local de La Habana · posiciones/).waitFor({state:"hidden",timeout:12000});await page.close();
 }
 const page=await browser.newPage({viewport:{width:390,height:844}});
 const stable=await browser.newPage({viewport:{width:390,height:844}});await stable.goto("http://127.0.0.1:4180/?map=ok");await stable.waitForFunction(()=>window.__mapFixture?.pins.length===7);await stable.getByRole("button",{name:"Mostrar filtros del mapa"}).click();const stableDrivers=stable.getByRole("button",{name:"Conductores",exact:true});assert.equal(await stableDrivers.getAttribute("aria-pressed"),"true");await stable.evaluate(async()=>{window.__mapFixture.mode="config-error";await window.__mapQueryClient.invalidateQueries({queryKey:["marketplace-operational-map-config","fixture"]});});await stableDrivers.click();await stable.waitForFunction(()=>window.__mapFixture.pins.length===4);await stableDrivers.click();await stable.waitForFunction(()=>window.__mapFixture.pins.length===7);await stable.clock.install();await stable.clock.fastForward(25000);assert.equal(await stable.evaluate(()=>window.__mapFixture.attempts),1);assert.equal(await stable.getByText(/Mapa local de La Habana/).count(),0);await stable.close();
 for(const mode of ["partial","partial-tile","partial-delayed"]){
  const p=await browser.newPage({viewport:{width:390,height:844}});await p.goto(`http://127.0.0.1:4180/?map=${mode}`);
  await p.waitForFunction(()=>window.__mapFixture?.pins.length===7,{},{timeout:10000});
  if(mode==="partial-delayed")assert.equal(await p.getByText("Conectando mapa…").count(),1,"markers appear before first render");
  await p.getByText("Conectando mapa…").waitFor({state:"hidden",timeout:10000});
  await p.waitForFunction(()=>window.__mapFixture.sources["tuktuk-live-routes"]?.features.length===4);
  await p.clock.install();await p.clock.fastForward(25_000);assert.equal(await p.evaluate(()=>window.__mapFixture.localAttempts),0,"visible primary never replaced for pending tiles");assert.equal(await p.evaluate(()=>window.__mapFixture.pins.length),7);await p.close();
 }
 for(const mode of ["slow","progress"]){await page.goto(`http://127.0.0.1:4180/?map=${mode}`);await page.waitForFunction(()=>window.__mapFixture.sources["tuktuk-live-routes"]?.features.length===4,{},{timeout:25000});await page.getByText("Conectando mapa…").waitFor({state:"hidden",timeout:12000});assert.equal(await page.evaluate(()=>window.__mapFixture.localAttempts),0);}
 await page.goto("http://127.0.0.1:4180/?map=error");await page.waitForFunction(()=>window.__mapFixture.sources["tuktuk-live-routes"]?.features.length===4,{},{timeout:40000});
 await page.context().setOffline(true);await page.getByRole("button",{name:"Sin conexión"}).waitFor();assert.ok(await page.getByRole("button",{name:"Sin conexión"}).isDisabled());assert.equal(await page.evaluate(()=>window.__mapFixture.styleChanges),0);
 await page.evaluate(()=>window.__mapFixture.mode="ok");await page.context().setOffline(false);await page.waitForFunction(()=>window.__mapFixture.styleChanges===1&&window.__mapFixture.sources["tuktuk-live-routes"]?.features.length===4);await page.getByText(/Mapa local de La Habana · posiciones/).waitFor({state:"hidden",timeout:12000});

 const failed=await browser.newPage({viewport:{width:390,height:844}});
 await failed.goto("http://127.0.0.1:4180/?map=error");await failed.waitForFunction(()=>window.__mapFixture.sources["tuktuk-live-routes"]?.features.length===4,{},{timeout:40000});
 await failed.clock.install();await failed.getByRole("button",{name:"Volver al mapa habitual"}).click();await failed.getByRole("button",{name:"Recuperando mapa habitual…"}).waitFor();assert.equal(await failed.getByText(/Mapa local de La Habana · posiciones/).count(),1);assert.equal(await failed.evaluate(()=>window.__mapFixture.pins.length),7);
 await failed.clock.fastForward(31_000);await failed.getByRole("button",{name:"Volver al mapa habitual"}).waitFor();assert.equal(await failed.getByText(/Mapa local de La Habana · posiciones/).count(),1);assert.equal(await failed.evaluate(()=>window.__mapFixture.attempts),2);assert.equal(await failed.evaluate(()=>window.__mapFixture.styleChanges),2);await failed.close();
 await page.goto("http://127.0.0.1:4180/?map=sync-error");
 await page.getByRole("img",{name:"Vista estática general del mapa operativo de TukTuk"}).waitFor({timeout:40000});
 assert.equal(await page.getByText(/Vista estática general de respaldo/).count(),1);assert.doesNotMatch(await page.locator("body").innerText(),/FIXTURE_SECRET|access_token/);
 await page.goto("http://127.0.0.1:4180/?map=sync-error&no-static");await page.getByText(/No se pudo cargar el mapa/).waitFor({timeout:40000});assert.equal(await page.getByRole("button",{name:"Reintentar mapa"}).count(),1);
 await page.evaluate(()=>{window.__mapFixture.mode="ok";window.dispatchEvent(new Event("online"))});await page.waitForFunction(()=>window.__mapFixture.sources["tuktuk-live-routes"]?.features.length===4);
 await page.goto("http://127.0.0.1:4180/?map=config-error");await page.waitForFunction(()=>window.__mapFixture?.sources["tuktuk-live-routes"]?.features.length===4,{},{timeout:40000});assert.equal(await page.getByText(/Mapa local de La Habana · posiciones/).count(),1);
 console.log("PASS remote failure -> interactive local map, live layers, mobile widths, return remote, terminal fallback, reconnect, configuration failure");
}finally{await browser.close()}
