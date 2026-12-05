import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";

const read = (path) => readFileSync(new URL("../" + path, import.meta.url), "utf8");
const release = read("src/features/admin/AppReleaseSettingsCard.tsx");
const settings = read("src/features/admin/ConfiguracionSection.tsx");

test("Android section no longer duplicates the giant settings snapshot", () => {
  assert.match(settings, /visibleSection === "application" \? \(/);
  assert.doesNotMatch(settings, /aria-label="Cambiar sección de ajustes"/);
  assert.match(settings, /visibleSection !== "application" (?:\?|&&) \(/);
  assert.match(settings, /showExtraAppSettings/);
  assert.match(settings, /aria-controls="app-extra-settings"/);
  assert.match(settings, /Atención: mantenimiento activo/);
  assert.doesNotMatch(settings, /Panel independiente/);
});

test("Premium update status explains release, delivery, adoption, and next action", () => {
  for (const word of [
    "Versión Android publicada", "Actualización obligatoria",
    "Notificaciones enviadas", "Instalaciones verificadas",
    "Enviado no significa instalado", "Sin datos no significa sin actualizar",
    "Sin información de instalación",
    "2. Preparar versión", "Avisar a los usuarios Android",
    "Usar sugerencia", "Ya notificados"
  ]) assert.ok(release.includes(word), word);
  assert.match(release, /lg:grid-cols-2/);
  assert.match(release, /role="progressbar"/);
  assert.match(release, /aria-expanded=\{editorOpen\}/);
});

test("The UI preserves release business actions and deduplicated push workflow", () => {
  assert.match(release, /admin_save_app_release_policy/);
  assert.match(release, /admin_send_android_app_update_v2/);
  assert.match(release, /admin_get_driver_android_adoption/);
  assert.match(release, /admin_get_android_update_delivery_v2/);
  assert.match(release, /query\.data\.latest_version/);
  assert.match(release, /TUKTUK_CONDUCTOR_PLAY_URL/);
  assert.match(release, /window\.confirm/);
});

test("Operational release dashboard precedes collapsed advanced runtime controls", () => {
  const runtime = read("src/features/admin/RuntimeConfigCard.tsx");
  const section = settings.slice(settings.indexOf('{visibleSection === "application" ? ('));
  assert.ok(section.indexOf("<AppReleaseSettingsCard") < section.indexOf("<RuntimeConfigCard"));
  assert.match(runtime, /\[expanded, setExpanded\] = useState\(false\)/);
  assert.match(runtime, /enabled: expanded/);
  assert.match(runtime, /aria-expanded=\{expanded\}/);
  assert.match(runtime, /readableInterval\(values\[key\], meters\)/);
  assert.match(runtime, /min=\{limit.min\} max=\{limit.max\}/);
  assert.match(runtime, /expected_revision: revision/);
  assert.match(runtime, /restore_revision: restore/);
  assert.match(runtime, /!draft \|\| !valid \|\| stale/);
  assert.match(runtime, /window.confirm\("¿Publicar los valores para esta aplicación\?"\)/);
  assert.match(release, /En cola · pendientes/);
  assert.match(release, /Fallidos u omitidos/);
  assert.match(release, /deliveryPercent/);
  assert.match(release, /openDetails\(metric.filter\)/);
});
