import { useQuery } from "@tanstack/react-query";
import { useState, type ReactNode } from "react";
import { MetricCard } from "@/components/admin/MetricCard";
import PulseFinanceLayout from "./PulseFinanceLayout";
import AgencyCommissionCollections from "./AgencyCommissionCollections";
import { PulseBlock, PulseDashboardLayout, PULSE_KPI_GRID } from "./PulseDashboardLayout";
import { Link } from "@tanstack/react-router";
import {
  AlertTriangle, Banknote, CarFront,
  CheckCircle2, Clock3, ShieldAlert, Users, WalletCards, ListChecks,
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

type PulseDestination = "trabajos" | "recargas" | "clientes" | "incidencias" | "conductores" | "billeteras" | "rendimiento";
type PulseFilters = {
  estadoRecarga?: "requested" | "confirmed";
  estadoCarrera?: "all" | "published" | "settled";
  estadoConductor?: "all" | "active";
  estadoBilletera?: "all";
  estadoIncidencia?: "open";
  ordenClientes?: "recent";
};

// El enlace envuelve la tarjeta aprobada: mismo diseño premium, sin panel adicional.
export function PulseMetricLink({
  projectId, vista, label, children, enabled = true, className, destinationLabel, description, ...filters
}: {
  projectId: string;
  vista: PulseDestination;
  label: string;
  children: ReactNode;
  enabled?: boolean;
  className?: string;
  destinationLabel?: string;
  description?: string;
} & PulseFilters) {
  if (!enabled) return <>{children}</>;
  return (
    <Link
      to="/admin/proyectos/$id/$section"
      params={{ id: projectId, section: vista === "rendimiento" ? "rendimiento" : "trabajos" }}
      search={vista === "rendimiento" ? {} : { vista, ...filters }}
      aria-label={`Abrir ${label} en ${destinationLabel ?? vista}`}
      aria-description={description}
      title={`Abrir ${label}`}
      className={`group block h-full min-w-0 cursor-pointer rounded-[var(--radius-card)] transition-[filter] hover:brightness-105 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring focus-visible:ring-offset-2 focus-visible:ring-offset-background ${className ?? ""}`}
    >
      {children}
    </Link>
  );
}

export default function MarketplacePulseDecisions({
  projectId, overview, overviewError, canPayments, canManagePayments, canAnalytics, canCustomers, canCommercial, operationExtras,
}: {
  projectId: string;
  overview: MarketplaceOverview | undefined;
  overviewError: boolean;
  canPayments: boolean;
  canManagePayments: boolean;
  canAnalytics: boolean;
  canCustomers: boolean;
  canCommercial: boolean;
  operationExtras: ReactNode;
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
      <PulseDashboardLayout>
      <PulseBlock kind="operation" context="Conductores, servicios e incidencias"
        actions={loading ? <span className="text-xs text-text-secondary">Consultando…</span> : null}>
        <div className={PULSE_KPI_GRID}>
          <PulseMetricLink projectId={projectId} vista="conductores" label="Conductores trabajando" estadoConductor="all" description="Jornada activa; GPS reciente indica posición de los últimos cinco minutos.">
            <MetricCard {...cardBase} label="Conductores trabajando" value={number(live?.working)}
              description={live ? number(live.gps_recent) + " con GPS reciente" : "Jornada activa"}
              icon={CarFront} module="resumen" isLoading={radar.isPending} />
          </PulseMetricLink>
          <PulseMetricLink projectId={projectId} vista="trabajos" label="Esperando conductor" estadoCarrera="published">
            <MetricCard {...cardBase} label="Esperando conductor" value={number(operation?.jobsPublished)}
              description="Publicadas" icon={Clock3}
              semanticState={operation && operation.jobsPublished > 0 ? "warning" : "info"} isLoading={!overview && !overviewError} />
          </PulseMetricLink>
          <PulseMetricLink projectId={projectId} vista="trabajos" label="En seguimiento" estadoCarrera="all">
            <MetricCard {...cardBase} label="En seguimiento" value={number(operation?.jobsActive)}
              description="Asignadas o por liquidar" icon={ListChecks} semanticState="info"
              isLoading={!overview && !overviewError} />
          </PulseMetricLink>
          <PulseMetricLink projectId={projectId} vista="incidencias" label="Incidencias abiertas" estadoIncidencia="open">
            <MetricCard {...cardBase} label="Incidencias abiertas" value={number(operation?.jobsIncidentOpen)}
              icon={AlertTriangle}
              semanticState={operation && operation.jobsIncidentOpen > 0 ? "danger" : undefined} isLoading={!overview && !overviewError} />
          </PulseMetricLink>
        </div>
        {operationExtras}
      </PulseBlock>

      <PulseBlock kind="activity" context={<>Solicitudes, viajes y clientes{summary.data?.as_of_day && !summary.isError ? ` · corte ${summary.data.as_of_day.split("-").reverse().join("/")}` : ""}</>}
        actions={canAnalytics ? <div className="flex flex-wrap gap-1 rounded-[var(--radius-control)] border border-border-default bg-surface-2 p-0.5" role="group" aria-label="Período de actividad">
            {([["today", "Hoy"], ["week", "7 días"], ["month", "30 días"]] as const).map(([value, label]) => (
              <Button key={value} type="button" variant={period === value ? "default" : "outline"} size="sm"
                aria-pressed={period === value} onClick={() => setPeriod(value)} className="min-h-11 px-2.5 sm:min-h-8">{label}</Button>
            ))}
        </div> : null}>
        {canAnalytics ? (
          <div className={PULSE_KPI_GRID}>
            <PulseMetricLink projectId={projectId} vista="trabajos" label="Solicitudes" estadoCarrera="all" description="Por fecha de creación; abre Operaciones.">
              <MetricCard {...cardBase} label="Solicitudes" value={number(stats?.requested)}
                icon={CarFront} module="planes" isLoading={summaryLoading} />
            </PulseMetricLink>
            <PulseMetricLink projectId={projectId} vista="trabajos" label="Carreras realizadas" estadoCarrera="all" description="Por fecha de finalización, incluye reservas anteriores; abre Operaciones.">
              <MetricCard {...cardBase} label="Carreras realizadas" value={number(stats?.completed)}
                icon={CheckCircle2} module="planes" isLoading={summaryLoading} />
            </PulseMetricLink>
            <PulseMetricLink projectId={projectId} vista="trabajos" label="Canceladas" estadoCarrera="all" description="Por fecha de cancelación; abre Operaciones.">
              <MetricCard {...cardBase} label="Canceladas" value={number(stats?.cancelled)}
                icon={ShieldAlert} isLoading={summaryLoading} />
            </PulseMetricLink>
            <PulseMetricLink projectId={projectId} vista="clientes" label="Clientes nuevos" enabled={canCustomers} ordenClientes="recent" description="Registros del período, hora de Cuba; abre Clientes ordenados por registro reciente.">
              <MetricCard {...cardBase} label="Clientes nuevos" value={number(stats?.new_clients)}
                description={canCustomers ? undefined : "Permiso requerido"} icon={Users}
                module="planes" isLoading={summaryLoading} />
            </PulseMetricLink>
          </div>
        ) : (
          <p className="text-xs text-text-secondary">Para ver el histórico se requiere permiso de Analítica.</p>
        )}
      </PulseBlock>

      {canPayments ? (
        <PulseBlock kind="finance" context="Comisiones y saldo aportado · desde el inicio">
          <PulseFinanceLayout
            commissions={<>
              <PulseMetricLink projectId={projectId} vista="trabajos" label="Comisiones generadas" estadoCarrera="settled"
                destinationLabel="operaciones liquidadas" className="@[300px]/finance:col-span-2 @[550px]/finance:col-span-1">
                <MetricCard {...cardBase} label="Comisiones generadas"
                  value={amount(commissions?.generated)} description="Netas de reversos" icon={Banknote} module="planes"
                  isLoading={summaryLoading} />
              </PulseMetricLink>
              <PulseMetricLink projectId={projectId} vista="billeteras" label="Cobradas en dinero real" estadoBilletera="all">
                <MetricCard {...cardBase} label="Cobradas en dinero real" value={amount(commissions?.collected)}
                  description={commissions && commissions.generated > 0 ? new Intl.NumberFormat("es-ES", { maximumFractionDigits: 1 }).format(commissions.collected * 100 / commissions.generated) + "% de las generadas" : "Cobros aplicados a carreras"}
                  icon={CheckCircle2} semanticState="success" isLoading={summaryLoading} />
              </PulseMetricLink>
              <PulseMetricLink projectId={projectId} vista={canAnalytics && canCommercial ? "rendimiento" : "billeteras"} label="Crédito pendiente de cobrar"
                destinationLabel={canAnalytics && canCommercial ? "Analítica, deuda actual" : "billeteras"} estadoBilletera="all">
                <MetricCard {...cardBase} label="Crédito pendiente de cobrar" value={amount(commissions?.pending_credit)}
                  description="Comisión por recuperar" icon={Clock3}
                  semanticState="warning" isLoading={summaryLoading} />
              </PulseMetricLink>
              {commissions && commissions.promotional > 0 ? <PulseMetricLink projectId={projectId} vista="billeteras" label="Comisión promocional" estadoBilletera="all">
                <MetricCard {...cardBase} label="Comisión promocional" value={amount(commissions.promotional)} description="Sin dinero nuevo" icon={WalletCards} />
              </PulseMetricLink> : null}
              {commissions && commissions.recycled_impulsa > 0 ? <PulseMetricLink projectId={projectId} vista="billeteras" label="Impulsa reutilizado" estadoBilletera="all">
                <MetricCard {...cardBase} label="Impulsa reutilizado" value={amount(commissions.recycled_impulsa)} description="Sin dinero nuevo" icon={WalletCards} />
              </PulseMetricLink> : null}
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
          />
          {canAnalytics ? <AgencyCommissionCollections projectId={projectId} marketplace={commissions} topups={topups}/> : <p className="text-xs text-text-secondary">El desglose de comisiones requiere permiso de Analítica.</p>}
        </PulseBlock>
      ) : null}
      </PulseDashboardLayout>
    </div>
  );
}
