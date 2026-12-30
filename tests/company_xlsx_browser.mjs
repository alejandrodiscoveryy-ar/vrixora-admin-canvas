import assert from "node:assert/strict";
import {createRequire} from "node:module";
import {readFileSync,existsSync} from "node:fs";
import {join} from "node:path";
const require=createRequire(process.env.EMPRESAS_PLAYWRIGHT_PACKAGE),{chromium}=require("playwright");
const folder=process.env.EMPRESAS_XLSX_FILES,browser=await chromium.launch({headless:true,args:["--no-sandbox"]});
try{for(const width of [390,1280]){
 const p=await browser.newPage({viewport:{width,height:850}}),errors=[],outside=[];
 p.on("pageerror",e=>errors.push(e.message));await p.route("**/*",r=>r.request().url().startsWith("http://127.0.0.1:8932/")?r.continue():(outside.push(r.request().url()),r.abort()));
 await p.goto("http://127.0.0.1:8932/");await p.getByText("Importar pedidos desde hoja de cálculo",{exact:true}).click();const file=p.getByLabel("Archivo Excel XLSX, CSV o TSV"),review=p.getByLabel("Revisión de filas");
 await file.setInputFiles(join(folder,"multi.xlsx"));await p.getByText("Selecciona explícitamente la hoja que contiene los pedidos.").waitFor();
 assert.equal(await review.count(),0);await p.getByText("1 hoja(s) ocultas no se importan.").waitFor();
 const sheet=p.getByRole("combobox",{name:"Hoja de Excel"});assert.equal(await sheet.locator("option").count(),3);
 await sheet.selectOption({label:"Otros"});await p.getByText("Falta identificar una cabecera con nombre, teléfono, dirección y referencia.").waitFor();
 await sheet.selectOption({label:"Pedidos"});await p.getByText("Hoja revisada: Pedidos").waitFor();await review.getByText("4 filas",{exact:true}).waitFor();await review.getByText("2 por corregir",{exact:true}).waitFor();await review.getByText("1 posibles duplicados",{exact:true}).waitFor();await review.getByText("1 seleccionadas",{exact:true}).waitFor();
 await review.getByText("Fila 2 · Entrega ficticia A",{exact:true}).waitFor();await review.getByText("Fila 4 · Entrega ficticia A",{exact:true}).waitFor();assert.equal(await review.getByText("Fila 3 · Entrega ficticia A",{exact:true}).count(),0);
 await review.getByText("Horario 09:00–11:00",{exact:false}).waitFor();
 assert.equal(await review.getByRole("button",{name:"Incluir fila 4",exact:true}).getAttribute("aria-pressed"),"false");assert.equal(await review.getByRole("button",{name:"Incluir fila 5",exact:true}).isEnabled(),false);assert.equal(await review.getByRole("button",{name:"Incluir fila 6",exact:true}).isEnabled(),false);
 assert.equal(await p.locator("output").innerText(),"[]");
 await review.getByRole("button",{name:"Editar fila 5",exact:true}).click();await review.getByLabel("Edición fila 5").getByLabel("Teléfono principal",{exact:true}).fill("50000001");await review.getByRole("button",{name:"Validar fila"}).click();
 await review.getByText("2 seleccionadas",{exact:true}).waitFor();await review.getByLabel("Entiendo que estas columnas no se importarán.").check();await review.getByRole("button",{name:"Agregar 2 fila(s) al borrador",exact:true}).click();
 const data=JSON.parse(await p.locator("output").innerText());assert.equal(data.length,2);assert.equal(data[0].phone,"50000000");assert.equal(data[0].kg,1.5);assert.equal(data[0].from,"09:00");assert.equal(data[0].until,"11:00");assert.equal(data[0].address,"Calle A, Palatino, Cerro");assert.equal(data[1].phone,"50000001");assert.equal(data[1].kg,null);
 await file.setInputFiles(join(folder,"hidden.xlsx"));await p.getByText("Hay filas con datos o columnas ocultas. Muéstralas y revisa qué deseas importar.").waitFor();assert.equal(await review.count(),0);
 await file.setInputFiles(join(folder,"merged.xlsx"));await p.getByText("Hay celdas combinadas. Descombínalas antes de importar.").waitFor();assert.equal(await review.count(),0);
 await file.setInputFiles(join(folder,"unsafe.xlsx"));await p.getByText("El documento contiene macros, vínculos externos o estructuras no permitidas.").waitFor();assert.equal(await review.count(),0);
 await file.setInputFiles(join(folder,"oversize.xlsx"));await p.getByText("La hoja Excel supera los límites de lectura segura. Divide el documento.").waitFor();assert.equal(await review.count(),0);
 await file.setInputFiles(join(folder,"corruptcrc.xlsx"));await p.getByText("El formato XLSX no es válido o no es compatible. Guarda una copia como XLSX estándar.").waitFor();assert.equal(await review.count(),0);
 const corrupt=Buffer.from(readFileSync(join(folder,"single.xlsx")));corrupt[0]=0;
 await file.setInputFiles({name:"corrupt.xlsx",mimeType:"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",buffer:corrupt});await p.getByText("El formato XLSX no es válido o no es compatible. Guarda una copia como XLSX estándar.").waitFor();assert.equal(await review.count(),0);
 assert.equal(JSON.parse(await p.locator("output").innerText()).length,2);
 if(existsSync(join(folder,"openpyxl.xlsx"))){await file.setInputFiles(join(folder,"openpyxl.xlsx"));await p.getByText("Hoja revisada: Pedidos ficticios").waitFor();await review.getByText("2 filas",{exact:true}).waitFor();await review.getByText("Horario 09:00–11:00",{exact:false}).waitFor();await review.getByRole("button",{name:"Descartar revisión"}).click()}
 assert.equal(errors.length,0,errors.join(";"));assert.equal(outside.length,0,outside.join(";"));console.log("PASS native XLSX "+width+"px local sheet selection, sparse rows, formula/phone, time, duplicate, corrections and unsafe rejection");await p.close()
}}finally{await browser.close()}
