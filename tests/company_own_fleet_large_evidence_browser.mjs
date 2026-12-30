import assert from "node:assert/strict";
import {createRequire} from "node:module";
const {chromium}=createRequire(process.env.EMPRESAS_PLAYWRIGHT_PACKAGE)("playwright");
const browser=await chromium.launch({headless:true,args:["--no-sandbox"]});
try{
 const p=await browser.newPage({viewport:{width:390,height:900}});const errors=[];
 p.on("pageerror",e=>errors.push(e.message));await p.route("**/*",r=>r.request().url().startsWith("http://127.0.0.1:8931/")||r.request().url().startsWith("data:")?r.continue():r.abort());
 await p.goto("http://127.0.0.1:8931/");await p.getByRole("combobox",{name:"Empresa",exact:true}).selectOption("00000000-0000-0000-0000-000000000301");
 await p.getByText("Importar pedidos desde hoja de cálculo",{exact:true}).click();
 const addresses=["11 entre avenida de los presidentes y calle f, vedado","animas entre aramburu y oquendo, centro habana","albear entre a y san quintin, cerro","10 entre a y b, lawton"];
 const rows=["Nombre;Teléfono;Dirección;Referencia;Pedido",...Array.from({length:40},(_,i)=>"Ficticia "+(i+1)+";"+(50000000+i)+";"+addresses[i%addresses.length]+";Portal;F"+(i+1))];
 await p.getByLabel("Pegar filas con cabecera").fill(rows.join("\n"));await p.getByRole("button",{name:"Revisar pedidos"}).click();await p.getByRole("button",{name:"Agregar 40 pedido(s) al borrador"}).click();
 await p.getByRole("button",{name:"Guardar lote propio"}).click();await p.getByText("Lote registrado. Prepara un borrador de recorrido.").waitFor();
 await p.getByLabel("Origen de recogida").fill("Calle I e/ 15 y 17, Vedado");await p.getByLabel("Salida prevista (hora de La Habana)").fill("2026-12-30T08:00");await p.getByLabel("Vehículo provisional").selectOption("00000000-0000-0000-0000-000000000501");await p.getByRole("button",{name:"Guardar borrador",exact:true}).click();
 await p.getByRole("button",{name:"Guardar jornadas de distribución"}).click();await p.getByText("Jornada registrada · 1 vehículo(s), 10 rutas · sin asignación real.").waitFor();
 await p.getByRole("button",{name:"Proponer distribución por carretera",exact:true}).click();await p.getByRole("button",{name:"Buscar ubicaciones"}).click();
 await p.getByText("Comprueba cada ubicación.",{exact:false}).waitFor();
 const points=p.getByRole("checkbox",{name:/Confirmar ubicación/});assert.equal(await points.count(),41);
 for(let i=0;i<41;i++)await points.nth(i).check();
 assert.equal(await p.getByRole("button",{name:"Calcular propuesta"}).isEnabled(),false);
 await p.getByRole("button",{name:"Confirmar puntos del recorrido manual"}).click();
 await p.getByRole("button",{name:"Registrar ubicaciones confirmadas"}).click();await p.getByText("Ubicaciones confirmadas; falta comprobar la red vial.").waitFor();
 await p.getByRole("button",{name:"Comprobar red vial en servidor"}).click();await p.getByText("Red vial comprobada por servidor. Capacidad y ejecución permanecen pendientes.").waitFor();
 const calls=await p.evaluate(()=>window.calls);assert.equal(calls.filter(x=>x==="tuktuk_fleet_review_locations_v2").length,1);assert.equal(calls.filter(x=>x==="edge_segment").length,10);assert.equal(calls.filter(x=>x==="edge_finalize").length,1);assert.equal(calls.filter(x=>x==="edge_network").length,0);assert.equal(errors.length,0,errors.join(";"));
 console.log("PASS browser 40 reviewed stops / 10 segments, sequential proof only; no dispatch");await p.close();
}finally{await browser.close()}
