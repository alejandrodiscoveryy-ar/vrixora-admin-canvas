import {createRequire} from 'node:module';
import {collectLayout,fixtureContext,viewports,themes} from './settings-responsive-evidence.mjs';
const {chromium}=createRequire(process.env.PLAYWRIGHT_PACKAGE)('playwright');
const launch=()=>chromium.launch({headless:true,args:['--no-sandbox','--disable-dev-shm-usage','--single-process','--no-zygote'],executablePath:process.env.CHROMIUM_PATH||undefined});
const base='http://127.0.0.1:8939';
try{for(const vp of viewports)for(const theme of themes){
const browser=await launch();const ctx=await fixtureContext(browser,vp,base);const page=await ctx.newPage();
for(const [screen,mode,heading] of [['owner-operator','owner','Consola deshabilitada'],['operator-console','','Sesión verificada']]){
try{await page.goto(base+'/tests/delegated_operator_console_fixture.html?mode='+mode);await page.getByText(heading,{exact:true}).first().waitFor();await page.evaluate(theme=>{document.documentElement.classList.toggle('dark',theme==='dark');document.documentElement.style.colorScheme=theme},theme);
console.log(JSON.stringify(await collectLayout(page,{screen,viewport:vp,theme})));if(mode==='owner'){await page.getByRole('button',{name:'Revisar habilitación'}).click();await page.getByRole('heading',{name:'Confirma el cambio'}).waitFor();console.log(JSON.stringify(await collectLayout(page,{screen,viewport:vp,theme,stage:'review'})));await page.getByRole('button',{name:'Cancelar'}).click();}else {await page.getByLabel('Acción',{exact:true}).selectOption('company-rename');await page.getByLabel('ID de empresa').fill('00000000-0000-4000-8000-000000000001');await page.getByLabel('Versión esperada').fill('1');await page.getByLabel('Nombre',{exact:true}).fill('Empresa de prueba');await page.getByLabel('Referencia de autorización de Alejandro').fill('Orden fixture');console.log(JSON.stringify(await collectLayout(page,{screen,viewport:vp,theme,stage:'form'})));}
const calls=await page.evaluate(()=>globalThis.testCalls);if(calls.length)throw Error('unexpected operation call');
}catch(e){console.log(JSON.stringify({screen,viewport:vp,theme,status:'blocked',note:String(e.message).split('\n')[0]}));}}
await ctx.close();await browser.close();}}finally{}
