import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
const s = readFileSync(new URL("../src/features/admin/AdminOperationalAlerts.tsx", import.meta.url), "utf8");

test("carrera nueva, llegada y cancelación tienen tonos diferentes", () => {
  const tone = s.slice(s.indexOf("function tone("), s.indexOf("function dateLabel("));
  const melodies = [...tone.matchAll(/\[(\d+(?:, \d+)*)\]/g)].map((m) => m[1]);
  assert.equal(melodies.length, 6);
  assert.equal(new Set(melodies).size, 6);
  assert.match(s, /id: arrivalKey, kind: "arrival"/);
  assert.match(s, /message\.kind === "admin_marketplace_cancellation" \? "cancellation"/);
  assert.match(s, /message\.kind === "admin_marketplace_pickup" \? "arrival"/);
});

test("salud no cae en alta de conductor y la muestra respeta el silencio", () => {
  assert.match(s, /"job", "health", "driver"/);
  assert.match(s, /if \(sound\) ring\(sound\)/);
  assert.match(s, /disabled=\{!soundEnabled\} onClick=\{\(\) => ring\(kind\)\}/);
});
