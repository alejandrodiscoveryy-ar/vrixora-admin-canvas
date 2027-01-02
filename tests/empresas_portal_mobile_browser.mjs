import {createRequire} from "node:module";
import assert from "node:assert/strict";
const {chromium}=createRequire(process.env.EMPRESAS_PLAYWRIGHT_PACKAGE)("playwright");
const browser=await chromium.launch({headless:true,...(process.env.TRACKING_CHROMIUM_PATH?{executablePath:process.env.TRACKING_CHROMIUM_PATH,args:["--no-sandbox"]}:{})});
try{
 for(const viewport of [{width:360,height:800},{width:390,height:844},{width:430,height:932},{width:945,height:2048},{width:1345,height:850}]){
  for(const dark of [false,true]){
   const page=await browser.newPage({viewport});
   const errors=[];page.on("pageerror",e=>errors.push(e.message));
   await page.route("**/*",r=>r.request().url().startsWith("http://127.0.0.1:8917/")?r.continue():r.abort());
   await page.goto("http://127.0.0.1:8917/?mode=access#invitacion=77777777-7777-4777-8777-777777777777");
   if(dark)await page.evaluate(()=>document.documentElement.classList.add("dark"));
   await page.getByRole("button",{name:"Continuar con Google"}).click();
   await page.getByRole("button",{name:"Aceptar invitación"}).click();
   await page.getByRole("heading",{name:"Pedidos registrados · 0"}).waitFor();
   const preview=page.locator(".company-portal-empty-map");
   const input=page.getByLabel("Nombre de quien recibe");
   assert.equal(await preview.getAttribute("open"),null);
   assert.equal(await page.getByLabel("Mapa de planificación de prueba").isVisible(),false);
   const form=await input.boundingBox(),summary=await preview.locator("summary").boundingBox();
   assert.ok(form.y<viewport.height*.6,"first form input above fold");
   if(viewport.width<=1000)assert.ok(summary.y>form.y,"mobile form precedes empty schematic");
   assert.ok(summary.height>=44);
   const controls=await page.getByRole("navigation",{name:"Secciones Empresa"}).getByRole("button").evaluateAll(nodes=>nodes.map(e=>({height:e.clientHeight,width:e.clientWidth})));
   assert.equal(controls.length,5);
   const contrast=({background,color})=>{
    const lum=s=>{const rgb=s.match(/\d+(?:\.\d+)?/g).slice(0,3).map(Number).map(v=>{v/=255;return v<=.04045?v/12.92:((v+.055)/1.055)**2.4});return .2126*rgb[0]+.7152*rgb[1]+.0722*rgb[2]};
    const a=lum(background),b=lum(color);return (Math.max(a,b)+.05)/(Math.min(a,b)+.05);
   };
   const active=await page.getByRole("button",{name:"Agregar paquete"}).evaluate(e=>({background:getComputedStyle(e).backgroundColor,color:getComputedStyle(e).color}));
   assert.ok(contrast(active)>=4.5,"active primary action contrast");
   const disabled=await page.getByRole("button",{name:"Continuar a rutas"}).evaluate(e=>({background:getComputedStyle(e).backgroundColor,color:getComputedStyle(e).color,opacity:getComputedStyle(e).opacity}));
   // Disabled controls are exempt from WCAG contrast, but remain legible.
   assert.equal(disabled.opacity,"1");assert.ok(contrast(disabled)>=4.5,"disabled action remains legible");
   if(dark)assert.equal(await page.locator("input[type=time]").first().evaluate(e=>getComputedStyle(e).colorScheme),"dark");
   assert.ok(controls.every(c=>c.height>=42&&c.width>=44),"44px touch target border included");
   assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1),"no horizontal overflow");
   await page.getByText("Manual de procedimiento",{exact:true}).click();
   await page.getByText("Familiarización.",{exact:true}).waitFor();
   await page.getByText("Manual de procedimiento",{exact:true}).click();
   await preview.locator("summary").click();
   await page.getByText("Mapa esquemático: ubicaciones y recorrido no verificados.",{exact:true}).waitFor();
   await preview.locator("summary").click();
   await page.evaluate(()=>scrollTo(0,0));
   if(process.env.PORTAL_SCREENSHOTS)await page.screenshot({path:process.env.PORTAL_SCREENSHOTS+"/portal-"+viewport.width+(dark?"-dark":"")+".png"});
   await input.fill("Persona ficticia");
   await page.getByLabel("Teléfono de contacto").fill("50000000");
   await page.getByLabel("Dirección de entrega").fill("Calle de prueba");
   await page.getByLabel("Punto de referencia").fill("Esquina");
   await page.getByRole("button",{name:"Agregar paquete"}).click();
   await page.getByRole("heading",{name:"Pedidos registrados · 1"}).waitFor();
   assert.equal(await preview.count(),0);
   assert.equal(await page.getByLabel("Mapa de planificación de prueba").isVisible(),true);
   await page.getByRole("button",{name:"Quitar"}).click();
   await page.getByRole("heading",{name:"Pedidos registrados · 0"}).waitFor();
   assert.equal(await preview.getAttribute("open"),null);
   assert.deepEqual(errors,[]);
   await page.close();console.log(viewport.width,dark?"dark":"light","first field y",Math.round(form.y),"empty summary height",Math.round(summary.height),"touch targets",controls);
  }
 }
}finally{await browser.close()}
