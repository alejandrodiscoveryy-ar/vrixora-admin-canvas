import React from "react";
import { renderToStaticMarkup } from "react-dom/server";
import { readdirSync } from "node:fs";
import { pathToFileURL } from "node:url";
import { resolve } from "node:path";
import { CarFront, Clock, AlertTriangle, Banknote, CheckCircle, WalletCards } from "lucide-react";
import { MetricCard, type MetricCardProps } from "../src/components/admin/MetricCard";
import PulseFinanceLayout from "../src/features/admin/PulseFinanceLayout";
const css = readdirSync(".output/public/assets").find(x => x.startsWith("styles-") && x.endsWith(".css"));
if (!css) throw new Error("Missing compiled stylesheet");
const metrics: MetricCardProps[] = [
  { label: "Conductores trabajando", value: "4", description: "4 con GPS reciente", module: "resumen", icon: CarFront },
  { label: "Esperando conductor", value: "0", description: "Publicadas y vigentes", semanticState: "info", icon: Clock },
  { label: "Incidencias abiertas", value: "3", description: "Por resolver", semanticState: "danger", icon: AlertTriangle },
  { label: "Crédito pendiente de cobrar", value: "1234567.89 CUP", description: "Por recuperar", semanticState: "warning", icon: Clock },
];
const finances: MetricCardProps[] = [
  { label: "Comisiones generadas", value: "12.345 CUP", description: "Total neto de reversos", module: "planes", icon: Banknote },
  { label: "Cobradas en dinero real", value: "9.876 CUP", description: "80% de las generadas", semanticState: "success", icon: CheckCircle },
  { label: "Crédito pendiente de cobrar", value: "2.469 CUP", description: "Comisión por recuperar", semanticState: "warning", icon: Clock },
  { label: "Recargas por verificar", value: "7.650 CUP", description: "6 solicitudes · no ingresado", semanticState: "warning", icon: WalletCards },
  { label: "Recargas vigentes", value: "35.000 CUP", description: "17 confirmadas · netas de anulaciones", icon: WalletCards },
];
const note = "Las recargas no equivalen a ingresos bancarios conciliados ni a ganancia por comisión.";
const financeCard = (item: MetricCardProps, idx: number, className?: string) =>
  <MetricCard key={idx} {...item} density="compact" appearance="premium" layout="pulse" className={className}/>;
// The historical comparison grid must not depend on utility classes that
// disappear from the production bundle after a layout migration.
const historicalGridCss = `
#stacked,#pulse{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:8px}
#finance-before>div:first-child{display:grid;grid-template-columns:minmax(0,1fr);gap:8px}
#finance-before>div:nth-child(2){display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:8px}
@media(max-width:350px){#stacked,#pulse,#finance-before>div:nth-child(2){grid-template-columns:minmax(0,1fr)}}
@media(min-width:390px){#finance-before>div:first-child{grid-template-columns:repeat(2,minmax(0,1fr))}#finance-before>div:first-child>div:first-child{grid-column:span 2/span 2}}
@media(min-width:640px){#stacked,#pulse,#finance-before>div:first-child,#finance-before>div:nth-child(2){gap:12px}}
@media(min-width:1024px){#stacked,#pulse{grid-template-columns:repeat(4,minmax(0,1fr))}#finance-before>div:first-child{grid-template-columns:repeat(3,minmax(0,1fr))}#finance-before>div:first-child>div:first-child{grid-column:span 1/span 1}}
`;
const href = pathToFileURL(resolve(".output/public/assets", css)).href;
console.log('<!doctype html><html lang="es" class="dark"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><link rel="stylesheet" href="' + href + '"><style>' + historicalGridCss + '</style><body style="margin:0">' +
  renderToStaticMarkup(<main className="space-y-4 p-3">
    {(["stacked", "pulse"] as const).map(layout =>
      <section id={layout} key={layout} className="grid grid-cols-2 gap-2 sm:gap-3 lg:grid-cols-4 xl:grid-cols-4 max-[350px]:grid-cols-1">
        {metrics.map(props => <MetricCard key={props.label} {...props} density="compact" appearance="premium" layout={layout} />)}
      </section>)}
    <section id="finance-before" className="space-y-2">
      <div className="grid grid-cols-1 gap-2 min-[390px]:grid-cols-2 sm:gap-3 lg:grid-cols-3">
        {finances.slice(0,3).map((item,i) => financeCard(item,i,i===0?"min-[390px]:col-span-2 lg:col-span-1":undefined))}
      </div>
      <div className="grid grid-cols-2 gap-2 sm:gap-3 max-[350px]:grid-cols-1">
        {finances.slice(3).map((item,i) => financeCard(item,i))}
      </div>
      <p className="text-[11px] leading-relaxed text-text-tertiary">{note}</p>
    </section>
    <section id="finance-after">
      <PulseFinanceLayout
        commissions={finances.slice(0,3).map((item,i) => financeCard(item,i,i===0?"@[300px]/finance:col-span-2 @[550px]/finance:col-span-1":undefined))}
        topups={finances.slice(3).map((item,i) => financeCard(item,i))}
        topupNote={<details className="rounded-[var(--radius-control)] border border-border-default bg-surface-2/50 px-2.5">
          <summary className="min-h-11 cursor-pointer py-2 text-xs font-semibold text-text-secondary sm:min-h-8">Detalle económico</summary>
          <p className="pb-2 text-xs text-text-secondary">{note}</p>
        </details>}
      />
    </section>
  </main>) + "</body></html>");
