import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";

const read = (name) => readFileSync(new URL("../src/features/admin/" + name + ".tsx", import.meta.url), "utf8");

for (const [name, title, section] of [
  ["PagosSection", "Evolución de ingresos (últimos 30 días)", "Prefacturas"],
  ["LicenciasSection", "Distribución de licencias por plan", "Listado de licencias"],
]) {
  test(name + ": gráfico visible bajo demanda en móvil, permanente en escritorio", () => {
    const src = read(name);
    assert.match(src, /const \[chartExpanded, setChartExpanded\] = useState\(false\)/);
    assert.match(src, /aria-expanded=\{chartExpanded\}/);
    assert.ok(src.includes("(!isMobile || chartExpanded)"));
    assert.ok(src.includes('title={isMobile ? undefined : "' + title + '"}'));
    const toggle = src.indexOf("aria-expanded={chartExpanded}");
    const next = src.indexOf(section, toggle);
    assert.ok(toggle >= 0 && next > toggle);
  });
}

test("Precios: encabezado más compacto sólo en móvil, sin reducir textos ni controles", () => {
  const src = read("MarketplacePricingSection");
  assert.match(src, /px-3 py-2\.5 sm:py-4/);
  assert.match(src, /gap-2 sm:gap-3/);
  assert.match(src, /min-h-11 sm:min-h-\[78px\]/);
  assert.match(src, /px-3 py-2 sm:px-3\.5 sm:py-3/);
});

test("Curva: texto semántico en móvil claro; escritorio y oscuro conservan tonos", () => {
  const src = read("MarketplacePricingSection");
  assert.match(src, /max-sm:not-dark:bg-surface-2/);
  assert.match(src, /max-sm:not-dark:text-foreground/);
  assert.match(src, /max-sm:not-dark:text-muted-foreground/);
});
