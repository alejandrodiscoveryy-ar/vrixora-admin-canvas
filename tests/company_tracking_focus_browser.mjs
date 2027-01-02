import assert from "node:assert/strict";
import {createRequire} from "node:module";
const {chromium}=createRequire(process.env.EMPRESAS_PLAYWRIGHT_PACKAGE)("playwright");
const browser=await chromium.launch({headless:true,...(process.env.TRACKING_CHROMIUM_PATH?{executablePath:process.env.TRACKING_CHROMIUM_PATH,args:["--no-sandbox"]}:{})});
try{
 const page=await browser.newPage({viewport:{width:390,height:844}});
 await page.clock.install({time:new Date("2026-12-31T15:00:00Z")});
 await page.goto(process.env.TRACKING_FIXTURE_URL||"http://127.0.0.1:8938");
 await page.locator(".company-tracking-sidebar").getByRole("button",{name:/^Conductor 1/}).waitFor();
 await page.getByText("Vehículo: Vehículo propio fixture",{exact:true}).waitFor();
 await page.getByText("Paradas confirmadas · trazado vial aún no guardado · línea discontinua = secuencia",{exact:true}).waitFor();
 assert.equal(await page.locator("svg polyline").evaluateAll(nodes=>nodes.filter(n=>n.getAttribute("points")?.trim()).length),1,"own road geometry must not be invented");
 assert.equal(await page.locator("svg path[aria-label='Secuencia de paradas, no trazado vial']").count(),1,"configured stop order is visible without inventing roads");
 const counts=()=>page.evaluate(()=>({lists:window.trackingFixture.lists,positions:[...window.trackingFixture.positions]}));
 assert.equal((await counts()).lists,1);assert.equal((await counts()).positions.length,0);
 await page.locator(".company-tracking-sidebar").getByRole("button",{name:/^Conductor 1/}).click();
 await page.waitForFunction(()=>window.trackingFixture.positions.length===1);
 await page.getByRole("button",{name:"Entrega 1 de Conductor 1",exact:true}).click();await page.clock.runFor(150);
 const directPopup=page.getByRole("region",{name:"Entrega 1"});await directPopup.getByText("Destinatario ejecución fixture",{exact:true}).waitFor();assert.match(await directPopup.innerText(),/Dirección registrada fixture[\s\S]*Teléfono sin registrar/);await directPopup.getByRole("button",{name:"Cerrar ficha de entrega"}).click();
 await page.clock.runFor(8000);
 await page.waitForFunction(()=>window.trackingFixture.positions.length===2);
 assert.equal((await counts()).lists,1);assert.ok((await counts()).positions.every(id=>id.endsWith("001")));
 await page.getByRole("button",{name:"Ver todos"}).click();
 const before=(await counts()).positions.length;
 await page.clock.runFor(24000);assert.equal((await counts()).positions.length,before);assert.equal((await counts()).lists,2);
 await page.locator(".company-tracking-sidebar").getByRole("button",{name:/^Conductor 2/}).click();
 await page.waitForFunction(()=>window.trackingFixture.positions.at(-1).endsWith("002"));
 await page.evaluate(()=>{Object.defineProperty(document,"visibilityState",{configurable:true,get:()=>"hidden"});document.dispatchEvent(new Event("visibilitychange"))});
 const hidden=await counts();await page.clock.runFor(40000);assert.deepEqual(await counts(),hidden);
 await page.evaluate(()=>{Object.defineProperty(document,"visibilityState",{configurable:true,get:()=>"visible"});document.dispatchEvent(new Event("visibilitychange"))});
 await page.locator(".company-tracking-sidebar").getByRole("button",{name:/^Conductor 2/}).waitFor();
 await page.getByRole("button",{name:"Salir de seguimiento"}).click();
 const end=await counts();await page.clock.runFor(40000);
 assert.deepEqual(await counts(),end);
 await page.getByRole("button",{name:"Abrir historial"}).click();
 await page.getByText("15 asignadas · 11 realizadas · 4 no realizadas",{exact:true}).waitFor();
 const ref=page.getByRole("region",{name:"Referencia privada del recorrido"});await ref.waitFor();
 assert.equal(await ref.locator("svg[aria-label*='Secuencia referencial'] g").count(),16);
 await ref.getByRole("button",{name:"Entrega 1",exact:true}).hover();await page.clock.runFor(150);
 let popup=ref.getByRole("region",{name:"Entrega 1"});await popup.getByText("Destinatario fixture 1",{exact:true}).waitFor();assert.match(await popup.innerText(),/Dirección sintética fixture 1[\s\S]*\+5350000000/);
 await popup.getByRole("button",{name:"Cerrar ficha de entrega"}).click();
 await ref.getByRole("button",{name:"Ruta 4"}).click();
 assert.equal(await ref.locator("svg[aria-label*='Secuencia referencial'] g").count(),4);
 await ref.getByRole("button",{name:"Entrega 15",exact:true}).click();await page.clock.runFor(150);popup=ref.getByRole("region",{name:"Entrega 15"});await popup.getByText("Destinatario fixture 15",{exact:true}).waitFor();assert.match(await popup.innerText(),/No realizada/);await popup.getByRole("button",{name:"Cerrar ficha de entrega"}).click();
 await ref.getByRole("button",{name:"Jornada"}).click();
 const sidebar=page.getByRole("complementary",{name:"Conductores y servicios del día"});
 assert.equal(await sidebar.locator(".company-tracking-driver").count(),2);
 await page.setViewportSize({width:1345,height:630});
 const desktop=await page.locator(".company-tracking-layout").evaluate(e=>{const m=e.querySelector(".company-tracking-map-pane").getBoundingClientRect(),s=e.querySelector(".company-tracking-sidebar").getBoundingClientRect();return {width:e.clientWidth,mRight:m.right,sLeft:s.left,mTop:m.top,sTop:s.top,sWidth:s.width}});
 assert.ok(Math.abs(desktop.mTop-desktop.sTop)<2&&desktop.sLeft>=desktop.mRight&&desktop.sWidth>=245,"desktop uses the space to the right of the map");
 assert.ok(await ref.evaluate(e=>e.scrollWidth<=e.clientWidth+1),"desktop historical reference fits");
 const aspect=await ref.locator(".company-tracking-canvas").evaluate(e=>e.clientWidth/e.clientHeight);assert.ok(Math.abs(aspect-640/420)<.02,"map canvas and SVG preserve a common projection aspect");
 await sidebar.getByRole("button",{name:/Otro conductor histórico/}).click();
 await page.getByRole("heading",{name:"Recorrido sin puntos guardados"}).waitFor();
 assert.equal(await ref.count(),0,"no owner reference attached to unrelated journal");
 assert.equal(await sidebar.locator(".company-tracking-driver").count(),2,"all daily services remain selectable");
 await sidebar.getByRole("button",{name:/^Conductor histórico/}).click();
 await ref.waitFor();assert.equal(await ref.locator("svg[aria-label*='Secuencia referencial'] g").count(),16);
 await ref.getByText(/Mapa local ·/).waitFor();
 if(process.env.TRACKING_SCREENSHOTS)await page.screenshot({path:process.env.TRACKING_SCREENSHOTS+"/historical-desktop.png"});
 await page.evaluate(()=>document.documentElement.classList.add("dark"));
 if(process.env.TRACKING_SCREENSHOTS)await page.screenshot({path:process.env.TRACKING_SCREENSHOTS+"/historical-desktop-dark.png"});
 await page.setViewportSize({width:390,height:844});
 assert.ok(await ref.evaluate(e=>e.scrollWidth<=e.clientWidth+1),"mobile historical reference fits");
 const mobile=await page.locator(".company-tracking-layout").evaluate(e=>{const m=e.querySelector(".company-tracking-map-pane").getBoundingClientRect(),s=e.querySelector(".company-tracking-sidebar").getBoundingClientRect();return {mBottom:m.bottom,sTop:s.top}});
 assert.ok(mobile.sTop>=mobile.mBottom,"mobile stacks the list below the map");
 assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1),"no mobile horizontal overflow");
 if(process.env.TRACKING_SCREENSHOTS)await page.screenshot({path:process.env.TRACKING_SCREENSHOTS+"/historical-phone.png",fullPage:true});
 for(const viewport of [{width:390,height:844},{width:945,height:2048}]){
  await page.setViewportSize(viewport);
  const bounds=await ref.locator(".company-tracking-canvas").evaluate(e=>{
   const rect=e.getBoundingClientRect(),shell=e.closest(".company-tracking-shell").getBoundingClientRect();
   const side=e.closest(".company-tracking-layout").querySelector(".company-tracking-sidebar").getBoundingClientRect();
   return {width:rect.width,height:rect.height,shell:shell.width,mapBottom:rect.bottom,listTop:side.top};
  });
  assert.ok(bounds.width>=bounds.shell-12,"portrait map uses nearly all available width");
  assert.ok(Math.abs(bounds.width/bounds.height-640/420)<.03,"portrait projection stays aligned");
  assert.ok(bounds.listTop>=bounds.mapBottom,"portrait list appears below map even at 945 CSS pixels");
  assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1),"portrait no horizontal overflow");
  assert.ok(await ref.getByRole("button",{name:"Ruta 4"}).evaluate(e=>e.getBoundingClientRect().height>=44),"route control has a touch target");
  assert.ok(await ref.getByRole("button",{name:"Acercar mapa"}).evaluate(e=>e.getBoundingClientRect().height>=44),"zoom control has a touch target");
  if(process.env.TRACKING_SCREENSHOTS)await page.screenshot({path:process.env.TRACKING_SCREENSHOTS+"/portrait-"+viewport.width+".png",fullPage:true});


 }
 await page.setViewportSize({width:390,height:844});
 const historical=await counts();await page.clock.runFor(40000);assert.deepEqual(await counts(),historical,"historical map does not poll");
 await page.getByRole("button",{name:"Abrir hoy vacío"}).click();
 await page.getByRole("region",{name:"Mapa base de La Habana, sin recorridos dibujados"}).waitFor();
 await page.getByText("Sin servicios para esta fecha.",{exact:true}).waitFor();
 assert.equal(await page.getByText("Sin servicios para esta fecha.",{exact:true}).count(),1);
 assert.equal(await page.getByRole("complementary",{name:"Conductores y servicios del día"}).count(),0,"empty snapshot has no selection sidebar");
 assert.equal(await page.getByText(/Selecciona una jornada|Sin actividad para esta fecha|Sin recorridos registrados/).count(),0);
 for(const viewport of [{width:360,height:800},{width:390,height:844},{width:430,height:932},{width:945,height:2048},{width:1345,height:850}]){
  await page.setViewportSize(viewport);
  const emptyRegion=page.getByRole("region",{name:"Mapa base de La Habana, sin recorridos dibujados"});
  assert.equal(await emptyRegion.isVisible(),true);
  const geometry=await emptyRegion.evaluate(e=>({width:e.clientWidth,height:e.clientHeight,parent:e.closest(".company-tracking-shell").clientWidth}));
  assert.ok(geometry.width>=geometry.parent*.97&&Math.abs(geometry.width/geometry.height-640/420)<.025,"empty map uses full available width without distortion");
  assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1));
 }
 assert.equal(await page.locator(".company-tracking-driver").count(),0);
 assert.equal(await page.locator(".company-tracking-canvas svg[role=img]").count(),0,"empty map must not invent markers or routes");
 await page.getByRole("button",{name:"Acercar mapa"}).click();
 console.log("PASS mixed fleet, eight-second single route, thirty-second global, stop after unmount, historical results and route reference");
}finally{await browser.close()}

// Real-clock responsive expansion: do not entangle layout ResizeObserver with the
// controlled clock used by the GPS cadence tests above.
const expandedBrowser=await chromium.launch({headless:true,...(process.env.TRACKING_CHROMIUM_PATH?{executablePath:process.env.TRACKING_CHROMIUM_PATH,args:["--no-sandbox"]}:{})});
try{
 const page=await expandedBrowser.newPage({viewport:{width:390,height:844}});
 await page.goto(process.env.TRACKING_FIXTURE_URL||"http://127.0.0.1:8938");
 await page.getByRole("button",{name:"Abrir historial"}).click();
 const ref=page.getByRole("region",{name:"Referencia privada del recorrido"});
 await ref.waitFor();
 for(const viewport of [{width:390,height:844},{width:945,height:2048}]){
  await page.setViewportSize(viewport);
  await ref.getByRole("button",{name:"Ampliar mapa",exact:true}).click();
  const expanded=ref.locator(".company-tracking-canvas[data-expanded=true]");
  await page.waitForFunction(()=>{
   const el=document.querySelector(".company-tracking-canvas[data-expanded=true]"),canvas=el?.querySelector("canvas"),svg=el?.querySelector("svg[viewBox]");
   return !!el&&!!canvas&&!!svg&&canvas.width===el.clientWidth&&canvas.height===el.clientHeight&&svg.getAttribute("viewBox")===`0 0 ${canvas.width} ${canvas.height}`;
  });
  await expanded.getByText(/Mapa local ·/).waitFor();
  const filled=await expanded.evaluate(el=>{
   const c=el.querySelector("canvas"),s=el.querySelector("svg[viewBox]"),ctx=c.getContext("2d"),r=el.getBoundingClientRect(),cr=c.getBoundingClientRect();
   const circles=[...s.querySelectorAll("g>circle")].map(n=>({x:+n.getAttribute("cx"),y:+n.getAttribute("cy"),r:+n.getAttribute("r")}));
   return {w:r.width,h:r.height,cw:cr.width,ch:cr.height,viewBox:s.getAttribute("viewBox"),sourceWidth:c.width,sourceHeight:c.height,
    opaque:[ctx.getImageData(1,1,1,1).data[3],ctx.getImageData(c.width-2,c.height-2,1,1).data[3]],
    count:circles.length,fit:circles.every(p=>p.x>=p.r&&p.y>=p.r&&p.x+p.r<=c.width&&p.y+p.r<=c.height)};
  });
  assert.ok(filled.w>=viewport.width*.90&&filled.h>=viewport.height*.90&&filled.cw>=filled.w*.98&&filled.ch>=filled.h*.98,"expanded map fills the available portrait viewport");
  assert.ok(Math.abs(filled.cw/filled.ch-filled.sourceWidth/filled.sourceHeight)<.02,"expanded canvas uses same proportions: no visual stretch or letterbox");
  assert.deepEqual(filled.opaque,[255,255],"local basemap draws both extremes, not a narrow centered strip");
  assert.equal(filled.count,16,"warehouse and all fifteen stops remain in expanded overview");
  assert.ok(filled.fit,"all markers fit the expanded projection");
  if(process.env.TRACKING_SCREENSHOTS)await page.screenshot({path:process.env.TRACKING_SCREENSHOTS+"/expanded-portrait-"+viewport.width+".png"});
  await page.keyboard.press("Escape");await expanded.waitFor({state:"hidden"});
  assert.equal(await ref.locator(".company-tracking-canvas[data-expanded=true]").count(),0);
 }
 console.log("PASS expanded portrait true projection and all 15 delivery stops");
}finally{await expandedBrowser.close()}
