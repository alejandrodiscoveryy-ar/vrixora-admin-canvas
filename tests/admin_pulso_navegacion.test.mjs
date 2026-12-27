import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const pulso = readFileSync(new URL("../src/features/admin/MarketplacePulseDecisions.tsx", import.meta.url), "utf8");
const section = readFileSync(new URL("../src/features/admin/MarketplaceSection.tsx", import.meta.url), "utf8");

const destinations = [
  ["Conductores trabajando", "conductores"],
  ["Solicitudes", "trabajos"],
  ["Carreras realizadas", "trabajos"],
  ["Canceladas", "trabajos"],
  ["Clientes nuevos", "clientes"],
  ["Esperando conductor", "trabajos"],
  ["Incidencias abiertas", "incidencias"],
  ["Recargas por verificar", "recargas"],
  ["Recargas vigentes", "recargas"],
  ["En seguimiento", "trabajos"],
  ["Comisiones generadas", "trabajos"],
  ["Cobradas en dinero real", "billeteras"],
  ["Comisión promocional", "billeteras"],
  ["Impulsa reutilizado", "billeteras"],
];

test("Las tarjetas navegables de Pulso son enlaces nativos a la sección correspondiente", () => {
  const wrappers = [...pulso.matchAll(/<PulseMetricLink projectId=\{projectId\} vista="([^"]+)" label="([^"]+)"/g)];
  assert.equal(wrappers.length, destinations.length);
  for (const [label, view] of destinations) {
    assert.ok(wrappers.some((m) => m[1] === view && m[2] === label), "Falta enlace para " + label);
  }
  assert.match(pulso, /to="\/admin\/proyectos\/\$id\/\$section"/);
  assert.match(pulso, /params=\{\{ id: projectId, section: vista === "rendimiento" \? "rendimiento" : "trabajos" \}\}/);
  assert.match(pulso, /search=\{vista === "rendimiento" \? \{\} : \{ vista, \.\.\.filters \}\}/);
});

test("Los enlaces mantienen la identidad premium y son accesibles con teclado", () => {
  assert.match(pulso, /aria-label=\{\x60Abrir \$\{label\} en \$\{destinationLabel \?\? vista\}\x60\}/);
  assert.match(pulso, /focus-visible:ring-2 focus-visible:ring-ring/);
  assert.match(pulso, /group block h-full min-w-0 cursor-pointer/);
  assert.match(pulso, /if \(!enabled\) return <>{children}<\/>;/);
  assert.match(pulso, /density: "compact" as const/);
  assert.match(pulso, /appearance: "premium" as const/);
  assert.doesNotMatch(pulso, /<OpenView projectId=\{projectId\} vista="mapa">|Ver mapa/);
  assert.doesNotMatch(pulso, /<OpenView|Ver operaciones|Detalle económico/);
  assert.doesNotMatch(pulso, /<section aria-label="Pulso para decisiones operativas"/);
});

test("Las tarjetas financieras enlazan a la pestaña correcta sin alterar la navegación habitual", () => {
  assert.match(pulso, /vista="recargas" label="Recargas por verificar" estadoRecarga="requested"/);
  assert.match(pulso, /vista="recargas" label="Recargas vigentes" estadoRecarga="confirmed"/);
  assert.match(section, /const pulsoTopupState = useRouterState/);
  assert.match(section, /setTopupStatus\(pulsoTopupState === "confirmed" \? "confirmed" : "requested"\)/);
  assert.match(section, /\[tab, pulsoTopupState\]/);
});

test("El acceso a clientes se limita a quienes tienen permiso; no navega a pantallas prohibidas", () => {
  assert.match(pulso, /vista="clientes" label="Clientes nuevos" enabled=\{canCustomers\}/);
  assert.match(section, /canCustomers=\{canCustomers\}/);
});

test("Cada ficha tiene destino real y los filtros únicos se aplican, sin falsos grupos", () => {
  assert.match(pulso, /vista="trabajos" label="Comisiones generadas" estadoCarrera="settled"/);
  assert.match(pulso, /vista="trabajos" label="Esperando conductor" estadoCarrera="published"/);
  assert.match(pulso, /vista="trabajos" label="Carreras realizadas" estadoCarrera="all"/);
  assert.match(pulso, /vista="billeteras" label="Cobradas en dinero real" estadoBilletera="all"/);
  assert.match(pulso, /vista=\{canAnalytics && canCommercial \? "rendimiento" : "billeteras"\} label="Crédito pendiente de cobrar"/);
  assert.match(section, /<PulseMetricLink key=\{metricLabel\} projectId=\{projectId\} vista="conductores" label=\{metricLabel\} estadoConductor=\{filter\}/);
  assert.match(section, /usePulseRouteFilter\(pulseRoute.scope, deepFilters.jobs, ""\)/);
  assert.match(section, /status: status \|\| undefined/);
  assert.match(section, /canCommercial=\{permissions.includes\("commercial.view"\)\}/);
});
