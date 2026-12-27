import React from "react";
import { renderToStaticMarkup } from "react-dom/server";
import { readdirSync } from "node:fs";
import { pathToFileURL } from "node:url";
import { resolve } from "node:path";
import { CarFront, Clock, AlertTriangle } from "lucide-react";
import { MetricCard, type MetricCardProps } from "../src/components/admin/MetricCard";
const css = readdirSync(".output/public/assets").find(x => x.startsWith("styles-") && x.endsWith(".css"));
if (!css) throw new Error("Missing compiled stylesheet");
const metrics: MetricCardProps[] = [
  { label: "Conductores trabajando", value: "4", description: "4 con GPS reciente", module: "resumen", icon: CarFront },
  { label: "Esperando conductor", value: "0", description: "Publicadas y vigentes", semanticState: "info", icon: Clock },
  { label: "Incidencias abiertas", value: "3", description: "Por resolver", semanticState: "danger", icon: AlertTriangle },
  { label: "Crédito pendiente de cobrar", value: "1234567.89 CUP", description: "Por recuperar", semanticState: "warning", icon: Clock },
];
const href = pathToFileURL(resolve(".output/public/assets", css)).href;
console.log('<!doctype html><html lang="es" class="dark"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><link rel="stylesheet" href="' + href + '"><body style="margin:0">' +
  renderToStaticMarkup(<main className="space-y-4 p-3">
    {(["stacked", "pulse"] as const).map(layout =>
      <section id={layout} key={layout} className="grid grid-cols-2 gap-2 sm:gap-3 lg:grid-cols-4 xl:grid-cols-4 max-[350px]:grid-cols-1">
        {metrics.map(props => <MetricCard key={props.label} {...props} density="compact" appearance="premium" layout={layout} />)}
      </section>)}
  </main>) + "</body></html>");
