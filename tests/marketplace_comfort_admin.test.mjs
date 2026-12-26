import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import {
  canEnableComfort,
  comfortChecksComplete,
  emptyComfortChecks,
  emptyComfortTariff,
  parseComfortTariff,
} from "../src/lib/marketplace-comfort.ts";

test("sin revisión explícita no se puede homologar por defecto", () => {
  const checks = emptyComfortChecks();
  assert.deepEqual(checks, { photo_reviewed: false, model_year_reviewed: false, visually_good_condition: false });
  assert.equal(comfortChecksComplete(checks), false);
  checks.photo_reviewed = checks.model_year_reviewed = true;
  assert.equal(comfortChecksComplete(checks), false);
  checks.visually_good_condition = true;
  assert.equal(comfortChecksComplete(checks), true);
});

test("borrador vacío: no se inventan tarifas ni ceros", () => {
  assert.equal(parseComfortTariff(emptyComfortTariff()), null);
  const draft = {base_price_usd:"0", minimum_price_usd:"2", per_km_price_usd:"1,1", per_extra_passenger_price_usd:"0", per_stop_price_usd:"0.30"};
  assert.deepEqual(parseComfortTariff(draft), {base_price_usd:0, minimum_price_usd:2, per_km_price_usd:1.1, per_extra_passenger_price_usd:0, per_stop_price_usd:0.3});
  assert.equal(parseComfortTariff({...draft, base_price_usd:"1.23450"})?.base_price_usd, 1.2345);
  for (const invalid of ["", "-1", "1e4", "0", "NaN", "Infinity"]) {
    assert.equal(parseComfortTariff({...draft, per_km_price_usd: invalid}), null);
  }
});

test("la activación exige certificación de servidor, tarifa activa y autos elegibles", () => {
  const state = {enabled:false, ready:true, runtime_certified:true, tariff_active:true, eligible_count:1};
  assert.equal(canEnableComfort(state), true);
  for (const [key, value] of [["enabled",true],["ready",false],["runtime_certified",false],["tariff_active",false],["eligible_count",0],["eligible_count",null],["eligible_count","1"]]) {
    assert.equal(canEnableComfort({...state,[key]:value}), false, key);
  }
});

test("entrada oficial 360 solo ofrece homologación por automóvil; centro de precios no reusa Auto", () => {
  const driver = readFileSync(new URL("../src/features/admin/MarketplaceDriver360Record.tsx", import.meta.url), "utf8");
  const pricing = readFileSync(new URL("../src/features/admin/MarketplacePricingSection.tsx", import.meta.url), "utf8");
  const care = readFileSync(new URL("../src/features/admin/MarketplaceCustomerCareWorkspace.tsx", import.meta.url), "utf8");
  assert.match(driver,/canManageDriver && item\.vehicle\.categoryCode === "light_car"/);
  assert.match(driver,/<MarketplaceVehicleComfortReview[\s\S]+?vehicleId=\{item\.vehicle\.id\}/);
  assert.match(pricing,/selectedService === "passenger" \? \(\s*<MarketplaceComfortPricingPanel/);
  assert.match(pricing,/canManage=\{permissions\.includes\("marketplace\.pricing\.manage"\)\}/);
  // Initial administrative phase must not add Confort as an ordinary physical category.
  assert.match(pricing,/const passengerCategories = \["light_car", "bicitaxi", "motorcycle", "tricycle"\]/);
  assert.match(care,/const COMFORT_OPTION = \{ value: "comfort" as const/);
  assert.match(care,/\(comfortAvailable \|\| isComfort\) \? <option/);
  assert.doesNotMatch(care,/const VEHICLES[\s\S]*?\{ value: "light_car", label: "Auto" \},\s*\{ value: "comfort"/);
});

test("los RPC y comprobaciones independientes no llaman a las mutaciones de Auto", () => {
  const vehicle = readFileSync(new URL("../src/features/admin/MarketplaceVehicleComfortReview.tsx", import.meta.url), "utf8");
  const pricing = readFileSync(new URL("../src/features/admin/MarketplaceComfortPricingPanel.tsx", import.meta.url), "utf8");
  assert.match(vehicle,/admin_get_marketplace_vehicle_comfort/);
  assert.match(vehicle,/admin_set_marketplace_vehicle_comfort/);
  assert.match(vehicle,/evidence_type: "visual_review"/);
  assert.match(vehicle,/expected_photo_asset_id: photoAssetId/);
  assert.match(vehicle,/expected_owner_user_id: driverUserId/);
  assert.match(readFileSync(new URL("../src/features/admin/MarketplaceDriver360Record.tsx", import.meta.url), "utf8"),/photoAssetId=\{media\?\.vehiclePhotoAssetIds\?\.\[item\.vehicle\.id\] \?\? null\}/);
  assert.doesNotMatch(vehicle,/admin_update_marketplace_driver_vehicle_full/);
  assert.match(pricing,/admin_publish_marketplace_comfort_tariff/);
  assert.match(pricing,/admin_set_marketplace_comfort_enabled/);
  assert.doesNotMatch(pricing,/savePricingTariff|setModalityVisibility|admin_publish_marketplace_pricing_tariff/);
});

test("el gateway autorizado devuelve el identificador ligado a la URL; no se mezclan respuestas", () => {
  const gateway=readFileSync(new URL("../supabase/functions/marketplace-map-admin-gateway/index.ts",import.meta.url),"utf8");
  const media=readFileSync(new URL("../src/lib/marketplace-map.ts",import.meta.url),"utf8");
  const section=readFileSync(new URL("../src/features/admin/MarketplaceSection.tsx",import.meta.url),"utf8");
  assert.match(gateway,/photo_url: photoUrl,\s*\/\/[^\n]+\n\s*photo_asset_id: photoUrl \? assetId : null/);
  assert.match(media,/vehiclePhotoAssetIds\[vehicleId\] = nullableString\(vehicle.photo_asset_id\)/);
  assert.match(section,/selected\?\.vehiclePhotos\[vehicleId\] !== undefined\s*\? selected\.vehiclePhotoAssetIds\?\.\[vehicleId\] \?\? null/);
});
