import { readFileSync } from "node:fs";
import { test } from "node:test";
import assert from "node:assert/strict";
const load = path => readFileSync(new URL("../" + path, import.meta.url), "utf8");
const doc = load("docs/MANUAL_VRIXORA_PROCEDIMIENTOS.md");
const sql = load("supabase/migrations/20261226181000_admin_tuktuk_procedure_manual.sql");
const ui = load("src/features/admin/TuktukManualSection.tsx");
const route = load("src/routes/admin.proyectos.$id.$section.tsx");
const chrome = load("src/routes/admin.tsx");
test("Canonical manual equals private SQL document byte-for-byte", () => {
  assert.equal(sql.match(/\$manual\$([\s\S]+?)\$manual\$/)?.[1], doc);
  assert.match(doc, /Versión 1\.0/);
  assert.match(doc, /Historial de revisiones/);
});
test("Sidebar, direct route and backend all restrict manual", () => {
  assert.match(chrome, /item.slug === "manual-procedimientos" && !manualAllowed/);
  assert.match(route, /"manual-procedimientos": "settings.manage"/);
  assert.match(route, /project.slug === "tuktuk-control" \? <TuktukManualSection/);
  assert.match(sql, /auth.uid\(\)\) IS NOT NULL/);
  assert.match(sql, /p.id = target_project_id AND p.slug = 'tuktuk-control'/);
  assert.match(sql, /is_project_owner\(target_project_id\)[\s\S]+is_project_administrator\(target_project_id\)/);
  assert.equal([...sql.matchAll(/REVOKE ALL ON FUNCTION/g)].length, 4);
  assert.equal([...sql.matchAll(/FROM PUBLIC, anon, authenticated;/g)].length, 4);
  assert.match(sql, /CASE WHEN app_private.admin_can_read_tuktuk_manual_v1/);
});
test("No markdown body in UI bundle or arbitrary HTML", () => {
  assert.doesNotMatch(ui, /dangerouslySetInnerHTML|innerHTML|MANUAL_VRIXORA_PROCEDIMIENTOS|localStorage/);
  assert.match(ui, /admin_get_tuktuk_manual_v1/);
  assert.match(ui, /projectId, user\?\.id/);
  assert.match(ui, /gcTime: 0/);
  assert.match(ui, /aria-label="Buscar en el manual"/);
});
