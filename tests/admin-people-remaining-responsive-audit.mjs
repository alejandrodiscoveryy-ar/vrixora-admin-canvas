import {createRequire} from 'node:module';
import {fixtureContext,collectLayout,viewports,themes} from './responsive-audit/evidence.mjs';
const {chromium}=createRequire(process.env.PEOPLE_PLAYWRIGHT_PACKAGE || import.meta.url)('playwright');
const base=process.env.PEOPLE_FIXTURE_BASE || 'http://127.0.0.1:4197';
let failures=0;
for(const viewport of viewports.filter(v=>!process.env.PEOPLE_VIEWPORT||v.width===Number(process.env.PEOPLE_VIEWPORT)))for(const theme of themes){
 const browser=await chromium.launch({headless:true,...(process.env.CHROMIUM_PATH?{executablePath:process.env.CHROMIUM_PATH}:{}),args:process.env.CHROMIUM_LOW_MEMORY?['--no-sandbox','--disable-gpu','--single-process','--no-zygote']:['--no-sandbox']});
 try {const ctx=await fixtureContext(browser,viewport,base);const page=await ctx.newPage();page.setDefaultTimeout(30000);
 const screens=[['users','/admin/proyectos/fixture/clientes'],['client360','/admin/proyectos/fixture/clientes/00000000-0000-4000-8000-000000000012'],['incidents','/admin/proyectos/fixture/trabajos?vista=incidencias']];
 for(const [screen,path] of screens.filter(([s])=>!process.env.SCREEN||s===process.env.SCREEN)){
  try{
  await page.goto(base+path,{waitUntil:'domcontentloaded',timeout:60000});await page.evaluate(t=>document.documentElement.classList.toggle('dark',t==='dark'),theme);
  if(screen==='incidents')await page.getByRole('button',{name:'Resolver',exact:true}).waitFor();
  else await page.getByText('Cliente de prueba con apellidos extensos',{exact:true}).first().waitFor({state:'attached'});
  const report=await collectLayout(page,{screen,viewport,theme,stage:'remaining'});
  const geo=await page.evaluate(({screen,desktop})=>{
    const isVisible=e=>e.getBoundingClientRect().width>0&&e.getBoundingClientRect().height>0;
    const root=document.documentElement;
    let targets=[];
    if(screen==='client360')targets=Array.from(document.querySelectorAll('button')).filter(e=>['Preparar cobro','Editar móvil','WhatsApp'].includes(e.textContent?.trim())&&isVisible(e));
    if(screen==='incidents')targets=Array.from(document.querySelectorAll('button')).filter(e=>['Abiertas','Resueltas','Todas','Resolver'].includes(e.textContent?.trim())&&isVisible(e));
    const controls=targets.map(e=>({name:e.textContent?.trim(),h:Math.round(e.getBoundingClientRect().height),w:Math.round(e.getBoundingClientRect().width)}));
    let identity=[];
    if(screen==='users'||screen==='client360'){
      const contents=['Cliente de prueba con apellidos extensos','usuario.demostracion.muy.largo@example.invalid'];
      for(const content of contents){
        const match=Array.from(document.querySelectorAll('p,h1,span')).filter(e=>e.textContent?.trim()===content&&isVisible(e))[0];
        if(match){const bounds=match.getBoundingClientRect(); const range=document.createRange();range.selectNodeContents(match); const lines=Array.from(range.getClientRects());identity.push({textLength:content.length,whitespace:getComputedStyle(match).whiteSpace,wrap:getComputedStyle(match).overflowWrap,lines:lines.length,within:lines.every(r=>r.left>=bounds.left-1&&r.right<=bounds.right+1&&r.right<=root.clientWidth+1),scrollWidth:match.scrollWidth,clientWidth:match.clientWidth});}
      }
    }
    return {controls,identity};
  },{screen,desktop:viewport.width>=768});
  const mobile=viewport.width<768;
  const expected=screen==='client360'?['Preparar cobro','Editar móvil']:screen==='incidents'?['Abiertas','Resueltas','Todas','Resolver']:[];
  const badTouch=mobile&&expected.some(name=>!geo.controls.find(x=>x.name===name&&x.h>=44&&x.w>=44));
  const badIdentity=mobile&&screen!=='incidents'&&(geo.identity.length!==2||geo.identity.some(x=>!x.within||x.whitespace==='nowrap'));
  const ok=report.status==='pass'&&!badTouch&&!badIdentity; if(!ok)failures++;
  console.log(JSON.stringify({...report,...geo,status:ok?'pass':'fail',badTouch,badIdentity}));
  if(viewport.width===360||viewport.width===390)await page.screenshot({path:'/tmp/people-remaining-'+screen+'-'+viewport.width+'-'+theme+'.png'});
  if(screen==='client360'){
   await page.getByRole('button',{name:'Editar móvil',exact:true}).click(); await page.getByRole('dialog').waitFor();const r=await collectLayout(page,{screen,viewport,theme,stage:'edit-preview'});console.log(JSON.stringify(r));if(r.status!=='pass')failures++;await page.keyboard.press('Escape');
   await page.getByRole('button',{name:'Preparar cobro',exact:true}).click();await page.getByRole('dialog').waitFor();const c=await collectLayout(page,{screen,viewport,theme,stage:'charge-preview'});console.log(JSON.stringify(c));if(c.status!=='pass')failures++;await page.keyboard.press('Escape');
  }
  if(screen==='incidents'){
    await page.getByRole('button',{name:'Resueltas',exact:true}).click();await page.getByRole('button',{name:'Abiertas',exact:true}).click();await page.getByRole('button',{name:'Resolver',exact:true}).click();await page.getByRole('dialog').waitFor();const r=await collectLayout(page,{screen,viewport,theme,stage:'resolve-preview'});console.log(JSON.stringify(r));if(r.status!=='pass')failures++;await page.keyboard.press('Escape');
  }
 }catch(e){failures++;console.log(JSON.stringify({screen,viewport,theme,status:'blocked',note:String(e.message).split('\n')[0]}));}
 }
 await ctx.close();
 }finally{await browser.close();}
}
if(failures)process.exitCode=1;
