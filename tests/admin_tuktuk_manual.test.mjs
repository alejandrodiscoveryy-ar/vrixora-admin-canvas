import { readFileSync, existsSync } from "node:fs";
import { test } from "node:test";
import assert from "node:assert/strict";
const load = path => readFileSync(new URL("../" + path, import.meta.url), "utf8");
const sql = load("supabase/migrations/20261226181000_admin_tuktuk_procedure_manual.sql");
const ui = load("src/features/admin/TuktukManualSection.tsx");
const route = load("src/routes/admin.proyectos.$id.$section.tsx");
const chrome = load("src/routes/admin.tsx");
test("Public source contains only private storage contract and checked hash, no seeded text", () => {
  assert.equal(existsSync(new URL("../docs/MANUAL_VRIXORA_PROCEDIMIENTOS.md", import.meta.url)), false);
  assert.match(sql, /content_sha256 = encode\(sha256\(convert_to\(markdown,'UTF8'\)\),'hex'\)/);
  assert.match(sql, /ENABLE ROW LEVEL SECURITY/);
  assert.match(sql, /REVOKE ALL ON TABLE[\s\S]+FROM PUBLIC, anon, authenticated/);
  assert.doesNotMatch(sql, /INSERT INTO|\$manual\$|Manual interno de procedimientos de Vrixora/);
});
test("Sidebar, direct route and backend all restrict manual", () => {
  assert.match(chrome, /item.slug === "manual-procedimientos" && !manualAllowed/);
  assert.match(route, /"manual-procedimientos": "settings.manage"/);
  assert.match(route, /project.slug === "tuktuk-control" \? <TuktukManualSection/);
  assert.match(sql, /auth.uid\(\)\) IS NOT NULL/);
  assert.match(sql, /p.id = target_project_id AND p.slug = 'tuktuk-control'/);
  assert.match(sql, /is_project_owner\(target_project_id\)[\s\S]+is_project_administrator\(target_project_id\)/);
  assert.equal([...sql.matchAll(/REVOKE ALL ON FUNCTION/g)].length, 4);
  assert.match(sql, /v.project_id = target_project_id[\s\S]+AND app_private.admin_can_read_tuktuk_manual_v1/);
});
test("No markdown body in UI bundle or arbitrary HTML", () => {
  assert.doesNotMatch(ui, /dangerouslySetInnerHTML|innerHTML|MANUAL_VRIXORA_PROCEDIMIENTOS|localStorage/);
  assert.match(ui, /admin_get_tuktuk_manual_v1/);
  assert.match(ui, /projectId, user\?\.id/);
  assert.match(ui, /gcTime: 0/);
  assert.match(ui, /aria-label="Buscar en el manual"/);
});
