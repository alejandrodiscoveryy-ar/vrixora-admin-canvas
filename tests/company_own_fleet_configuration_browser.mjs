import {createRequire} from "node:module";
import assert from "node:assert/strict";
const require=createRequire(process.env.EMPRESAS_PLAYWRIGHT_PACKAGE);
const {chromium}=require("playwright");
const browser=await chromium.launch({headless:true});
try{
 const page=await browser.newPage({viewport:{width:390,height:844}});
 await page.goto("http://127.0.0.1:8938/");
 await page.getByRole("button",{name:"Gestionar"}).waitFor();
 assert.deepEqual(await page.evaluate(()=>window.ownConfigCalls),[]);
 await page.getByRole("button",{name:"Gestionar"}).click();
 await page.getByText("fixture@example.test", {exact:false}).waitFor();
 await page.getByRole("button",{name:"Activar",exact:true}).click();
 await page.getByRole("button",{name:"Confirmar cambio"}).waitFor();
 assert.ok(await page.getByRole("button",{name:"Confirmar cambio"}).isDisabled());
 await page.getByLabel("Motivo").fill("Fixture confirmado");
 assert.ok(await page.getByRole("button",{name:"Confirmar cambio"}).isDisabled());
 await page.getByRole("checkbox").check();
 assert.deepEqual(await page.evaluate(()=>window.ownConfigCalls),["read"]);
 await page.getByRole("button",{name:"Confirmar cambio"}).click();
 await page.getByText("Cambio registrado con auditoría.").waitFor();
 const calls=await page.evaluate(()=>window.ownConfigCalls);
 assert.equal(calls.length,2);assert.equal(calls[1].confirmed,true);
 assert.equal(calls[1].intent.after,"active");assert.equal(calls[1].intent.revision,0);
 assert.ok(await page.getByText("fixture@example.test · Responsable · Activo",{exact:true}).isVisible());
 console.log("PASS explicit owner confirmation, only selected fixture, no write before consent, audit readback");
}finally{await browser.close()}
