import assert from "node:assert/strict";
import {createRequire} from "node:module";
const require=createRequire(process.env.EMPRESAS_PLAYWRIGHT_PACKAGE);
const {chromium}=require("playwright");
const browser=await chromium.launch({headless:true,args:["--no-sandbox"]});
try {
 for(const width of [390,1280]){
  const page=await browser.newPage({viewport:{width,height:900}});
  const errors=[],forbidden=[];page.on("pageerror",e=>errors.push(e.message));
  await page.route("**/*",r=>{if(r.request().url().startsWith("http://127.0.0.1:8930/"))return r.continue();forbidden.push(r.request().url());return r.abort()});
  await page.goto("http://127.0.0.1:8930/");
  await page.getByRole("button",{name:"Proponer distribución por carretera"}).click();
  await page.getByRole("button",{name:"Buscar ubicaciones"}).click();
  await page.getByText("Comprueba cada ubicación.",{exact:false}).waitFor();
  const checks=page.getByRole("checkbox",{name:/Confirmar ubicación/});assert.equal(await checks.count(),5);
  assert.equal(await page.getByRole("button",{name:"Calcular propuesta"}).isEnabled(),false);
  await page.getByRole("checkbox",{name:/Vehículo ficticio 1/}).check();await page.getByRole("checkbox",{name:/Vehículo ficticio 2/}).check();
  for(let i=0;i<5;i++)await checks.nth(i).check();
  await page.getByLabel("Máximo de paradas por vehículo").fill("2");
  await page.getByRole("button",{name:"Calcular propuesta"}).click();
  await page.getByText("Propuesta orientativa, aún sin asignación",{exact:false}).waitFor({timeout:50000});
  assert.equal(await page.getByRole("img",{name:"Esquema de recorrido por carretera"}).count(),2);
  assert.equal(await page.getByText("desde parada anterior",{exact:false}).count(),4);
  assert.equal(await page.getByText("Carga o capacidad incompleta",{exact:false}).count(),1);
  assert.equal(await page.locator("output").innerText(),"[]");
  assert.equal(await page.getByRole("button",{name:"Copiar propuesta al borrador"}).isEnabled(),false);
  await page.getByRole("checkbox",{name:/Entiendo que es una propuesta/}).check();
  await page.getByRole("button",{name:"Copiar propuesta al borrador"}).click();
  const draft=JSON.parse(await page.locator("output").innerText());assert.equal(draft.length,2);assert.deepEqual(draft.flatMap(x=>x.parcel_keys).sort(),["P1","P2","P3","P4"]);
  // Editing the origin discards the previously confirmed coordinate proposals.
  await page.getByLabel("Origen de prueba").fill("Ubicación ficticia no encontrada");assert.equal(await checks.count(),0);
  await page.getByRole("button",{name:"Buscar ubicaciones"}).click();
  await page.getByText("Comprueba cada ubicación.",{exact:false}).waitFor();
  assert.equal(await page.getByRole("checkbox",{name:"Confirmar ubicación Origen"}).isEnabled(),false);
  assert.equal(await page.getByRole("button",{name:"Calcular propuesta"}).isEnabled(),false);
  assert.equal(forbidden.length,0,forbidden.join(";"));assert.equal(errors.length,0,errors.join(";"));
  console.log("PASS own fleet road review, metrics, apply and fail closed "+width);await page.close()
 }
 const owner=await browser.newPage({viewport:{width:390,height:844}});
 const blocked=[],errors=[];owner.on("pageerror",e=>errors.push(e.message));await owner.route("**/*",r=>{if(r.request().url().startsWith("http://127.0.0.1:8930/")&&r.request().method()==="GET")return r.continue();blocked.push(r.request().url());return r.abort()});
 await owner.goto("http://127.0.0.1:8930/?owner=1");
 await owner.getByRole("button",{name:/Distribución inteligente/}).click();
 await owner.getByRole("button",{name:/Propuesta con capacidad y horarios/}).click();
 const preview=owner.getByRole("region",{name:"Proponer distribución por carretera"});
 await preview.getByRole("button",{name:"Buscar ubicaciones"}).click();
 await preview.getByRole("button",{name:"Confirmar puntos ficticios localizados"}).click();
 for(const i of [1,2,3])await preview.getByRole("checkbox",{name:new RegExp("Vehículo ficticio "+i)}).check();
 await preview.getByLabel("Máximo de paradas por vehículo").fill("6");
 await preview.getByRole("button",{name:"Calcular propuesta"}).click();
 await preview.getByText(/Propuesta orientativa, aún sin asignación/).waitFor({timeout:65000});
 assert.equal(await preview.getByRole("img",{name:"Esquema de recorrido por carretera"}).count(),3);
 assert.equal(await preview.getByText("desde parada anterior",{exact:false}).count(),15);
 await preview.getByRole("checkbox",{name:/Entiendo que es una propuesta/}).check();
 await preview.getByRole("button",{name:"Copiar propuesta al ejercicio"}).click();
 await owner.getByText("3 recorridos · 15 entregas ficticias · sin guardar").waitFor();
 await owner.getByRole("button",{name:"Reiniciar ejemplo"}).click();
 assert.equal(await owner.getByText("Propuesta copiada solo al ejercicio").count(),0);
 assert.equal(blocked.length,0,blocked.join(";"));assert.equal(errors.length,0,errors.join(";"));console.log("PASS owner 15 fictional stops and 3 selected vehicles, reset no operation");await owner.close();
}finally{await browser.close()}
