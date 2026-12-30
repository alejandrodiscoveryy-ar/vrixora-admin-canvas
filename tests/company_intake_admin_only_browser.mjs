import {createRequire} from "node:module";
import assert from "node:assert/strict";
const {chromium}=createRequire(process.env.EMPRESAS_PLAYWRIGHT_PACKAGE)("playwright");const b=await chromium.launch({headless:true});
try{for(const width of [390,1280]){const p=await b.newPage({viewport:{width,height:900}});const errors=[];p.on("pageerror",e=>errors.push(e.message));
await p.route("**/*",r=>r.request().url().startsWith("http://127.0.0.1:8919/")?r.continue():r.abort());
await p.goto("http://127.0.0.1:8919/");await p.getByRole("button",{name:"Consultar solicitudes"}).click();await p.getByRole("button",{name:/Empresa ficticia/}).click();await p.getByText("Receptor ficticio",{exact:true}).waitFor();
assert.equal(await p.getByLabel("PK1 Largo (cm)").count(),0);await p.getByLabel("PK1 Peso (kg)").fill("2.5");await p.getByLabel("PK1 Ancho (cm)").fill("20");await p.getByLabel("PK1 Alto (cm)").fill("15");await p.getByRole("button",{name:"Guardar revisión de carga"}).click();await p.getByText("Medidas revisadas y guardadas. Pendiente planificar el recorrido.",{exact:true}).waitFor();assert.equal(await p.getByRole("button",{name:"Guardar revisión de carga"}).count(),0);assert.deepEqual(errors,[]);await p.close();console.log(width+"px manual review and verified readback");}}finally{await b.close()}
