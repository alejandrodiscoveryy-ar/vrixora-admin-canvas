import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";

const gateway = readFileSync("supabase/functions/marketplace-map-admin-gateway/index.ts", "utf8");
const proof = readFileSync("docs/security/marketplace-scheduled-route-proof-candidate.sql", "utf8");
const start = gateway.indexOf('if (operation === "care_scheduled_route_verify_v1")');
const end = gateway.indexOf('if (operation === "care_route_verify_v1"', start);
const route = gateway.slice(start, end);

test("programar verifica geometría persistida, sin aceptar coordenadas del navegador", () => {
  assert.ok(start > 0 && end > start);
  assert.match(route, /userClient\.auth\.getUser/);
  assert.match(route, /userClient\.rpc\(\s*"admin_marketplace_scheduled_route_points"/);
  assert.match(route, /const origin = points\.origin_lng/);
  assert.doesNotMatch(route, /body\?\.(target_origin_point|target_destination_point|distance|price)/);
  assert.match(route, /if \(points\.verified_route_id\)/);
});

test("la prueba de ruta no cotiza, acepta, publica ni despacha", () => {
  assert.match(route, /serviceClient\.rpc\(\s*delegated \? "service_record_vrixora_delegated_scheduled_route_v1" : "service_record_marketplace_scheduled_route"/);
  assert.doesNotMatch(route, /preview_marketplace_customer_quote|publish_marketplace|accept_job|notification_outbox/);
  assert.doesNotMatch(proof, /public\.(jobs|wallets|marketplace_notification_outbox)\b/);
});

test("solo service_role puede escribir la prueba y operador habilitado puede consultar", () => {
  assert.match(proof, /enable row level security/);
  assert.match(proof, /marketplace_scheduled_admin_actor\(p_project_id\)/);
  assert.match(proof, /marketplace_scheduled_assignments_enabled\(p_project_id\)/);
  assert.match(proof, /revoke all on function public\.service_record_marketplace_scheduled_route[^;]+from public,anon,authenticated/);
  assert.match(proof, /grant execute on function public\.service_record_marketplace_scheduled_route[^;]+to service_role/);
  assert.match(proof, /foreign key \(project_id, reservation_id\)/);
});
