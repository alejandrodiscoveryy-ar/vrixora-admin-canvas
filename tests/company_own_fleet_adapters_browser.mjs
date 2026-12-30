import assert from "node:assert/strict";
import {createRequire} from "node:module";
const require=createRequire(process.env.EMPRESAS_PLAYWRIGHT_PACKAGE);
const {chromium}=require("playwright");
const browser=await chromium.launch({headless:true,args:["--no-sandbox"]});
try{
 for (const width of [390,1280]){
  const page=await browser.newPage({viewport:{width,height:900}});const errors=[];
  page.on("pageerror",e=>errors.push(e.message));await page.route("**/*",r=>r.request().url().startsWith("http://127.0.0.1:8929/")||r.request().url().startsWith("data:")?r.continue():r.abort());
  await page.goto("http://127.0.0.1:8929/");
  await page.getByRole("combobox",{name:"Empresa",exact:true}).selectOption("00000000-0000-0000-0000-000000000301");
  for(const [name,phone] of [["Ficticia uno","50000000"],["Ficticia dos","50000001"]]){
   await page.getByLabel("Destinatario",{exact:true}).fill(name);await page.getByLabel("Teléfono",{exact:true}).fill(phone);await page.getByLabel("Dirección",{exact:true}).fill("Calle ficticia");await page.getByLabel("Referencia",{exact:true}).fill("Portal");await page.getByRole("button",{name:"Agregar pedido",exact:true}).click()
  }
  await page.getByRole("button",{name:"Guardar lote propio"}).click();
  await page.getByText("Lote registrado. Prepara un borrador de recorrido.").waitFor();
  await page.getByLabel("Origen de recogida").fill("Almacén ficticio");await page.getByRole("button",{name:"Agregar recorrido"}).click();
  await page.getByLabel("Mover parada 2",{exact:true}).selectOption("1");
  await page.getByRole("button",{name:"Guardar borrador",exact:true}).click();
  await page.getByText("Borrador guardado. Capacidad y recorrido aún sin verificar.").waitFor();
  assert.equal(await page.getByText("Recorrido · revisión 1",{exact:true}).count(),1);
  await page.getByRole("combobox",{name:"Empresa",exact:true}).selectOption("00000000-0000-0000-0000-000000000302");assert.equal(await page.getByText("Ficticia uno",{exact:false}).count(),0);
  await page.getByRole("button",{name:"Cerrar sesión"}).click();await page.getByRole("button",{name:"Entrar con Google"}).waitFor();
  assert.equal(await page.getByText("Ficticia B",{exact:true}).count(),0);
  assert.equal(errors.length,0,errors.join(";"));
  await page.goto("http://127.0.0.1:8929/?role=driver");await page.getByText("Las entregas asignadas",{exact:false}).waitFor();assert.equal(await page.getByRole("button",{name:"Guardar lote propio"}).count(),0);
  assert.equal((await page.evaluate(()=>window.calls)).filter(s=>s.includes("list_batches")).length,0);
  await page.goto("http://127.0.0.1:8929/?admin=1");await page.getByRole("button",{name:"Gestionar flota propia"}).click();
  await page.getByLabel("Nombre de la empresa").fill("Ficticia propia");await page.getByRole("button",{name:"Preparar organización"}).click();await page.getByText("Organización preparada; acceso deshabilitado.").waitFor();
  await page.getByLabel("Correo de cuenta Google existente").fill("fixture@example.test");await page.getByRole("button",{name:"Preparar identidad"}).click();await page.getByText("Identidad existente preparada, sin acceso activo.").waitFor();
  await page.getByLabel("Código de vehículo").fill("A1");await page.getByRole("button",{name:"Preparar vehículo"}).click();await page.getByText("Vehículo preparado; no está activo ni asignado.").waitFor();
  assert.equal(await page.getByRole("button",{name:"Habilitar acceso"}).count(),0);assert.equal(errors.length,0,errors.join(";"));await page.close();console.log("PASS own fleet portal/admin candidate "+width)
 }
}finally{await browser.close()}
