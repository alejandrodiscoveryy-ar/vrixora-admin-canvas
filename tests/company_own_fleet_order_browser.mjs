import assert from "node:assert/strict";
import {createRequire} from "node:module";
const {chromium}=createRequire(process.env.EMPRESAS_PLAYWRIGHT_PACKAGE)("playwright");
const browser=await chromium.launch({headless:true,args:["--no-sandbox"]});
try{
 for(const width of [390,1280]){
  const page=await browser.newPage({viewport:{width,height:900}}),errors=[];
  page.on("pageerror",e=>errors.push(e.message));await page.route("**/*",r=>r.request().url().startsWith("http://127.0.0.1:8929/")||r.request().url().startsWith("data:")?r.continue():r.abort());
  await page.goto("http://127.0.0.1:8929/");
  await page.getByRole("combobox",{name:"Empresa",exact:true}).selectOption("00000000-0000-0000-0000-000000000301");
  await page.getByText("Importar pedidos desde hoja de cálculo",{exact:true}).click();
  const csv=["Nombre;Teléfono;Dirección;Referencia;Pedido;Bultos;Producto;Cantidad;Unidad","Ficticia A;50000000;Esquina A;Portal;F1;2;Huevos;2;cartón","Ficticia A;50000000;Esquina A;Portal;F1;2;Aceite;1;pomo","Ficticia B;50000001;Esquina B;Portal;F2;;Arroz;2.5;kg","Ficticia C;50000002;Esquina C;Portal;F3;;Café;0;paquete"].join("\n");
  if(width===1280&&process.env.EMPRESAS_ORDER_XLSX)await page.getByLabel("Archivo Excel XLSX, CSV o TSV").setInputFiles(process.env.EMPRESAS_ORDER_XLSX);
  else{await page.getByLabel("Pegar filas con cabecera").fill(csv);await page.getByRole("button",{name:"Revisar pedidos"}).click();}
  await page.getByText("2 pedidos válidos · "+(width===1280&&process.env.EMPRESAS_ORDER_XLSX?"2":"1")+" filas por corregir · 2 seleccionados.").waitFor();
  assert.equal(await page.getByText("Pedido F1",{exact:true}).count(),1);
  await page.getByRole("button",{name:"Agregar 2 pedido(s) al borrador"}).click();
  await page.getByText("2 entrega(s) para registrar.",{exact:true}).waitFor();
  await page.getByLabel("Destinatario",{exact:true}).fill("Ficticia manual");await page.getByLabel("Teléfono",{exact:true}).fill("50000008");await page.getByLabel("Dirección",{exact:true}).fill("Esquina manual");await page.getByLabel("Referencia",{exact:true}).fill("Portal");
  await page.getByLabel("Referencia de pedido").fill("F4");await page.getByLabel("Bultos físicos").fill("3");
  await page.getByLabel("Producto",{exact:true}).fill("Producto manual");await page.getByLabel("Cantidad",{exact:true}).fill("3");await page.getByLabel("Unidad",{exact:true}).fill("unidad");await page.getByRole("button",{name:"Agregar producto",exact:true}).click();
  await page.getByRole("button",{name:"Agregar pedido",exact:true}).click();
  await page.getByText("3 entrega(s) para registrar.",{exact:true}).waitFor();
  await page.getByRole("button",{name:"Guardar lote propio"}).click();
  await page.getByText("Lote registrado. Prepara un borrador de recorrido.").waitFor();
  await page.getByText("Pedido F1 · 2 producto(s) · 2 bulto(s)",{exact:true}).waitFor();
  await page.getByText("Pedido F4 · 1 producto(s) · 3 bulto(s)",{exact:true}).waitFor();
  const calls=await page.evaluate(()=>window.calls);
  assert.equal(calls.filter(s=>s==="tuktuk_fleet_submit_order_batch_v2").length,1);
  assert.equal(calls.filter(s=>s==="tuktuk_fleet_submit_batch_v1").length,0);
  assert.equal(errors.length,0,errors.join(";"));
  await page.close();console.log("PASS whole-order product import + atomic readback "+width);
 }
}finally{await browser.close()}
