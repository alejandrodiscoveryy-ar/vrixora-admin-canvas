import {createRequire} from "node:module";
import assert from "node:assert/strict";
const {chromium}=createRequire(process.env.EMPRESAS_PLAYWRIGHT_PACKAGE)("playwright");
const b=await chromium.launch({headless:true});
try{
 for(const width of [390,1280]){
 const p=await b.newPage({viewport:{width,height:900}}),errors=[];p.on("pageerror",e=>errors.push(e.message));
 await p.route("**/*",r=>r.request().url().startsWith("http://127.0.0.1:8918/")?r.continue():r.abort());
 await p.goto("http://127.0.0.1:8918/");
 await p.getByRole("button",{name:"Consultar solicitudes"}).click();
 await p.getByRole("button",{name:/Empresa de prueba · 5 entregas/}).click();
 await p.getByRole("button",{name:"Aprobar recorrido 1"}).click();
 await p.getByRole("button",{name:"Aprobar recorrido 2"}).click();
 await p.getByRole("heading",{name:/Elegir conductores/}).waitFor();
 await p.getByRole("button",{name:"Buscar verificados"}).first().click();
 await p.getByRole("button",{name:"Buscar verificados"}).last().click();
 await p.getByRole("button",{name:"Conductor Uno · tricycle"}).first().click();
 assert.equal(await p.getByRole("button",{name:"Conductor Uno · tricycle"}).last().isDisabled(),true);
 await p.getByRole("button",{name:"Conductor Dos · tricycle"}).last().click();
 await p.getByRole("button",{name:"Proponer revisión a Empresa"}).click();
 await p.getByRole("heading",{name:/Esperando aceptación de Empresa/}).waitFor();
 assert.equal(await p.getByRole("button",{name:"Confirmar selección privada"}).count(),0);
 await p.getByRole("button",{name:"Fixture: aceptación de empresa"}).click();
 await p.getByRole("button",{name:"Actualizar bandeja"}).click();
 await p.getByRole("button",{name:"Confirmar selección privada"}).click();
 await p.getByText("No se ha enviado al conductor ni creado una carrera.").waitFor();
 assert.equal(await p.getByRole("button",{name:/publicar|radar|enviar carrera/i}).count(),0);assert.deepEqual(errors,[]);
 assert.ok(await p.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth+1));
 await p.close();
 console.log(width+"px: revisión de dos recorridos, elección única, revisión aceptada y selección explícita sin despacho.");
 }
}finally{await b.close()}
