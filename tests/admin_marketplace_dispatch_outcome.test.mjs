import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
const read = (p) => readFileSync(new URL("../" + p, import.meta.url), "utf8");
const ui = read("src/features/admin/MarketplaceSection.tsx");
const migration = read("supabase/migrations/20261207115000_marketplace_dispatch_outcome.sql");
test("una deduplicación no equivale a cero elegibles y una fase no equivale a falta de candidatos", () => {
  assert.match(migration, /when enqueued_count>0 then 'enqueued'/);
  assert.match(migration, /when v_dispatch_eligible_count>0 then 'already_enqueued'/);
  assert.match(migration, /when jsonb_array_length\(v_candidates\)>0 then 'not_yet_eligible'/);
  assert.match(migration, /else 'no_eligible_candidates'/);
  assert.match(ui, /dispatchOutcome\.data\?\.outcome === "no_eligible_candidates"/);
});
test("consulta protegida y limitada a la publicación actual; no se infieren datos históricos", () => {
  assert.match(migration, /require_project_permission\(target_project_id, 'marketplace.view'\)/);
  assert.match(migration, /t\.last_dispatch_outcome_publication_at=coalesce\(j\.published_at,j\.created_at\)/);
  assert.match(ui, /Motivo no registrado/);
  assert.match(ui, /actual\.every\(\(item\) => item\.deliveryStatus === "failed"\)/);
  assert.match(ui, /recipients\.data\?\.length === 0/);
});
