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
 const setup=await browser.newPage();await setup.goto(url+'?mode=setup');await setup.getByRole('heading',{name:'Identidad apta para revisión'}).waitFor();
 assert.equal(await setup.getByLabel('Identificador Auth').inputValue(),'00000000-0000-4000-8000-000000000002');assert.equal(await setup.getByRole('button',{name:'Revisar concesión'}).count(),0);
 assert.deepEqual((await setup.evaluate(()=>globalThis.testCalls)).map(c=>c.op),['identity-status']);await setup.close();
 const ownerSetup=await browser.newPage();await ownerSetup.goto(url+'?mode=owner-setup');await ownerSetup.getByRole('heading',{name:'Propietario verificado'}).waitFor();
 await ownerSetup.getByLabel('UUID de la cuenta operativa').fill('00000000-0000-4000-8000-000000000002');await ownerSetup.getByRole('button',{name:'Comprobar identidad'}).click();await ownerSetup.getByText('Identidad apta. Ningún permiso concedido.').waitFor();
 assert.deepEqual((await ownerSetup.evaluate(()=>globalThis.testCalls)).map(c=>c.op),['identity-check','identity-check']);assert.equal(await ownerSetup.getByRole('button',{name:'Revisar habilitación'}).count(),0);await ownerSetup.close();
 const first=await browser.newPage();await first.goto(url+'?mode=owner-read-only');await first.getByRole('heading',{name:'Consola deshabilitada'}).waitFor();assert.equal(await first.getByRole('combobox').locator('option').count(),1);assert.equal(await first.getByRole('combobox').inputValue(),'company-profile');await first.close();
 const batch=await browser.newPage({viewport:{width:390,height:850}});await batch.goto(url+'?mode=owner-batch');await batch.getByRole('heading',{name:'Lecturas liberadas (12)'}).waitFor();
 await batch.getByLabel('UUID de la cuenta operativa').fill('00000000-0000-4000-8000-000000000002');
 await batch.getByRole('button',{name:'Revisar 12 lecturas'}).click();
 const review=batch.getByRole('region',{name:'Confirmar cambio'});await review.waitFor();
 assert.equal(await review.locator('li').count(),12);assert.ok(!(await review.innerText()).includes('Cambiar nombre de empresa'));assert.ok((await review.innerText()).includes('7 días'));
 assert.equal((await batch.evaluate(()=>globalThis.testCalls)).length,0);
 await batch.getByRole('button',{name:'Confirmar cambio'}).click();await batch.getByText('Cambio verificado mediante nueva consulta.').waitFor();
 const calls=await batch.evaluate(()=>globalThis.testCalls);assert.equal(calls.length,1);assert.equal(calls[0].op,'grantBatch');assert.equal(calls[0].actions.length,12);assert.ok(!calls[0].actions.includes('company-rename'));await batch.close();

 const ops=await browser.newPage({viewport:{width:390,height:850}});await ops.goto(url+'?mode=owner-operations');
 await ops.getByRole('heading',{name:'Operación revisada (31)'}).waitFor();
 await ops.getByLabel('UUID de la cuenta operativa').fill('00000000-0000-4000-8000-000000000002');
 await ops.getByRole('button',{name:'Revisar 31 operaciones'}).click();
 const confirmation=ops.getByRole('region',{name:'Confirmar cambio'});await confirmation.waitFor();
 assert.equal(await confirmation.locator('li').count(),31);
 assert.ok((await confirmation.innerText()).includes('Publicar cotización'));
 assert.ok(!(await confirmation.innerText()).includes('Asignar carrera existente'));
 assert.equal((await ops.evaluate(()=>globalThis.testCalls)).length,0);
 await ops.getByRole('button',{name:'Confirmar cambio'}).click();await ops.getByText('Cambio verificado mediante nueva consulta.').waitFor();
 const o=await ops.evaluate(()=>globalThis.testCalls);assert.equal(o.length,1);assert.equal(o[0].op,'grantReviewedOperations');assert.equal(o[0].actions.length,31);assert.ok(!o[0].actions.includes('reservation-confirm'));await ops.close();

 const assign=await browser.newPage({viewport:{width:390,height:850}});await assign.goto(url+'?mode=owner-assignment');await assign.getByRole('heading',{name:'Operación revisada (40)'}).waitFor();
 await assign.getByLabel('UUID de la cuenta operativa').fill('00000000-0000-4000-8000-000000000002');await assign.getByRole('button',{name:'Revisar 40 operaciones'}).click();
 const all=assign.getByRole('region',{name:'Confirmar cambio'});await all.waitFor();assert.equal(await all.locator('li').count(),40);assert.ok((await all.innerText()).includes('Asignar carrera existente'));assert.ok((await all.innerText()).includes('Registrar aceptación de reserva'));assert.equal((await assign.evaluate(()=>globalThis.testCalls)).length,0);
 await assign.getByRole('button',{name:'Confirmar cambio'}).click();await assign.getByText('Cambio verificado mediante nueva consulta.').waitFor();const allCalls=await assign.evaluate(()=>globalThis.testCalls);assert.equal(allCalls.length,1);assert.equal(allCalls[0].actions.length,40);assert.ok(!allCalls[0].actions.includes('wallet-credit'));await assign.close();

 const support=await browser.newPage();await support.goto(url+'?mode=support');await support.getByText('Sesión verificada').waitFor();
 await support.getByRole('combobox',{name:'Acción'}).selectOption('support-finish');
 await support.getByLabel('ID de carrera').fill('00000000-0000-4000-8000-000000000001');
 await support.getByLabel('Estado actual comprobado').fill('in_progress');await support.getByLabel('Versión actual comprobada').fill('3');await support.getByLabel('Precio acordado CUP').fill('1000');await support.getByLabel('ID de conductor confirmado').fill('00000000-0000-4000-8000-000000000002');
 await support.getByLabel('Motivo real').fill('Servicio concluido');await support.getByLabel('Referencia a evidencia real').fill('Llamada verificada');await support.getByLabel('Existe evidencia real de que el servicio terminó').selectOption('true');
 await support.getByLabel('Referencia de autorización de Alejandro').fill('Orden fixture 123');await support.getByRole('button',{name:'Revisar operación'}).click();
 await support.getByRole('region',{name:'Vista previa'}).waitFor();assert.deepEqual((await support.evaluate(()=>globalThis.testCalls)).map(x=>x.op),['support-job-state']);
 await support.getByLabel('Confirmo que coincide con la instrucción autorizada.').check();await support.getByRole('button',{name:'Ejecutar una vez'}).click();await support.getByText(/Confirmado mediante nueva lectura/).waitFor();
 assert.deepEqual((await support.evaluate(()=>globalThis.testCalls)).map(x=>x.op),['support-job-state','support-job-state','support-finish','support-job-state']);await support.close();

 const finance=await browser.newPage();await finance.goto(url+'?mode=finance');await finance.getByText('Sesión verificada').waitFor();
 await finance.getByRole('combobox',{name:'Acción'}).selectOption('finance-confirm-verified-topup');
 await finance.getByLabel('ID de solicitud de recarga').fill('00000000-0000-4000-8000-000000000001');await finance.getByLabel('ID del conductor titular').fill('00000000-0000-4000-8000-000000000002');
 await finance.getByLabel('Importe exacto CUP').fill('2350');await finance.getByLabel('Número de transacción bancaria (no tarjeta)').fill('BANK-FIXTURE-456');await finance.getByLabel('Referencia a evidencia bancaria verificada').fill('Owner bank fixture verified');
 await finance.getByLabel('Alejandro verificó el banco y autorizó este importe exacto').selectOption('true');await finance.getByLabel('Referencia de autorización de Alejandro').fill('Orden fixture 123');
 await finance.getByRole('button',{name:'Revisar operación'}).click();await finance.getByRole('region',{name:'Vista previa'}).waitFor();assert.deepEqual((await finance.evaluate(()=>globalThis.testCalls)).map(x=>x.op),['finance-topup-state']);
 await finance.getByLabel('Confirmo que coincide con la instrucción autorizada.').check();await finance.getByRole('button',{name:'Ejecutar una vez'}).click();await finance.getByText(/Confirmado mediante nueva lectura/).waitFor();
 assert.deepEqual((await finance.evaluate(()=>globalThis.testCalls)).map(x=>x.op),['finance-topup-state','finance-topup-state','finance-confirm-verified-topup','finance-topup-state']);await finance.close();

 const directory=await browser.newPage();await directory.goto(url+'?mode=directory');await directory.getByText('Sesión verificada').waitFor();
 await directory.getByRole('combobox',{name:'Acción'}).selectOption('directory-driver-contact-update');
 await directory.getByLabel('ID de conductor',{exact:true}).fill('00000000-0000-4000-8000-000000000002');
 await directory.getByLabel('Nombre actual comprobado').fill('Conductor anterior');await directory.getByLabel('Teléfono actual comprobado').fill('+5355555555');await directory.getByLabel('Nombre corregido').fill('Conductor corregido');await directory.getByLabel('Teléfono internacional corregido').fill('+5355555557');
 await directory.getByLabel('Motivo y referencia real').fill('Solicitud verificada');await directory.getByLabel('Identidad del conductor y solicitud de corrección verificadas').selectOption('true');await directory.getByLabel('Referencia de autorización de Alejandro').fill('Orden fixture 123');
 await directory.getByRole('button',{name:'Revisar operación'}).click();await directory.getByRole('region',{name:'Vista previa'}).waitFor();assert.deepEqual((await directory.evaluate(()=>globalThis.testCalls)).map(x=>x.op),['directory-driver-contact-state']);
 await directory.getByLabel('Confirmo que coincide con la instrucción autorizada.').check();await directory.getByRole('button',{name:'Ejecutar una vez'}).click();await directory.getByText(/Confirmado mediante nueva lectura/).waitFor();
 assert.deepEqual((await directory.evaluate(()=>globalThis.testCalls)).map(x=>x.op),['directory-driver-contact-state','directory-driver-contact-state','directory-driver-contact-update','directory-driver-contact-state']);await directory.close();

 const reporting=await browser.newPage();await reporting.goto(url+'?mode=reporting');await reporting.getByText('Sesión verificada').waitFor();
 await reporting.getByRole('combobox',{name:'Acción'}).selectOption('reporting-system-health');await reporting.getByRole('button',{name:'Consultar',exact:true}).click();await reporting.getByText(/Consulta recibida/).waitFor();
 assert.ok((await reporting.getByLabel('Resultado').innerText()).includes('cpu_pct'));
 await reporting.getByRole('combobox',{name:'Acción'}).selectOption('company-tracking-summary');await reporting.getByLabel('ID de empresa',{exact:true}).fill('00000000-0000-4000-8000-000000000001');await reporting.getByLabel('Fecha Cuba (AAAA-MM-DD)').fill('2027-01-01');
 await reporting.getByRole('button',{name:'Consultar',exact:true}).click();await reporting.getByText(/Consulta recibida/).waitFor();assert.ok((await reporting.getByLabel('Resultado').innerText()).includes('in_service'));
 assert.deepEqual((await reporting.evaluate(()=>globalThis.testCalls)).map(x=>x.op),['reporting-system-health','company-tracking-summary']);await reporting.close();

 const brand=await browser.newPage();
 await brand.goto('http://127.0.0.1:8939/tests/delegated_operator_console_fixture.html?mode=brand');
 await brand.getByRole('region',{name:'Identidad visual autorizada'}).waitFor();
 const panel=brand.getByRole('region',{name:'Identidad visual autorizada'});
 await panel.getByLabel('Recurso').selectOption('startup');
 assert.equal(await panel.getByRole('option',{name:'Mascota interior'}).count(),0);
 const png=await brand.evaluate(()=>{const c=document.createElement('canvas');c.width=256;c.height=256;const ctx=c.getContext('2d');ctx.fillStyle='#123456';ctx.fillRect(20,20,216,216);return c.toDataURL('image/png').split(',')[1]});
 await panel.getByLabel('PNG original').setInputFiles({name:'original.png',mimeType:'image/png',buffer:Buffer.from(png,'base64')});
 await panel.getByAltText('Vista previa del PNG original').waitFor();
 assert.equal((await brand.evaluate(()=>globalThis.testCalls)).length,0);
 await panel.getByLabel('Referencia de autorización de Alejandro').fill('Orden fixture 123');
 assert.equal(await panel.getByRole('button',{name:'Publicar identidad visual'}).isDisabled(),true);
 await panel.getByRole('checkbox').check();
 await panel.getByRole('button',{name:'Publicar identidad visual'}).click();
 await panel.getByText('Publicado y comprobado · revisión 1.').waitFor();
 assert.deepEqual(await brand.evaluate(()=>globalThis.testCalls),[{op:'brand-publish',app:'cliente',asset:'startup',revision:0,authorization:'Orden fixture 123'}]);
 await brand.close();
}finally{await browser.close();}
