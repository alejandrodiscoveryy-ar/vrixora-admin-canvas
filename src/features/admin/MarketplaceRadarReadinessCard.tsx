import { useId, useState } from "react";
import { useQuery } from "@tanstack/react-query";
import {
  Activity,
  AlertTriangle,
  BellRing,
  ChevronDown,
  MapPin,
  MapPinOff,
  Navigation,
  RadioTower,
  ShieldCheck,
  UsersRound,
  UserRoundCheck,
} from "lucide-react";
import { getSupabaseClient } from "@/lib/supabase";

type RadarReadiness = {
  checked_at: string;
  gps_ttl_seconds: number;
  working: number;
  gps_recent: number;
  gps_missing: number;
  gps_unconfirmed: number;
  gps_no_contact: number;
  gps_rests_today: number;
  gps_watch_active: boolean;
  profile_ready: number;
  profile_blocked: number;
  radar_reachable: number;
  android_push_enabled: number;
  android_channel_v2: number;
};

type MetricTone = "neutral" | "signal" | "eligible";

type CategoryReach = {
  category: string;
  working: number;
  fresh: number;
  requests: number;
  sent: number;
  opened: number;
  accepted: number;
};

type RadarFunnel = {
  checkedAt: string;
  requests: number;
  settled: number;
  cancelled: number;
  noOffers: number;
  offersWithoutAssignment: number;
  unrecorded: number;
  categories: CategoryReach[];
};

const vehicleNames: Record<string, string> = {
  motorcycle: "Moto", tricycle: "Triciclo", light_car: "Auto", comfort: "Confort",
  bicitaxi: "Bicitaxi", bicycle: "Bicicleta", van: "Furgoneta", truck: "Camión", other: "Otra",
};
const countValid = (n: number) => Number.isSafeInteger(n) && n >= 0;

// Un único resumen a demanda, sin contactos, coordenadas ni bucles por carrera.
async function getRadarFunnel(projectId: string): Promise<RadarFunnel> {
  const { data, error } = await getSupabaseClient().rpc("admin_get_marketplace_radar_funnel_v1", {
    target_project_id: projectId,
  });
  if (error) throw error;
  const row = data as RadarFunnel | null;
  if (!row || !Number.isFinite(Date.parse(row.checkedAt)) ||
      ![row.requests, row.settled, row.cancelled, row.noOffers,
        row.offersWithoutAssignment, row.unrecorded].every(countValid) ||
      !Array.isArray(row.categories) || !row.categories.every((r) =>
        r && typeof r.category === "string" &&
        [r.working, r.fresh, r.requests, r.sent, r.opened, r.accepted].every(countValid) &&
        r.fresh <= r.working)) {
    throw new Error("RADAR_FUNNEL_RESPONSE_INVALID");
  }
  return row;
}

function CategoryReachList({ funnel }: { funnel: RadarFunnel }) {
  // Igual que Salud, se muestra el instante del servidor en la zona del dispositivo.
  const captured = new Date(funnel.checkedAt);
  const time = captured.toLocaleTimeString("es", {
    hour: "2-digit", minute: "2-digit", hour12: false,
  });
  const day = captured.toLocaleDateString("es", { day: "2-digit", month: "2-digit" });
  return (
    <div className="space-y-2">
      <h4 className="font-semibold text-white">Alcance por modalidad</h4>
      <p>Consulta del <time dateTime={funnel.checkedAt}>{day} a las {time}</time> (hora local). El GPS cubre los 5 minutos anteriores a la consulta. Los demás datos cubren 14 días y excluyen pruebas y pedidos de operador.</p>
      {funnel.categories.length === 0 ? <p>Sin actividad registrada.</p> : (
        <ul className="space-y-1.5">
          {funnel.categories.map((item) => (
            <li key={item.category} className="rounded-lg border border-white/10 bg-white/[0.035] px-2.5 py-2">
              <div className="flex flex-wrap items-baseline justify-between gap-1">
                <strong className="text-white">{vehicleNames[item.category] ?? item.category}</strong>
                <span className={item.working > 0 && item.fresh === 0 ? "text-amber-200" : "text-cyan-100"}>
                  GPS reciente en {item.fresh} de {item.working} trabajando
                </span>
              </div>
              <dl className="mt-1.5 grid grid-cols-2 gap-1 tabular-nums sm:grid-cols-4">
                <div><dt>Solicitudes</dt><dd className="font-semibold text-white">{item.requests}</dd></div>
                <div><dt>Con aviso enviado</dt><dd className="font-semibold text-white">{item.sent}</dd></div>
                <div><dt>Abrieron</dt><dd className="font-semibold text-white">{item.opened}</dd></div>
                <div><dt>Aceptaron</dt><dd className="font-semibold text-white">{item.accepted}</dd></div>
              </dl>
            </li>
          ))}
        </ul>
      )}
      <p>Los avisos, aperturas y aceptaciones cuentan conductores distintos por modalidad solicitada. Un mismo conductor puede aparecer en varias modalidades.</p>
    </div>
  );
}

function Metric({
  label,
  value,
  note,
  tone = "neutral",
  icon: Icon,
  fullOnMobile = false,
}: {
  label: string;
  value: number;
  note?: string;
  tone?: MetricTone;
  icon: typeof MapPin;
  fullOnMobile?: boolean;
}) {
  const surface =
    tone === "signal"
      ? "border-cyan-400/25 bg-gradient-to-br from-cyan-400/[0.12] to-cyan-950/[0.10]"
      : tone === "eligible"
        ? "border-emerald-400/25 bg-gradient-to-br from-emerald-400/[0.12] to-emerald-950/[0.10]"
        : "border-white/[0.09] bg-white/[0.035]";
  const emphasis =
    tone === "signal"
      ? "text-cyan-200"
      : tone === "eligible"
        ? "text-emerald-200"
        : "text-white";
  const iconTone =
    tone === "signal"
      ? "border-cyan-400/20 bg-cyan-400/10 text-cyan-200"
      : tone === "eligible"
        ? "border-emerald-400/20 bg-emerald-400/10 text-emerald-200"
        : "border-white/10 bg-white/5 text-slate-300";

  return (
    <div
      title={note}
      className={
        "relative min-w-0 rounded-[14px] border px-3 py-2.5 shadow-[0_10px_22px_-18px_rgba(0,0,0,0.8)] transition-colors sm:px-3.5 " +
        surface +
        (fullOnMobile ? " col-span-2 sm:col-span-1" : "")
      }
    >
      <div className="flex min-w-0 items-center gap-2">
        <span className={"flex h-6 w-6 shrink-0 items-center justify-center rounded-lg border " + iconTone}>
          <Icon aria-hidden="true" className="h-3.5 w-3.5" />
        </span>
        <span className="min-w-0 text-[11px] font-medium leading-tight text-slate-300">
          {label}
        </span>
      </div>
      <div className="mt-1.5 flex items-end justify-between gap-2">
        <strong className={"text-[25px] font-bold leading-none tracking-tight tabular-nums sm:text-[27px] " + emphasis}>
          {value}
        </strong>
        {tone !== "neutral" ? (
          <span aria-hidden="true" className={"mb-0.5 h-1.5 w-1.5 shrink-0 rounded-full " + (tone === "signal" ? "bg-cyan-400/70" : "bg-emerald-400/70")} />
        ) : null}
      </div>
    </div>
  );
}

export default function MarketplaceRadarReadinessCard({ projectId }: { projectId: string }) {
  const [diagnosisOpen, setDiagnosisOpen] = useState(false);
  const [funnelOpen, setFunnelOpen] = useState(false);
  const diagnosisId = useId();
  const readiness = useQuery({
    queryKey: ["marketplace-radar-readiness", projectId],
    queryFn: async () => {
      const { data, error } = await getSupabaseClient().rpc(
        "admin_get_marketplace_radar_readiness",
        { target_project_id: projectId },
      );
      if (error) throw error;
      return data as RadarReadiness;
    },
    refetchInterval: 30_000,
    staleTime: 10_000,
    retry: 1,
  });
  const funnel = useQuery({
    queryKey: ["marketplace-radar-funnel-14d", projectId],
    queryFn: () => getRadarFunnel(projectId),
    enabled: diagnosisOpen && funnelOpen,
    staleTime: 60_000,
    retry: 1,
  });
  const d = readiness.isError ? undefined : readiness.data;
  const problem = d != null && d.working > 0 && d.radar_reachable === 0;

  return (
    <section
      aria-label="Diagnóstico de disponibilidad del GPS"
      className="relative isolate min-w-0 overflow-hidden rounded-[18px] border border-cyan-300/[0.13] bg-gradient-to-br from-[#11252c] via-[#101e27] to-[#0b1720] p-3 shadow-[0_20px_48px_-38px_rgba(8,145,178,0.55)] sm:p-3.5"
    >
      <div aria-hidden="true" className="pointer-events-none absolute inset-x-0 top-0 h-px bg-gradient-to-r from-transparent via-cyan-300/35 to-transparent" />
      <div aria-hidden="true" className="pointer-events-none absolute -right-12 -top-16 h-36 w-36 rounded-full bg-cyan-400/[0.035] blur-3xl" />
      <div className="relative flex min-w-0 items-center justify-between gap-2">
        <div className="flex min-w-0 items-center gap-2.5">
          <span className="flex h-8 w-8 shrink-0 items-center justify-center rounded-[10px] border border-cyan-300/20 bg-cyan-400/[0.08] text-cyan-200">
            <MapPin className="h-4 w-4" aria-hidden="true" />
          </span>
          <div className="min-w-0">
            <h3 className="text-sm font-semibold tracking-tight text-white sm:text-[15px]">GPS operativo</h3>
            <p className="hidden text-[11px] text-slate-400 sm:block">Disponibilidad técnica en tiempo real</p>
          </div>
        </div>
        <div className="flex shrink-0 items-center gap-1.5 sm:gap-2">
          {d ? (
            <button
              type="button"
              aria-expanded={diagnosisOpen}
              aria-controls={diagnosisId}
              aria-label={diagnosisOpen ? "Ocultar diagnóstico GPS" : "Ver diagnóstico GPS"}
              onClick={() => setDiagnosisOpen((open) => !open)}
              className="inline-flex min-h-9 items-center gap-1.5 rounded-lg border border-cyan-400/20 bg-cyan-400/[0.055] px-2.5 text-[11px] font-semibold text-cyan-200 transition-colors hover:border-cyan-300/40 hover:bg-cyan-400/[0.09] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-cyan-400/70 sm:px-3"
            >
              <span className="sm:hidden">Detalles</span>
              <span className="hidden sm:inline">Ver diagnóstico</span>
              <ChevronDown aria-hidden="true" className={`h-3.5 w-3.5 shrink-0 transition-transform ${diagnosisOpen ? "rotate-180" : ""}`} />
            </button>
          ) : null}
          <span
            role="status"
            aria-label={readiness.isFetching ? "Actualizando disponibilidad GPS" : "Actualización automática cada 30 segundos"}
            className="inline-flex shrink-0 items-center gap-1.5 rounded-full border border-white/10 bg-black/20 px-2 py-1.5 text-[10px] font-medium text-slate-300 sm:px-2.5"
          >
            <Activity aria-hidden="true" className="h-3 w-3 text-cyan-300" />
            <span className="sm:hidden">{readiness.isFetching ? "…" : "30 s"}</span>
            <span className="hidden sm:inline">{readiness.isFetching ? "Actualizando…" : "Cada 30 s"}</span>
          </span>
        </div>
      </div>

      {readiness.isPending ? <p className="mt-2 text-xs text-slate-300">Consultando disponibilidad…</p> : null}
      {readiness.isError ? <p role="alert" className="mt-2 text-xs text-amber-200">No se pudo consultar la disponibilidad GPS. No se muestran valores estimados.</p> : null}

      {d ? (
        <>
          <div className="relative mt-3 grid grid-cols-2 gap-2 sm:grid-cols-3 xl:grid-cols-5">
            <Metric label="Trabajando" value={d.working} icon={UsersRound} />
            <Metric label="GPS reciente" value={d.gps_recent} tone="signal" icon={MapPin} note={d.working > 0 ? `${Math.round(d.gps_recent * 100 / d.working)} % de los que trabajan` : "Sin jornada activa"} />
            <Metric label="Aptos" value={d.profile_ready} icon={ShieldCheck} note="Perfil y vehículo aptos" />
            <Metric label="Candidatos con GPS" value={d.radar_reachable} tone="eligible" icon={Navigation} note="Preselección técnica" />
            <Metric label="Alertas Android" value={d.android_channel_v2} icon={BellRing} fullOnMobile note="Canal Android V2" />
          </div>

          {d.gps_unconfirmed > 0 ? (
            <div className="relative mt-2.5 flex flex-wrap items-center gap-x-3 gap-y-1 rounded-lg border border-amber-400/25 bg-amber-400/[0.08] px-2.5 py-2 text-[11px] leading-relaxed tabular-nums text-amber-100">
              <strong className="inline-flex items-center gap-1.5">
                <MapPinOff aria-hidden="true" className="h-3.5 w-3.5 shrink-0" />
                Disponibilidad sin confirmar · {d.gps_unconfirmed}
              </strong>
              <span>{d.gps_no_contact} sin contacto</span>
              <span>{d.gps_unconfirmed - d.gps_no_contact} con contacto reciente</span>
              <span className="text-slate-300">15 min o más sin GPS</span>
            </div>
          ) : null}

          {problem ? (
            <p role="status" className="mt-2.5 flex items-center gap-2 rounded-lg border border-amber-400/25 bg-amber-400/[0.08] px-2.5 py-2 text-[11px] font-medium text-amber-100">
              <AlertTriangle aria-hidden="true" className="h-3.5 w-3.5 shrink-0" />
              Sin candidatos aptos con GPS reciente.
            </p>
          ) : d.working === 0 ? (
            <p role="status" className="mt-2.5 flex items-center gap-2 text-[11px] font-medium text-amber-200">
              <AlertTriangle aria-hidden="true" className="h-3.5 w-3.5 shrink-0" />
              No hay conductores trabajando.
            </p>
          ) : null}

          <div id={diagnosisId} hidden={!diagnosisOpen} className="relative mt-2 border-t border-white/[0.09] pt-2">
            <div className="space-y-2 rounded-xl border border-white/[0.08] bg-black/[0.12] px-3 py-3 text-[11px] leading-relaxed text-slate-300">
              <p>GPS reciente: últimos 5 minutos · Actualización cada 30 s</p>
              <div className="grid gap-2 sm:grid-cols-2 xl:grid-cols-3">
                <span className="inline-flex min-w-0 items-center gap-1.5">
                  <MapPinOff aria-hidden="true" className="h-3.5 w-3.5 shrink-0" />
                  Sin GPS reciente: <strong className="text-white">{d.gps_missing}</strong>
                </span>
                <span className="inline-flex min-w-0 items-center gap-1.5">
                  <UserRoundCheck aria-hidden="true" className="h-3.5 w-3.5 shrink-0" />
                  Perfil o vehículo no apto: <strong className="text-white">{d.profile_blocked}</strong>
                </span>
                <span className="inline-flex min-w-0 items-center gap-1.5">
                  <RadioTower aria-hidden="true" className="h-3.5 w-3.5 shrink-0" />
                  Alertas Android V2: {d.android_channel_v2} de {d.android_push_enabled} con token
                </span>
              </div>
              {typeof d.gps_rests_today === "number" ? (
                <div className="space-y-1 border-t border-white/10 pt-2">
                  <p className="font-medium text-white">
                    Pasos automáticos a Descansando por desconexión hoy · {d.gps_rests_today}
                  </p>
                  <p>Tras 15 minutos sin ubicación, el radar distingue si hubo contacto con la app en los últimos 15 minutos.</p>
                  <p>{d.gps_watch_active
                    ? "A partir de 10 minutos sin GPS se solicita un aviso por jornada si hay un dispositivo habilitado. Tras 30 minutos sin GPS ni contacto se pasa a Descansando. Las carreras en curso, pendientes de cierre y las incidencias abiertas quedan protegidas."
                    : "Los avisos y el descanso por desconexión están en pausa."}</p>
                </div>
              ) : null}
              <p>La selección definitiva depende de radio, expansión, prioridad, servicio y compatibilidad.</p>
              <p>Los indicadores pueden solaparse. El diagnóstico no cambia el estado de los conductores.</p>
              <div className="border-t border-white/10 pt-3">
                <button type="button" onClick={() => setFunnelOpen((open) => !open)}
                  aria-expanded={funnelOpen}
                  className="rounded-lg border border-cyan-400/25 bg-cyan-400/10 px-3 py-2 text-xs font-semibold text-cyan-100">
                  {funnelOpen ? "Ocultar diagnóstico de solicitudes" : "Ver solicitudes y conductores por modalidad · 14 días"}
                </button>
                {funnelOpen ? (
                  <div className="mt-3 space-y-2" role="status">
                    {funnel.isPending ? <p>Consultando radar de carreras reales…</p> : null}
                    {funnel.isError ? <p className="text-amber-200">No se pudo completar la auditoría; no mostramos cifras parciales.</p> : null}
                    {funnel.data && !funnel.isError ? (
                      <>
                        <div className="grid grid-cols-2 gap-2 sm:grid-cols-4">
                          <Metric label="Solicitudes reales" value={funnel.data.requests} icon={UsersRound} />
                          <Metric label="Finalizadas" value={funnel.data.settled} tone="eligible" icon={ShieldCheck} />
                          <Metric label="Sin ofertas" value={funnel.data.noOffers} icon={RadioTower} />
                          <Metric label="Ofertas sin asignación" value={funnel.data.offersWithoutAssignment} tone="signal" icon={BellRing} />
                        </div>
                        <p>El cliente canceló {funnel.data.cancelled} solicitudes. Los grupos de ofertas solo cuentan las canceladas por el cliente sin conductor asignado, según los avisos puestos en cola.</p>
                        {funnel.data.unrecorded > 0 ? <p className="text-amber-200">{funnel.data.unrecorded} sin registro del radar. Se excluyen de ambos grupos.</p> : null}
                        <CategoryReachList funnel={funnel.data} />
                        <button
                          type="button"
                          disabled={funnel.isFetching}
                          onClick={() => void funnel.refetch()}
                          className="min-h-11 rounded-lg border border-white/15 px-3 text-xs font-semibold text-cyan-100 disabled:opacity-60 sm:min-h-8"
                        >
                          {funnel.isFetching ? "Actualizando…" : "Actualizar desglose"}
                        </button>
                        <p>Para identificar la causa, abre la carrera en «Trabajos» y consulta «Radar y cobertura» y sus destinatarios. Una notificación «enviada» no equivale a recepción confirmada.</p>
                      </>
                    ) : null}
                  </div>
                ) : null}
              </div>
            </div>
          </div>
        </>
      ) : null}
    </section>
  );
}
