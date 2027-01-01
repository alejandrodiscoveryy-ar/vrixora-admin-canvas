import assert from 'node:assert/strict';
import {createRequire} from 'node:module';
const {chromium}=createRequire(process.env.OPERATOR_PLAYWRIGHT_PACKAGE)('playwright');
const browser=await chromium.launch({headless:true,executablePath:process.env.OPERATOR_CHROMIUM_PATH||undefined,args:['--no-sandbox']});
try{
 for(const width of [390,1280]){
  const page=await browser.newPage({viewport:{width,height:850}});const errors=[];page.on('pageerror',e=>errors.push(e.message));
  await page.goto('http://127.0.0.1:8939/tests/delegated_operator_console_fixture.html');await page.getByText('Sesión verificada').waitFor();
  assert.equal(await page.getByLabel('Acción',{exact:true}).locator('option').count(),2);
  await page.getByLabel('Acción',{exact:true}).selectOption('company-rename');
  await page.getByLabel('ID de empresa').fill('00000000-0000-4000-8000-000000000001');
  await page.getByLabel('Versión esperada').fill('1');await page.getByLabel('Nombre',{exact:true}).fill('Empresa revisada');
  await page.getByLabel('Referencia de autorización de Alejandro').fill('Orden fixture 123');
  await page.getByRole('button',{name:'Revisar operación'}).click();await page.getByRole('heading',{name:'Revisión antes de ejecutar'}).waitFor();
  assert.equal(await page.getByRole('button',{name:'Ejecutar una vez'}).isDisabled(),true);
  assert.deepEqual((await page.evaluate(()=>globalThis.testCalls)).map(c=>c.op),['company-profile']);
  await page.getByRole('checkbox').check();await page.getByRole('button',{name:'Ejecutar una vez'}).click();
  await page.getByRole('status').filter({hasText:'Confirmado mediante nueva lectura'}).waitFor();
  assert.deepEqual((await page.evaluate(()=>globalThis.testCalls)).map(c=>c.op),['company-profile','company-profile','company-rename','company-profile']);
  assert.equal((await page.evaluate(()=>globalThis.testCalls)).find(c=>c.op==='company-rename').authorizationReference,'Orden fixture 123');
  assert.ok(await page.getByLabel('Resultado').textContent().then(t=>t.includes('Empresa revisada')));
  assert.equal(errors.length,0);
  assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1));
  await page.close();
 }
 const url='http://127.0.0.1:8939/tests/delegated_operator_console_fixture.html';
 const blocked=await browser.newPage();await blocked.goto(url+'?mode=blocked');await blocked.getByRole('heading',{name:'Acceso de operación no habilitado'}).waitFor();assert.equal(await blocked.getByLabel('Acción',{exact:true}).count(),0);assert.equal((await blocked.evaluate(()=>globalThis.testCalls)).length,0);await blocked.close();
 const owner=await browser.newPage({viewport:{width:390,height:850}});await owner.goto(url+'?mode=owner');await owner.getByRole('heading',{name:'Consola deshabilitada'}).waitFor();
 await owner.getByRole('button',{name:'Revisar habilitación'}).click();assert.equal((await owner.evaluate(()=>globalThis.testCalls)).length,0);await owner.getByRole('button',{name:'Confirmar cambio'}).click();await owner.getByRole('heading',{name:'Consola habilitada'}).waitFor();
 await owner.getByLabel('UUID de la cuenta operativa').fill('00000000-0000-4000-8000-000000000002');await owner.getByRole('button',{name:'Revisar concesión'}).click();assert.equal((await owner.evaluate(()=>globalThis.testCalls)).length,1);await owner.getByRole('button',{name:'Confirmar cambio'}).click();await owner.getByRole('button',{name:'Revocar'}).waitFor();await owner.getByRole('button',{name:'Revocar'}).click();await owner.getByRole('button',{name:'Confirmar cambio'}).click();await owner.getByText(/Revocada/).waitFor();
 assert.deepEqual((await owner.evaluate(()=>globalThis.testCalls)).map(c=>c.op),['enable','grant','grant']);assert.ok(await owner.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1));await owner.close();
}finally{await browser.close();}
