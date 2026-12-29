import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";

function source(relative) {
  return readFileSync(new URL("../src/features/admin/" + relative, import.meta.url), "utf8");
}

const panel = source("MarketplaceSection.tsx");
const listPrimitives = source("MarketplaceListPrimitives.tsx");
const fleet = source("MarketplaceFleetPulse.tsx");
const radar = source("MarketplaceRadarReadinessCard.tsx");
const care = source("MarketplaceCustomerCareWorkspace.tsx");
const settings = source("MarketplaceConfigurationWorkspace.tsx");

test("Pulso móvil muestra métricas críticas en dos columnas y permite abrir el resto", () => {
  const decision = source("MarketplacePulseDecisions.tsx");
  const dashboard = source("PulseDashboardLayout.tsx");
  assert.match(dashboard, /@\[280px\]\/block:grid-cols-2 @\[600px\]\/block:grid-cols-4/);
  assert.match(decision, /className=\{PULSE_KPI_GRID\}/);
  assert.match(decision, /aria-label="Período de actividad"/);
  assert.match(decision, /aria-pressed=\{period === value\}/);
  assert.match(decision, /min-h-11/);
  assert.match(panel, /aria-label="Perfiles y promociones"/);
  const pulse = panel.slice(panel.indexOf('aria-label="Indicadores operativos de Pulso"'), panel.indexOf('<TabsContent value="trabajos"'));
  assert.match(pulse, /operationExtras=\{<>[\s\S]*?<MarketplaceFleetPulse[\s\S]*?aria-label="Perfiles y promociones"/);
  assert.match(pulse, /<MetricCard[\s\S]*?density="compact"[\s\S]*?appearance="premium"/);
  assert.doesNotMatch(pulse, /sm:min-h-\[174px\]/);
  assert.match(pulse, /value=\{overview\.isError \|\| value == null \? "—" : Number\(value\)\}/);
  assert.match(decision, /label="Incidencias abiertas"/);
  assert.doesNotMatch(pulse, /label: "Incidencias abiertas"/);
});

test("Las operaciones conservan todos sus accesos y controles", () => {
  for (const tab of ["resumen", "trabajos", "atencion", "mapa", "conductores", "clientes", "billeteras", "recargas", "incidencias", "configuracion"]) {
    assert.ok(panel.includes('value="' + tab + '"'), "Pestaña faltante: " + tab);
  }
  for (const method of ["setDriver360Id", "setCustomerId", "setJobId", "setIncidentState", "setTopupStatus", "setExpandedOperationId"]) {
    assert.ok(panel.includes(method), "Acción faltante: " + method);
  }
  assert.match(panel, /<MarketplaceJobsToolbar/);
  const jobsToolbar = source("MarketplaceJobsToolbar.tsx");
  assert.match(jobsToolbar, /data-testid="jobs-compact-toolbar"/);
  assert.match(jobsToolbar, /<PopoverTrigger asChild>/);
  assert.match(jobsToolbar, /<FilterSelect appearance="premium" labelText="Estado"/);
  assert.match(jobsToolbar, /<FilterSelect appearance="premium" labelText="Servicio"/);
  // El filtro móvil reside ahora en su componente visual reutilizable.
  assert.match(listPrimitives, /sm:min-w-52/);
  assert.match(panel, /<FilterSelect/);
  // Shared compact directory: status filters wrap and keep their existing action.
  const topups = panel.slice(panel.indexOf('<TabsContent value="recargas"'), panel.indexOf('<TabsContent value="incidencias"'));
  assert.match(topups, /flex min-w-0 flex-wrap items-center gap-1\.5/);
  assert.match(topups, /className="marketplace-record-filter min-h-11 sm:min-h-8"/);
  assert.match(topups, /variant=\{topupStatus === value \? "default" : "ghost"\}/);
  assert.match(topups, /aria-pressed=\{topupStatus === value\}/);
  assert.match(topups, /onClick=\{\(\) => setTopupStatus\(value\)\}/);
  for (const value of ["Pendientes", "Confirmadas", "Conciliadas", "Rechazadas"]) assert.ok(topups.includes(value));
  assert.doesNotMatch(topups, /overflow-x-auto overscroll-x-contain/);
  const customers = panel.slice(panel.indexOf('<TabsContent value="clientes"'), panel.indexOf('<TabsContent value="billeteras"'));
  assert.match(customers, /data-marketplace-record="customer"/);
  assert.match(customers, /labelText="Trabajos" value=\{customer\.jobsTotal\}/);
  assert.match(customers, /customer\.jobsActive.*customer\.jobsSettled/);
  assert.match(panel, /break-words text-sm font-semibold tabular-nums/);
  assert.match(panel, /rounded-2xl border p-3 sm:p-4/);
});

test("Flota, radar, atención y configuración usan estructuras móviles compactas", () => {
  assert.match(fleet, /relative grid min-w-0 grid-cols-1 gap-2 @\[280px\]\/block:grid-cols-2 @\[600px\]\/block:grid-cols-4/);
  assert.match(fleet, /aria-expanded=\{active\}/);
  assert.match(fleet, /onOpenDriver\(person\.userId\)/);
  assert.match(radar, /rounded-\[18px\].*sm:p-3\.5/);
  assert.match(radar, /grid grid-cols-2 gap-2 sm:grid-cols-3 xl:grid-cols-5/);
  assert.match(care, /min-w-0 space-y-3 sm:space-y-4/);
  assert.match(care, /data-testid="customer-care-workspace"/);
  assert.match(care, /Publicar carrera real/);
  assert.match(settings, /grid grid-cols-2 gap-1\.5 sm:grid-cols-4/);
  assert.match(settings, /premiumColumnHeaderSurface/);
  assert.doesNotMatch(settings, /xl:grid-cols-\[252px_minmax/);
  assert.match(settings, /min-h-11/);
  assert.match(settings, /canManageSettings && canManageMarketplace/);
  assert.doesNotMatch(settings, /sm:p-2\.5-\[/);
});

test("Las recargas resueltas ofrecen WhatsApp con datos reales y envío manual", () => {
  const topups = panel.slice(panel.indexOf('<TabsContent value="recargas"'), panel.indexOf('<TabsContent value="incidencias"'));
  assert.match(topups, /\["confirmed", "reconciled", "rejected"\]\.includes\(item\.status\)/);
  assert.match(topups, /driverWhatsAppLinks\(\s*item\.driverPhone,\s*topupWhatsAppMessage\(item, paymentMethodLabel\(item\.method\), receipt\?\.documentNumber\)/);
  assert.match(topups, /links=\{notificationLink\}/);
  assert.match(topups, /Notificar por WhatsApp/);
  assert.doesNotMatch(topups, /href=\{notificationLink\.web\}/);
  assert.doesNotMatch(topups, /target="_blank"/);
  assert.match(panel, /item\.rejectionReason \? \[`⚠️ \*Motivo:\* \$\{item\.rejectionReason\}`\]/);
  assert.match(panel, /receiptNumber \? \[`🧾 \*Comprobante:\* \$\{receiptNumber\}`\]/);
  assert.match(panel, /"🛺 \*Agencia TukTuk\*"/);
  assert.match(panel, /"✅ \*Recarga confirmada\*"/);
  assert.match(panel, /"❌ \*Recarga rechazada\*"/);
  assert.match(panel, /`💰 \*Importe:\* \$\{formatAmount\(item\.amount, item\.currency\)\}`/);
  assert.match(panel, /formatCustomerDateTime\(handledAt\)/);
  assert.doesNotMatch(topups, /navigator\.share\(/);
});

test("Recargas permite configurar cuenta receptora independiente de WhatsApp", () => {
  const payments = readFileSync(new URL("../src/features/admin/MarketplaceTopupPaymentDestination.tsx", import.meta.url), "utf8");
  const topupsView = panel.slice(panel.indexOf('<TabsContent value="recargas"'), panel.indexOf('<TabsContent value="incidencias"'));
  const walletsView = panel.slice(panel.indexOf('<TabsContent value="billeteras"'), panel.indexOf('<TabsContent value="recargas"'));
  assert.match(topupsView, /<MarketplaceTopupPaymentDestination/);
  assert.doesNotMatch(walletsView, /<MarketplaceTopupPaymentDestination/);
  assert.match(topupsView, /canManagePayments\s*\?\s*<div className="marketplace-topup-account[\s\S]*?<MarketplaceTopupPaymentDestination[\s\S]*?<\/div> : null\}/);
  assert.match(payments, /admin_get_marketplace_topup_payment_destination/);
  assert.match(payments, /admin_set_marketplace_topup_payment_destination/);
  for (const field of ["topup-destination-card", "topup-destination-phone", "topup-destination-whatsapp"]) {
    assert.ok(payments.includes(field), "Falta el campo: " + field);
  }
  assert.match(payments, /target_payment_phone: normalizedPaymentPhone/);
  assert.match(payments, /target_whatsapp_phone: normalizedWhatsappPhone/);
  assert.match(payments, /cardValid && paymentPhoneValid && whatsappPhoneValid && pairComplete/);
  assert.match(payments, /tu billetera se acreditará únicamente cuando confirmemos la recepción del dinero/i);
});

test("Recargas pendientes de transferencia envían datos guardados a WhatsApp Desktop", () => {
  const topups = panel.slice(panel.indexOf('<TabsContent value="recargas"'), panel.indexOf('<TabsContent value="incidencias"'));
  assert.match(topups, /item\.status === "requested" && item\.method === "transfer"/);
  assert.match(topups, /topupPaymentInstructionsMessage\(item\.driverDisplayName/);
  assert.match(topups, /links=\{instructionLink\}/);
  assert.match(topups, /Enviar datos de pago/);
  assert.match(topups, /Configura la tarjeta y el teléfono en el botón Datos de recarga/);
});

test("Mensaje de recarga evita duplicar WhatsApp cuando coincide con teléfono de tarjeta", () => {
  const payments = readFileSync(new URL("../src/features/admin/MarketplaceTopupPaymentDestination.tsx", import.meta.url), "utf8");
  const message = payments.slice(payments.indexOf("export function topupPaymentInstructionsMessage("), payments.indexOf("export function MarketplaceTopupPaymentDestination("));
  assert.match(message, /const sameWhatsAppNumber =/);
  assert.match(message, /destination\.whatsappPhone\.replace\(\s*\/\\D\/g,\s*""\)/);
  assert.match(message, /destination\.paymentPhone\.replace\(\s*\/\\D\/g,\s*""\)/);
  assert.match(message, /const separateWhatsAppNumber = Boolean\(destination\.whatsappPhone\) && !sameWhatsAppNumber/);
  assert.match(message, /\.\.\.\(separateWhatsAppNumber/);
  assert.match(message, /respondiendo a este chat/);
});

test("Recarga transferida: referencia y verificación antes de acreditar saldo", () => {
  const topups = panel.slice(panel.indexOf('<TabsContent value="recargas"'), panel.indexOf('<TabsContent value="incidencias"'));
  const form = panel.slice(panel.indexOf('<DialogTitle>Gestionar recarga de'), panel.indexOf('type JobRadarImpact'));
  const service = readFileSync(new URL("../src/lib/services/supabase.ts", import.meta.url), "utf8");
  const types = readFileSync(new URL("../src/lib/services/types.ts", import.meta.url), "utf8");
  assert.match(topups, /setReceivedPaymentReference\(item\.reference \?\? ""\)/);
  assert.match(topups, /method: item\.method/);
  assert.match(form, /htmlFor="topup-received-reference"/);
  assert.match(form, /value=\{receivedPaymentReference\}/);
  assert.match(form, /checked=\{verifiedPaymentReceived\}/);
  assert.match(form, /!receivedPaymentReference\.trim\(\) \|\| !verifiedPaymentReceived/);
  assert.match(panel, /confirmTopupWithReference\(/);
  assert.match(service, /"admin_confirm_marketplace_topup_with_reference"/);
  assert.match(service, /target_payment_reference: paymentReference/);
  assert.match(types, /confirmTopupWithReference\(projectId:/);
  assert.match(panel, /Notificar por WhatsApp para enviar el comprobante/);
});

test("La referencia verificada se conserva en el documento y en el historial de Recargas", () => {
  const sql = readFileSync(new URL("../supabase/migrations/20261121120705_marketplace_topup_reference_at_confirmation.sql", import.meta.url), "utf8");
  assert.match(sql, /create table if not exists app_private\.marketplace_topup_received_references/i);
  assert.match(sql, /recorded_by uuid not null/);
  assert.match(sql, /admin_confirm_marketplace_topup_with_reference/);
  assert.match(sql, /return public\.admin_confirm_marketplace_topup\(/);
  assert.match(sql, /app_private\.issue_marketplace_topup_receipt/);
  assert.match(sql, /public\.admin_list_marketplace_topups/);
  assert.match(sql, /PAYMENT_REFERENCE_ALREADY_RECORDED/);
  assert.match(sql, /revoke all on app_private\.marketplace_topup_received_references from public, anon, authenticated/);
});

test("El servidor impide acreditar transferencias sin referencia aunque Admin esté desactualizada", () => {
  const sql = readFileSync(new URL("../supabase/migrations/20261121120912_marketplace_topup_confirm_requires_reference.sql", import.meta.url), "utf8");
  assert.match(sql, /topup_record\.method='transfer'/);
  assert.match(sql, /topup_record\.reference/);
  assert.match(sql, /marketplace_topup_received_references/);
  assert.match(sql, /PAYMENT_REFERENCE_REQUIRED_FOR_CONFIRMATION/);
  assert.match(sql, /prior_balance:=app_private\.marketplace_wallet_total_balance/);
  assert.ok(sql.indexOf("PAYMENT_REFERENCE_REQUIRED_FOR_CONFIRMATION") < sql.indexOf("prior_balance:=app_private.marketplace_wallet_total_balance"));
});

test("Recargas premium reutiliza sistema grafito aprobado y mantiene acciones críticas accesibles", () => {
  const recargas = panel.slice(panel.indexOf('<TabsContent value="recargas"'), panel.indexOf('<PaginationButton query={topups}'));
  const styles = readFileSync(new URL("../src/styles.css", import.meta.url), "utf8");
  const account = source("MarketplaceTopupPaymentDestination.tsx");
  assert.match(recargas, /marketplace-topup-toolbar/);
  assert.match(recargas, /premiumHeaderSurface/);
  assert.match(recargas, /<h2[^>]*>Recargas<\/h2>/);
  assert.match(recargas, /data-topup-status=\{isTopupReversed \? "reversed" : item\.status\}/);
  assert.match(recargas, /marketplace-topup-main/);
  assert.match(recargas, /marketplace-topup-amount/);
  assert.match(recargas, /marketplace-topup-actions/);
  assert.match(recargas, /<details className="marketplace-record-details group">/);
  assert.match(recargas, /links=\{instructionLink\}/);
  assert.match(recargas, /links=\{notificationLink\}/);
  assert.match(recargas, /setReceivedPaymentReference\(item\.reference \?\? ""\)/);
  assert.match(recargas, /setVerifiedPaymentReceived\(false\)/);
  assert.match(account, /premiumHeaderSurface/);
  assert.match(account, /data-topup-account-panel/);
  assert.match(styles, /\.marketplace-record-workspace\[aria-label="Recargas"\] \{\s*max-inline-size: none;/);
  assert.match(styles, /\.marketplace-topup-toolbar-top/);
  assert.match(styles, /@container \(max-width: 560px\)/);
  assert.doesNotMatch(recargas, /grid-cols-3 xl:grid-cols-4/);
});

test("Billeteras premium solo altera presentación y conserva operaciones financieras", () => {
  const walletView = panel.slice(panel.indexOf('<TabsContent value="billeteras"'), panel.indexOf('<TabsContent value="recargas"'));
  const styles = readFileSync(new URL("../src/styles.css", import.meta.url), "utf8");
  assert.match(walletView, /sortedWalletRows\.map\(\(wallet\) =>/);
  assert.match(walletView, /reserved = Number\(wallet\.realReservedBalance\) \+ Number\(wallet\.promotionalReservedBalance\)/);
  assert.match(walletView, /labelText="Disponible"/);
  assert.match(walletView, /labelText="Reservado"/);
  assert.match(walletView, /labelText="Saldo total"/);
  assert.match(walletView, /RecordSearch value=\{walletSearch\}/);
  assert.match(styles, /\.marketplace-record-workspace\[aria-label="Billeteras"\] \{\s*max-inline-size: none;/);
  assert.match(styles, /@container \(max-width: 420px\)/);
});

test("Billeteras: filtro de estado local no altera saldos ni registros financieros", () => {
  const view = panel.slice(panel.indexOf('<TabsContent value="billeteras"'), panel.indexOf('<TabsContent value="recargas"'));
  assert.match(panel, /const filteredWalletRows = walletRows\.filter/);
  assert.match(panel, /switch \(walletFilter\)/);
  assert.match(view, /sortedWalletRows\.map\(\(wallet\) =>/);
  assert.match(view, /wallet\.realReservedBalance/);
  assert.match(view, /wallet\.promotionalReservedBalance/);
  assert.match(view, /wallet\.totalBalance/);
  assert.match(view, /wallet\.availableBalance/);
  assert.doesNotMatch(view, /PaginationButton query=\{wallets\}/);
  assert.match(view, /aria-label="Filtrar billeteras"/);
  assert.match(view, /setWalletFilter\("has_available"\)/);
});

test("Colores y marcas financieras no cambian búsquedas, saldos ni confirmaciones", () => {
  const wallet = panel.slice(panel.indexOf('<TabsContent value="billeteras"'), panel.indexOf('<TabsContent value="recargas"'));
  const topup = panel.slice(panel.indexOf('<TabsContent value="recargas"'), panel.indexOf('<TabsContent value="incidencias"'));
  for (const balance of ["wallet.availableBalance", "wallet.totalBalance", "wallet.realReservedBalance", "wallet.promotionalReservedBalance"]) {
    assert.ok(wallet.includes(balance), balance);
  }
  assert.match(wallet, /sortedWalletRows\.map/);
  assert.match(wallet, /setWalletFilter\(value\)/);
  assert.match(topup, /filteredTopupRows\.map/);
  assert.match(topup, /setTopupStatus\(value\)/);
  assert.match(topup, /setVerifiedPaymentReceived\(false\)/);
  assert.match(topup, /links=\{instructionLink\}/);
  assert.match(topup, /links=\{notificationLink\}/);
});
test("Recargas mantiene los datos y acciones financieras mientras muestra teléfono y referencia", () => {
  const view = panel.slice(panel.indexOf('<TabsContent value="recargas"'), panel.indexOf('<TabsContent value="incidencias"'));
  const top = view.slice(0, view.indexOf('<details className="marketplace-record-details group">'));
  assert.match(top, /item\.driverDisplayName/);
  assert.match(top, /item\.driverPhone \|\| "Sin registrar"/);
  assert.match(top, /item\.reference \|\| \(item\.method === "transfer"/);
  assert.match(top, /<StatusBadge status=\{item\.status\} \/>/);
  assert.match(top, /formatAmount\(item\.amount, item\.currency\)/);
  assert.match(top, /Gestionar recarga pendiente/);
  assert.match(top, /Enviar datos de pago/);
  assert.match(view, /links=\{notificationLink\}/);
  assert.match(view, /receiptsByTopup\.get\(item\.topupId\)/);
});
test("La suspensión administrativa explica el bloqueo completo de Conductor", () => {
  assert.match(panel, /La suspensión bloqueará TukTuk Conductor en APK y WebApp actualizadas/);
  assert.match(panel, /cerrará su sesión/);
  assert.match(panel, /Se conservan saldos e historial/);
  assert.match(panel, /podrá volver a iniciar sesión/);
  assert.match(panel, /setDriverSuspension\(projectId/);
});

test("Recargas integra los datos de pago antes del buscador",()=>{
 const panel=source("MarketplaceSection.tsx");
 const view=panel.slice(panel.indexOf('<TabsContent value="recargas"'));
 assert.ok(view.indexOf("marketplace-topup-toolbar-top")<view.indexOf("<MarketplaceTopupPaymentDestination"));
 assert.ok(view.indexOf("<MarketplaceTopupPaymentDestination")<view.indexOf("marketplace-topup-search"));
 assert.match(view,/DialogTrigger asChild/);
});
