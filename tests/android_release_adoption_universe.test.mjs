import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";

const read = (path) => readFileSync(new URL("../" + path, import.meta.url), "utf8");
const ui = read("src/features/admin/AppReleaseSettingsCard.tsx");
const sql = read("supabase/migrations/20261205180000_tuktuk_android_adoption_universe.sql");

test("Adoption includes licensed accounts without driver profiles while preserving project permissions", () => {
  assert.match(sql, /v_user uuid := auth.uid\(\)/);
  assert.match(sql, /l.project_id = target_project_id and l.user_id = v_user/);
  assert.match(sql, /PROJECT_USER_REQUIRED/);
  assert.match(sql, /require_project_permission\(target_project_id, 'settings.view'\)/);
  assert.match(sql, /select user_id from public.licenses[\s\S]*?union[\s\S]*?select user_id from public.driver_profiles/);
  assert.match(sql, /left join public.driver_profiles/);
  assert.match(sql, /group by grouping sets/);
  assert.match(sql, /'universe', v_universe/);
  assert.match(sql, /'active_drivers', v_total/);
});

test("UI defaults to all accounts and distinguishes token evidence from version reports", () => {
  assert.match(ui, /setAdoptionScope\] = useState<string>\("all"\)/);
  assert.match(ui, /Sin perfil de conductor/);
  assert.match(ui, /Usuarios vinculados al proyecto/);
  assert.match(ui, /Con licencia vigente/);
  assert.match(ui, /Un token no confirma una instalación/);
  assert.match(ui, /Vista de agencia únicamente/);
  assert.match(ui, /Notificaciones enviadas · universo Android/);
  assert.match(sql, /'30 days'/);
  assert.doesNotMatch(sql, /create or replace function public.admin_send_android_app_update_v2/);
});

test("Details load only on demand and notification targeting remains a deliberate action", () => {
  const details = read("supabase/migrations/20261205183000_tuktuk_android_adoption_details.sql");
  const audience = read("supabase/migrations/20261205183100_tuktuk_android_notification_audience_v2.sql");
  assert.match(ui, /enabled: canManage && detailFilter !== null/);
  assert.match(ui, /refetchOnWindowFocus: false/);
  assert.match(ui, /openDetails\("unknown_android"\)/);
  assert.match(ui, /Cerrar detalle/);
  assert.match(ui, /Confirmar envío/);
  assert.match(ui, /remaining_users/);
  assert.match(details, /'settings.manage'/);
  assert.match(details, /limit 501/);
  assert.match(audience, /t.app_scope='client'/);
  assert.match(audience, /d.status='suspended'/);
  assert.match(audience, /i.installed_build>=build/);
  assert.match(audience, /on conflict \(project_id, user_id, kind, dedupe_key\) do nothing/);
  assert.match(audience, /'target_audience', 'client'/);
});
