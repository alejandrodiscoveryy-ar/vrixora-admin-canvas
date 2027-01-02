import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
const sql = readFileSync(new URL("../docs/branding/app_brand_assets_v1.candidate.sql",import.meta.url),"utf8");
const ui = readFileSync(new URL("../src/features/admin/AppBrandingCard.tsx",import.meta.url),"utf8");
const config = readFileSync(new URL("../src/features/admin/ConfiguracionSection.tsx",import.meta.url),"utf8");
test("Identidades independientes, recursos diferenciados y sin mutación del master heredado",()=>{
  assert.match(sql,/primary key \(project_id, app_key, asset_key\)/i);
  assert.match(sql,/b\.app_key = target_app_key/);
  assert.match(sql,/on conflict\(project_id,app_key,asset_key\)/i);
  assert.doesNotMatch(sql,/update public\.projects/i);
  assert.match(ui,/target_app_key: pending\.app, target_asset_key: pending\.key/);
  assert.match(ui,/expected_revision: pending\.revision/);
  assert.match(ui,/key === "exterior" \? "favicon" : "logo"/);
  assert.match(ui,/app === "vrixora" \? key === "exterior" \|\| key === "logo"/);
  assert.match(ui,/app === "cliente" \? key !== "mascot" : true/);
  assert.match(ui,/app === "cliente"\) return key === "exterior" \|\| key === "startup" \? CLIENT_ICON/);
  assert.match(config,/isMarketplaceReferralProgram \? <AppBrandingCard/);
});
test("Aislamiento de la escritura y recursos de Storage aprobados",()=>{
  assert.match(sql,/enable row level security/);
  assert.match(sql,/revoke all on app_private\.app_brand_assets_v1 from public, anon, authenticated/);
  assert.match(sql,/auth\.uid\(\) is null/);
  assert.match(sql,/require_project_permission\(target_project_id,'settings.manage'\)/);
  assert.match(sql,/require_project_owner\(target_project_id\)/);
  assert.match(sql,/o\.bucket_id='project-branding' and o\.name=target_object_path/);
  assert.match(sql,/BRAND_VARIANTS_INCOMPLETE/);
  assert.match(sql,/BRAND_REVISION_CHANGED/);
  assert.match(sql,/insert into public\.audit_events/);
  assert.match(sql,/revoke all on function public\.admin_save_app_brand_asset_v1\(uuid,text,text,text,bigint\) from public, anon/);
});
test("La carga y guardado requieren entrada explícita; el fallo conserva el recurso anterior",()=>{
  assert.match(ui,/Catálogo de marca aún no disponible/);
  assert.match(ui,/disabled=\{!canManage \|\| !assets\.isSuccess/);
  assert.match(ui,/Vista previa sin guardar/);
  assert.match(ui,/onClick=\{\(\) => save\.mutate\(pending\)\}/);
  assert.match(ui,/onClick=\{\(\) => setDraft\(null\)\}/);
  assert.match(ui,/legacyIcon/);
});
