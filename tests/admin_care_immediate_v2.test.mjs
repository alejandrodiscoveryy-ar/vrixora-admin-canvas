import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
const read=p=>readFileSync(new URL("../"+p,import.meta.url),"utf8");
const migration=read("supabase/migrations/20261226163000_marketplace_care_immediate_passengers_attestation.sql");
const gateway=read("supabase/functions/marketplace-map-admin-gateway/index.ts");
const ui=read("src/features/admin/MarketplaceCustomerCareWorkspace.tsx");
test("gated v2 route proof binds integer passenger count without breaking v1",()=>{
 assert.match(gateway,/operation === "care_route_verify_v1" \|\| operation === "care_route_verify_v2"/);
 assert.match(gateway,/admin_marketplace_care_attested_confirmation_ready/);
 assert.match(gateway,/Number\.isInteger\(requestedPassengers\)/);
 assert.match(gateway,/careV2 \? requestedPassengers as number : 1/);
 assert.match(gateway,/target_passenger_count: passengers/);
 assert.match(gateway,/care_immediate_v2: true, passenger_count: passengers/);
 assert.match(gateway,/passenger_count: passengers, care_immediate_v2: true/);
});
test("proof, quote, attested facts, and canonical publication carry actual count",()=>{
 assert.match(migration,/passenger_count integer/);
 assert.match(migration,/q\.passenger_count/);
 assert.match(migration,/v_previous\.passenger_count is distinct from v_proof\.passenger_count/);
 assert.match(migration,/v_proof\.passenger_count is distinct from v_quote\.passenger_count/);
 assert.match(migration,/coalesce\(v_quote\.passenger_count,1\)/);
 assert.match(migration,/v_passengers,\s*case when v_service='cargo'/);
 assert.match(migration,/CARE_IMMEDIATE_V2_ACCEPTANCE_REQUIRED/);
 assert.doesNotMatch(migration,/CREATE OR REPLACE FUNCTION (?:public\.accept_job|app_private\.accept_marketplace_job_core_v_schedule|app_private\.finish_marketplace_job_core|public\.create_marketplace_customer_request_v2)\(/);
});
test("actual evidence and correction use owner/admin gate and atomic linkage",()=>{
 assert.match(migration,/require_marketplace_care_manual_admin\(p_project\)/);
 assert.match(migration,/target_confirmed_facts is not true/);
 assert.match(migration,/confirmation_channel=channel,confirmation_evidence=evidence,acceptance_facts=app_private\.care_immediate_quote_facts\(q\)/);
 assert.match(migration,/perform public\.admin_supersede_marketplace_care_quote\(target_project_id,target_old_quote_id,\(q->>'id'\)::uuid,target_reason\)/);
 assert.match(migration,/q\.status='superseded'/);
 assert.match(migration,/DEPENDENCY_DRIFT/);
 assert.doesNotMatch(migration,/insert into app_private\.marketplace_care_immediate_v2_policy/i);
});
test("UI requires explicit count, real consent, no direct v2 publish and reopens saved values",()=>{
 assert.match(ui,/VITE_ENABLE_CARE_IMMEDIATE_PASSENGERS/);
 assert.match(ui,/Cantidad de pasajeros/);
 assert.match(ui,/target_passenger_count: passengerCount/);
 assert.match(ui,/admin_prepare_marketplace_care_corrected_quote/);
 assert.match(ui,/admin_confirm_marketplace_care_quote_attested/);
 assert.match(ui,/target_confirmed_facts: confirmedFacts/);
 assert.match(ui,/savedPassengerCount\(saved\)/);
 assert.match(ui,/Confirmo que el cliente aceptó realmente esta ruta/);
});

test("v2 natural acceptance has no client-side reference code; legacy remains exact and operator verifies actual contact",()=>{
 assert.match(ui,/!useImmediateV2 \? \["Referencia: " \+ whatsappQuote\.id\.slice\(0, 8\)\.toUpperCase\(\)\] : \[\]/);
 assert.match(ui,/Confirma este servicio respondiendo ACEPTO a este mensaje\./);
 assert.match(ui,/Si recibiste varias cotizaciones, indica también la ruta y el importe que aceptas\./);
 assert.match(ui,/\["Confirma este importe respondiendo ACEPTO y la referencia indicada\."\]/);
 assert.match(ui,/!useImmediateV2 && whatsappMode && whatsappQuote\.status === "sent"/);
 assert.match(ui,/if \(useImmediateV2 \|\| !whatsappQuote \|\| !quoteMatchesCurrent/);
 assert.match(ui,/Si fue por WhatsApp, comprobé el contacto y cuál cotización aceptó/);
 assert.match(ui,/CARE_BARE_ACCEPTANCE_AMBIGUOUS/);
 assert.match(ui,/CARE_BARE_ACCEPTANCE_REQUIRES_WHATSAPP_SENT/);
});
