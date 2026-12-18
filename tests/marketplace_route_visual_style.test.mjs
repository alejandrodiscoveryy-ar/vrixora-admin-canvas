import { readFileSync } from "node:fs";
import assert from "node:assert/strict";
import test from "node:test";

const read = (file) => readFileSync(new URL("../" + file, import.meta.url), "utf8");
const style = read("src/lib/marketplace-route-style.ts");
const operational = read("src/features/admin/MarketplaceOperationalMap.tsx");
const laboratory = read("src/features/admin/MarketplaceTestRouteMap.tsx");

test("recorridos comparten perfil luminoso y fino, sin cambiar semantica", () => {
  assert.match(style, /trip: "#FFD54A"/);
  assert.match(style, /pickup: "#28C7FF"/);
  assert.match(style, /activeWidth: 3\.5/);
  assert.match(style, /inactiveWidth: 2\.5/);
  assert.match(style, /borderWidth: 0\.5/);
  assert.match(style, /emissiveStrength: 1/);
  assert.match(style, /"line-emissive-strength": marketplaceRouteStyle.emissiveStrength/);
  for (const segment of ["pickup", "trip"]) {
    for (const selected of [true, false]) {
      assert.ok(operational.includes(`marketplaceRoutePaint("${segment}", ${selected})`));
    }
  }
  assert.ok(laboratory.includes('marketplaceRoutePaint("trip", true)'));
  assert.match(laboratory, /"line-dasharray": \[3, 2\]/);
  assert.match(operational, /"line-dasharray": \[2\.2, 1\.7\]/);
});

test("la alternativa estatica usa los mismos tonos sin cambiar geometria", () => {
  const gateway = read("supabase/functions/marketplace-map-admin-gateway/index.ts");
  assert.match(gateway, /routeColor = result.segment === "pickup" \? "28C7FF" : "FFD54A"/);
  assert.ok(gateway.includes("path-3+\${routeColor}-0.95("));
});
