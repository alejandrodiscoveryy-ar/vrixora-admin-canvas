import { createRequire } from "node:module";
import assert from "node:assert/strict";
const { chromium }=createRequire(process.env.EMPRESAS_PLAYWRIGHT_PACKAGE)("playwright");
const b=await chromium.launch({headless:true});
try {
 for(const width of [390,1280]) {
  const p=await b.newPage({viewport:{width,height:900}});const errors=[];p.on("pageerror",e=>errors.push(e.message));
  await p.route("**/*",r=>r.request().url().startsWith("http://127.0.0.1:8917/")?r.continue():r.abort());
  await p.goto("http://127.0.0.1:8917/");
  await p.getByRole("button",{name:"Continuar con Google"}).click();
  await p.getByLabel("Código de invitación").waitFor();
  assert.equal(await p.getByRole("navigation",{name:"Secciones Empresa"}).count(),0);
  await p.getByLabel("Código de invitación").fill("77777777-7777-4777-8777-777777777777");
  await p.getByRole("button",{name:"Aceptar invitación"}).click();
  await p.getByRole("heading",{name:"Pedidos registrados · 0"}).waitFor();
  assert.equal(await p.getByRole("navigation",{name:"Secciones Empresa"}).isVisible(),true);
  assert.equal(await p.getByRole("button",{name:"Administración",exact:true}).count(),0);
  await p.getByLabel("Dirección de entrega").fill("Calle de prueba");
  await p.getByLabel("Teléfono de contacto").fill("00000000");
  await p.getByLabel("Punto de referencia").fill("Esquina de prueba");
  await p.getByRole("button",{name:"Agregar paquete"}).click();
  await p.getByRole("heading",{name:"Pedidos registrados · 1"}).waitFor();
  await p.getByRole("button",{name:"Continuar a rutas"}).click();
  assert.equal(await p.getByRole("button",{name:"Solicitar cotización"}).count(),0);
  await p.getByRole("button",{name:"Proponer recorridos"}).click();
  await p.getByRole("button",{name:"Solicitar cotización"}).click();
  await p.getByRole("button",{name:"Aceptar cotización"}).click();
  await p.getByText("Cotización aceptada",{exact:false}).waitFor();
  assert.match(await p.locator("main").innerText(),/5425|5[.\s]425/);
  assert.doesNotMatch(await p.locator("main").innerText(),/15%|comisión|bruto/i);
  await p.getByLabel("Empresa",{exact:true}).selectOption("22222222-2222-4222-8222-222222222222");
  await p.getByRole("heading",{name:"Pedidos registrados · 0"}).waitFor();
  assert.equal(await p.getByText("Calle de prueba",{exact:false}).count(),0);
  assert.equal(await p.getByText("Cotización aceptada",{exact:false}).count(),0);
  await p.getByRole("button",{name:"Cerrar sesión"}).click();await p.getByRole("button",{name:"Continuar con Google"}).waitFor();
  assert.equal(await p.getByRole("navigation",{name:"Secciones Empresa"}).count(),0);
  assert.deepEqual(errors,[]);
  await p.close();
  console.log(width+" px: invitación, pedidos, cotización, aislamiento y salida verificados");
 }
}finally{await b.close()}
