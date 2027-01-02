import {createRequire} from 'node:module';
import {collectLayout,fixtureContext,viewports,themes} from './settings-responsive-evidence.mjs';
const {chromium}=createRequire(process.env.PLAYWRIGHT_PACKAGE)('playwright');
const launch=()=>chromium.launch({headless:true,args:["--disable-dev-shm-usage","--single-process","--no-zygote"],executablePath:process.env.CHROMIUM_PATH||undefined});
const base='http://127.0.0.1:4198';
const cases=[
 ['settings-general','configuracion',['Identidad y marca','Monedas y cambio','Referidos','Comunicación y contacto','Aplicación y versiones']],
 ['employees','empleados',[]],['communications','comunicados',[]],['integrations','integraciones',['Mapas y rutas']],['audit','auditoria',[]],['commercial','comercial',['Campañas','Resultados','Impulsa','Aliados','Gestión','Referidos y red','Beneficios de conductores','Captación y contactos']],['operational-settings','trabajos?tab=configuracion',['Centro de pruebas','Radar','Provincia','Cancelaciones']]
];
try{for(const vp of (process.env.FIRST_ONLY?[viewports[0]]:viewports))for(const theme of (process.env.FIRST_ONLY?['dark']:themes)){
const browser=await launch();const ctx=await fixtureContext(browser,vp,base);
await ctx.addInitScript(theme=>{localStorage.setItem('theme',theme);document.addEventListener('readystatechange',()=>document.documentElement.classList.toggle('dark',theme==='dark'))},theme);
const page=await ctx.newPage();let errors=[];page.on('pageerror',e=>errors.push(e.message));
for(const [screen,section,sub] of cases.filter(([screen])=>(!process.env.REGRESSION_ONLY||['settings-general','employees'].includes(screen))&&(!process.env.SCREENS||process.env.SCREENS.split(',').includes(screen)))){
try{errors=[];await page.goto(base+'/admin/proyectos/fixture/'+section);await page.locator('main').first().waitFor({timeout:10000});await page.evaluate(theme=>document.documentElement.classList.toggle('dark',theme==='dark'),theme);
if(errors.length)throw Error(errors.join('; '));
const initial=await collectLayout(page,{screen,viewport:vp,theme});console.log(JSON.stringify(initial));if(process.env.REGRESSION_ONLY&&['settings-general','employees'].includes(screen)&&initial.status!=='pass')throw Error('responsive regression '+screen);
if(screen==='communications'){await page.getByLabel('Título',{exact:true}).fill('Aviso sintético de prueba');await page.getByLabel('Mensaje',{exact:true}).fill('Este mensaje no se enviará a nadie.');await page.getByRole('button',{name:'Enviar comunicado'}).click();await page.getByRole('alertdialog').waitFor();console.log(JSON.stringify(await collectLayout(page,{screen,viewport:vp,theme,stage:'confirm-preview'})));await page.getByRole('button',{name:'Cancelar',exact:true}).click();}if(screen==='audit'){for(const tab of ['Por usuario','Por área']){await page.getByRole('tab',{name:tab}).click();console.log(JSON.stringify(await collectLayout(page,{screen,viewport:vp,theme,stage:tab})));}}if(screen==='employees'){await page.getByRole('button',{name:'Añadir empleado'}).click();await page.getByRole('dialog').waitFor();console.log(JSON.stringify(await collectLayout(page,{screen,viewport:vp,theme,stage:'add-dialog'})));await page.keyboard.press('Escape');}for(const label of sub){if(screen==='settings-general'&&vp.width<768){await page.getByLabel('Elegir categoría de configuración').click();await page.getByRole('option',{name:new RegExp(label)}).click();}else await page.getByRole('button',{name:new RegExp(label)}).first().click({timeout:3000});await page.waitForTimeout(200);if(errors.length)throw Error(errors.join('; '));console.log(JSON.stringify(await collectLayout(page,{screen,viewport:vp,theme,stage:label})));if(screen==='integrations'&&label==='Mapas y rutas'){await page.getByRole('button',{name:'Administrar credenciales'}).click();await page.getByRole('dialog').waitFor();console.log(JSON.stringify(await collectLayout(page,{screen,viewport:vp,theme,stage:'credential-modal'})));await page.keyboard.press('Escape');}}
}catch(e){console.log(JSON.stringify({screen,viewport:vp,theme,status:'blocked',note:String(e.message).split('\n')[0]}));if(process.env.REGRESSION_ONLY)throw e;}
}
await ctx.close();await browser.close();
}}finally{}
