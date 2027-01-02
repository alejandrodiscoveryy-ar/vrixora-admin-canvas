import assert from 'node:assert/strict';import {createRequire} from 'node:module';
const {chromium}=createRequire(process.env.PLAYWRIGHT_PACKAGE)('playwright');
for(const width of [360,390,430,1440])for(const theme of ['light','dark']){
const browser=await chromium.launch({headless:true,args:['--disable-dev-shm-usage','--single-process','--no-zygote'],executablePath:process.env.CHROMIUM_PATH||undefined});
try{
 const context=await browser.newContext({viewport:{width,height:800},hasTouch:width<600,serviceWorkers:'block'});
 await context.route('**/*',route=>route.request().url().startsWith('http://127.0.0.1:4199/')||route.request().url().startsWith('data:')?route.continue():route.abort());
 const p=await context.newPage();await p.goto('http://127.0.0.1:4199/');await p.evaluate(theme=>document.documentElement.classList.toggle('dark',theme==='dark'),theme);
 const a=p.getByRole('switch',{name:'Primer ajuste'}),b=p.getByRole('switch',{name:'Segundo ajuste'}),custom=p.getByRole('switch',{name:'Control con tamaño explícito'});
 const ra=await a.boundingBox(),rb=await b.boundingBox(),rc=await custom.boundingBox();assert.equal(ra.height,width<600?44:20);assert.equal(ra.width,width<600?44:36);assert.equal(rc.height,44);assert.equal(rc.width,56);assert.ok(rb.y>=ra.y+ra.height);
 await a.click({position:{x:2,y:2}});assert.equal(await a.getAttribute('aria-checked'),'true');assert.equal(await b.getAttribute('aria-checked'),'false');await a.focus();await p.keyboard.press('Space');assert.equal(await a.getAttribute('aria-checked'),'false');
 const calendar=p.getByRole('button',{name:'Abrir selector de rango personalizado'});assert.equal((await calendar.boundingBox()).height,width<600?44:36);await calendar.click();await p.getByLabel('Desde').waitFor();assert.ok(await p.getByRole('button',{name:'Aplicar',exact:true}).isVisible());await p.getByRole('button',{name:'Cancelar',exact:true}).click();
 assert.equal(await p.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+2),true);console.log('PASS',width,theme,'switch target, adjacent non-overlap, keyboard, custom control and period click');
}finally{await browser.close();}
}
