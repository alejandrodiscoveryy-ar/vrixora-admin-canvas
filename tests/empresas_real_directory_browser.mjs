import assert from "node:assert/strict";
import {createRequire} from "node:module";
const {chromium}=createRequire(process.env.EMPRESAS_PLAYWRIGHT_PACKAGE)("playwright");
const browser=await chromium.launch({headless:true,...(process.env.EMPRESAS_CHROMIUM?{executablePath:process.env.EMPRESAS_CHROMIUM}:{})});
try{
 for(const width of [360,390,768,1440])for(const theme of ["light","dark"]){
 const page=await browser.newPage({viewport:{width,height:900}}),errors=[];
 page.on("pageerror",e=>errors.push(e.message));
 await page.goto(process.env.EMPRESAS_FIXTURE_URL||"http://127.0.0.1:8937");
 await page.evaluate(t=>document.documentElement.classList.toggle("dark",t==="dark"),theme);
 await page.getByRole("button",{name:"Abrir ficha 360 de Empresa B"}).waitFor();
 await page.waitForFunction(()=>document.querySelector(".agreement-row")?.textContent.includes("15%"));
 assert.equal(await page.locator(".agreement-row").count(),2);
 assert.match(await page.locator(".agreement-row").nth(1).innerText(),/Contratación directa/);
 assert.match(await page.locator(".agreement-row").first().innerText(),/2,50|2\.50/);
 assert.equal(await page.locator("iframe").count(),0);
 assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1),"directory overflow");
 if(process.env.EMPRESAS_SCREENSHOTS)await page.screenshot({path:process.env.EMPRESAS_SCREENSHOTS+"/directory-"+width+"-"+theme+".png"});
 await page.getByRole("button",{name:"Abrir ficha 360 de Empresa B"}).click();
 await page.getByRole("button",{name:"Servicios",exact:true}).click();
 await page.getByText("Cerrada · 11/15 · 4 no realizadas").waitFor();
 assert.equal(await page.locator(".agreement-row").count(),0);
 assert.match(await page.locator('[aria-label="Ficha 360 de Empresa B"]').innerText(),/10 previstas/);
 assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1),"detail overflow");
 if(process.env.EMPRESAS_SCREENSHOTS)await page.screenshot({path:process.env.EMPRESAS_SCREENSHOTS+"/services-"+width+"-"+theme+".png"});
 await page.getByRole("button",{name:"Finanzas",exact:true}).click();
 assert.match(await page.locator('[aria-label="Ficha 360 de Empresa B"]').innerText(),/5,50 USD|5\.50 USD/);
 await page.getByRole("button",{name:"Vista del cliente"}).click();
 await page.getByRole("button",{name:"Volver a ficha 360"}).waitFor();
 assert.doesNotMatch(await page.locator('[aria-label="Vista del cliente de Empresa B"]').innerText(),/USD|Agencia|Empresa A/);
 await page.getByRole("button",{name:"Volver a ficha 360"}).click();
 await page.getByRole("button",{name:"Volver al listado"}).click();
 assert.equal(await page.locator(".agreement-row").count(),2);
 assert.deepEqual(errors,[]);
 console.log("PASS",width,theme);
 await page.close();
 }
}finally{await browser.close()}
