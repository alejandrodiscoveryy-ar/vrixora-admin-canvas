import assert from "node:assert/strict";
import {createRequire} from "node:module";
const require=createRequire(process.env.EMPRESAS_PLAYWRIGHT_PACKAGE),{chromium}=require("playwright");
const browser=await chromium.launch({headless:true,args:["--no-sandbox"]});
try{
 const page=await browser.newPage({viewport:{width:390,height:844}}),errors=[],blocked=[];page.on("pageerror",e=>errors.push(e.message));
 await page.route("**/*",r=>r.request().url().startsWith("http://127.0.0.1:8931/")||r.request().url().startsWith("data:")?r.continue():(blocked.push(r.request().url()),r.abort()));
 await page.goto("http://127.0.0.1:8931/");await page.getByRole("combobox",{name:"Empresa",exact:true}).selectOption("00000000-0000-0000-0000-000000000301");
 for(const [name,address] of [["Ficticia uno","Infanta entre San Lázaro y Jovellar, Centro Habana"],["Ficticia dos","Calle San Lázaro entre Infanta y Espada, Centro Habana"]]){
  await page.getByLabel("Destinatario",{exact:true}).fill(name);await page.getByLabel("Teléfono",{exact:true}).fill("50000000");await page.getByLabel("Dirección",{exact:true}).fill(address);await page.getByLabel("Referencia",{exact:true}).fill("Portal");await page.getByRole("button",{name:"Agregar pedido",exact:true}).click()
 }
 await page.getByRole("button",{name:"Guardar lote propio"}).click();await page.getByText("Lote registrado. Prepara un borrador de recorrido.").waitFor();
 await page.getByLabel("Origen de recogida").fill("Calle I e/ 15 y 17, Vedado");
 await page.getByRole("button",{name:"Proponer distribución por carretera"}).click();await page.getByRole("button",{name:"Buscar ubicaciones"}).click();await page.getByText("Comprueba cada ubicación.",{exact:false}).waitFor();
 const checks=page.getByRole("checkbox",{name:/Confirmar ubicación/});assert.equal(await checks.count(),3);for(let i=0;i<3;i++)await checks.nth(i).check();
 await page.getByRole("checkbox",{name:/A1 · triciclo/}).check();await page.getByRole("button",{name:"Calcular propuesta"}).click();await page.getByText("Propuesta orientativa, aún sin asignación",{exact:false}).waitFor({timeout:50000});
 await page.getByRole("checkbox",{name:/Entiendo que es una propuesta/}).check();await page.getByRole("button",{name:"Copiar propuesta al borrador"}).click();
 assert.equal(await page.getByRole("button",{name:"Registrar ubicaciones confirmadas"}).count(),0);
 await page.getByRole("button",{name:"Guardar borrador",exact:true}).click();await page.getByText("Borrador guardado. Capacidad y recorrido aún sin verificar.").waitFor();
 await page.getByRole("button",{name:"Registrar ubicaciones confirmadas"}).click();await page.getByText("Ubicaciones confirmadas; falta comprobar la red vial.").waitFor();assert.equal((await page.evaluate(()=>window.calls)).includes("edge_network"),false);
 await page.getByRole("button",{name:"Comprobar red vial en servidor"}).click();await page.getByText("Red comprobada, sin autorización de ejecución.").waitFor();
 assert.equal((await page.evaluate(()=>window.calls)).filter(s=>s==="edge_network").length,1);
 await page.getByRole("button",{name:"Revisar capacidad y carga"}).click();
 await page.getByRole("button",{name:"Registrar revisión de carga"}).waitFor();
 const numeric=page.locator('section').filter({has:page.getByRole("button",{name:"Cerrar revisión de carga",exact:true})}).last().locator('input[type="number"]');
 assert.equal(await numeric.count(),12);
 for(let i=0;i<await numeric.count();i++)await numeric.nth(i).fill(i<4?(i===0?"20":"100"):(i%4===0?"2":"20"));
 assert.equal(await page.getByRole("button",{name:"Registrar revisión de carga"}).isEnabled(),false);
 await page.getByRole("checkbox",{name:/He comprobado las medidas reales/}).check();
 await page.getByRole("button",{name:"Registrar revisión de carga"}).click();
 await page.getByText("Medidas y revisión de carga registradas. No autorizan salida, asignación ni ocupación.").waitFor();
 assert.equal((await page.evaluate(()=>window.calls)).filter(s=>s.includes("review_load")).length,1);
 await page.getByLabel("Origen de recogida").fill("Origen distinto");assert.equal(await page.getByRole("button",{name:"Comprobar estado de evidencia"}).isEnabled(),false);
 await page.getByRole("combobox",{name:"Empresa",exact:true}).selectOption("00000000-0000-0000-0000-000000000302");assert.equal(await page.getByText("Red comprobada, sin autorización de ejecución.").count(),0);
 assert.equal(errors.length,0,errors.join(";"));assert.equal(blocked.length,0,blocked.join(";"));console.log("PASS reviewed coordinates, explicit saved draft, service readback and company switch");
}finally{await browser.close()}
