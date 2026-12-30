import assert from "node:assert/strict";
import {createRequire} from "node:module";
const {chromium}=createRequire(process.env.EMPRESAS_PLAYWRIGHT_PACKAGE)("playwright");
const browser=await chromium.launch({headless:true,args:["--no-sandbox"]});
try{
 for(const width of [390,1280]){
  const p=await browser.newPage({viewport:{width,height:960}});const errors=[];
  p.on("pageerror",e=>errors.push(e.message));await p.route("**/*",r=>r.request().url().startsWith("http://127.0.0.1:8929/")||r.request().url().startsWith("data:")?r.continue():r.abort());
  await p.goto("http://127.0.0.1:8929/");
  await p.getByRole("combobox",{name:"Empresa",exact:true}).selectOption("00000000-0000-0000-0000-000000000301");
  await p.getByText("Importar pedidos desde hoja de cálculo",{exact:true}).click();
  const rows=["Nombre;Teléfono;Dirección;Referencia;Pedido",...Array.from({length:15},(_,i)=>"Ficticia "+(i+1)+";"+(50000000+i)+";Esquina ficticia "+(i+1)+";Portal;F"+(i+1))];
  await p.getByLabel("Pegar filas con cabecera").fill(rows.join("\n"));await p.getByRole("button",{name:"Revisar pedidos"}).click();await p.getByRole("button",{name:"Agregar 15 pedido(s) al borrador"}).click();
  await p.getByText("15 entrega(s) para registrar.",{exact:true}).waitFor();await p.getByRole("button",{name:"Guardar lote propio"}).click();
  await p.getByText("Lote registrado. Prepara un borrador de recorrido.").waitFor();
  await p.getByLabel("Origen de recogida").fill("Origen ficticio");await p.getByLabel("Vehículo provisional").selectOption("00000000-0000-0000-0000-000000000501");
  await p.getByRole("button",{name:"Guardar borrador",exact:true}).click();
  await p.getByLabel("Jornadas por vehículo").waitFor();
  assert.equal(await p.getByLabel("Tamaños de rutas jornada 1").inputValue(),"4, 4, 4, 3");
  await p.getByLabel("Tamaños de rutas jornada 1").fill("4,4");assert.equal(await p.getByRole("button",{name:"Guardar jornadas de distribución"}).isEnabled(),false);
  await p.getByRole("button",{name:"Dividir por grupos consecutivos"}).click();
  await p.getByRole("button",{name:"Guardar jornadas de distribución"}).click();
  await p.getByText("Jornada registrada · 1 vehículo(s), 4 rutas · sin asignación real.",{exact:true}).waitFor();
  assert.equal(await p.getByText("Ruta 4 · paradas 13–15",{exact:true}).count(),1);
  const calls=await p.evaluate(()=>window.calls);assert.equal(calls.filter(s=>s==="tuktuk_fleet_prepare_journey_segments_v1").length,1);
  assert(calls.every(s=>!s.includes("assign")&&!s.includes("dispatch")&&!s.includes("wallet")));
  assert.equal(errors.length,0,errors.join(";"));await p.close();console.log("PASS journey 15/4/1, draft-only "+width);
 }
}finally{await browser.close()}
