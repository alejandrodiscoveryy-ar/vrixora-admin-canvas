import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {isPublishedCareComfort,isExactComfortPrice,isExactComfortProof} from "../src/lib/marketplace-care-comfort.mjs";
const settings={enabled:true,ready:true,runtime_certified:true,tariff_active:true,eligible_count:1};
const catalog=[{service_code:"passenger",vehicle_category_code:"light_car"},{service_code:"passenger",vehicle_category_code:"comfort"}];

test("exact capability: server certified, configured active tariff and eligible car plus published alias",()=>{
 assert.equal(isPublishedCareComfort(settings,catalog),true);
 for(const [key,value] of [["enabled",false],["ready",false],["runtime_certified",false],["tariff_active",false],["eligible_count",0],["eligible_count","1"],["enabled","true"]]) {
  assert.equal(isPublishedCareComfort({...settings,[key]:value},catalog),false);
 }
 assert.equal(isPublishedCareComfort(settings,[catalog[0]]),false,"legacy catalog Auto cannot bless Confort");
 assert.equal(isPublishedCareComfort(settings,[{service_code:"cargo",vehicle_category_code:"comfort"}]),false);
 assert.equal(isPublishedCareComfort(null,catalog),false);
});

test("quote is CUP, exact independent commercial code and positive amount, never inferred from Auto",()=>{
 const quote={currency:"CUP",pricing_vehicle_category_code:"comfort",pricing_breakdown:{vehicle_category_code:"comfort"},recommended_price:3000};
 assert.equal(isExactComfortPrice(quote),true);
 for(const wrong of [{...quote,currency:"USD"},{...quote,pricing_vehicle_category_code:"light_car"},{...quote,pricing_breakdown:{vehicle_category_code:"light_car"}},{...quote,recommended_price:"3000"},{...quote,recommended_price:0},{...quote,recommended_price:NaN}]) assert.equal(isExactComfortPrice(wrong),false);
 assert.equal(isExactComfortPrice({recommended_price:3000}),false);
});

test("verified route proof binds exact commercial code, immediate V2, CUP and actual passengers",()=>{
 const proof={vehicle_category_code:"comfort",currency:"CUP",care_immediate_v2:true,passenger_count:3};
 assert.equal(isExactComfortProof(proof,3),true);
 for(const wrong of [{...proof,vehicle_category_code:"light_car"},{...proof,care_immediate_v2:false},{...proof,currency:"USD"},{...proof,passenger_count:1}]) assert.equal(isExactComfortProof(wrong,3),false);
 assert.equal(isExactComfortProof(proof,null),false);
});

const read=p=>readFileSync(new URL("../"+p,import.meta.url),"utf8");
const ui=read("src/features/admin/MarketplaceCustomerCareWorkspace.tsx");
const gateway=read("supabase/functions/marketplace-map-admin-gateway/index.ts");
test("actual Asistencia entry only accepts Comfort from new catalog + project settings + same-session V2",()=>{
 assert.match(ui,/useImmediateV2 && service === "passenger"/);
 assert.match(ui,/admin_get_marketplace_comfort_settings/);
 assert.match(ui,/list_marketplace_published_modalities_v2/);
 assert.match(ui,/before\.data\.session\?\.user\?\.id !== actor/);
 assert.match(ui,/after\.data\.session\?\.user\?\.id === actor && isPublishedCareComfort/);
 assert.match(ui,/comfort_client_capable: true/);
 assert.match(ui,/isComfort && !isExactComfortPrice\(priced\)/);
 assert.equal((ui.match(/isComfort && !isExactComfortProof\(verified\?\.data, passengerCount\)/g) ?? []).length,2);
 assert.match(ui,/if \(isComfort\) throw new Error\("CARE_COMFORT_UNAVAILABLE"\);\s*return rpc<Published>\("admin_publish_marketplace_care_job"/);
 assert.match(ui,/if \(isComfort\) \{\s*if \(manualPriceMode\) throw new Error\("CARE_COMFORT_AUTO_PRICING_ONLY"\)/);
 assert.match(ui,/maySchedule && !isComfort \? \(/);
 assert.match(ui,/mayOpenScheduling && !isComfort \? <MarketplaceOpenScheduledOffersPanel/);
 assert.match(ui,/saved\.vehicle_category_code === "comfort" && \(/);
});

test("verified gateway only extends immediate passenger V2 care; standard test/scheduled allowlists unchanged",()=>{
 const care=gateway.slice(gateway.indexOf('if (operation === "care_route_verify_v1"'),gateway.indexOf('if (operation === "test_lab_create_v3")'));
 assert.match(care,/comfort && careV2 && serviceCode === "passenger"/);
 assert.match(care,/admin_marketplace_care_attested_confirmation_ready/);
 assert.match(care,/list_marketplace_published_modalities_v2/);
 assert.match(care,/quoted\?\.pricing_vehicle_category_code !== "comfort"/);
 assert.match(care,/quoted\?\.pricing_breakdown\?\.vehicle_category_code !== "comfort"/);
 assert.match(care,/quoted\?\.currency !== "CUP"/);
 assert.match(care,/vehicle_category_code: vehicleCode/);
 assert.match(care,/comfort \? \{ vehicle_category_code: "comfort", currency: "CUP" \}/);
 const outside=gateway.slice(0,gateway.indexOf('if (operation === "care_route_verify_v1"'))+gateway.slice(gateway.indexOf('if (operation === "test_lab_create_v3")'));
 assert.doesNotMatch(outside,/const comfort = vehicleCode/);
});
