import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { pathToFileURL } from "node:url";
const require = createRequire(process.env.PULSE_PLAYWRIGHT_PACKAGE);
const { chromium } = require("playwright");
const browser = await chromium.launch({ headless: true });
try {
  for (const width of [320, 390, 768, 1024, 1440]) {
    const page = await browser.newPage({ viewport: { width, height: 900 } });
    await page.goto(pathToFileURL(process.env.PULSE_VISUAL_HTML).href);
    const result = await page.evaluate(() => {
      const compact = document.querySelector("#pulse");
      return {
        viewport: innerWidth, documentWidth: document.documentElement.scrollWidth,
        oldHeight: document.querySelector("#stacked").getBoundingClientRect().height,
        height: compact.getBoundingClientRect().height,
        columns: getComputedStyle(compact).gridTemplateColumns.split(" ").length,
        cards: [...compact.querySelectorAll("[data-metric-layout=pulse]")].map(x => ({
          overflow: x.scrollWidth > x.clientWidth, background: getComputedStyle(x).backgroundColor,
        })),
      };
    });
    assert.equal(result.documentWidth, width, "no page overflow");
    assert.equal(result.cards.length, 4);
    assert.ok(result.cards.every(card => !card.overflow), "no clipped metrics");
    assert.ok(result.height < result.oldHeight, "compact cards reduce height");
    assert.equal(result.columns, width < 351 ? 1 : width < 1024 ? 2 : 4);
    assert.ok(result.cards[0].background !== result.cards[3].background, "subtle accents use different tones");
    assert.ok(await page.locator("#pulse").getByText("1234567.89 CUP", { exact: true }).isVisible());
    console.log(width + "px: " + result.oldHeight + " → " + result.height + " px, " + result.columns + " columns");
    await page.close();
  }
} finally { await browser.close(); }
