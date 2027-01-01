import assert from "node:assert/strict";
import {createRequire} from "node:module";
const {chromium}=createRequire(process.env.EMPRESAS_PLAYWRIGHT_PACKAGE)("playwright");
const browser=await chromium.launch({headless:true});
try{
 for(const [width,theme] of [[390,"light"],[1280,"dark"]]){
  const page=await browser.newPage({viewport:{width,height:900}}),errors=[];
  page.on("pageerror",e=>errors.push(e.message));
  await page.goto("http://127.0.0.1:8938");
  await page.evaluate(t=>document.documentElement.classList.toggle("dark",t==="dark"),theme);
  await page.getByRole("button",{name:"Editar nombre"}).click();
  await page.getByRole("textbox",{name:"Nombre de empresa"}).fill("Empresa nueva fixture");
  await page.getByRole("button",{name:"Guardar datos"}).click();
  await page.getByText("Empresa nueva fixture",{exact:true}).waitFor();
  await page.getByRole("button",{name:"Editar contacto"}).click();
  await page.getByRole("textbox",{name:"Correo comercial"}).fill("contact@example.test");
  await page.getByRole("textbox",{name:"Teléfono comercial"}).fill("+5351234567");
  await page.getByRole("button",{name:"Guardar datos"}).click();
  await page.getByText("contact@example.test",{exact:true}).waitFor();
  await page.getByRole("button",{name:"Editar acuerdo"}).click();
  await page.getByLabel("Tarifa por entrega USD").fill("3");
  await page.getByLabel("Motivo del cambio").fill("Revisión de acuerdo fixture");
  await page.getByRole("button",{name:"Revisar cambio"}).click();
  assert.equal((await page.evaluate(()=>globalThis.profileWrites)).length,2);
  await page.getByRole("button",{name:"Confirmar acuerdo"}).click();
  await page.getByText(/3[,.]00 USD/).waitFor();
  assert.equal(await page.getByTestId("prepared-continuation").count(),0);
  await page.getByLabel("Correo Google del propietario o responsable").fill("manager@example.test");
  await page.getByRole("checkbox").check();
  await page.getByRole("button",{name:"Preparar acceso"}).click();
  await page.getByText("Preparado · deshabilitado",{exact:true}).waitFor();
  await page.getByTestId("prepared-continuation").waitFor();
  const writes=await page.evaluate(()=>globalThis.profileWrites);
  assert.equal(writes.length,4);
  assert.deepEqual([writes[2].args.p_driver,writes[2].args.p_agency,writes[2].args.p_helper],[240,60,300000]);
  assert.equal(writes[3].name,"admin_tuktuk_company_prepare_access_v2");
  assert.equal(errors.length,0);
  assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1));
  if(process.env.EMPRESAS_SCREENSHOTS)await page.screenshot({path:process.env.EMPRESAS_SCREENSHOTS+"/profile-"+width+"-"+theme+".png"});
  await page.close();
 }
}finally{await browser.close()}
