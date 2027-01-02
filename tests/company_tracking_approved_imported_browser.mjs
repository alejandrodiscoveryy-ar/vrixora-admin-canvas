import assert from "node:assert/strict";
import {createRequire} from "node:module";
const {chromium}=createRequire(process.env.EMPRESAS_PLAYWRIGHT_PACKAGE)("playwright");
const browser=await chromium.launch({headless:true,...(process.env.TRACKING_CHROMIUM_PATH?{executablePath:process.env.TRACKING_CHROMIUM_PATH}:{}),args:["--no-sandbox","--enable-webgl","--use-gl=angle","--use-angle=swiftshader","--enable-unsafe-swiftshader"]});
try{
 const page=await browser.newPage({viewport:{width:390,height:844}});
 const requests=[],errors=[];page.on("pageerror",e=>errors.push(e.message));
 let roots=0,imports=0,held=0,release;const gate=new Promise(r=>{release=r});
 const headers={"access-control-allow-origin":"*","content-type":"application/json"};
 const root={version:8,name:"Approved Studio fixture",sources:{},layers:[],imports:[{id:"basemap",url:"mapbox://styles/fixture/imported"}]};
 const fragment={version:8,fragment:true,name:"Imported style fixture",sources:{secondary:{type:"raster",tiles:["https://api.mapbox.com/v4/fixture.held/{z}/{x}/{y}.png"],tileSize:256,minzoom:0,maxzoom:18,attribution:"Fixture attributed data"}},layers:[{id:"background",type:"background",paint:{"background-color":"#466c82"}},{id:"held-raster",type:"raster",source:"secondary"}]};
 await page.route("**/*",async r=>{
  const url=r.request().url();if(url.startsWith("http://127.0.0.1:8938/"))return r.continue();
  requests.push(url);
  const u=new URL(url);
  if(u.hostname==="api.mapbox.com"&&u.pathname==="/styles/v1/alejandrodiscoveryy/cmuxhqa9v00ez01rwegq7703v"){roots++;return r.fulfill({status:200,headers,body:JSON.stringify(root)})}
  if(u.hostname==="api.mapbox.com"&&u.pathname==="/styles/v1/fixture/imported"){imports++;return r.fulfill({status:200,headers,body:JSON.stringify(fragment)})}
  if(u.hostname==="api.mapbox.com"&&u.pathname.startsWith("/v4/fixture.held/")){held++;await gate;return r.abort().catch(()=>{})}
  return r.abort();
 });
 await page.goto("http://127.0.0.1:8938/?mapbox-failure=1");
 const canvas=page.locator(".company-tracking-canvas");
 const approved=canvas.locator("div.mapboxgl-map");
 await approved.waitFor({state:"attached",timeout:10000});
 try{await page.waitForFunction(()=>document.querySelector(".company-tracking-canvas .mapboxgl-map")?.getAttribute("aria-hidden")==="false",{},{timeout:12000})}catch(e){console.log({roots,imports,held,requests,errors});throw e}
 // style.load + first render may precede the asynchronous secondary tile request.
 for(let n=0;n<100&&held===0;n++)await page.waitForTimeout(50);
 assert.ok(roots>=1&&imports>=1&&held>=1,"real SDK requested root/import/held raster");
 assert.equal(await approved.getAttribute("aria-hidden"),"false");
 assert.equal(await canvas.getByText("Mapa local · © OpenStreetMap contributors",{exact:true}).count(),0,"approved first rendered frame must not be replaced by local fallback");
 await page.waitForTimeout(16500);
 assert.equal(await approved.getAttribute("aria-hidden"),"false","approved style survives watchdog with pending secondary allowed resource");
 assert.equal(await canvas.locator("svg polyline").evaluateAll(nodes=>nodes.filter(n=>n.getAttribute("points")?.trim()).length),1);
 assert.equal(await canvas.locator("svg path[aria-label='Secuencia de paradas, no trazado vial']").count(),1);
 await page.locator(".company-tracking-driver").filter({hasText:"Conductor 1"}).click();
 await page.getByRole("button",{name:"Entrega 1 de Conductor 1",exact:true}).click();
 await page.getByText("Destinatario ejecución fixture",{exact:true}).waitFor();
 await page.getByRole("button",{name:"Cerrar ficha de entrega"}).click();
 for(const url of requests)assert.ok(!/directions|geocoding|Destino|Destinatario|50000000|Conductor|23\.1[,;%]|-82\.4[,;%]/i.test(decodeURIComponent(url)),"no private or route request to provider");
 assert.deepEqual(errors,[]);
 await page.getByRole("button",{name:"Salir de seguimiento"}).click();release();
 console.log("real SDK imported Studio style stays visible after watchdog while secondary tile is held; exact local overlays retained");
}finally{await browser.close()}
