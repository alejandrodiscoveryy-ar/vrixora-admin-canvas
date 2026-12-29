import { readPulseDestinationFilters } from "../src/lib/marketplace-pulse-navigation.ts";
import { adminNavTone, adminSubnavTone, adminGroupDefault, ADMIN_PROJECT_TABS, MARKETPLACE_WORKSPACE_VIEWS, PRICING_WORKSPACE_VIEWS, ADMINISTRATION_VIEWS } from "../src/lib/admin-navigation.ts";
import { driverWhatsAppLinks, driverWelcomeMessage, tuktukDriverGroupInviteUrl } from "../src/lib/driver-whatsapp.ts";
import assert from "node:assert/strict";
import { test } from "bun:test";
import { createElement as h } from "react";
import { renderToStaticMarkup } from "react-dom/server";
import { CreditCard } from "lucide-react";
import { ModuleHeader } from "../src/components/admin/ModuleHeader.tsx";
import { SectionCard } from "../src/components/admin/SectionCard.tsx";
import { MetricCard } from "../src/components/admin/MetricCard.tsx";
import { AdminDataTableShell } from "../src/components/admin/AdminDataTableShell.tsx";
import { FilterToolbar } from "../src/components/admin/FilterToolbar.tsx";
import { DataToolbar } from "../src/components/admin/DataToolbar.tsx";
import { EmptyState } from "../src/components/admin/EmptyState.tsx";
import { AdminPeriodSelector } from "../src/components/admin/AdminPeriodSelector.tsx";
import { FilterSelect, EmptyMarketplaceState } from "../src/features/admin/MarketplaceListPrimitives.tsx";
import { readFileSync } from "node:fs";
import { premiumSurface, premiumMetricSurface, premiumHeaderSurface, premiumColumnHeaderSurface, premiumControlSurface, premiumTableDensity, premiumTableRow } from "../src/components/admin/density.ts";
import { Table, TableHeader, TableBody, TableRow, TableHead, TableCell } from "../src/components/ui/table.tsx";

const render = (Component, props) => renderToStaticMarkup(h(Component, props));
const noop = () => {};
const action = h("button", { type: "button" }, "Accion de prueba");

function classTokens(markup) {
  return new Set(
    Array.from(markup.matchAll(/class="([^"]*)"/g)).flatMap((match) =>
      match[1].replaceAll("&amp;", "&").split(/\s+/),
    ),
  );
}

function hasClasses(markup, ...tokens) {
  const actual = classTokens(markup);
  for (const token of tokens) {
    assert.ok(actual.has(token), `Missing class: ${token}`);
  }
}

const cases = [
  [ModuleHeader, { title: "Cabecera", description: "Descripcion", icon: CreditCard, actions: action }],
  [SectionCard, { title: "Seccion", children: "Contenido", actions: action }],
  [MetricCard, { label: "Ingresos", value: "1234567.89 CUP" }],
  [AdminDataTableShell, { title: "Tabla", children: "Registro", actions: action }],
  [FilterToolbar, { searchValue: "ana", onSearchChange: noop, showReset: true, onReset: noop }],
  [DataToolbar, { searchValue: "ana", onSearchChange: noop, activeFilterCount: 1, onReset: noop }],
  [EmptyState, { title: "Sin datos", description: "No hay resultados", action }],
];

for (const [Component, props] of cases) {
  test(`${Component.name}: comfortable by default, compact opt-in`, () => {
    const normal = render(Component, props);
    assert.match(normal, /data-density="comfortable"/);
    assert.equal(normal, render(Component, { ...props, density: "comfortable" }));
    const compact = render(Component, { ...props, density: "compact" });
    assert.match(compact, /data-density="compact"/);
    assert.notEqual(normal, compact);
  });
}

test("ModuleHeader: compact heading retains title, context and action", () => {
  const markup = render(ModuleHeader, {
    title: "Pagos",
    description: "Gestion financiera",
    icon: CreditCard,
    actions: action,
    module: "pagos",
    density: "compact",
  });
  assert.match(markup, /<h1[^>]*>Pagos<\/h1>/);
  assert.ok(markup.includes("Gestion financiera"));
  assert.ok(markup.includes("Accion de prueba"));
  assert.match(markup, /data-admin-module="pagos"/);
  hasClasses(markup, "px-3", "py-3", "sm:px-4", "bg-surface-1");
});

test("SectionCard: shared compact padding and content", () => {
  const markup = render(SectionCard, {
    title: "Prefacturas",
    description: "Cobros preparados",
    children: "Registro de ejemplo",
    actions: action,
    density: "compact",
  });
  assert.ok(markup.includes("Prefacturas"));
  assert.ok(markup.includes("Cobros preparados"));
  assert.ok(markup.includes("Registro de ejemplo"));
  assert.ok(markup.includes("Accion de prueba"));
  hasClasses(markup, "p-3", "sm:p-4", "backdrop-blur-none");
});

test("MetricCard: full financial value and comparison survive compact render", () => {
  const markup = render(MetricCard, {
    label: "Ingresos",
    value: "1234567890.12 CUP",
    description: "Pagos confirmados",
    comparison: "98765.43 CUP",
    density: "compact",
  });
  assert.ok(markup.includes("1234567890.12 CUP"));
  assert.ok(markup.includes("Pagos confirmados"));
  assert.ok(markup.includes("98765.43 CUP"));
  hasClasses(markup, "whitespace-normal", "break-words", "tabular-nums", "sm:p-4");
  assert.ok(!classTokens(markup).has("truncate"));
});

test("MetricCard: loading state does not expose the finished metric", () => {
  const markup = render(MetricCard, {
    label: "Ingresos",
    value: "987654321 CUP",
    isLoading: true,
    density: "compact",
  });
  assert.ok(!markup.includes("987654321 CUP"));
  hasClasses(markup, "space-y-2");
});

for (const Toolbar of [FilterToolbar, DataToolbar]) {
  test(`${Toolbar.name}: embedded compact toolbar retains labelled search and reset`, () => {
    const markup = render(Toolbar, {
      density: "compact",
      embedded: true,
      searchValue: "ana",
      searchPlaceholder: "Buscar usuarios",
      onSearchChange: noop,
      onReset: noop,
      showReset: true,
      activeFilterCount: 1,
      resultCount: 7,
      actions: action,
    });
    assert.match(markup, /aria-label="Buscar usuarios"/);
    assert.match(markup, /data-search-active="true"/);
    assert.match(markup, /aria-label="Filtros"/);
    assert.ok(markup.includes("Accion de prueba"));
    if (Toolbar === DataToolbar) assert.ok(markup.includes("7 resultados"));
    hasClasses(markup, "border-0", "p-0", "shadow-none", "max-sm:[&_button]:min-h-11");
  });
}

test("DataTableShell: table, toolbar and footer are retained", () => {
  const markup = render(AdminDataTableShell, {
    density: "compact",
    title: "Historial",
    actions: action,
    children: h("table", null, h("tbody", null, h("tr", null, h("td", null, "Registro")))),
    footer: "Pagina 1",
  });
  assert.ok(markup.includes("Historial"));
  assert.ok(markup.includes("Accion de prueba"));
  assert.ok(markup.includes("<table>"));
  assert.ok(markup.includes("Registro"));
  assert.ok(markup.includes("Pagina 1"));
  hasClasses(markup, "overflow-x-auto", "px-3", "sm:px-4");
});

test("DataTableShell: empty state replaces rows but preserves the toolbar", () => {
  const markup = render(AdminDataTableShell, {
    density: "compact",
    title: "Historial",
    actions: action,
    isEmpty: true,
    emptyState: h(EmptyState, {
      density: "compact",
      title: "Sin registros",
      description: "Revisa los filtros",
    }),
    children: "Fila no visible",
  });
  assert.ok(markup.includes("Sin registros"));
  assert.ok(markup.includes("Revisa los filtros"));
  assert.ok(markup.includes("Accion de prueba"));
  assert.ok(!markup.includes("Fila no visible"));
  hasClasses(markup, "p-3", "sm:p-4", "p-4", "sm:p-5");
});

test("Premium MetricCard: layered surface, compact KPI and decorative watermark are opt-in", () => {
  const props = {
    label: "Total usuarios",
    value: 162,
    description: "Registrados en el sistema",
    module: "clientes",
    icon: CreditCard,
    density: "compact",
  };
  const standard = render(MetricCard, props);
  assert.equal(standard, render(MetricCard, { ...props, appearance: "standard" }));
  assert.doesNotMatch(standard, /data-appearance=|data-watermark=/);
  const markup = render(MetricCard, { ...props, appearance: "premium" });
  assert.match(markup, /data-appearance="premium"/);
  assert.match(markup, /data-density="compact"/);
  assert.ok(markup.includes("Total usuarios"));
  assert.ok(markup.includes("162"));
  assert.ok(markup.includes("Registrados en el sistema"));
  const watermark = markup.match(/<svg[^>]*data-watermark="metric"[^>]*>/);
  assert.ok(watermark);
  assert.match(watermark[0], /aria-hidden="true"/);
  assert.match(watermark[0], /focusable="false"/);
  hasClasses(markup, ...premiumMetricSurface.split(" "), "p-3", "sm:p-3", "h-px", "tabular-nums", "pointer-events-none", "opacity-[0.06]", "dark:opacity-[0.07]", "bottom-2", "size-12", "sm:size-16", "z-10");
  assert.ok(!classTokens(markup).has("truncate"));
  assert.ok(!classTokens(markup).has("h-7"));
});

test("Premium MetricCard: loading stays discreet and no data or watermark is exposed", () => {
  const markup = render(MetricCard, {
    appearance: "premium",
    density: "compact",
    label: "Usuarios",
    value: "99887766",
    icon: CreditCard,
    isLoading: true,
  });
  assert.match(markup, /data-appearance="premium"/);
  assert.doesNotMatch(markup, /99887766|data-watermark=/);
  hasClasses(markup, "space-y-2");
});

test("Premium table: shared surfaces, dense rows, headers and data remain intact", () => {
  const table = h(Table, { className: premiumTableDensity },
    h(TableHeader, { className: premiumColumnHeaderSurface },
      h(TableRow, null, h(TableHead, null, "Cliente"), h(TableHead, null, "Adopcion"))
    ),
    h(TableBody, null,
      h(TableRow, { className: premiumTableRow },
        h(TableCell, null, "Usuario de prueba"),
        h(TableCell, null, "Sin actividad")
      )
    )
  );
  const props = {
    density: "compact",
    title: "Usuarios registrados",
    description: "Registro y actividad",
    actions: action,
    children: table,
  };
  assert.equal(render(AdminDataTableShell, props), render(AdminDataTableShell, { ...props, appearance: "standard" }));
  assert.doesNotMatch(render(AdminDataTableShell, props), /data-appearance=/);
  const markup = render(AdminDataTableShell, { ...props, appearance: "premium" });
  assert.match(markup, /data-appearance="premium"/);
  assert.ok(markup.includes("Usuarios registrados"));
  assert.ok(markup.includes("Registro y actividad"));
  assert.ok(markup.includes("Accion de prueba"));
  assert.ok(markup.includes("Usuario de prueba"));
  assert.ok(markup.includes("Sin actividad"));
  hasClasses(markup, ...premiumSurface.split(" "), ...premiumHeaderSurface.split(" "), ...premiumColumnHeaderSurface.split(" "), ...premiumTableDensity.split(" "), ...premiumTableRow.split(" "), "overflow-x-auto");
});

test("Premium graphite: neutral surface hierarchy keeps brand accents out of large backgrounds", () => {
  const layers = [premiumSurface, premiumMetricSurface, premiumHeaderSurface, premiumColumnHeaderSurface, premiumControlSurface];
  const backgrounds = layers.map((layer) => layer.split(" ").find((token) => token.startsWith("dark:bg-")));
  assert.equal(new Set(backgrounds).size, layers.length);
  for (const layer of layers) {
    assert.match(layer, /var\(--surface-3\)/);
    assert.match(layer, /var\(--text-secondary\)/);
    assert.doesNotMatch(layer, /var\(--primary\)/);
  }
});

test("Premium DataToolbar: graphite search is opt-in and keeps search/reset controls", () => {
  const props = {
    density: "compact",
    embedded: true,
    searchValue: "ana",
    searchPlaceholder: "Buscar usuarios",
    onSearchChange: noop,
    onReset: noop,
    activeFilterCount: 1,
  };
  const standard = render(DataToolbar, props);
  assert.equal(standard, render(DataToolbar, { ...props, appearance: "standard" }));
  const markup = render(DataToolbar, { ...props, appearance: "premium" });
  assert.match(markup, /aria-label="Buscar usuarios"/);
  assert.match(markup, /data-search-active="true"/);
  assert.match(markup, /aria-label="Filtros"/);
  hasClasses(markup, ...premiumControlSurface.split(" "));
  assert.ok(!classTokens(standard).has(premiumControlSurface.split(" ")[0]));
});

test("Premium SectionCard: opt-in graphite panel retains heading, actions and contents", () => {
  const props = { density: "compact", title: "Operacion", description: "Datos operativos", actions: action, children: "Registro", module: "resumen" };
  const standard = render(SectionCard, props);
  assert.equal(standard, render(SectionCard, { ...props, appearance: "standard" }));
  assert.doesNotMatch(standard, /data-appearance=/);
  const markup = render(SectionCard, { ...props, appearance: "premium" });
  assert.match(markup, /data-appearance="premium"/);
  assert.ok(markup.includes("Operacion"));
  assert.ok(markup.includes("Datos operativos"));
  assert.ok(markup.includes("Accion de prueba"));
  assert.ok(markup.includes("Registro"));
  hasClasses(markup, ...premiumSurface.split(" "), ...premiumHeaderSurface.split(" "), "p-3", "sm:p-4");
});

test("Premium operational KPI: error and pending values stay distinct from zero", () => {
  const props = { density: "compact", appearance: "premium", label: "Recargas pendientes", description: "En revision financiera", comparison: "Finanzas", semanticState: "warning", icon: CreditCard };
  const error = render(MetricCard, { ...props, value: "—" });
  const zero = render(MetricCard, { ...props, value: 0 });
  assert.match(error, />—<\/span>/);
  assert.match(zero, />0<\/span>/);
  assert.ok(error.includes("En revision financiera"));
  assert.ok(error.includes("Finanzas"));
  assert.ok(error.includes("var(--semantic-warning)"));
});

test("MetricCard: invalid numeric tokens are sanitized without losing valid labels", () => {
  for (const value of [NaN, Infinity, -Infinity, "NaN CUP", "Infinity%", "-Infinity CUP", "undefined"]) {
    const markup = render(MetricCard, { label: "Importe", value, density: "compact", appearance: "premium" });
    assert.match(markup, />0<\/span>/);
    assert.doesNotMatch(markup, /(?:NaN|Infinity|undefined)(?: CUP|%|<)/);
  }
  const markup = render(MetricCard, { label: "Operación", value: "Sin datos", comparison: "Finanzas", density: "compact", appearance: "premium" });
  assert.ok(markup.includes("Sin datos"));
  assert.ok(markup.includes("Finanzas"));
});

test("Premium EmptyState: neutral inset surface preserves message, action and compact density", () => {
  const props = { density: "compact", title: "Sin captacion", description: "No hay resultados", module: "comercial", icon: CreditCard, action };
  const normal = render(EmptyState, props);
  assert.equal(normal, render(EmptyState, { ...props, appearance: "standard" }));
  const markup = render(EmptyState, { ...props, appearance: "premium" });
  assert.match(markup, /data-appearance="premium"/);
  assert.ok(markup.includes("Sin captacion"));
  assert.ok(markup.includes("No hay resultados"));
  assert.ok(markup.includes("Accion de prueba"));
  hasClasses(markup, ...premiumColumnHeaderSurface.split(" "), ...premiumControlSurface.split(" "), "border-solid", "shadow-none", "p-4", "sm:p-5");
  assert.ok(!classTokens(markup).has("border-dashed"));
});

test("Premium AdminPeriodSelector: graphite controls preserve period navigation and displayed dates", () => {
  const props = { value: "custom", range: { from: "2026-09-30", to: "2026-10-06" }, onChange: noop };
  const normal = render(AdminPeriodSelector, props);
  assert.equal(normal, render(AdminPeriodSelector, { ...props, appearance: "standard" }));
  const markup = render(AdminPeriodSelector, { ...props, appearance: "premium" });
  assert.match(markup, /data-appearance="premium"/);
  assert.match(markup, /aria-label="Selector de período"/);
  for (const label of ["Período anterior", "Período siguiente", "Período", "Volver al período actual", "Abrir selector de rango personalizado"]) {
    assert.ok(markup.includes('aria-label="' + label + '"'));
  }
  assert.match(markup, /30 sept.*6 oct.*2026/);
  hasClasses(markup, ...premiumControlSurface.split(" "), ...premiumColumnHeaderSurface.split(" "), "max-sm:h-11", "max-sm:w-11");
  assert.ok(!classTokens(normal).has(premiumControlSurface.split(" ")[0]));
});

test("Premium period selector: one range label, responsive wrap and custom touch target", () => {
  const range = { from: "2026-09-30", to: "2026-10-06" };
  const props = { value: "custom", range, onChange: noop, appearance: "premium" };
  const markup = render(AdminPeriodSelector, props);
  hasClasses(markup, "sm:flex-row", "sm:flex-wrap", "sm:items-center", "max-sm:min-h-11", "whitespace-normal", "break-words");
  assert.equal((markup.match(/30 sept[^<]*6 oct[^<]*2026/g) || []).length, 1);
  const standard = render(AdminPeriodSelector, { ...props, appearance: "standard" });
  assert.ok(!classTokens(standard).has("sm:flex-wrap"));
  const all = render(AdminPeriodSelector, { ...props, value: "all", range: { from: "", to: "" } });
  assert.ok(all.includes("Todo el historial"));
});

test("Operations FilterSelect: premium graphite and native filter values are retained", () => {
  const props = { labelText: "Estado", value: "accepted", onChange: noop, children: [h("option", { key: "all", value: "" }, "Todos"), h("option", { key: "accepted", value: "accepted" }, "Aceptado")] };
  const standard = render(FilterSelect, props);
  assert.equal(standard, render(FilterSelect, { ...props, appearance: "standard" }));
  const markup = render(FilterSelect, { ...props, appearance: "premium" });
  assert.match(markup, /<select/);
  assert.match(markup, /value="accepted" selected/);
  assert.ok(markup.includes("Aceptado"));
  assert.ok(markup.includes("Estado"));
  hasClasses(markup, ...premiumControlSurface.split(" "), "min-h-11", "min-w-0", "focus-within:ring-2");
});

test("Driver directory empty state: premium graphite is opt-in and retains content", () => {
  const props = { title: "No hay coincidencias", description: "Prueba otro nombre o número" };
  const standard = render(EmptyMarketplaceState, props);
  assert.equal(standard, render(EmptyMarketplaceState, { ...props, appearance: "standard" }));
  const markup = render(EmptyMarketplaceState, { ...props, appearance: "premium" });
  assert.ok(markup.includes(props.title));
  assert.ok(markup.includes(props.description));
  hasClasses(markup, ...premiumColumnHeaderSurface.split(" "), ...premiumControlSurface.split(" "), "border-solid", "sm:min-h-28");
  assert.ok(!classTokens(markup).has("border-dashed"));
});

test("Driver premium directory and 360: responsive surfaces, contact, navigation and permission contracts", () => {
  const source = (name) => readFileSync(new URL("../src/features/admin/" + name, import.meta.url), "utf8");
  const panel = source("MarketplaceSection.tsx");
  const directory = panel.slice(panel.indexOf('<TabsContent value="conductores">'), panel.indexOf('<TabsContent value="clientes">'));
  assert.equal((directory.match(/<FilterSelect appearance="premium"/g) ?? []).length, 5);
  assert.match(directory, /driverSearch/);
  assert.match(directory, /driverWhatsAppLinks\(item.phone\)/);
  assert.match(directory, /onClick=\{\(\) => setDriver360Id\(item.userId\)\}/);
  const rows = directory.slice(directory.indexOf("{visibleDriverRows.map"), directory.indexOf("{visibleDriverRows.length < filteredDriverRows.length"));
  assert.match(rows, /data-driver-row="compact"/);
  assert.match(rows, /grid-cols-2 items-center gap-x-3 gap-y-2 xl:grid-cols-\[minmax\(0,1\.65fr\)/);
  assert.match(rows, /px-3 py-2 transition-colors/);
  assert.match(rows, /premiumSurface, "shadow-none"/);
  assert.doesNotMatch(rows, /premiumColumnHeaderSurface|bg-gradient|blur-3xl/);
  assert.match(rows, /<DriverDirectoryPortrait/);
  assert.match(panel, /function DriverDirectoryPortrait/);
  assert.match(panel, /h-9 w-9 shrink-0/);
  assert.match(rows, /<StatusBadge status=\{item.status\} compact \/>/);
  assert.match(rows, /item\.isAvailable/);
  assert.match(rows, /dateOfRegistration\(item.createdAt\)/);
  assert.match(rows, /item\.phone \?\? "Sin WhatsApp"/);
  assert.match(rows, /item\.vehicleName \?\? "Sin vehículo"/);
  assert.match(rows, /absolute inset-0 z-10 cursor-pointer/);
  assert.match(rows, /focus-visible:ring-inset/);
  assert.match(rows, /aria-label=\{\x60Abrir ficha 360 de/);
  assert.match(rows, /pointer-events-none relative z-20/);
  assert.match(rows, /pointer-events-auto min-h-11/);
  assert.match(rows, /<AdminWhatsAppOpenChooser/);
  assert.match(rows, /Ver ficha 360/);
  assert.match(rows, /xl:min-h-8/);
  const record = source("MarketplaceDriver360Record.tsx");
  assert.match(record, /marketplace-360-hero/);
  assert.match(record, /flex min-w-0 items-start gap-2 rounded-xl border p-2.5/);
  assert.match(record, /premiumColumnHeaderSurface/);
  assert.match(record, /grid min-w-0 grid-cols-2 gap-1 sm:flex sm:flex-wrap/);
  assert.match(record, /aria-selected=\{activeTab === id\}/);
  assert.match(record, /canSeeFinancial/);
  assert.match(record, /canManageDriver/);
  assert.match(record, /onChangeSuspension/);
  assert.match(record, /links=\{whatsApp\}/);
  assert.match(record, /marketplace-360-avatar relative overflow-hidden/);
  const avatarCss = readFileSync(new URL("../src/styles.css", import.meta.url), "utf8");
  assert.match(avatarCss, /\.marketplace-360-avatar\s*\{[^}]*border-radius: 999px;/);
  assert.match(avatarCss, /\.marketplace-360-avatar\s*\{[^}]*border: 1px solid/);
  assert.doesNotMatch(record, /bg-\[#|bg-black/);
  const management = source("MarketplaceDriverManagementPanel.tsx");
  assert.match(management, /driver_document_signed_url/);
  assert.match(management, /admin_update_marketplace_driver_contact_v1/);
  assert.match(management, /not_accepted/);
  assert.match(management, /premiumControlSurface/);
  const editor = source("MarketplaceDriverVehicleEditor.tsx");
  assert.match(editor, /admin_get_marketplace_driver_vehicle_edit_v1/);
  assert.match(editor, /active_job/);
  assert.match(editor, /working/);
  assert.match(editor, /premiumControlSurface/);
  assert.match(editor, /overflow-y-auto overflow-x-hidden/);
});

const testInviteUrl = "https://chat.whatsapp.com/testOnlyNoRealInvite2026";

test("Driver welcome: personalized editable draft uses the currently prepared private invitation", () => {
  const draft = driverWelcomeMessage("María José", testInviteUrl);
  assert.ok(draft.startsWith("¡Hola, María!"));
  assert.ok(draft.includes("Agencia TukTuk"));
  assert.ok(draft.includes(testInviteUrl));
  const rotated = "https://chat.whatsapp.com/testOnlyNewInvite2026";
  assert.ok(!driverWelcomeMessage("María", rotated).includes(testInviteUrl));
  for (const invalid of [null, "", "http://chat.whatsapp.com/testOnlyNoRealInvite2026", "https://evil.invalid/testOnlyNoRealInvite2026", testInviteUrl + "?extra=1"]) {
    assert.equal(tuktukDriverGroupInviteUrl(invalid), null);
    assert.throws(() => driverWelcomeMessage("María", invalid));
  }
  const links = driverWhatsAppLinks("+53 5555 0000", draft);
  for (const link of [links.web, links.desktop]) {
    const url = new URL(link);
    assert.equal(url.searchParams.get("phone"), "5355550000");
    assert.equal(url.searchParams.get("text"), draft);
    assert.equal(url.searchParams.has("p"), false);
    assert.equal(url.searchParams.has("iam"), false);
  }
  assert.ok(driverWelcomeMessage(null, testInviteUrl).startsWith("¡Hola!"));
  assert.ok(driverWelcomeMessage("  ", testInviteUrl).startsWith("¡Hola!"));
  assert.equal(driverWhatsAppLinks(null, draft), null);
  assert.equal(driverWhatsAppLinks("abc", draft), null);
  assert.equal(driverWhatsAppLinks("+53 5555 0000").web, "https://web.whatsapp.com/send?phone=5355550000");
  assert.equal(driverWhatsAppLinks("+53 5555 0000", " ").desktop, "whatsapp://send?phone=5355550000");
});

test("Driver welcome: scoped to TukTuk directory; 360 remains ordinary contact", () => {
  const route = readFileSync(new URL("../src/routes/admin.proyectos.$id.$section.tsx", import.meta.url), "utf8");
  const directory = readFileSync(new URL("../src/features/admin/MarketplaceSection.tsx", import.meta.url), "utf8");
  const record = readFileSync(new URL("../src/features/admin/MarketplaceDriver360Record.tsx", import.meta.url), "utf8");
  assert.match(route, /welcomeDrivers=\{project\.slug === "tuktuk-control"\}/);
  assert.match(directory, /welcomeDrivers = false/);
  assert.match(directory, /prepareLinks=\{welcomeDrivers/);
  assert.match(record, /driverWhatsAppLinks\(contactPhone\)/);
  assert.doesNotMatch(record, /driverWelcomeMessage/);
});

test("Driver WhatsApp: installed app protocol, web alternative and clipboard are independent", () => {
  const directory = readFileSync(new URL("../src/features/admin/MarketplaceSection.tsx", import.meta.url), "utf8");
  const rows = directory.slice(directory.indexOf("{visibleDriverRows.map"), directory.indexOf("{visibleDriverRows.length < filteredDriverRows.length"));
  assert.match(rows, /<AdminWhatsAppOpenChooser/);
  assert.match(rows, /prepareLinks=\{welcomeDrivers/);
  assert.match(rows, /driverName=\{item\.displayName\}/);
  assert.doesNotMatch(rows, /preventDefault|window\.open/);
  assert.match(directory, /await navigator\.clipboard\.writeText\(message\)/);
  assert.match(directory, /setWelcomeCopyFallback\(message\)/);
  assert.match(directory, /value=\{welcomeCopyFallback \?\? ""\}/);
  assert.match(directory, /onFocus=\{\(event\) => event\.currentTarget\.select\(\)\}/);
  assert.equal(driverWhatsAppLinks("+53 5555 0000").web, "https://web.whatsapp.com/send?phone=5355550000");
  const nativeUrl = new URL(driverWhatsAppLinks("+53 5555 0000", driverWelcomeMessage("María", testInviteUrl)).desktop);
  assert.equal(nativeUrl.protocol, "whatsapp:");
  assert.equal(nativeUrl.searchParams.get("text"), driverWelcomeMessage("María", testInviteUrl));
});

test("ModuleHeader premium: opt-in graphite keeps title, actions and compact spacing", () => {
  const props = { title: "Atencion al cliente", description: "Solicitudes", actions: action, icon: CreditCard, density: "compact" };
  const standard = render(ModuleHeader, props);
  assert.equal(standard, render(ModuleHeader, { ...props, appearance: "standard" }));
  const markup = render(ModuleHeader, { ...props, appearance: "premium" });
  assert.match(markup, /data-appearance="premium"/);
  assert.match(markup, /<h1[^>]*>Atencion al cliente<\/h1>/);
  assert.ok(markup.includes("Accion de prueba"));
  hasClasses(markup, ...premiumHeaderSurface.split(" "), "px-3", "py-3", "max-sm:[&_button]:min-h-11");
});

test("FilterToolbar premium: opt-in graphite preserves search and embedded layout", () => {
  const props = { density: "compact", searchValue: "recarga", searchPlaceholder: "Buscar pagos", onSearchChange: noop, showReset: true, onReset: noop };
  const standard = render(FilterToolbar, props);
  assert.equal(standard, render(FilterToolbar, { ...props, appearance: "standard" }));
  const markup = render(FilterToolbar, { ...props, appearance: "premium" });
  assert.match(markup, /data-appearance="premium"/);
  assert.match(markup, /data-search-active="true"/);
  assert.match(markup, /aria-label="Buscar pagos"/);
  assert.match(markup, /aria-label="Filtros"/);
  hasClasses(markup, ...premiumSurface.split(" "), ...premiumControlSurface.split(" "));
  const embedded = render(FilterToolbar, { ...props, embedded: true, appearance: "premium" });
  hasClasses(embedded, "bg-transparent", "border-0", "shadow-none");
});

test("Admin final rollout: migrated modules opt in to shared graphite without global theme overrides", () => {
  const source = (name) => readFileSync(new URL("../src/features/admin/" + name + ".tsx", import.meta.url), "utf8");
  for (const name of ["PagosSection", "PlanesPreciosSection", "ComercialSection", "LicenciasSection", "EmpleadosSection", "RendimientoSection", "AuditoriaSection", "ComunicadosSection", "IntegracionesSection", "ConfiguracionSection"]) {
    assert.match(source(name), /appearance="premium"/, name);
  }
  for (const name of ["MarketplaceCustomerCareWorkspace", "MarketplaceLiteContactCard", "MarketplaceConfigurationWorkspace", "MarketplaceDispatchSettingsCard", "MarketplaceJobReminderSettingsCard", "MarketplaceTerritoryCatalog", "MarketplaceTestCenterV2", "MarketplacePricingSection", "MarketplacePricingLaboratoryV2", "MarketplacePricingV3Diagnostics", "MarketplacePricingV3Hierarchy", "MarketplaceTemporalDraftsV3", "MarketplacePricingGlobalAdjustment", "AdministrationWorkspace", "MarketplaceOffersPanel", "CommercialReferralsPanel", "MarketplaceWelcomePolicyPanel"]) {
    // Migrated Comercial screens now use official ModuleHeader and shared density tokens
    // instead of requiring legacy per-screen graphite classes.
    if (["MarketplaceOffersPanel", "CommercialReferralsPanel", "MarketplaceWelcomePolicyPanel"].includes(name)) {
      assert.match(source(name), /CommercialPageHeader|commercialPremium as cp/, name);
    } else if (["MarketplaceConfigurationWorkspace", "AdministrationWorkspace"].includes(name)) {
      assert.match(source(name), /<ModuleHeader|premiumColumnHeaderSurface/, name);
      assert.doesNotMatch(source(name), /bg-gradient-to-br|from-slate-950/, name);
    } else {
      assert.match(source(name), /admin-graphite-/, name);
    }
  }
  const workspace = source("MarketplaceSection");
  const wallet = workspace.slice(workspace.indexOf('<TabsContent value="billeteras"'), workspace.indexOf('<TabsContent value="configuracion"'));
  assert.match(wallet, /marketplace-record-workspace/);
  assert.match(wallet, /premiumSurface/);
  assert.match(wallet, /formatWalletAmount\(wallet.availableBalance, wallet.currency\)/);
  assert.match(wallet, /topupStatus === value/);
  assert.match(wallet, /setNewTopup\(true\)/);
  const map = workspace.slice(workspace.indexOf('<TabsContent value="mapa"'), workspace.indexOf('<TabsContent value="conductores">'));
  assert.doesNotMatch(map, /admin-graphite-/);
  const css = readFileSync(new URL("../src/styles.css", import.meta.url), "utf8");
  const adapter = css.slice(css.indexOf("/* Opt-in adapters for legacy Admin surfaces."));
  assert.ok(adapter.includes(".dark .admin-graphite-panel"));
  assert.ok(adapter.includes("var(--surface-3) 89%, var(--text-secondary) 11%"));
  assert.doesNotMatch(adapter, /--(?:primary|canvas|surface-1|background)\s*:/);
});


test("Admin navigation: thematic families reuse palette and preserve group membership", () => {
  const expected = { salud: "panel", "manual-procedimientos": "auditoria", trabajos: "trabajos", empresas: "comercial", "": "panel", clientes: "usuarios", etiquetas: "usuarios", comercial: "comercial", planes: "tarifas", rendimiento: "analitica", administracion: "administracion", auditoria: "auditoria" };
  for (const tab of ADMIN_PROJECT_TABS) assert.equal(adminNavTone(tab.slug), expected[tab.slug]);
  for (const slug of ["configuracion","empleados","comunicados","integraciones"]) assert.equal(adminNavTone(slug), "administracion");
  for (const slug of ["pagos","billeteras","recargas"]) assert.equal(adminNavTone(slug), "finanzas");
  assert.equal(adminNavTone("licencias"), "licencias");
  assert.equal(adminNavTone("unknown"), "panel");
  const css = readFileSync(new URL("../src/styles.css", import.meta.url), "utf8");
  for (const [tone, token] of Object.entries({trabajos:"licencias",panel:"resumen",usuarios:"clientes",comercial:"comercial",tarifas:"planes",analitica:"rendimiento",administracion:"configuracion",auditoria:"auditoria",finanzas:"pagos"})) {
    assert.ok(css.includes('[data-nav-tone="' + tone + '"]'), tone);
    assert.ok(css.includes("--nav-accent: var(--module-" + token + ")"), token);
  }
  const styles = css.slice(css.indexOf("/* Thematic Admin navigation."));
  assert.match(styles, /\.admin-nav-icon > svg \{ width: 22px; height: 22px; \}/);
  assert.match(styles, /#admin-desktop-sidebar\[data-state="collapsed"\] \.admin-nav-icon > svg \{ width: 23px; height: 23px; \}/);
  assert.match(styles, /\.admin-nav-item:focus-visible/);
  assert.match(styles, /\[data-admin-reference-drawer="graphite"\] \.admin-nav-item \{ min-height: 44px; \}/);
  assert.match(styles, /prefers-reduced-motion: reduce/);
  assert.doesNotMatch(styles, /--(?:primary|canvas|surface-1|background|semantic-success)\s*:/);
});

test("Admin thematic inner menus use the common premium density without losing selected states", () => {
  const pricing = readFileSync(new URL("../src/features/admin/MarketplacePricingSection.tsx", import.meta.url), "utf8");
  const operational = readFileSync(new URL("../src/features/admin/MarketplaceConfigurationWorkspace.tsx", import.meta.url), "utf8");
  assert.match(pricing, /data-nav-tone="tarifas"/);
  assert.match(pricing, /admin-graphite-nav-item/);
  assert.match(operational, /data-nav-tone="administracion"/);
  assert.match(operational, /premiumColumnHeaderSurface/);
  assert.match(operational, /<ModuleHeader/);
  assert.match(operational, /aria-pressed=\{isSelected\}/);
  assert.match(operational, /grid-cols-2 gap-1\.5 sm:grid-cols-4/);
});


test("Admin submenus: every destination has a stable thematic accent without changing parent groups", () => {
  const groups = {
    trabajos: {resumen:"panel", trabajos:"trabajos", atencion:"comercial", mapa:"mapa", conductores:"equipo", clientes:"usuarios", billeteras:"finanzas", recargas:"recargas", incidencias:"auditoria", configuracion:"administracion"},
    precios: {global:"tarifas", passenger:"usuarios", cargo:"analitica", courier:"trabajos"},
    administracion: {configuracion:"administracion", empleados:"equipo", comunicados:"comercial", integraciones:"licencias"},
    configuracion: {pruebas:"comercial", operacion:"panel", territorio:"trabajos"},
  };
  assert.deepEqual(MARKETPLACE_WORKSPACE_VIEWS.map(v => v.slug), Object.keys(groups.trabajos));
  assert.deepEqual(PRICING_WORKSPACE_VIEWS.map(v => v.code), Object.keys(groups.precios));
  assert.deepEqual(ADMINISTRATION_VIEWS.map(v => v.slug), Object.keys(groups.administracion));
  for (const [group, children] of Object.entries(groups)) {
    for (const [slug, tone] of Object.entries(children)) assert.equal(adminSubnavTone(group, slug), tone);
    assert.equal(new Set(Object.values(children)).size, Object.keys(children).length);
  }
  assert.equal(adminNavTone("trabajos"), "trabajos");
  assert.equal(adminNavTone("planes"), "tarifas");
  const css = readFileSync(new URL("../src/styles.css", import.meta.url), "utf8");
  assert.match(css, /data-nav-tone="equipo".*--module-empleados/);
  assert.match(css, /data-nav-tone="recargas".*--module-pagos.*--module-planes/);
  assert.match(css, /data-nav-tone="mapa".*--module-clientes.*--module-licencias/);
  assert.match(css, /admin-nav-secondary \.admin-nav-icon > svg \{ width: 20px; height: 20px; \}/);
  assert.match(css, /data-nav-submenu/);
  assert.match(css, /admin-nav-secondary\[aria-current="page"\]/);
});

test("Admin submenu accents remain aligned with the shared premium components", () => {
  const pricing = readFileSync(new URL("../src/features/admin/MarketplacePricingSection.tsx", import.meta.url), "utf8");
  const workspace = readFileSync(new URL("../src/features/admin/AdministrationWorkspace.tsx", import.meta.url), "utf8");
  const operational = readFileSync(new URL("../src/features/admin/MarketplaceConfigurationWorkspace.tsx", import.meta.url), "utf8");
  assert.match(pricing, /data-nav-tone=\{adminSubnavTone\("precios",/);
  assert.match(operational, /data-nav-tone=\{adminSubnavTone\("configuracion",/);
  assert.match(workspace, /<ModuleHeader/);
  assert.match(operational, /<ModuleHeader/);
  assert.doesNotMatch(workspace, /bg-gradient|admin-nav-watermark/);
  assert.doesNotMatch(operational, /bg-gradient|admin-nav-watermark/);
  const care = readFileSync(new URL("../src/features/admin/MarketplaceCustomerCareWorkspace.tsx", import.meta.url), "utf8");
  assert.match(care, /data-nav-tone="comercial" className="admin-subnav-tab/);
  assert.match(care, /data-nav-tone="finanzas" className="admin-subnav-tab/);
  assert.match(care, /onKeyDown=\{onCareTabKeyDown\}/);
  assert.match(care, /canManageContact \?/);
  const commercial = readFileSync(new URL("../src/features/admin/ComercialSection.tsx", import.meta.url), "utf8");
  // Five TukTuk areas (including Aliados) plus the non-TukTuk CRM fallback.
  assert.equal((commercial.match(/className="admin-subnav-tab"/g) ?? []).length, 6);
  for (const name of ["Campañas", "Resultados", "Impulsa", "Gestión"]) assert.ok(commercial.includes(name), name);
  // Gestión usa una subnavegación de valores tipados; el destino ofertas ya no tiene botón principal.
  assert.match(commercial, /\["ofertas",\s*"Beneficios de conductores"\]/);
  assert.match(commercial, /setCommercialView\(value\)/);
  assert.match(commercial, /setCommercialView\("impulsa"\)/);
  assert.match(commercial, /setCommercialView\("captacion"\)/);
  assert.match(commercial, /\["referidos",\s*"Referidos y red"\]/);
  assert.match(commercial, /\["configuracion",\s*"Configuración general"\]/);
});

test("Configuración replaces the Administration label without duplicate entries or route changes", () => {
  const group = ADMIN_PROJECT_TABS.find(item => item.slug === "administracion");
  assert.ok(group && "children" in group);
  assert.equal(group.label, "Configuración");
  assert.equal(ADMIN_PROJECT_TABS.filter(item => item.label === "Configuración").length, 1);
  assert.ok(ADMIN_PROJECT_TABS.every(item => item.label !== "Administración"));
  assert.deepEqual(group.children.map(item => [item.slug, item.label, item.permission]), [
    ["configuracion", "Ajustes generales", "settings.view"],
    ["empleados", "Empleados", "members.view"],
    ["comunicados", "Comunicados", "settings.view"],
    ["integraciones", "Integraciones", "settings.view"],
  ]);
  assert.equal(MARKETPLACE_WORKSPACE_VIEWS.find(item => item.slug === "configuracion").label, "Configuración operativa");
  const workspace = readFileSync(new URL("../src/features/admin/AdministrationWorkspace.tsx", import.meta.url), "utf8");
  // La categoría despliega sus destinos en el menú principal, no en una segunda barra.
  const route = readFileSync(new URL("../src/routes/admin.tsx", import.meta.url), "utf8");
  assert.doesNotMatch(workspace, /aria-label="Secciones de configuración del proyecto TukTuk"/);
  assert.match(route, /data-nav-submenu/);
  assert.match(route, /permissions\.includes\(child\.permission\)/);
  assert.match(route, /section: child\.slug/);
  assert.match(route, /onClick=\{\(\) => toggleSubmenu\("configuracion"\)\}/);
  assert.doesNotMatch(route, /onOpenConfiguration/);
});


test("Configuration parent selects general settings or the first authorized child", () => {
  const group = ADMIN_PROJECT_TABS.find(item => item.slug === "administracion");
  assert.ok(group && "children" in group);
  assert.equal(adminGroupDefault(group)?.slug, "configuracion");
  assert.equal(adminGroupDefault({...group, children: group.children.filter(child => child.permission === "members.view")})?.slug, "empleados");
  assert.equal(adminGroupDefault({...group, children: []}), undefined);
  const route = readFileSync(new URL("../src/routes/admin.tsx", import.meta.url), "utf8");
  // El padre abre el submenú; se navega a cada sección desde sus enlaces autorizados.
  assert.match(route, /aria-controls=\{configurationGroupId\}/);
  assert.match(route, /hidden=\{!groupOpen\}/);
  assert.match(route, /onClick=\{\(\) => toggleSubmenu\("configuracion"\)\}/);
  assert.match(route, /const groupOpen = configurationExpanded/);
  assert.match(route, /params=\{\{\s*id: project.id,\s*section: child.slug/);
  assert.doesNotMatch(route, /configurationPageActive|onOpenConfiguration/);
});

test("Marketplace compact directories share one responsive row and preserve actions", () => {
  const panel = readFileSync(new URL("../src/features/admin/MarketplaceSection.tsx", import.meta.url), "utf8");
  const start = panel.indexOf('<TabsContent value="clientes"');
  const end = panel.indexOf('<TabsContent value="incidencias"', start);
  const block = panel.slice(start, end);
  for (const kind of ["customer","wallet","topup"]) assert.ok(block.includes('data-marketplace-record="' + kind + '"'));
  assert.equal((block.match(/marketplace-record-workspace/g) ?? []).length, 3);
  assert.doesNotMatch(block, /sm:hidden|lg:hidden|hidden grid-cols|bg-gradient-to-br|mix-blend-screen/);
  assert.match(block, /setCustomerId\(customer\.customerId\)/);
  assert.match(block, /customerSearchInput/);
  assert.match(block, /setCustomerSort/);
  assert.match(block, /walletSearch/);
  assert.match(block, /topupSearch/);
  assert.match(block, /setTopup\(/);
  assert.match(block, /canManagePayments/);
  assert.match(block, /PaginationButton query=\{customers\}/);
  assert.match(panel, /receiptsByTopup = useMemo/);
  const css = readFileSync(new URL("../src/styles.css", import.meta.url), "utf8");
  assert.match(css, /@container \(min-width: 850px\)/);
  assert.match(css, /marketplace-record-icon/);
  assert.match(css, /marketplace-record-summary:focus-visible/);
  assert.match(css, /marketplace-record-filter\[aria-pressed="true"\]/);
});

test("Compact Marketplace tabs preserve separate customer and payment permission gates", () => {
  const panel = readFileSync(new URL("../src/features/admin/MarketplaceSection.tsx", import.meta.url), "utf8");
  assert.match(panel, /\{canCustomers \? \(\s*<TabsContent value="clientes">/);
  assert.match(panel, /<\/TabsContent>\s*\) : null\}\s*\{canPayments \? \(\s*<>\s*<TabsContent value="billeteras"/);
  assert.match(panel, /<\/TabsContent>\s*<\/>\s*\) : null\}\s*<TabsContent value="incidencias">/);
  assert.match(panel, /enabled: tab === "clientes" && canCustomers/);
  assert.match(panel, /enabled: tab === "billeteras" && canPayments/);
  assert.match(panel, /enabled: tab === "recargas" && canPayments/);
});

test("Conductores: verification filters distinguish false from unknown and include the entire directory", async () => {
  const { matchesDriverVerification } = await import("../src/features/admin/driver-verification-filter.ts");
  const drivers = Array.from({ length: 82 }, (_, index) => ({
    id: index, verified: index === 30 || index === 81,
  }));
  assert.deepEqual(drivers.filter(d => matchesDriverVerification("verified", d.verified)).map(d => d.id), [30, 81]);
  assert.equal(drivers.filter(d => matchesDriverVerification("unverified", d.verified)).length, 80);
  assert.equal(matchesDriverVerification("unverified", undefined), false);
  assert.equal(matchesDriverVerification("verified", undefined), false);
  assert.equal(matchesDriverVerification("", undefined), true);
  const directory = readFileSync(new URL("../src/features/admin/MarketplaceSection.tsx", import.meta.url), "utf8");
  assert.match(directory, /useDriverVerifications\(projectId, driverRows\.map/);
  assert.ok(directory.indexOf("useDriverVerifications(projectId, driverRows.map") < directory.indexOf("const filteredDriverRows"));
  assert.ok(directory.indexOf("const filteredDriverRows") < directory.indexOf("const visibleDriverRows = filteredDriverRows.slice"));
  assert.match(directory, /matchesDriverVerification\(driverVerificationFilter,/);
  assert.match(directory, /labelText="Verificación"/);
  assert.match(directory, /setDriverVerificationFilter\(""\)/);
  assert.match(directory, /verificationFilterUnavailable/);
});


test("Navegación: siluetas únicas por destino y jerarquía, sin repetir iconos entre padres e hijos", () => {
  const primary = ADMIN_PROJECT_TABS.map(tab => tab.icon);
  const work = MARKETPLACE_WORKSPACE_VIEWS.map(tab => tab.icon);
  const pricing = PRICING_WORKSPACE_VIEWS.map(tab => tab.icon);
  const settings = ADMINISTRATION_VIEWS.map(tab => tab.icon);
  const checkUnique = (name, icons) => assert.equal(new Set(icons).size, icons.length, `Iconos repetidos en ${name}`);
  checkUnique("menú principal", primary);
  checkUnique("Trabajos", work);
  checkUnique("Centro de precios", pricing);
  checkUnique("Configuración", settings);
  checkUnique("todos los destinos", [...primary, ...work, ...pricing, ...settings]);

  const workGroup = ADMIN_PROJECT_TABS.find(tab => tab.slug === "trabajos");
  const operations = MARKETPLACE_WORKSPACE_VIEWS.find(tab => tab.slug === "trabajos");
  const users = ADMIN_PROJECT_TABS.find(tab => tab.slug === "clientes");
  const drivers = MARKETPLACE_WORKSPACE_VIEWS.find(tab => tab.slug === "conductores");
  const wallets = MARKETPLACE_WORKSPACE_VIEWS.find(tab => tab.slug === "billeteras");
  const topups = MARKETPLACE_WORKSPACE_VIEWS.find(tab => tab.slug === "recargas");
  assert.notEqual(workGroup.icon, operations.icon);
  assert.notEqual(users.icon, drivers.icon);
  assert.notEqual(wallets.icon, topups.icon);
});

test("Comercial: Impulsa y Aliados distintos; submenú Gestión con iconos semánticos propios", () => {
  const commercial = readFileSync(new URL("../src/features/admin/ComercialSection.tsx", import.meta.url), "utf8");
  const styles = readFileSync(new URL("../src/features/admin/commercial-premium.ts", import.meta.url), "utf8");
  assert.match(commercial, /<Target \/><\/span>\s*Campañas/);
  assert.match(commercial, /<TrendingUp \/><\/span>\s*Resultados/);
  assert.match(commercial, /<Rocket \/><\/span>\s*Impulsa/);
  assert.match(commercial, /<Handshake \/><\/span>\s*Aliados/);
  assert.match(commercial, /<Layers \/><\/span>\s*Gestión/);
  assert.match(commercial, /configuracion: SlidersHorizontal/);
  assert.match(commercial, /referidos: GitFork/);
  assert.match(commercial, /ofertas: Gift/);
  assert.match(commercial, /captacion: UserPlus/);
  assert.match(commercial, /<ChildIcon className="size-4 shrink-0" aria-hidden="true" \/>/);
  assert.match(styles, /managementNavItem: "flex min-w-0 min-h-11 items-center gap-2/);
  const operationalConfig = readFileSync(new URL("../src/features/admin/MarketplaceConfigurationWorkspace.tsx", import.meta.url), "utf8");
  const cancellationBlock = operationalConfig.slice(operationalConfig.indexOf('id: "cancelaciones"'));
  assert.match(cancellationBlock, /icon: CalendarX2/);
});


test("Driver welcome: dropdown fetches only on opening, gates both WhatsApp transports until resolved", () => {
  const directory = readFileSync(new URL("../src/features/admin/MarketplaceSection.tsx", import.meta.url), "utf8");
  const chooser = readFileSync(new URL("../src/features/admin/ImpulsaWhatsAppOpenChooser.tsx", import.meta.url), "utf8");
  assert.match(directory, /rpc\("admin_get_tuktuk_conductor_group_invite_v1", \{/);
  assert.match(directory, /target_project_id: projectId/);
  assert.match(directory, /driverWelcomeMessage\(displayName, invite\)/);
  assert.match(directory, /return \{ links, onChooseApplication: \(\) => \{ void copyDriverWelcome\(message\); \} \}/);
  assert.match(chooser, /if \(next && prepareLinks\)/);
  assert.match(chooser, /if \(revision === request\.current\) setPrepared\(result\)/);
  assert.match(chooser, /const links = prepareLinks \? prepared\?\.links : initialLinks/);
  assert.match(chooser, /!links \?/);
  assert.match(chooser, /href=\{links\.desktop\}/);
  assert.match(chooser, /href=\{links\.web\}/);
  assert.match(chooser, /prepared\?\.onChooseApplication\?\.\(\)/);
});

test("Pulso opt-in: compact, tinted, wrap-safe and preserves full data", () => {
  const markup = render(MetricCard, {
    label: "Crédito pendiente de cobrar", value: "1234567.89 CUP",
    description: "Comisión aún por recuperar", density: "compact",
    appearance: "premium", layout: "pulse", semanticState: "warning",
  });
  assert.match(markup, /data-metric-layout="pulse"/);
  assert.match(markup, /color-mix\(in oklab, var\(--semantic-warning\) 22%, var\(--border-default\)\)/);
  assert.match(markup, /px-3 py-2/);
  assert.match(markup, /flex-wrap items-baseline/);
  assert.match(markup, /1234567.89 CUP/);
  assert.match(markup, /Comisión aún por recuperar/);
  assert.doesNotMatch(markup, /min-h-28|truncate|font-mono/);
  assert.match(markup, /font-sans/);
  const loading = render(MetricCard, {
    label: "Oculto", value: "1234567.89 CUP", layout: "pulse", isLoading: true,
  });
  assert.doesNotMatch(loading, /1234567.89 CUP/);
});


test("Pulse destination filters are scoped, whitelisted, and preserve existing controls", () => {
  assert.equal(readPulseDestinationFilters("trabajos", {estadoCarrera:"settled"}).jobs,"settled");
  assert.equal(readPulseDestinationFilters("trabajos", {estadoCarrera:"all"}).jobs,"");
  assert.equal(readPulseDestinationFilters("trabajos", {estadoCarrera:"fake-cohort"}).jobs,undefined);
  assert.equal(readPulseDestinationFilters("conductores", {estadoConductor:"active",estadoCarrera:"settled"}).drivers,"active");
  assert.equal(readPulseDestinationFilters("conductores", {estadoConductor:"active",estadoCarrera:"settled"}).jobs,undefined);
  assert.equal(readPulseDestinationFilters("billeteras", {estadoBilletera:"all"}).wallets,"");
  assert.equal(readPulseDestinationFilters("clientes", {ordenClientes:"recent"}).customers,"recent");
  assert.equal(readPulseDestinationFilters("incidencias", {estadoIncidencia:"open"}).incidents,"open");
  assert.equal(readPulseDestinationFilters("trabajos", {estadoCarrera:{toString:null}}).jobs,undefined);
});
