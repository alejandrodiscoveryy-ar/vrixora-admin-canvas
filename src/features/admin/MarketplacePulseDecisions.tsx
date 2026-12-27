import { useQuery } from "@tanstack/react-query";
import { useState, type ReactNode } from "react";
import { MetricCard } from "@/components/admin/MetricCard";
import PulseFinanceLayout from "./PulseFinanceLayout";
import { Link } from "@tanstack/react-router";
import {
  AlertTriangle, ArrowUpRight, Banknote, CarFront, Activity, BarChart3,
  CheckCircle2, Clock3, MapPinOff, ShieldAlert, Users, WalletCards, ListChecks,
} from "lucide-react";
import { parseOperationalPulse, type PulsePeriod } from "@/lib/operational-pulse";
import { Button } from "@/components/ui/button";
import { getSupabaseClient } from "@/lib/supabase";
import type { MarketplaceOverview } from "@/lib/services";

type Radar = {
  checked_at: string;
  working: number;
  gps_recent: number;
  gps_missing: number;
  profile_ready: number;
  profile_blocked: number;
  radar_reachable: number;
};
const amount = (n: number | null | undefined) => n == null ? "—" : new Intl.NumberFormat("es-ES", { maximumFractionDigits: 2 }).format(n) + " CUP";
const number = (n: number | null | undefined) =>
  n == null || !Number.isFinite(n) ? "—" : new Intl.NumberFormat("es-ES").format(n);

async function readRadar(projectId: string): Promise<Radar> {
  const { data, error } = await getSupabaseClient().rpc("admin_get_marketplace_radar_readiness", {
    target_project_id: projectId,
  });
  if (error) throw error;
  if (!data || typeof data !== "object") throw new Error("RADAR_UNAVAILABLE");
  const source = data as Record<string, unknown>;
  const fields = ["working", "gps_recent", "gps_missing", "profile_ready", "profile_blocked", "radar_reachable"];
  for (const field of fields) {
    if (typeof source[field] !== "number" || !Number.isFinite(source[field]) || Number(source[field]) < 0) {
      throw new Error("RADAR_INVALID");
    }
  }
  return data as Radar;
}

function OpenView({ projectId, vista, children }: {
  projectId: string;
  vista: "trabajos" | "recargas" | "mapa" | "clientes" | "incidencias" | "conductores";
  children: ReactNode;
}) {
  return (
    <Link to="/admin/proyectos/$id/$section" params={{ id: projectId, section: "trabajos" }}
      search={{ vista }}
      className="inline-flex min-h-11 sm:min-h-8 shrink-0 items-center gap-1 rounded-lg border border-border-default bg-surface-2 px-2.5 py-1.5 text-xs font-semibold text-primary transition-colors hover:bg-surface-3 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring">
      {children} <ArrowUpRight aria-hidden="true" className="h-3.5 w-3.5" />
    </Link>
  );
}

type PulseDestination = "trabajos" | "recargas" | "mapa" | "clientes" | "incidencias" | "conductores";

// El enlace envuelve la tarjeta aprobada: mismo diseño premium, sin panel adicional.
function PulseMetricLink({
  projectId, vista, label, children, enabled = true, estadoRecarga,
}: {
  projectId: string;
  vista: PulseDestination;
  label: string;
  children: ReactNode;
  enabled?: boolean;
  estadoRecarga?: "requested" | "confirmed";
}) {
  if (!enabled) return <>{children}</>;
  return (
    <Link
      to="/admin/proyectos/$id/$section"
      params={{ id: projectId, section: "trabajos" }}
      search={estadoRecarga ? { vista, estadoRecarga } : { vista }}
      aria-label={`Abrir ${label} en ${vista}`}
      title={`Abrir ${label}`}
      className="group block h-full min-w-0 cursor-pointer rounded-[var(--radius-card)] transition-[filter] hover:brightness-105 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring focus-visible:ring-offset-2 focus-visible:ring-offset-background"
    >
      {children}
    </Link>
  );
}

export default function MarketplacePulseDecisions({
  projectId, overview, overviewError, canPayments, canManagePayments, canAnalytics, canCustomers,
}: {
  projectId: string;
  overview: MarketplaceOverview | undefined;
  overviewError: boolean;
  canPayments: boolean;
  canManagePayments: boolean;
  canAnalytics: boolean;
  canCustomers: boolean;
}) {
  const [period, setPeriod] = useState<PulsePeriod>("week");
  const radar = useQuery({
    queryKey: ["marketplace-radar-readiness", projectId],
    queryFn: () => readRadar(projectId),
    refetchInterval: (query) => query.state.status === "error" ? 120_000 : 30_000,
    staleTime: 30_000, refetchIntervalInBackground: false, retry: 1, refetchOnWindowFocus: false,
  });
  const summary = useQuery({
    queryKey: ["marketplace-operational-pulse-v1", projectId, canAnalytics, canPayments, canManagePayments, canCustomers],
    queryFn: async () => {
      const { data, error } = await getSupabaseClient().rpc("admin_get_operational_pulse_v1", {
        target_project_id: projectId,
      });
      if (error) throw error;
      return parseOperationalPulse(data);
    },
    enabled: canAnalytics || canPayments,
    refetchInterval: (query) => query.state.status === "error" ? 600_000 : 300_000,
    staleTime: 300_000, refetchIntervalInBackground: false, retry: 1, refetchOnWindowFocus: false,
  });

  const live = radar.isError ? null : radar.data;
  const stats = summary.isError ? null : summary.data?.periods?.[period];
  const topups = summary.isError ? null : summary.data?.topups;
  const commissions = summary.isError ? null : summary.data?.commissions;
  const operation = overviewError ? null : overview;
  const summaryLoading = (canAnalytics || canPayments) && summary.isPending;
  const incomplete = radar.isError || ((canAnalytics || canPayments) && summary.isError) || overviewError;
  const loading = radar.isPending || summaryLoading || (!overview && !overviewError);
  const cardBase = { density: "compact" as const, appearance: "premium" as const, layout: "pulse" as const };

  return (
    <div className="space-y-3">
      {incomplete ? (
        <p role="alert" className="flex items-center gap-2 rounded-[var(--radius-control)] border border-[var(--semantic-warning-border)] bg-[var(--semantic-warning-surface)] px-3 py-2 text-xs text-[var(--semantic-warning-foreground)]">
          <AlertTriangle aria-hidden="true" className="h-4 w-4 shrink-0" />
          Datos parciales: las cifras que faltan se muestran como «—», no como cero.
        </p>
      ) : null}
      <section aria-labelledby="pulse-now-heading" className="space-y-2">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <h3 id="pulse-now-heading" className="flex items-center gap-2 text-[15px] font-semibold text-text-primary"><span aria-hidden="true" className="rounded-[var(--radius-control)] border border-[var(--module-resumen-border)] bg-[var(--module-resumen-surface)] p-1.5 text-primary"><Activity className="size-4" /></span>Operación ahora</h3>
          {loading ? <span className="text-xs text-text-secondary">Consultando…</span> : null}
        </div>
        <div className="grid grid-cols-2 gap-2 sm:gap-3 lg:grid-cols-4 xl:grid-cols-4 max-[350px]:grid-cols-1">
          <PulseMetricLink projectId={projectId} vista="conductores" label="Conductores trabajando">
            <MetricCard {...cardBase} label="Conductores trabajando" value={number(live?.working)}
              description={live ? number(live.gps_recent) + " con GPS reciente" : "Jornada activa"}
              icon={CarFront} module="resumen" isLoading={radar.isPending} />
          </PulseMetricLink>
          <PulseMetricLink projectId={projectId} vista="trabajos" label="Esperando conductor">
            <MetricCard {...cardBase} label="Esperando conductor" value={number(operation?.jobsPublished)}
              description="Publicadas" icon={Clock3}
              semanticState={operation && operation.jobsPublished > 0 ? "warning" : "info"} isLoading={!overview && !overviewError} />
          </PulseMetricLink>
          <PulseMetricLink projectId={projectId} vista="trabajos" label="En seguimiento">
            <MetricCard {...cardBase} label="En seguimiento" value={number(operation?.jobsActive)}
              description="Asignadas o por liquidar" icon={ListChecks} semanticState="info"
              isLoading={!overview && !overviewError} />
          </PulseMetricLink>
          <PulseMetricLink projectId={projectId} vista="incidencias" label="Incidencias abiertas">
            <MetricCard {...cardBase} label="Incidencias abiertas" value={number(operation?.jobsIncidentOpen)}
              icon={AlertTriangle}
              semanticState={operation && operation.jobsIncidentOpen > 0 ? "danger" : undefined} isLoading={!overview && !overviewError} />
          </PulseMetricLink>
        </div>
        <div className="flex flex-wrap items-center justify-between gap-2 rounded-[var(--radius-control)] border border-border-default bg-surface-2/60 px-2.5 py-1.5">
          <div className="min-w-0">
            <p className="flex items-center gap-1.5 text-xs font-medium text-text-primary">
              <MapPinOff aria-hidden="true" className="h-4 w-4 shrink-0" />
              {number(live?.gps_missing)} trabajando sin GPS reciente
            </p>
          </div>
          <OpenView projectId={projectId} vista="mapa">Ver mapa</OpenView>
        </div>
      </section>

      <section aria-labelledby="pulse-activity-heading" className="space-y-2 border-t border-border-default pt-2">
        <header className="flex flex-wrap items-center justify-between gap-2">
          <div className="flex flex-wrap items-center gap-2">
            <h3 id="pulse-activity-heading" className="flex items-center gap-2 text-[15px] font-semibold text-text-primary"><span aria-hidden="true" className="rounded-[var(--radius-control)] border border-[var(--module-planes-border)] bg-[var(--module-planes-surface)] p-1.5 text-[var(--module-planes-foreground)]"><BarChart3 className="size-4" /></span>Actividad del negocio</h3>
            {summary.data?.as_of_day && !summary.isError ? (
              <p className="mt-0.5 text-xs text-text-secondary">Corte {summary.data.as_of_day.split("-").reverse().join("/")}</p>
            ) : null}
          </div>
          {canAnalytics ? <div className="flex gap-1 rounded-[var(--radius-control)] border border-border-default bg-surface-2 p-0.5" role="group" aria-label="Período de actividad">
            {([["today", "Hoy"], ["week", "7 días"], ["month", "30 días"]] as const).map(([value, label]) => (
              <Button key={value} type="button" variant={period === value ? "default" : "outline"} size="sm"
                aria-pressed={period === value} onClick={() => setPeriod(value)} className="min-h-11 px-2.5 sm:min-h-8">{label}</Button>
            ))}
          </div> : null}
        </header>
        {canAnalytics ? (
          <div className="grid grid-cols-2 gap-2 sm:gap-3 lg:grid-cols-4 xl:grid-cols-4 max-[350px]:grid-cols-1">
            <PulseMetricLink projectId={projectId} vista="trabajos" label="Solicitudes">
              <MetricCard {...cardBase} label="Solicitudes" value={number(stats?.requested)}
                icon={CarFront} module="planes" isLoading={summaryLoading} />
            </PulseMetricLink>
            <PulseMetricLink projectId={projectId} vista="trabajos" label="Carreras realizadas">
              <MetricCard {...cardBase} label="Carreras realizadas" value={number(stats?.completed)}
                icon={CheckCircle2} module="planes" isLoading={summaryLoading} />
            </PulseMetricLink>
            <PulseMetricLink projectId={projectId} vista="trabajos" label="Canceladas">
              <MetricCard {...cardBase} label="Canceladas" value={number(stats?.cancelled)}
                icon={ShieldAlert} isLoading={summaryLoading} />
            </PulseMetricLink>
            <PulseMetricLink projectId={projectId} vista="clientes" label="Clientes nuevos" enabled={canCustomers}>
              <MetricCard {...cardBase} label="Clientes nuevos" value={number(stats?.new_clients)}
                description={canCustomers ? undefined : "Permiso requerido"} icon={Users}
                module="planes" isLoading={summaryLoading} />
            </PulseMetricLink>
          </div>
        ) : (
          <p className="text-xs text-text-secondary">Para ver el histórico se requiere permiso de Analítica.</p>
        )}
        <details className="text-xs leading-relaxed text-text-secondary">
          <summary className="min-h-11 cursor-pointer py-2 font-medium sm:min-h-8 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring">Cómo se cuentan las cifras</summary>
          <p className="pb-1">Solicitudes: Por fecha de creación. Realizadas: Por fecha de finalización; incluyen reservas anteriores. Canceladas: Por fecha de cancelación. Clientes nuevos: registros del período. Cada indicador cuenta su propio evento, no un porcentaje de las solicitudes. Hora de Cuba.</p>
          <p className="pb-1">GPS: sin posición en los últimos 5 min no significa conductor inactivo. Actualización: radar 30 s, operación 3 min, actividad y economía 5 min.</p>
        </details>
      </section>

      {canPayments ? (
        <section aria-labelledby="pulse-finance-heading" className="space-y-2 border-t border-border-default pt-2">
          <header className="flex flex-wrap items-center justify-between gap-2">
            <div className="flex flex-wrap items-center gap-2">
              <h3 id="pulse-finance-heading" className="flex items-center gap-2 text-[15px] font-semibold text-text-primary"><span aria-hidden="true" className="rounded-[var(--radius-control)] border border-[var(--semantic-success-border)] bg-[var(--semantic-success-surface)] p-1.5 text-[var(--semantic-success-foreground)]"><Banknote className="size-4" /></span>Resultado económico</h3>
              <p className="text-xs text-text-secondary">Desde el inicio · CUP</p>
            </div>
            <OpenView projectId={projectId} vista="trabajos">Ver operaciones</OpenView>
          </header>
          <PulseFinanceLayout
            commissions={<>
              <MetricCard {...cardBase} className="@[300px]/finance:col-span-2 @[550px]/finance:col-span-1" label="Comisiones generadas"
                value={amount(commissions?.generated)} description="Netas de reversos" icon={Banknote} module="planes"
                isLoading={summaryLoading} />
              <MetricCard {...cardBase} label="Cobradas en dinero real" value={amount(commissions?.collected)}
                description={commissions && commissions.generated > 0 ? new Intl.NumberFormat("es-ES", { maximumFractionDigits: 1 }).format(commissions.collected * 100 / commissions.generated) + "% de las generadas" : "Cobros aplicados a carreras"}
                icon={CheckCircle2} semanticState="success" isLoading={summaryLoading} />
              <MetricCard {...cardBase} label="Crédito pendiente de cobrar" value={amount(commissions?.pending_credit)}
                description="Comisión por recuperar" icon={Clock3}
                semanticState="warning" isLoading={summaryLoading} />
            </>}
            topups={<>
              <PulseMetricLink projectId={projectId} vista="recargas" label="Recargas por verificar" estadoRecarga="requested">
                <MetricCard {...cardBase} label="Recargas por verificar" value={amount(topups?.pending_amount)}
                  description={topups ? number(topups.pending_count) + " solicitudes · no ingresado" : "Pendientes de comprobar"}
                  icon={WalletCards} semanticState={topups && topups.pending_count > 0 ? "warning" : undefined} isLoading={summaryLoading} />
              </PulseMetricLink>
              <PulseMetricLink projectId={projectId} vista="recargas" label="Recargas vigentes" estadoRecarga="confirmed">
                <MetricCard {...cardBase} label="Recargas vigentes" value={amount(topups?.confirmed_net)}
                  description={topups?.confirmed_count == null ? "Permiso o datos no disponibles" : number(topups.confirmed_count) + " confirmadas · netas de anulaciones"}
                  icon={WalletCards} isLoading={summaryLoading} />
              </PulseMetricLink>
            </>}
            topupNote={<details className="rounded-[var(--radius-control)] border border-border-default bg-surface-2/50 px-2.5">
              <summary className="min-h-11 cursor-pointer py-2 text-xs font-semibold text-text-secondary sm:min-h-8 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring">Detalle económico</summary>
              <p className="pb-2 text-xs text-text-secondary">Las comisiones generadas incluyen dinero real cobrado, crédito pendiente de recuperar y otras fuentes, si corresponden. Las recargas no equivalen a ingresos bancarios conciliados ni a ganancia por comisión.</p>
              <p className="pb-2 text-xs font-semibold tabular-nums text-text-primary">Valor bruto liquidado: {amount(commissions?.gross_jobs)} <span className="font-normal text-text-secondary">· No es ingreso de la plataforma.</span></p>
            </details>}
          />
          {commissions && (commissions.promotional > 0 || commissions.recycled_impulsa > 0) ? (
            <p className="rounded-[var(--radius-control)] border border-border-default bg-surface-2/60 px-2.5 py-1.5 text-xs text-text-secondary">
              Otras fuentes sin entrada de dinero nuevo: {commissions.promotional > 0 ? "promocional " + amount(commissions.promotional) : ""}
              {commissions.promotional > 0 && commissions.recycled_impulsa > 0 ? " · " : ""}
              {commissions.recycled_impulsa > 0 ? "Impulsa reutilizado " + amount(commissions.recycled_impulsa) : ""}.
            </p>
          ) : null}
          {!canAnalytics ? <p className="text-xs text-text-secondary">El desglose de comisiones requiere permiso de Analítica.</p> : null}
        </section>
      ) : null}
    </div>
  );
}
