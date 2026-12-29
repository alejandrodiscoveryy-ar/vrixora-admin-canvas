import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { mkdirSync } from "node:fs";
import { join } from "node:path";
const require = createRequire(process.env.PULSE_PLAYWRIGHT_PACKAGE);
const { chromium } = require("playwright");
const browser = await chromium.launch({ headless: true });
const out = process.env.PULSE_VISUAL_SCREENSHOTS;
if (out) mkdirSync(out, { recursive: true });
try {
  for (const width of [320, 390, 1440])
    for (const theme of ["light", "dark"]) {
      const ctx = await browser.newContext({ viewport: { width, height: 850 } });
      const page = await ctx.newPage();
      const blocked = [];
      await page.route("**/*", (route) => {
        const u = new URL(route.request().url());
        if (u.hostname !== "127.0.0.1") {
          blocked.push(u.hostname);
          return route.abort();
        }
        return route.continue();
      });
      const errors = [];
      page.on("pageerror", (e) => errors.push(e.message));
      await page.goto("http://127.0.0.1:4187/");
      await page.evaluate(
        (t) => document.documentElement.classList.toggle("dark", t === "dark"),
        theme,
      );
      const start = page.getByRole("button", { name: "Iniciar medición" });
      await start.waitFor();
      assert.equal(await start.isDisabled(), true);
      assert.deepEqual(await page.evaluate(() => window.probeCalls), []);
      assert.equal(await page.evaluate(() => document.documentElement.scrollWidth), width);
      if (out) await page.screenshot({ path: join(out, `capacity-probe-${width}-${theme}.png`) });
      await page.getByRole("checkbox").check();
      assert.equal(await start.isEnabled(), true);
      await start.click();
      const stop = page.getByRole("button", { name: "Detener" });
      await stop.waitFor();
      await page.waitForFunction(() => window.probeCalls.length === 1);
      await stop.click();
      await page.getByText(/Detenida:/).waitFor();
      assert.deepEqual(await page.evaluate(() => window.probeCalls), [
        "admin_get_system_health_v5",
      ]);
      assert.equal(await start.isDisabled(), true);
      assert.deepEqual(errors, []);
      await page.getByRole("checkbox").check();
      await start.click();
      await page.getByText(/Debe transcurrir media hora/).waitFor();
      assert.deepEqual(await page.evaluate(() => window.probeCalls), [
        "admin_get_system_health_v5",
      ]);
      assert.ok(
        blocked.every((h) => !h.includes("supabase")),
        "fixture must never attempt Supabase",
      );
      console.log(
        width,
        theme,
        "no overflow; default off; cancellation and cooldown verified; external requests blocked",
      );
      await ctx.close();
    }
} finally {
  await browser.close();
}
