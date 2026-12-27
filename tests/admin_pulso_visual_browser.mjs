import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { pathToFileURL } from "node:url";
import { mkdirSync } from "node:fs";
import { join } from "node:path";
const require = createRequire(process.env.PULSE_PLAYWRIGHT_PACKAGE);
const { chromium } = require("playwright");
const browser = await chromium.launch({ headless: true });
try {
  if (process.env.PULSE_VISUAL_SCREENSHOTS) mkdirSync(process.env.PULSE_VISUAL_SCREENSHOTS, {recursive:true});
  for (const theme of ["dark", "light"]) for (const width of [320, 390, 768, 1024, 1348, 1440]) {
    const page = await browser.newPage({ viewport: { width, height: 900 } });
    await page.goto(pathToFileURL(process.env.PULSE_VISUAL_HTML).href);
    await page.evaluate(({ theme, width }) => {
      document.documentElement.classList.toggle("dark", theme === "dark");
      // Reproduce the measured 1204px inner panel on Alejandro's 1348px desktop,
      // without depending on sidebar or browser chrome in a synthetic fixture.
      if (width === 1348) for (const el of document.querySelectorAll("#finance-before,#finance-after")) {
        el.style.width = "1204px";
        el.style.marginInline = "auto";
      }
    }, {theme,width});
    const result = await page.evaluate(() => {
      const compact = document.querySelector("#pulse");
      return {
        viewport: innerWidth, documentWidth: document.documentElement.scrollWidth,
        oldHeight: document.querySelector("#stacked").getBoundingClientRect().height,
        height: compact.getBoundingClientRect().height,
        columns: getComputedStyle(compact).gridTemplateColumns.split(" ").length,
        cards: [...compact.querySelectorAll("[data-metric-layout=pulse]")].map(x => ({
          overflow: x.scrollWidth > x.clientWidth, border: getComputedStyle(x).borderColor,
        })),
      };
    });
    assert.equal(result.documentWidth, width, "no page overflow");
    assert.equal(result.cards.length, 4);
    assert.ok(result.cards.every(card => !card.overflow), "no clipped metrics");
    assert.ok(result.height < result.oldHeight, "compact cards reduce height");
    assert.equal(result.columns, width < 351 ? 1 : width < 1024 ? 2 : 4);
    assert.ok(result.cards[0].border !== result.cards[3].border, "subtle accents use different tones");
    assert.ok(await page.locator("#pulse").getByText("1234567.89 CUP", { exact: true }).isVisible());
    console.log(width + "px: " + result.oldHeight + " → " + result.height + " px, " + result.columns + " columns");
    const finance = await page.evaluate(() => {
      const before = document.querySelector("#finance-before");
      const after = document.querySelector("#finance-after");
      const getCards = parent => [...parent.querySelectorAll("[data-metric-layout=pulse]")].map(x => {
        const rect = x.getBoundingClientRect();
        return { x: rect.x, y: rect.y, w: rect.width, h: rect.height, overflow: x.scrollWidth > x.clientWidth };
      });
      return {
        width: after.getBoundingClientRect().width,
        beforeHeight: before.getBoundingClientRect().height,
        afterHeight: after.getBoundingClientRect().height,
        original: getCards(before),
        updated: getCards(after),
        topupColumns: getComputedStyle(after.querySelector("[data-finance-topups]")).gridTemplateColumns.split(" ").length,
      };
    });
    assert.equal(finance.updated.length, 5);
    assert.ok(finance.updated.every(card => !card.overflow), "all finance card data fits");
    if (finance.width >= 850) {
      assert.ok(finance.updated.every(card => Math.abs(card.y-finance.updated[0].y) < 1), "five metrics occupy the same desktop row");
      assert.ok(finance.updated[3].w < finance.original[3].w * 0.6, "recharge no longer occupies half the row");
      assert.ok(finance.afterHeight < finance.beforeHeight, "desktop finance panel is shorter");
    } else if (finance.width >= 550) {
      assert.equal(finance.topupColumns, 3);
      assert.ok(finance.updated[3].w < finance.original[3].w * 0.8, "tablet recharge uses one-third of row");
    } else {
      assert.equal(finance.topupColumns, finance.width >= 300 ? 2 : 1);
      if (finance.width >= 300) {
        assert.ok(Math.abs(finance.updated[1].y-finance.updated[2].y) < 1, "collected and credit align side by side");
        assert.ok(Math.abs(finance.updated[3].y-finance.updated[4].y) < 1, "topups align side by side");
      }
    }
    for (const label of ["Comisiones generadas", "Crédito pendiente de cobrar", "Recargas por verificar", "7.650 CUP", "6 solicitudes · no ingresado", "35.000 CUP"]) {
      assert.ok(await page.locator("#finance-after").getByText(label,{exact:true}).isVisible(), "finance shows " + label);
    }
    console.log(theme + " " + width + "px finance: actual width " + finance.width + ", recharge card " + finance.original[3].w + " → " + finance.updated[3].w + " px, section height " + finance.beforeHeight + " → " + finance.afterHeight + " px");
    // Native help is keyboard/touch accessible. Verify collapsed content, then
    // expand and collapse via keyboard without changing values.
    const help = page.locator("#finance-after").getByText("Detalle económico", {exact:true});
    assert.equal(await page.locator("#finance-after details").getAttribute("open"), null);
    await help.focus();
    await help.press("Enter");
    assert.notEqual(await page.locator("#finance-after details").getAttribute("open"), null);
    await help.press("Enter");
    assert.equal(await page.locator("#finance-after details").getAttribute("open"), null);
    if (process.env.PULSE_VISUAL_SCREENSHOTS && [390,1348].includes(width)) {
      await page.locator("#finance-after").screenshot({path:join(process.env.PULSE_VISUAL_SCREENSHOTS, `finance-${theme}-${width}.png`)});
      await page.locator("#finance-before").screenshot({path:join(process.env.PULSE_VISUAL_SCREENSHOTS, `finance-before-${theme}-${width}.png`)});
    }
    await page.close();
  }
} finally { await browser.close(); }
