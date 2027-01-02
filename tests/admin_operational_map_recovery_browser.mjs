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
  await page.evaluate(()=>{window.__mapFixture.mode="ok"});await button.click();await page.waitForFunction(()=>window.__mapFixture.attempts===3&&window.__mapFixture.sources["tuktuk-live-routes"]?.features.length===4);assert.equal(await page.getByText(/Mapa local de La Habana · posiciones/).count(),0);await page.close();
 }
 const page=await browser.newPage({viewport:{width:390,height:844}});
 await page.goto("http://127.0.0.1:4180/?map=sync-error");
 await page.getByRole("img",{name:"Vista estática general del mapa operativo de TukTuk"}).waitFor({timeout:40000});
 assert.equal(await page.getByText(/Vista estática general de respaldo/).count(),1);assert.doesNotMatch(await page.locator("body").innerText(),/FIXTURE_SECRET|access_token/);
 await page.goto("http://127.0.0.1:4180/?map=sync-error&no-static");await page.getByText(/No se pudo cargar el mapa/).waitFor({timeout:40000});assert.equal(await page.getByRole("button",{name:"Reintentar mapa"}).count(),1);
 await page.evaluate(()=>{window.__mapFixture.mode="ok";window.dispatchEvent(new Event("online"))});await page.waitForFunction(()=>window.__mapFixture.sources["tuktuk-live-routes"]?.features.length===4);
 await page.goto("http://127.0.0.1:4180/?map=config-error");await page.waitForFunction(()=>window.__mapFixture?.sources["tuktuk-live-routes"]?.features.length===4,{},{timeout:40000});assert.equal(await page.getByText(/Mapa local de La Habana · posiciones/).count(),1);
 console.log("PASS remote failure -> interactive local map, live layers, mobile widths, return remote, terminal fallback, reconnect, configuration failure");
}finally{await browser.close()}
