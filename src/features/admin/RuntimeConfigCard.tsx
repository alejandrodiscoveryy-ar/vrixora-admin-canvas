import { useState } from "react";
import { ChevronDown, ChevronUp, Clock3, Gauge, History, MapPin, RefreshCw, SlidersHorizontal, Smartphone } from "lucide-react";
import { useQuery, useMutation } from "@tanstack/react-query";
import { getSupabaseClient } from "@/lib/supabase";
import { SectionCard } from "@/components/admin/SectionCard";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { toast } from "sonner";
import { premiumMetricSurface } from "@/components/admin/density";

type App = "conductor" | "cliente";
type Group = "runtime" | "motion";
type Values = Record<string, number>;
type Limit = { default: number; min: number; max: number };
type History = { revision: number; config: Values; changed_at: string };
type Snapshot = { policy: Record<string, Limit>; current: { revision: number; values: Values }; history: History[] };
const LABELS: Record<string, string> = {
  sync_interval_seconds: "Sincronización periódica",
  financial_audit_seconds: "Auditoría financiera",
  identity_cache_seconds: "Identidad visual",
  exchange_cache_seconds: "Tasa de cambio",
  whatsapp_cache_seconds: "Configuración WhatsApp",
  push_registration_cache_seconds: "Registro de notificaciones",
  fleet_poll_seconds: "Actualización de flota",
  exchange_poll_seconds: "Tasa de cambio",
  lite_support_poll_seconds: "Soporte Lite",
  available_sample_seconds: "GPS disponible · muestreo WebApp",
  available_stream_seconds: "GPS disponible · muestreo Android",
  available_heartbeat_seconds: "GPS disponible · reporte periódico",
  available_distance_meters: "GPS disponible · distancia de actualización",
  active_sample_seconds: "GPS en servicio · muestreo",
  active_heartbeat_seconds: "GPS en servicio · reporte periódico",
  active_distance_meters: "GPS en servicio · distancia de actualización",
  offer_recovery_seconds: "Recuperación de ofertas sin notificación",
  presence_heartbeat_seconds: "Reporte de presencia",
  tracking_poll_seconds: "Seguimiento de carrera",
};

function readableInterval(value: number, meters: boolean) {
  if (!Number.isFinite(value)) return "—";
  if (meters) return `${value} m`;
  if (value >= 3600 && value % 3600 === 0) return `${value / 3600} h`;
  if (value >= 60 && value % 60 === 0) return `${value / 60} min`;
  return `${value} s`;
}

export default function RuntimeConfigCard({ projectId }: { projectId: string }) {
  const [expanded, setExpanded] = useState(false);
  const [app, setApp] = useState<App>("conductor");
  const [group, setGroup] = useState<Group>("runtime");
  const [draft, setDraft] = useState<{ revision: number; values: Values } | null>(null);
  const query = useQuery({
    queryKey: ["runtime-config", projectId, app, group],
    queryFn: async (): Promise<Snapshot> => {
      const { data, error } = await getSupabaseClient().rpc(group === "motion" ? "admin_get_tuktuk_motion_history_v2" : "admin_get_tuktuk_runtime_history_v1", {
        target_project_id: projectId, target_app: app,
      });
      if (error) throw error;
      const snapshot = data as Snapshot;
      if (!snapshot?.policy || !snapshot.current || !Array.isArray(snapshot.history)) {
        throw new Error("Respuesta de configuración no válida.");
      }
      return snapshot;
    },
    enabled: expanded,
    staleTime: 60_000,
    refetchOnWindowFocus: false,
    refetchOnReconnect: false,
  });
  const snapshot = query.data;
  const values = draft?.values ?? snapshot?.current.values ?? {};
  const valid = !!snapshot && Object.entries(snapshot.policy).every(([key, limit]) =>
    Number.isInteger(values[key]) && values[key] >= limit.min && values[key] <= limit.max);
  const stale = !!draft && draft.revision !== snapshot?.current.revision;
  const save = useMutation({
    mutationFn: async (restore: number | null) => {
      if (!snapshot || stale) throw new Error("Revisa la configuración vigente antes de guardar.");
      const revision = draft?.revision ?? snapshot.current.revision;
      const { error } = restore === null
        ? await getSupabaseClient().rpc(group === "motion" ? "admin_set_tuktuk_motion_config_v2" : "admin_set_tuktuk_runtime_config_v1", {
            target_project_id: projectId, target_app: app, expected_revision: revision,
            target_config: values,
          })
        : await getSupabaseClient().rpc(group === "motion" ? "admin_restore_tuktuk_motion_config_v2" : "admin_restore_tuktuk_runtime_config_v1", {
            target_project_id: projectId, target_app: app, expected_revision: revision,
            restore_revision: restore,
          });
      if (error) throw new Error(error.message);
    },
    onSuccess: async () => {
      setDraft(null);
      await query.refetch();
      toast.success("Configuración guardada como una nueva revisión.");
    },
    onError: (error: Error) => toast.error(error.message),
  });
  function changeApp(next: App) {
    if (next === app) return;
    if (draft && !window.confirm("¿Descartar cambios sin guardar?")) return;
    setDraft(null);
    setApp(next);
  }
  function changeGroup(next: Group) {
    if (next === group) return;
    if (draft && !window.confirm("¿Descartar cambios sin guardar?")) return;
    setDraft(null);
    setGroup(next);
  }
  function restore(revision: number) {
    if (window.confirm("¿Restaurar esta revisión? Se conservará el historial.")) {
      save.mutate(revision);
    }
  }
  return (
    <SectionCard title="Control remoto de aplicaciones" description="Configuración técnica avanzada" module="configuracion" appearance="premium" density="compact">
      <button type="button" aria-expanded={expanded} aria-controls="runtime-config-content"
        onClick={() => setExpanded(value => !value)}
        className="flex min-h-11 w-full items-center gap-3 rounded-xl border border-border-default bg-surface-2/65 p-3 text-left transition-colors hover:border-primary/40 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-primary">
        <span className="flex size-10 shrink-0 items-center justify-center rounded-xl bg-primary/10 text-primary">
          <SlidersHorizontal className="size-5" aria-hidden="true" />
        </span>
        <span className="min-w-0 flex-1">
          <strong className="block text-sm font-semibold text-text-primary">Parámetros de operación y GPS</strong>
          <span className="mt-0.5 block text-xs text-text-secondary">{draft ? "Cambios sin guardar · edición conservada" : "Conductor y Cliente · sincronización, rendimiento y seguimiento"}</span>
        </span>
        {expanded ? <ChevronUp className="size-4 shrink-0 text-primary" aria-hidden="true" /> : <ChevronDown className="size-4 shrink-0 text-primary" aria-hidden="true" />}
      </button>
      {expanded && <div id="runtime-config-content" className="mt-3 space-y-3">
        <div className="grid gap-3 lg:grid-cols-[1fr_1.4fr_auto] lg:items-end">
          <div className="min-w-0 space-y-1.5">
            <p className="flex items-center gap-1.5 text-xs font-medium text-text-secondary"><Smartphone className="size-3.5 text-primary" aria-hidden="true" /> Aplicación</p>
            <div role="group" aria-label="Aplicación" className="grid grid-cols-2 gap-1 rounded-xl border border-border-default bg-surface-1 p-1">
              <Button size="sm" variant={app === "conductor" ? "default" : "ghost"} aria-pressed={app === "conductor"} disabled={save.isPending} onClick={() => changeApp("conductor")}>Conductor</Button>
              <Button size="sm" variant={app === "cliente" ? "default" : "ghost"} aria-pressed={app === "cliente"} disabled={save.isPending} onClick={() => changeApp("cliente")}>Cliente</Button>
            </div>
          </div>
          <div className="min-w-0 space-y-1.5">
            <p className="flex items-center gap-1.5 text-xs font-medium text-text-secondary"><Gauge className="size-3.5 text-primary" aria-hidden="true" /> Categoría</p>
            <div role="group" aria-label="Categoría de configuración" className="grid grid-cols-2 gap-1 rounded-xl border border-border-default bg-surface-1 p-1">
              <Button size="sm" variant={group === "runtime" ? "default" : "ghost"} className="h-auto min-h-9 whitespace-normal px-2" aria-pressed={group === "runtime"} disabled={save.isPending} onClick={() => changeGroup("runtime")}>Operación y sincronización</Button>
              <Button size="sm" variant={group === "motion" ? "default" : "ghost"} className="h-auto min-h-9 whitespace-normal px-2" aria-pressed={group === "motion"} disabled={save.isPending} onClick={() => changeGroup("motion")}>GPS y seguimiento</Button>
            </div>
          </div>
          <Button size="sm" variant="outline" className="min-h-10" disabled={save.isPending || query.isFetching} onClick={() => void query.refetch()}><RefreshCw className={"mr-1.5 size-4" + (query.isFetching ? " animate-spin" : "")} />Actualizar</Button>
        </div>
        <p className="text-xs leading-relaxed text-text-secondary">Ajustes para versiones compatibles. No cambian tarifas ni permisos. Los intervalos activos del GPS se mantienen durante el servicio mientras la aplicación conserva la sesión de trabajo. Los cambios se recogen al renovar la configuración; no son instantáneos.</p>
        {group === "motion" && <p role="note" className="rounded-lg border border-amber-400/25 bg-amber-400/[0.07] p-3 text-xs leading-relaxed text-amber-300">Conserva los valores iniciales hasta completar las pruebas de ubicación, recepción de ofertas y seguimiento en WebApp y Android. Los límites de seguridad y llegada automática no son editables.</p>}
        {query.isPending && <p role="status" className="text-sm text-text-secondary">Cargando configuración…</p>}
        {query.isError && <p role="alert" className="text-sm text-red-400">No se pudo consultar la configuración. No se aplicaron cambios.</p>}
        {snapshot && <>
          <div className="flex flex-wrap items-center justify-between gap-2 rounded-lg border border-border-subtle bg-surface-1 px-3 py-2">
            <p className="flex items-center gap-2 text-xs text-text-secondary"><Clock3 className="size-4 text-primary" aria-hidden="true" /> Revisión vigente: <strong className="tabular-nums text-text-primary">{snapshot.current.revision}</strong></p>
            <span className="text-xs text-text-secondary">{draft ? "Edición sin guardar" : "Sin cambios pendientes"} · {group === "motion" ? "segundos y metros" : "segundos"}</span>
          </div>
          {stale && <p role="alert" className="text-sm text-amber-400">La revisión cambió en el servidor. Descarta tu edición y revisa los valores nuevos.</p>}
          <div className="grid gap-2 sm:grid-cols-2 xl:grid-cols-3">
            {Object.entries(snapshot.policy).map(([key, limit]) => {
              const meters = key.endsWith("_meters");
              const invalid = !Number.isInteger(values[key]) || values[key] < limit.min || values[key] > limit.max;
              const MetricIcon = meters ? MapPin : Clock3;
              return (
                <label key={key} className={`min-w-0 space-y-2 rounded-xl border border-border-default p-3 ${premiumMetricSurface}`}>
                  <span className="flex items-start gap-2 text-sm font-semibold leading-snug text-text-primary"><MetricIcon className="mt-0.5 size-4 shrink-0 text-primary" aria-hidden="true" />{LABELS[key] ?? key}</span>
                  <span className="flex items-center justify-between gap-2">
                    <span className="text-xl font-semibold tabular-nums text-text-primary">{readableInterval(values[key], meters)}</span>
                    <span className="text-xs text-text-secondary">Valor editable ({meters ? "m" : "s"})</span>
                  </span>
                  <Input type="number" step={1} min={limit.min} max={limit.max}
                    aria-label={`${LABELS[key] ?? key} (${meters ? "metros" : "segundos"})`}
                    aria-invalid={invalid}
                    className="min-h-10 rounded-lg border-border-default bg-surface-1 text-sm tabular-nums text-text-primary"
                    value={Number.isFinite(values[key]) ? values[key] : ""}
                    disabled={save.isPending}
                    onChange={(event) => {
                      const value = event.currentTarget.value === "" ? NaN : Number(event.currentTarget.value);
                      setDraft({ revision: draft?.revision ?? snapshot.current.revision, values: { ...values, [key]: value } });
                    }} />
                  <span className="block text-xs leading-relaxed text-text-secondary">Rango: {limit.min}–{limit.max} {meters ? "m" : "s"} · inicial: {limit.default} {meters ? "m" : "s"}</span>
                  {invalid && <span className="block text-xs text-destructive">Introduce un valor entero dentro del rango.</span>}
                </label>
              );
            })}
          </div>
          <div className="flex flex-wrap items-center justify-between gap-2 border-t border-border-subtle pt-3">
            <Button size="sm" variant="outline" disabled={!!draft || save.isPending || query.isError} onClick={() => restore(0)}>Restaurar valores iniciales</Button>
            <div className="flex flex-wrap gap-2">
              <Button size="sm" variant="outline" disabled={!draft || save.isPending} onClick={() => setDraft(null)}>Descartar edición</Button>
              <Button size="sm" disabled={!draft || !valid || stale || save.isPending || query.isError} onClick={() => {
                if (window.confirm("¿Publicar los valores para esta aplicación?")) save.mutate(null);
              }}>Guardar revisión</Button>
            </div>
          </div>
          <details className="rounded-xl border border-border-default bg-surface-1 px-3 py-2">
            <summary className="cursor-pointer rounded-md py-1 text-sm font-medium text-text-primary focus-visible:ring-2 focus-visible:ring-primary"><History className="mr-2 inline size-4 text-primary" aria-hidden="true" />Historial de revisiones ({snapshot.history.length})</summary>
            <div className="mt-2 space-y-2">
              {snapshot.history.length === 0 && <p className="text-xs text-text-secondary">Sin revisiones anteriores registradas.</p>}
              {snapshot.history.map((item) => (
                <div key={item.revision} className="flex flex-wrap items-center justify-between gap-2 rounded-lg border border-border-default p-2">
                  <span className="text-sm">Rev. {item.revision} · {new Date(item.changed_at).toLocaleString("es")}</span>
                  <Button variant="outline" size="sm" disabled={!!draft || save.isPending || query.isError || item.revision === snapshot.current.revision} onClick={() => restore(item.revision)}>Restaurar</Button>
                </div>
              ))}
            </div>
          </details>
        </>}
      </div>}
    </SectionCard>
  );
}
