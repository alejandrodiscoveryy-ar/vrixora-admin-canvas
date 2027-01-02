import assert from "node:assert/strict";import {inflateSync} from "node:zlib";import {createRequire} from "node:module";
const {chromium}=createRequire(process.env.CARE_PLAYWRIGHT_PACKAGE)("playwright");
function inspectPng(png){const width=png.readUInt32BE(16),height=png.readUInt32BE(20),channels=png[25]===6?4:3;assert.equal(png[24],8);assert.ok([2,6].includes(png[25]));const chunks=[];for(let i=8;i<png.length;){const n=png.readUInt32BE(i);if(png.toString("ascii",i+4,i+8)==="IDAT")chunks.push(png.subarray(i+8,i+8+n));i+=12+n;}const raw=inflateSync(Buffer.concat(chunks)),stride=width*channels;let prev=Buffer.alloc(stride),current=Buffer.alloc(stride),dark=0,roads=0;for(let y=0,idx=0;y<height;y++){const f=raw[idx++];for(let x=0;x<stride;x++){const a=x>=channels?current[x-channels]:0,b=prev[x],c=x>=channels?prev[x-channels]:0,p=a+b-c,pa=Math.abs(p-a),pb=Math.abs(p-b),pc=Math.abs(p-c);current[x]=(raw[idx++]+(f===1?a:f===2?b:f===3?Math.floor((a+b)/2):f===4?(pa<=pb&&pa<=pc?a:pb<=pc?b:c):0))&255;}if(y>height*.20&&y<height*.82){for(let x=Math.floor(width*.12)*channels;x<width*.80*channels;x+=channels){const r=current[x],g=current[x+1],b=current[x+2];if(r===25&&g===39&&b===49)dark++;if(r>27&&r<105&&g>42&&g<125&&b>53&&b<145)roads++;}}[prev,current]=[current,prev];}return {dark,roads};}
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
 const shot=await page.screenshot({path:`/tmp/radar-local-real-${width}.png`});const counts=inspectPng(shot);assert.ok(counts.dark>1000&&counts.roads>1000,`visible geographic background and road pixels: ${JSON.stringify(counts)}`);

 console.log("PASS real Mapbox GL local style, no external maps, live fixture markers, viewport",width);await page.close();
}}finally{await browser.close()}
