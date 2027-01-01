import assert from 'node:assert/strict';
import {createRequire} from 'node:module';
const {chromium}=createRequire(process.env.OPERATOR_PLAYWRIGHT_PACKAGE)('playwright');
const browser=await chromium.launch({headless:true,executablePath:process.env.OPERATOR_CHROMIUM_PATH||undefined,args:['--no-sandbox']});
const url='http://127.0.0.1:8939/tests/delegated_transport_console_fixture.html';
try{
 const page=await browser.newPage({viewport:{width:390,height:900}});const errors=[];page.on('pageerror',e=>errors.push(e.message));
 const open=async()=>{await page.goto(url);await page.getByRole('heading',{name:'Servicios de transporte'}).waitFor();await page.getByLabel('Referencia de la instrucción autorizada').fill('Orden fixture 123');};
 const route=async()=>{
  await page.getByLabel('Teléfono',{exact:true}).fill('55555555');await page.getByRole('button',{name:'Buscar cliente'}).click();await page.getByText(/Cliente: Cliente fixture/).waitFor();
  await page.getByLabel('Buscar recogida',{exact:true}).fill('Origen');await page.getByRole('button',{name:'Buscar recogida',exact:true}).click();await page.getByLabel('Seleccionar recogida').selectOption('0');
  await page.getByLabel('Buscar destino',{exact:true}).fill('Destino');await page.getByRole('button',{name:'Buscar destino',exact:true}).click();await page.getByLabel('Seleccionar destino').selectOption('0');
  await page.getByRole('button',{name:'Calcular precio oficial'}).click();await page.getByText(/Precio y recorrido consultados/).waitFor();
 };
 await open();await route();
 assert.ok(await page.getByText(/1[.,]?975[,.]00 CUP/).count());
 await page.getByRole('button',{name:'Guardar cotización sin publicar'}).click();await page.getByText(/Cotización guardada/).waitFor();
 await page.getByLabel('Referencia del envío comprobado').fill('Envío fixture 123');await page.getByRole('button',{name:'Registrar envío ya realizado'}).click();await page.getByText(/Registrado el envío comprobado/).waitFor();
 await page.getByLabel('Canal de aceptación').selectOption('whatsapp');await page.getByLabel('Evidencia de aceptación real').fill('ACEPTO');await page.getByRole('checkbox',{name:'Confirmé cliente, recorrido, pasajeros e importe.'}).check();
 await page.getByRole('button',{name:'Registrar aceptación'}).click();await page.getByText(/Aceptación real registrada/).waitFor();
 await page.getByRole('button',{name:'Publicar carrera aceptada'}).click();await page.getByText(/Carrera publicada y comprobada/).waitFor();
 let calls=await page.evaluate(()=>globalThis.transportCalls);assert.equal(calls.filter(x=>x.action==='care-publish').length,1);assert.equal(calls.filter(x=>x.operation==='care_route_verify_v2').length,2);assert.equal(calls.find(x=>x.action==='care-publish').reference,'Orden fixture 123');
 assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1));
 await open();await page.locator('select').first().selectOption('reservation');await route();await page.getByRole('button',{name:'Consultar conductores'}).click();await page.locator('select').last().selectOption('00000000-0000-4000-8000-000000000007');await page.getByLabel('Recogida (hora de Cuba)').fill('2027-01-02T12:00');await page.getByRole('button',{name:'Guardar reserva privada'}).click();await page.getByText(/Reserva privada guardada/).waitFor();await page.getByRole('button',{name:'Verificar ruta guardada'}).click();await page.getByText(/Ruta verificada; el importe/).waitFor();await page.getByLabel('Evidencia de aceptación real').fill('Confirmación fixture');await page.getByRole('checkbox',{name:'El cliente confirmó el recorrido, precio y hora.'}).check();await page.getByRole('button',{name:'Registrar aceptación de reserva'}).click();await page.getByText(/Aceptación del cliente registrada/).waitFor();
 calls=await page.evaluate(()=>globalThis.transportCalls);assert.equal(calls.filter(x=>x.action==='reservation-create').length,1);
 await open();await page.locator('select').first().selectOption('direct');await page.getByLabel('ID de carrera').fill('00000000-0000-4000-8000-000000000004');await page.getByRole('button',{name:'Consultar carrera y candidatos'}).click();await page.getByRole('combobox').nth(1).selectOption(JSON.stringify(['00000000-0000-4000-8000-000000000007','veh-fixture']));await page.getByLabel('Evidencia de aceptación del conductor').fill('Confirmación conductor real fixture');await page.getByRole('checkbox',{name:'El conductor aceptó este servicio y su importe.'}).check();await page.getByRole('button',{name:'Asignar esta misma carrera'}).click();await page.getByText(/Asignación de la misma carrera comprobada/).waitFor();
 calls=await page.evaluate(()=>globalThis.transportCalls);assert.equal(calls.filter(x=>x.action==='direct-assign').length,1);assert.equal(errors.length,0);
 await page.close();
}finally{await browser.close();}
