import {createRequire} from "node:module";
import assert from "node:assert/strict";
const {chromium}=createRequire(process.env.EMPRESAS_PLAYWRIGHT_PACKAGE)("playwright");const b=await chromium.launch({headless:true,...(process.env.EMPRESAS_CHROMIUM_PATH?{executablePath:process.env.EMPRESAS_CHROMIUM_PATH}:{})});
try{for(const width of [390,1280]){const p=await b.newPage({viewport:{width,height:900}});const errors=[];p.on("pageerror",e=>errors.push(e.message));await p.route("**/*",r=>r.request().url().startsWith("http://127.0.0.1:8923/")?r.continue():r.abort());await p.goto("http://127.0.0.1:8923/");await p.getByLabel("Dirección de recogida").fill("Calle I e/ 15 y 17, Vedado");await p.getByLabel("Paquetes máximos por recorrido (orientativo)").fill("2");await p.getByRole("button",{name:"Organizar por cercanía"}).click();await p.getByText("Propuesta automática por cercanía. Revisa las agrupaciones y la capacidad antes de guardar.").waitFor();await p.getByText("4 ubicados · 4 por tramo aproximado · 0 pendientes.").waitFor();assert.equal(await p.getByLabel("Vehículo recorrido 1").count(),1);assert.equal(await p.getByLabel("Vehículo recorrido 2").count(),1);await p.getByRole("button",{name:"Calcular recorrido vial estimado"}).click();await p.getByText("Recorridos viales estimados con la red abierta disponible; no son tráfico en tiempo real ni una aprobación de capacidad.").waitFor();assert.equal(await p.getByRole("img",{name:"Trazado estimado de la red vial"}).count(),2);assert.deepEqual(errors,[]);await p.close();console.log(width+"px local automatic grouping");}}finally{await b.close()}

// Cold mobile browser for the field exercise: seven municipalities, 15 fictional
// recipients, fresh browser context and no calls beyond the bundled local assets.
const mobile=await chromium.launch({headless:true,...(process.env.EMPRESAS_CHROMIUM_PATH?{executablePath:process.env.EMPRESAS_CHROMIUM_PATH}:{})});
try{
 const url="http://127.0.0.1:8923/";
 const setup=async(scenario)=>{
  const p=await mobile.newPage({viewport:{width:390,height:844},isMobile:true,hasTouch:true,deviceScaleFactor:2});
  const errors=[];p.on("pageerror",e=>errors.push(e.message));
  await p.route("**/*",r=>r.request().url().startsWith(url)?r.continue():r.abort());
  await p.goto(url+"?scenario="+scenario);
  await p.getByLabel("Dirección de recogida").fill("Calle I e/ 15 y 17, Vedado");
  await p.getByLabel("Paquetes máximos por recorrido (orientativo)").fill("15");
  await p.getByLabel("Vehículo recorrido 1").selectOption("furgoneta");
  return {p,errors};
 };
 const readDraft=async p=>p.locator('article').filter({has:p.locator('select[aria-label^="Vehículo recorrido"]')}).evaluateAll(articles=>articles.map(a=>({type:a.querySelector('select').value,orders:[...a.querySelectorAll('button[aria-label^="Subir F"]')].map(b=>b.getAttribute("aria-label"))})));
 for(const vehicles of [1,2,3]){
  const {p,errors}=await setup("fleet");
  await p.getByLabel("Vehículos a planificar").fill(String(vehicles));
  if(vehicles>1){
   await p.getByRole("button",{name:"Agregar recorrido"}).click();
   await p.getByLabel("Vehículo recorrido 2").selectOption("moto");
  }
  // First progress includes cold index+graph loading and the first road solve.
  await p.evaluate(()=>{
   window.fleetTiming={start:0,progress:0,end:0};
   const observer=new MutationObserver(()=>{
    const statuses=[...document.querySelectorAll('[role="status"]')].map(n=>n.textContent||"");
    if(!window.fleetTiming.progress&&statuses.some(t=>t.startsWith("Calculando tramos")))window.fleetTiming.progress=performance.now();
    if(!window.fleetTiming.end&&statuses.some(t=>t.startsWith("Propuesta de ")))window.fleetTiming.end=performance.now();
   });observer.observe(document.body,{childList:true,subtree:true,characterData:true});
   document.addEventListener("click",e=>{if(e.target.closest("button")?.textContent==="Distribuir por red vial")window.fleetTiming.start=performance.now();},true);
  });
  await p.getByRole("button",{name:"Distribuir por red vial"}).click();
  await p.getByText(new RegExp("Propuesta de "+vehicles+" recorrido\\(s\\);")).waitFor({timeout:65000});
  const draft=await readDraft(p);
  assert.equal(draft.length,vehicles);
  assert.equal(draft[0].type,"furgoneta");
  if(vehicles>1)assert.equal(draft[1].type,"moto");
  if(vehicles>2)assert.equal(draft[2].type,"triciclo");
  assert.deepEqual(draft.flatMap(x=>x.orders).sort(),Array.from({length:15},(_,i)=>"Subir F"+(i+1)).sort());
  const legs=p.getByLabel(/Tiempos estimados por tramo del recorrido/);
  assert.equal(await legs.count(),vehicles);
  const counts=await legs.evaluateAll(ls=>ls.map(l=>l.querySelectorAll("li").length));
  assert.deepEqual(counts,draft.map(r=>r.orders.length));
  const texts=await legs.locator("li").allTextContents();
  assert.equal(texts.length,15);assert.equal(new Set(texts.map(t=>t.split(":")[0])).size,15);
  for(const text of texts)assert.match(text,/: \d+\.\d{2} km · \d+ min$/);
  assert.equal(await p.getByRole("img",{name:"Trazado estimado de la red vial"}).count(),vehicles);
  const timing=await p.evaluate(()=>window.fleetTiming);
  assert.ok(timing.start>0&&timing.progress>timing.start&&timing.end>timing.progress);
  console.log("390px cold 15 stops / "+vehicles+" vehicles: load + first leg "+Math.round(timing.progress-timing.start)+" ms; remaining solve "+Math.round(timing.end-timing.progress)+" ms; "+await p.locator('[role="status"]').first().innerText());
  assert.deepEqual(errors,[]);await p.close();
 }
 for(const scenario of ["unknown","timeout"]){
  const {p,errors}=await setup(scenario==="unknown"?"unknown":"fleet");
  await p.getByRole("button",{name:"Bajar F1",exact:true}).click();
  const before=await readDraft(p);
  await p.getByRole("button",{name:"Distribuir por red vial"}).click();
  if(scenario==="timeout"){
   await p.getByText(/Calculando tramos/).waitFor({timeout:20000});
   await p.evaluate(()=>{const real=Date.now.bind(Date);Date.now=()=>real()+60000;});
  }
  await p.getByText(scenario==="unknown"?"Falta ubicar la recogida o alguna entrega. El borrador no cambió.":"No se pudo completar una propuesta vial dentro del límite seguro. El borrador no cambió.").waitFor({timeout:65000});
  assert.deepEqual(await readDraft(p),before);
  assert.equal(await p.getByLabel("Estimaciones viales").count(),0);
  assert.deepEqual(errors,[]);console.log("390px "+scenario+": draft unchanged");await p.close();
 }
 // Exact owner-example UI: collapsed by default, no real intake adapter or storage.
 {
  const p=await mobile.newPage({viewport:{width:390,height:844},isMobile:true,hasTouch:true,deviceScaleFactor:2});
  const errors=[],calls=[];
  p.on("pageerror",e=>errors.push(e.message));
  await p.route("**/*",r=>{calls.push([r.request().method(),r.request().url()]);return r.request().url().startsWith(url)?r.continue():r.abort()});
  await p.goto(url+"?scenario=example");
  assert.equal(await p.getByRole("button",{name:"Distribuir por red vial"}).count(),0);
  await p.getByRole("button",{name:/Distribución inteligente/}).click();
  await p.getByText(/Esta modalidad de planificación no requiere contratar conductores/).waitFor();
  assert.equal(await p.getByRole("button",{name:"Guardar borrador de recorrido"}).count(),0);
  assert.equal(await p.getByLabel("Salida (hora de La Habana)").count(),0);
  assert.equal(await p.getByLabel("Dirección de recogida").getAttribute("readonly"),"");
  assert.equal(await p.getByLabel("Dirección de recogida").inputValue(),"Calle I e/ 15 y 17, Vedado");
  assert.equal(await p.getByLabel("Paquetes máximos por recorrido (orientativo)").inputValue(),"15");
  await p.getByLabel("Vehículos a planificar").fill("2");
  await p.getByRole("button",{name:"Distribuir por red vial"}).click();
  await p.getByText(/Propuesta de 2 recorrido\(s\);/).waitFor({timeout:65000});
  assert.equal(await p.getByLabel(/Tiempos estimados por tramo del recorrido/).locator("li").count(),15);
  assert.equal(await p.getByRole("img",{name:"Trazado estimado de la red vial"}).count(),2);
  await p.getByRole("button",{name:"Reiniciar ejemplo"}).click();
  assert.equal(await p.getByLabel("Estimaciones viales").count(),0);
  assert.equal((await readDraft(p))[0].orders.length,15);
  await p.getByRole("button",{name:/Distribución inteligente/}).click();
  assert.equal(await p.getByLabel("Planificación de recorridos").count(),0);
  assert.ok(calls.every(([method,path])=>method==="GET"&&path.startsWith(url)));
  assert.ok(calls.some(([,path])=>path.includes("havana-road-v1.part0.bin")));
  assert.deepEqual(errors,[]);
  console.log("390px owner example: 15 stops, local assets only, no save, reset verified");
  await p.close();
 }
}finally{await mobile.close()}
