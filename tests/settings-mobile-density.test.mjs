import assert from 'node:assert/strict';import {createRequire} from 'node:module';
const {chromium}=createRequire(process.env.PLAYWRIGHT_PACKAGE)('playwright');
for(const width of [360,390,430,1440])for(const theme of ['light','dark']){
const browser=await chromium.launch({headless:true,args:['--single-process','--no-zygote','--disable-dev-shm-usage'],executablePath:process.env.CHROMIUM_PATH||undefined});
try{const ctx=await browser.newContext({viewport:{width,height:844},hasTouch:width<=430,serviceWorkers:'block'});await ctx.route('**/*',route=>route.request().url().startsWith('http://127.0.0.1:4198/')||route.request().url().startsWith('data:')?route.continue():route.abort());const p=await ctx.newPage();
const open=async(section,ready)=>{await p.goto('http://127.0.0.1:4198/admin/proyectos/fixture/'+section);await p.getByText(ready,{exact:true}).first().waitFor();await p.evaluate(theme=>document.documentElement.classList.toggle('dark',theme==='dark'),theme);};
const y=async(label)=>(await p.getByText(label,{exact:true}).first().boundingBox()).y;
const fits=async()=>assert.ok(await p.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+2));
await open('empleados','Empleados asignados');assert.equal((await y('Empleados asignados'))<(await y('Roles del proyecto y permisos')),width<768);await fits();
await open('integraciones','Tasa actual');assert.equal((await y('Tasa actual'))<(await y('Clave API')),width<768);await fits();
await open('comunicados','Audiencia de notificaciones');const a=await y('Usuarios Android elegibles'),b=await y('Dispositivos con notificaciones activas');assert.ok(Math.abs(a-b)<5);await fits();
await open('comercial','Campañas de TukTuk');const nav=p.getByRole('navigation',{name:'Áreas de Comercial'});const ys=await nav.locator('button').evaluateAll(nodes=>[...new Set(nodes.map(n=>Math.round(n.getBoundingClientRect().y)))]);assert.ok(ys.length<=2);await fits();
console.log('PASS',width,theme,'entry hierarchy, compact audience, commercial navigation');
}finally{await browser.close();}
}
