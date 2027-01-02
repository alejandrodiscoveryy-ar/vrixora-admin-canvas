import assert from 'node:assert/strict';
import {createRequire} from 'node:module';
import {collectLayout,fixtureContext,viewports,themes} from './responsive-audit/evidence.mjs';
const {chromium}=createRequire(process.env.PLAYWRIGHT_PACKAGE)('playwright');
let failures=0;
const record=result=>{if(result.status!=='pass')failures++;console.log(JSON.stringify(result));};
const base='http://127.0.0.1:4194';
const screens=[
 ['login','/admin/login','Iniciar sesión'],
 ['projects','/admin/proyectos/?seleccionar=1','Proyectos'],
 ['general','/admin/proyectos/fixture/panel-general','Estado del negocio'],
 ['health','/admin/proyectos/fixture/salud','Salud del sistema'],
 ['manual','/admin/proyectos/fixture/manual-procedimientos','Manual de procedimientos'],
];
for(const vp of (process.env.FIRST_ONLY?[viewports[1]]:viewports.filter(v=>!process.env.VIEWPORT||Number(process.env.VIEWPORT)===v.width)))for(const theme of (process.env.FIRST_ONLY?['dark']:themes.filter(t=>!process.env.THEME||process.env.THEME===t))){
const browser=await chromium.launch({headless:true,executablePath:process.env.CHROMIUM_PATH||undefined,args:process.env.LOW_MEMORY?['--disable-gpu','--single-process','--no-zygote']:[]});try{
 const ctx=await fixtureContext(browser,vp,base);
 await ctx.addInitScript(theme=>{try{localStorage.setItem('theme',theme)}catch{};document.addEventListener('readystatechange',()=>document.documentElement.classList.toggle('dark',theme==='dark'))},theme);

 for(const [screen,path,heading] of screens.filter(s=>!process.env.SCREEN||process.env.SCREEN.split(',').includes(s[0]))){
 const page=await ctx.newPage();page.on('pageerror',e=>console.log('fixture error',e.message));try{await page.goto(base+path);if(screen==='login')await page.getByRole('button',{name:'Continuar con Google'}).waitFor({timeout:20000});else await page.getByRole('heading',{name:heading,exact:true}).first().waitFor({timeout:20000});await page.evaluate(theme=>document.documentElement.classList.toggle('dark',theme==='dark'),theme);record(await collectLayout(page,{screen,viewport:vp,theme}));
 if(screen==='projects'&&vp.width<=430){const btn=page.getByRole('button',{name:'Abrir navegación'});await btn.click();const d=page.getByRole('dialog');await d.waitFor();await page.waitForTimeout(450);const opened=await collectLayout(page,{screen,viewport:vp,theme,stage:'drawer'});assert.equal(opened.narrow.length,0,'mobile drawer close must have a comfortable target');record(opened);await page.keyboard.press('Escape');await d.waitFor({state:'hidden'});}
 if(screen==='general'){await page.getByText('Crecimiento del negocio',{exact:true}).waitFor();await page.locator('.recharts-wrapper').first().waitFor({timeout:15000});await page.getByRole('combobox',{name:'Período'}).click();await page.getByRole('option',{name:'Hoy',exact:true}).click();await page.locator('.recharts-wrapper').first().waitFor();record(await collectLayout(page,{screen,viewport:vp,theme,stage:'period today'}));}
 if(screen==='health'){await page.getByText('1 incidencia',{exact:true}).waitFor({timeout:15000});const alerts=page.locator('details[aria-label="Alertas y acciones"]');await alerts.locator('summary').click();await page.getByText('Alerta preventiva de prueba',{exact:true}).first().waitFor();record(await collectLayout(page,{screen,viewport:vp,theme,stage:'alert details'}));}
 if(screen==='manual'){await page.getByRole('button',{name:'Cliente',exact:true}).click();await page.getByRole('heading',{name:'Cliente',exact:true}).waitFor();await page.getByText('Este registro es sintético y no modifica los datos reales.',{exact:true}).waitFor();record(await collectLayout(page,{screen,viewport:vp,theme,stage:'client manual'})); }
 }catch(e){record({screen,viewport:vp,theme,status:'blocked',note:String(e.message).split('\n')[0]});}finally{await page.close();}
 }
 await ctx.close();
 }finally{await browser.close();}}
if(failures)process.exitCode=1;
