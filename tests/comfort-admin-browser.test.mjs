import assert from "node:assert/strict";
import { createRequire } from "node:module";
const require = createRequire(import.meta.url);
const { chromium } = require(process.env.PLAYWRIGHT_MODULE ?? "playwright");
const browser = await chromium.launch({
  headless: true,
  ...(process.env.CHROMIUM_PATH ? { executablePath: process.env.CHROMIUM_PATH } : {}),
  args: ["--no-sandbox"],
});
const url = "http://127.0.0.1:4186";
const calls = (page) => page.evaluate(() => window.comfortFixtureCalls);
const mutations = async (page) => (await calls(page)).filter((x) => /_set_|_publish_/.test(x.name));
try {
  for (const theme of ["light","dark"]) {
    for (const width of [390,1440]) {
      const page = await browser.newPage({ viewport: { width, height: 844 } });
      await page.goto(url + "?theme=" + theme);
      await page.getByRole("button",{name:"Homologación Confort"}).click();
      await page.getByText("Sin homologación aprobada").waitFor();
      assert.equal(await page.getByRole("button",{name:"Revisar y homologar"}).isEnabled(), false);
      await page.getByLabel("Foto real del automóvil revisada").check();
      await page.getByLabel("Marca, modelo y año revisados; aspecto moderno").check();
      await page.getByLabel("Buen estado visual aparente").check();
      await page.getByLabel("Motivo de homologación").fill("Evaluación visual del auto de prueba.");
      await page.getByRole("button",{name:"Revisar y homologar"}).click();
      assert.equal((await mutations(page)).length, 0);
      await page.getByRole("button",{name:"Confirmar cambio"}).click();
      await page.getByText("Homologación visual aprobada").waitFor();
      const [approved] = await mutations(page);
      assert.equal(approved.args.target_approved,true);
      assert.deepEqual(approved.args.target_checks,{evidence_type:"visual_review",photo_reviewed:true,model_year_reviewed:true,visually_good_condition:true,expected_brand:"Auto de prueba",expected_model:"Modelo visual",expected_year:2020,expected_photo_asset_id:"00000000-0000-4000-8000-000000000123",expected_owner_user_id:"00000000-0000-4000-8000-000000000124"});
      await page.getByLabel("Motivo de revocación").fill("Revocación visual de prueba.");
      await page.getByRole("button",{name:"Revocar homologación"}).click();
      await page.getByRole("button",{name:"Confirmar cambio"}).click();
      await page.getByText("Sin homologación aprobada").waitFor();
      assert.equal((await mutations(page))[1].args.target_approved,false);
      await page.getByRole("button",{name:"Configurar Confort"}).click();
      await page.getByText("Sin configurar",{exact:true}).waitFor();
      assert.equal(await page.getByLabel("Precio base",{exact:true}).inputValue(),"");
      assert.equal(await page.getByRole("button",{name:"Revisar tarifa aprobada"}).isEnabled(),false);
      await page.getByLabel("Precio base",{exact:true}).fill("1.25");
      await page.getByLabel("Precio mínimo",{exact:true}).fill("3");
      await page.getByLabel("Por kilómetro",{exact:true}).fill("1.10");
      await page.getByLabel("Pasajero adicional",{exact:true}).fill("0");
      await page.getByLabel("Parada adicional",{exact:true}).fill("0");
      await page.getByRole("button",{name:"Revisar tarifa aprobada"}).click();
      assert.equal((await mutations(page)).length,2);
      await page.getByRole("button",{name:"Confirmar",exact:true}).click();
      await page.getByText("Configurada · pendiente de activación").waitFor();
      assert.equal(await page.getByRole("button",{name:"Habilitar Confort"}).isEnabled(),false);
      assert.equal((await mutations(page)).length,3);
      assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),true);
      console.log("PASS",theme,width,"px: aprobación/revocación, borrador de tarifa, bloqueo dark launch; sin overflow");
      await page.close();
    }
  }
  const missing=await browser.newPage();
  await missing.goto(url+"?evidence=missing");
  await missing.getByRole("button",{name:"Homologación Confort"}).click();
  await missing.getByText("Completa o verifica marca, modelo, año y foto visible antes de homologar.",{exact:false}).waitFor();
  for(const name of ["Foto real del automóvil revisada","Marca, modelo y año revisados; aspecto moderno","Buen estado visual aparente"]) await missing.getByLabel(name).check();
  await missing.getByLabel("Motivo de homologación").fill("No corresponde homologar.");
  assert.equal(await missing.getByRole("button",{name:"Revisar y homologar"}).isEnabled(),false);
  assert.equal((await mutations(missing)).length,0);
  await missing.close();
  const read=await browser.newPage();
  await read.goto(url+"?role=read");
  assert.equal(await read.getByRole("button",{name:"Homologación Confort"}).count(),0);
  await read.getByRole("button",{name:"Configurar Confort"}).click();
  await read.getByText("Solo lectura:",{exact:false}).waitFor();
  assert.equal(await read.getByRole("button",{name:"Habilitar Confort"}).count(),0);
  assert.equal((await mutations(read)).length,0);
  await read.close();
  const error=await browser.newPage();
  await error.goto(url+"?error=schema");
  await error.getByRole("button",{name:"Configurar Confort"}).click();
  await error.getByText("No se pudo consultar Confort. La edición y la publicación están bloqueadas.").waitFor();
  assert.equal(await error.getByRole("button",{name:"Habilitar Confort"}).count(),0);
  assert.equal((await mutations(error)).length,0);
  await error.close();
  console.log("PASS falta evidencia, rol lectura, RPC ausente: sin mutaciones");
} finally { await browser.close(); }
