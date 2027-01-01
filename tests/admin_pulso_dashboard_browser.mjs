import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { join } from "node:path";
import { mkdirSync } from "node:fs";
const require = createRequire(process.env.PULSE_PLAYWRIGHT_PACKAGE);
const { chromium } = require("playwright");
const browser = await chromium.launch({ headless: true });
const url = "http://127.0.0.1:4182/";
try {
  if (process.env.PULSE_VISUAL_SCREENSHOTS) mkdirSync(process.env.PULSE_VISUAL_SCREENSHOTS,{recursive:true});
  for (const theme of ["dark", "light"]) for (const width of [320, 390, 768, 1024, 1348, 1440]) {
    const page = await browser.newPage({ viewport: { width, height: 926 } });
    await page.goto(url);
    await page.evaluate(theme => document.documentElement.classList.toggle("dark", theme==="dark"),theme);
    await page.getByRole("heading",{name:"Resultado económico"}).waitFor();
    await page.getByText(new Intl.NumberFormat("es-ES").format(9876)+" CUP",{exact:true}).waitFor();
    await page.waitForFunction(()=>window.__pulseFixture.calls.radar===1 && window.__pulseFixture.calls.fleet===1 && window.__pulseFixture.calls.pulse===1);
    const operation = page.locator('[data-pulse-block="operation"]');
    const activity = page.locator('[data-pulse-block="activity"]');
    const finance = page.locator('[data-pulse-block="finance"]');
    const collections=finance.getByRole("region",{name:"Ingresos reales por comisiones de la agencia"});
    const direct=collections.getByRole("region",{name:"Comisiones por contratación directa"});
    await direct.getByText(/5,50 USD|5\.50 USD/,{exact:true}).waitFor();
    assert.match(await direct.innerText(),/9,50 USD|9\.50 USD/);
    assert.match(await direct.innerText(),/4,00 USD|4\.00 USD/);
    assert.match(await direct.innerText(),/sin cobro registrado/);
    assert.match(await collections.innerText(),/Total cobrado · equivalente CUP/);
    assert.match(await collections.innerText(),/15\.211,00 CUP|15211,00 CUP/);
    assert.match(await collections.innerText(),/elTOQUE/);
    const topupsInflow=collections.getByRole("region",{name:"Recargas recibidas · saldo aportado"});
    assert.match(await topupsInflow.innerText(),/35\.000,00 CUP|35000,00 CUP/);
    assert.match(await topupsInflow.innerText(),/No es ingreso por comisión/);
    assert.match(await collections.getByRole("region",{name:"Comisiones de carreras"}).innerText(),/9876,00 CUP|9\.876,00 CUP|9,876\.00 CUP/);

    assert.equal(await page.locator("[data-pulse-block]").count(),3);
    const working = operation.getByRole("link",{name:"Abrir Conductores trabajando en conductores"});
    assert.ok(await working.isVisible());
    assert.ok(await working.getByText("6",{exact:true}).isVisible());
    assert.ok(await working.getByText("5 con GPS reciente",{exact:true}).isVisible());
    assert.equal(await operation.getByText(/trabajando sin GPS reciente/i).count(),0);
    assert.equal(await operation.getByRole("link",{name:"Ver mapa",exact:true}).count(),0);
    assert.equal(await operation.getByRole("button",{name:"Ver mapa",exact:true}).count(),0);
    assert.ok(await operation.getByRole("heading",{name:"Conductores por modalidad"}).isVisible());
    assert.ok(await operation.getByRole("heading",{name:"Perfiles y promociones"}).isVisible());
    assert.ok(await operation.getByRole("link",{name:"Abrir Perfiles registrados en conductores"}).getByText("25",{exact:true}).isVisible());
    assert.equal(await page.getByText(/Cómo se cuenta|Detalle económico|Ver operaciones|Ver más: perfiles/).count(),0);
    assert.ok(await finance.getByRole("link",{name:"Abrir Comisiones generadas en operaciones liquidadas"}).isVisible());
    assert.ok(await finance.getByRole("link",{name:"Abrir Cobradas en dinero real en billeteras"}).isVisible());
    assert.ok(await finance.getByRole("link",{name:"Abrir Crédito pendiente de cobrar en Analítica, deuda actual"}).isVisible());
    assert.ok(await activity.getByRole("link",{name:"Abrir Carreras realizadas en trabajos"}).getByText("9",{exact:true}).isVisible());
    assert.ok(await finance.getByRole("link",{name:"Abrir Recargas por verificar en recargas"}).getByText(new Intl.NumberFormat("es-ES").format(7650)+" CUP",{exact:true}).isVisible());
    const layout = await page.evaluate(() => {
      const bounds = el => { const b = el.getBoundingClientRect(); return {x:b.x,y:b.y,w:b.width,h:b.height,overflow:el.scrollWidth>el.clientWidth,accent:getComputedStyle(el).borderLeftColor} };
      return { width: document.documentElement.scrollWidth, containerWidth:document.querySelector("[data-pulse-dashboard]").getBoundingClientRect().width, blocks: [...document.querySelectorAll("[data-pulse-block]")].map(bounds), cardOverflow: [...document.querySelectorAll("[data-metric-layout=pulse]")].filter(el=>el.getBoundingClientRect().width>0).some(el=>el.scrollWidth>el.clientWidth) };
    });
    assert.equal(layout.width,width);
    assert.ok(layout.blocks.every(x=>!x.overflow));
    assert.equal(new Set(layout.blocks.map(x=>x.accent)).size,3,"three block accents are distinguishable");
    assert.ok(!layout.cardOverflow);
    const [a,b,c] = layout.blocks;
    if (layout.containerWidth >= 1000) {
      assert.ok(Math.abs(a.y-b.y)<1 && a.x<b.x);
      assert.ok(c.y>=Math.max(a.y+a.h,b.y+b.h));
      assert.ok(c.w>a.w && c.w>b.w);
    } else { assert.ok(a.y<b.y && b.y<c.y); }
    console.log(`Actual Pulso ${theme} ${width}px: ${a.w.toFixed(1)}×${a.h.toFixed(1)}, ${b.w.toFixed(1)}×${b.h.toFixed(1)}, ${c.w.toFixed(1)}×${c.h.toFixed(1)}; three grouped blocks`);
    if (process.env.PULSE_VISUAL_SCREENSHOTS && [390,1348].includes(width)) await page.screenshot({path:join(process.env.PULSE_VISUAL_SCREENSHOTS,`three-blocks-${theme}-${width}.png`),fullPage:true});
    if (width===390 || width===1348) {
      const calls = await page.evaluate(()=>({...window.__pulseFixture.calls}));
      assert.deepEqual(calls,{radar:1,pulse:1,fleet:1});
      // The existing conductors KPI still navigates to its destination.
      await working.click();
      await page.waitForFunction(()=>window.__pulseFixture.getSearch().vista==="conductores" && window.__pulseFixture.getSearch().estadoConductor==="all");
      const assertFilter=async(key,value)=>{
        await page.waitForFunction(({key,value})=>JSON.parse(document.querySelector('[data-testid="destination-filters"]').textContent)[key]===value,{key,value});
        assert.equal(JSON.parse(await page.getByTestId("destination-filters").textContent())[key],value);
      };
      await assertFilter("driverFilter","");
      await activity.getByRole("button",{name:"Hoy",exact:true}).click();
      assert.ok(await activity.getByRole("link",{name:"Abrir Carreras realizadas en trabajos"}).getByText("1",{exact:true}).isVisible());
      await activity.getByRole("button",{name:"30 días",exact:true}).click();
      assert.ok(await activity.getByRole("link",{name:"Abrir Carreras realizadas en trabajos"}).getByText("30",{exact:true}).isVisible());
      await operation.getByRole("button",{name:/Pasajeros/}).click();
      await operation.getByRole("button",{name:/Autos/}).click();
      await operation.getByRole("button",{name:"Abrir ficha 360 de Conductor de prueba A"}).click();
      assert.equal(await page.getByTestId("selected-driver").textContent(),"synthetic-driver-a");
      await operation.getByRole("link",{name:"Abrir Perfiles habilitados en conductores activos"}).click();
      await page.waitForFunction(()=>window.__pulseFixture.getSearch().estadoConductor==="active");
      await assertFilter("driverFilter","active");
      await operation.getByRole("link",{name:"Abrir Esperando conductor en trabajos"}).click();
      await page.waitForFunction(()=>window.__pulseFixture.getSearch().estadoCarrera==="published");
      await assertFilter("jobFilter","published");
      await finance.getByRole("link",{name:"Abrir Comisiones generadas en operaciones liquidadas"}).click();
      await page.waitForFunction(()=>window.__pulseFixture.getSearch().estadoCarrera==="settled");
      await assertFilter("jobFilter","settled");
      await activity.getByRole("link",{name:"Abrir Carreras realizadas en trabajos"}).click();
      await page.waitForFunction(()=>window.__pulseFixture.getSearch().estadoCarrera==="all");
      await assertFilter("jobFilter","");
      await finance.getByRole("link",{name:"Abrir Cobradas en dinero real en billeteras"}).click();
      await page.waitForFunction(()=>window.__pulseFixture.getSearch().estadoBilletera==="all");
      await assertFilter("walletFilter","");
      await finance.getByRole("link",{name:"Abrir Crédito pendiente de cobrar en Analítica, deuda actual"}).click();
      await page.waitForFunction(()=>window.__pulseFixture.getPath().endsWith("/rendimiento"));
      await activity.getByRole("link",{name:"Abrir Clientes nuevos en clientes"}).click();
      await page.waitForFunction(()=>window.__pulseFixture.getSearch().ordenClientes==="recent");
      await assertFilter("customerSort","recent");
      await operation.getByRole("link",{name:"Abrir Incidencias abiertas en incidencias"}).click();
      await page.waitForFunction(()=>window.__pulseFixture.getSearch().estadoIncidencia==="open");
      await assertFilter("incidentFilter","open");
      assert.equal(await operation.getByText("Quitar filtro de vehículo",{exact:true}).count(),0);
      await finance.getByRole("link",{name:"Abrir Recargas por verificar en recargas"}).click();
      await page.waitForFunction(()=>window.__pulseFixture.getSearch().estadoRecarga==="requested");
      assert.deepEqual(await page.evaluate(()=>window.__pulseFixture.getSearch()),{vista:"recargas",estadoRecarga:"requested"});
      assert.deepEqual(await page.evaluate(()=>({...window.__pulseFixture.calls})),calls,"changing period and expanding fleet/details does not issue more reads");
    }
    await page.close();
  }
  const page = await browser.newPage({viewport:{width:390,height:844}});
  await page.goto(url+"?limited=1");
  await page.getByRole("heading",{name:"Operación ahora"}).waitFor();
  assert.equal(await page.locator('[data-pulse-block="finance"]').count(),0);
  assert.ok(await page.getByText("Para ver el histórico se requiere permiso de Analítica.",{exact:true}).isVisible());
  await page.waitForFunction(()=>window.__pulseFixture.calls.radar===1 && window.__pulseFixture.calls.fleet===1);
  assert.equal(await page.evaluate(()=>window.__pulseFixture.calls.pulse),0);
  await page.close();
} finally { await browser.close(); }
