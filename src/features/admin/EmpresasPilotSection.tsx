import { useEffect, useRef, useState } from "react";
import { RotateCcw } from "lucide-react";
import { Button } from "@/components/ui/button";
import { getElToqueIntegration } from "@/lib/eltoque-integration";
import CompanyReviewInbox from "./CompanyReviewInbox";
import CompanyAccessProvisioning from "./CompanyAccessProvisioning";
import CompanyContactAdmin from "./CompanyContactAdmin";
import CompanyManualRegister from "./CompanyManualRegister";
import CompanyIntakeInbox from "./CompanyIntakeInbox";
import CompanyFleetPlanningOwner from "./CompanyFleetPlanningOwner";
import CompanyOwnFleetAdmin from "./CompanyOwnFleetAdmin";
import demoDocument from "./empresas-pilot/demo.html?raw";

function havanaDay(d: Date) { return new Intl.DateTimeFormat("en-CA",{timeZone:"America/Havana",year:"numeric",month:"2-digit",day:"2-digit"}).format(d); }
function exchangeSnapshot(settings: Awaited<ReturnType<typeof getElToqueIntegration>>) {
  const updated = new Date(settings.rateUpdatedAt);
  if (settings.rateSource !== "elTOQUE" || settings.baseCurrency !== "USD" || settings.chargeCurrency !== "CUP" || settings.autoCurrency !== "USD" || !settings.autoSyncEnabled || settings.lastAutoSyncStatus !== "ok" || !Number.isFinite(settings.currentRate) || settings.currentRate <= 0 || settings.currentRate > 100000 || !Number.isFinite(updated.getTime()) || havanaDay(updated) !== havanaDay(new Date())) throw new Error("La tasa USD/CUP de elTOQUE de hoy no está disponible.");
  return { cents: Math.round(settings.currentRate * 100), date: updated.toISOString() };
}
/**
 * Isolated review only: opaque origin and deny-by-default CSP remain intact.
 * Only a validated read-only USD/CUP rate/date is embedded; messaging remains limited to visual theme, height and scroll.
 */
export default function EmpresasPilotSection({ projectId }: { projectId: string }) {
  const [revision, setRevision] = useState(0);
  const [height, setHeight] = useState(600);
  const [rate, setRate] = useState<{cents:number;date:string} | null>(null);
  const [rateError,setRateError] = useState(false);
  useEffect(() => {
    let cancelled=false;
    setRate(null);setRateError(false);
    getElToqueIntegration(projectId).then(exchangeSnapshot).then(value=>{if(!cancelled)setRate(value)}).catch(()=>{if(!cancelled)setRateError(true)});
    return ()=>{cancelled=true};
  },[projectId,revision]);
  const embeddedDocument=rate ? demoDocument.replace("<body>", `<body data-embedded="true" data-fx-cents="${rate.cents}" data-fx-date="${rate.date}">`) : "";
  const frame = useRef<HTMLIFrameElement>(null);
  function syncTheme() {
    const root = document.documentElement;
    const theme = root.classList.contains("dark") || root.dataset.theme === "dark" ? "dark" : "light";
    frame.current?.contentWindow?.postMessage({kind: "TUKTUK_EMPRESAS_THEME", theme}, "*");
  }
  useEffect(() => {
    const observer = new MutationObserver(syncTheme);
    observer.observe(document.documentElement, {attributes:true, attributeFilter:["class","data-theme"]});
    return () => observer.disconnect();
  }, []);
  useEffect(() => {
    const measure = (event: MessageEvent) => {
      if (event.source !== frame.current?.contentWindow || event.origin !== "null") return;
      if (event.data?.kind === "TUKTUK_EMPRESAS_SHOW_TOP") {
        frame.current?.scrollIntoView({ block: "start", behavior: "auto" });
        return;
      }
      if (event.data?.kind !== "TUKTUK_EMPRESAS_HEIGHT" ||
          typeof event.data.height !== "number" || !Number.isFinite(event.data.height) ||
          event.data.height < 1 || event.data.height > 150000) return;
      setHeight(Math.max(180, Math.ceil(event.data.height) + 2));
    };
    window.addEventListener("message", measure);
    return () => window.removeEventListener("message", measure);
  }, []);
  function reset() {
    setHeight(600);
    setRevision((n) => n + 1);
  }
  return (
    <section className="min-w-0 px-1 sm:px-2" aria-label="TukTuk Empresas">
      <CompanyManualRegister projectId={projectId} commercialDetails={<CompanyContactAdmin projectId={projectId}/>}/>
      <details className="mt-3 rounded-xl border border-border bg-card text-card-foreground">
        <summary className="cursor-pointer px-3 py-3 text-sm font-semibold">Gestión de solicitudes y distribución</summary>
        <div className="border-t border-border p-3">
      <CompanyIntakeInbox projectId={projectId}/>
      <CompanyAccessProvisioning projectId={projectId}/>
      <CompanyReviewInbox projectId={projectId}/>
      <CompanyOwnFleetAdmin projectId={projectId}/>
      <CompanyFleetPlanningOwner projectId={projectId}/>
      <details className="mt-2 rounded-lg border border-border">
        <summary className="cursor-pointer p-3 text-sm text-muted-foreground">Vista de planificación y procedimientos</summary>
      {!rate ? <div className="p-4 text-sm">{rateError ? <>No se puede consultar la tasa USD/CUP vigente de elTOQUE. <Button type="button" variant="ghost" onClick={reset}>Reintentar</Button></> : "Consultando la tasa vigente de elTOQUE…"}</div> : <iframe
        ref={frame}
        key={revision}
        title="TukTuk Empresas - demostración interactiva"
        sandbox="allow-scripts allow-forms allow-downloads"
        referrerPolicy="no-referrer"
        srcDoc={embeddedDocument}
        scrolling="no"
        onLoad={() => {
          syncTheme();
          frame.current?.contentWindow?.postMessage({kind: "TUKTUK_EMPRESAS_MEASURE"}, "*");
        }}
        className="block w-full scroll-mt-14 border-0 bg-transparent"
        style={{ height }}
      />}
      <div className="flex justify-end">
        <Button type="button" variant="ghost" size="sm" onClick={reset}>
          <RotateCcw className="size-4" /> Reiniciar demostración
        </Button>
      </div>
      </details>
        </div>
      </details>
    </section>
  );
}
