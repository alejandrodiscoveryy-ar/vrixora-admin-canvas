import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
const read = p => readFileSync(new URL("../" + p, import.meta.url), "utf8");
const panel = read("src/features/admin/MarketplacePulseDecisions.tsx");
const layout = read("src/features/admin/MarketplaceSection.tsx");
const financeLayout = read("src/features/admin/PulseFinanceLayout.tsx");
const dashboard = read("src/features/admin/PulseDashboardLayout.tsx");
const sql = read("supabase/migrations/20261227124520_admin_operational_pulse_v1.sql");

test("Un único Pulso premium con jerarquía de operación, actividad y dinero", () => {
  const start = layout.indexOf('<TabsContent value="resumen">');
  const end = layout.indexOf('<TabsContent value="trabajos"',start);
  const slot = layout.slice(start,end);
  const decision = slot.indexOf('<MarketplacePulseDecisions');
  const extras = slot.indexOf('operationExtras={<');
  const fleet = slot.indexOf('<MarketplaceFleetPulse');
  const profiles = slot.indexOf('aria-label="Perfiles y promociones"');
  assert.ok(start >= 0 && decision >= 0 && extras > decision && fleet > extras && profiles > fleet);
  assert.equal(slot.match(/<MarketplacePulseDecisions/g)?.length, 1);
  assert.equal(slot.match(/<MarketplaceFleetPulse/g)?.length, 1);
  assert.match(panel, /<PulseDashboardLayout>[\s\S]*<PulseBlock kind="operation"[\s\S]*\{operationExtras\}[\s\S]*<PulseBlock kind="activity"[\s\S]*<PulseBlock kind="finance"/);
  assert.equal(panel.match(/<PulseBlock kind=/g)?.length,3);
  assert.match(panel, /\{canPayments \? \(\s*<PulseBlock kind="finance"/);
  assert.match(dashboard, /Operación ahora[\s\S]*Actividad del negocio[\s\S]*Resultado económico/);
  assert.match(dashboard, /<section data-pulse-block=\{kind\} aria-labelledby=\{id\}/);
  assert.match(dashboard, /premiumSurface/);
  assert.match(panel, /import \{ MetricCard \} from "@\/components\/admin\/MetricCard"/);
  assert.match(panel, /appearance: "premium" as const/);
  assert.match(panel, /density: "compact" as const/);
  assert.match(dashboard, /@\[600px\]\/block:grid-cols-4/);
  assert.doesNotMatch(slot, /label: "(Trabajos publicados|Trabajos activos|Incidencias abiertas)"/);
});

test("Conserva radar y separa trabajo real, GPS, operación en seguimiento e incidencias", () => {
  for (const field of ["working", "gps_recent", "gps_missing", "jobsActive", "jobsPublished", "jobsIncidentOpen"]) assert.ok(panel.includes(field), "Falta " + field);
  assert.match(panel, /number\(live\?\.working\)/);
  assert.match(panel, /number\(live.gps_recent\) \+ " con GPS reciente"/);
  assert.match(panel, /"working", "gps_recent", "gps_missing"/);
  assert.doesNotMatch(panel, /trabajando sin GPS reciente|Ver mapa|MapPinOff/);
  assert.match(panel, /admin_get_marketplace_radar_readiness/);
  assert.match(panel, /refetchIntervalInBackground: false/);
});

test("Tres ventanas en una RPC compacta, por evento y sin porcentaje inválido", () => {
  assert.match(panel, /admin_get_operational_pulse_v1/);
  assert.match(panel, /summary\.data\?\.periods\?\.\[period\]/);
  assert.match(panel, /\["today", "Hoy"\].*\["week", "7 días"\].*\["month", "30 días"\]/);
  assert.match(panel, /Por fecha de creación/);
  assert.match(panel, /Por fecha de finalización/);
  assert.match(panel, /Por fecha de cancelación/);
  assert.doesNotMatch(panel, /listTopups|listFinancialDocuments|admin_get_agency_vitality_v1|cancelled \/.*requested/);
  assert.match(sql, /America\/Havana/);
  assert.match(sql, /public\.job_events e/);
  assert.match(sql, /min\(e\.created_at\)/);
  assert.match(sql, /older\.created_at < t_month/);
  assert.match(sql, /count\(distinct c\.job_id\)/);
});

test("Contabilidad separa dinero real, crédito, promociones y dinero reciclado", () => {
  for (const label of ["Comisiones generadas", "Cobradas en dinero real", "Crédito pendiente de cobrar", "Recargas por verificar", "Recargas vigentes"]) assert.ok(panel.includes(label), "Falta " + label);
  assert.match(sql, /status='consumed'/);
  assert.match(sql, /rev\.reversed_ledger_id=t\.id/);
  assert.match(sql, /-a\.real_delta \+ a\.impulsa_delta \+ a\.cash_repaid/);
  assert.match(sql, /a\.debt_delta - a\.cash_repaid - a\.impulsa_repaid/);
  assert.match(sql, /d\.document_type='credit_note'/);
  assert.match(financeLayout, /saldo aportado, no ingresos por comisión/i);
  assert.doesNotMatch(panel, /Detalle económico|Ver operaciones|Cómo se cuentan las cifras/);
  assert.match(panel, /commissions.promotional > 0/);
  assert.match(panel, /commissions.recycled_impulsa > 0/);
  assert.match(panel, /no ingresado/);
});

test("Permisos y error parcial: RPC de lectura, no se exponen datos ajenos", () => {
  assert.match(panel, /enabled: canAnalytics \|\| canPayments/);
  assert.match(panel, /Datos parciales/);
  assert.match(panel, /las cifras que faltan se muestran como «—», no como cero/);
  assert.match(sql, /require_project_permission\(target_project_id, 'marketplace.view'\)/);
  for(const permission of ["analytics.view","customers.view","payments.view","payments.manage"]) assert.ok(sql.includes(permission));
  assert.match(sql, /if can_analytics and can_payments then/);
  assert.match(sql, /if can_manage_payments then/);
  assert.match(sql, /revoke all on function .* from public, anon, authenticated/);
  assert.match(sql, /grant execute on function .* to authenticated/);
  assert.doesNotMatch(sql, /\b(?:insert into|update public\.|delete from)\b/i);
});

test("Economía agrupa comisiones y recargas por su ancho real, sin cambiar datos", () => {
  assert.match(panel, /<PulseFinanceLayout/);
  assert.match(financeLayout, /Ingresos por comisión/);
  assert.match(financeLayout, /Recargas de billetera/);
  assert.match(financeLayout, /@container\/finance/);
  assert.match(financeLayout, /@\[850px\]\/finance:grid-cols-\[minmax\(0,3fr\)_minmax\(0,2fr\)\]/);
  assert.match(financeLayout, /@\[300px\]\/finance:grid-cols-2/);
  assert.match(panel, /Comisión por recuperar/);
  assert.doesNotMatch(financeLayout, /useQuery|\.rpc\(/);
});
