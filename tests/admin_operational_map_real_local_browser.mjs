import assert from "node:assert/strict";import {createRequire} from "node:module";
const {chromium}=createRequire(process.env.CARE_PLAYWRIGHT_PACKAGE)("playwright");
const browser=await chromium.launch({headless:true,executablePath:process.env.CARE_CHROMIUM_PATH||undefined,args:["--enable-unsafe-swiftshader","--use-angle=swiftshader"]});
try{for(const width of [390,945]){
 const page=await browser.newPage({viewport:{width,height:width===390?844:2048}});
 page.on("pageerror",e=>console.log("page error",e.message));page.on("console",m=>{if(m.type()==="error"||m.type()==="warning")console.log("console",m.text().slice(0,200));});
 const external=[];page.on("request",r=>{if(r.url().startsWith("https://api.mapbox.com")&&/styles|tiles|fonts/.test(r.url()))external.push("unexpected external map resource")});
 await page.route("https://api.mapbox.com/**",r=>r.abort());await page.route("https://events.mapbox.com/**",r=>r.abort());
 await page.goto("http://127.0.0.1:4180/?map=config-error");
 await page.getByText(/Mapa local de La Habana · posiciones/).waitFor({timeout:40000});
 await page.waitForFunction(()=>document.querySelectorAll(".mapboxgl-marker").length>=3);
 assert.ok(await page.locator("canvas.mapboxgl-canvas").count());assert.equal(external.length,0);
 assert.equal(await page.getByText(/Mapa interactivo no disponible/).count(),0);
 await page.waitForFunction(()=>{const c=document.querySelector('canvas[aria-hidden="true"]');if(!c||!c.width)return false;const d=c.getContext('2d')?.getImageData(0,0,c.width,c.height).data;if(!d)return false;let roads=0;for(let i=0;i<d.length;i+=4){if(d[i]>45&&d[i]<110&&d[i+1]>65&&d[i+2]>85)roads++;}return roads>1000;},{},{timeout:15000});await page.screenshot({path:`/tmp/radar-local-real-${width}.png`});
 console.log("PASS real Mapbox GL local style, no external maps, live fixture markers, viewport",width);await page.close();
}}finally{await browser.close()}
