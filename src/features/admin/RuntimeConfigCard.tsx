import { useState } from "react";
import { useQuery, useMutation } from "@tanstack/react-query";
import { getSupabaseClient } from "@/lib/supabase";
import { SectionCard } from "@/components/admin/SectionCard";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { toast } from "sonner";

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

export default function RuntimeConfigCard({ projectId }: { projectId: string }) {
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
    staleTime: 60_000,
    refetchOnWindowFocus: false,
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
    <SectionCard title="Control remoto de aplicaciones" module="configuracion" appearance="premium" density="compact">
      <div className="space-y-4">
        <p className="text-sm text-text-secondary">Ajustes operativos para versiones compatibles. No cambian tarifas ni permisos. Los intervalos activos del GPS se mantienen durante el servicio mientras la aplicación conserva la sesión de trabajo. La aplicación recoge los cambios al renovar la configuración; no es instantáneo.</p>
        <div className="flex flex-wrap gap-2">
          <Button variant={app === "conductor" ? "default" : "outline"} disabled={save.isPending} onClick={() => changeApp("conductor")}>Conductor</Button>
          <Button variant={app === "cliente" ? "default" : "outline"} disabled={save.isPending} onClick={() => changeApp("cliente")}>Cliente</Button>
          <Button variant="outline" disabled={save.isPending || query.isFetching} onClick={() => void query.refetch()}>Actualizar</Button>
        </div>
        <div className="flex flex-wrap gap-2">
          <Button variant={group === "runtime" ? "default" : "outline"} disabled={save.isPending} onClick={() => changeGroup("runtime")}>Operación y sincronización</Button>
          <Button variant={group === "motion" ? "default" : "outline"} disabled={save.isPending} onClick={() => changeGroup("motion")}>GPS y seguimiento</Button>
        </div>
        {group === "motion" && <p role="note" className="text-sm text-amber-400">Conserva los valores iniciales hasta completar las pruebas de ubicación, recepción de ofertas y seguimiento en WebApp y Android. Los límites de seguridad y llegada automática no son editables.</p>}
        {query.isPending && <p className="text-sm">Cargando configuración…</p>}
        {query.isError && <p role="alert" className="text-sm text-red-400">No se pudo consultar la configuración. No se aplicaron cambios.</p>}
        {snapshot && <>
          <p className="text-xs text-text-secondary">Revisión vigente: {snapshot.current.revision} · {group === "motion" ? "segundos y metros" : "segundos"}</p>
          {stale && <p role="alert" className="text-sm text-amber-400">La revisión cambió en el servidor. Descarta tu edición y revisa los valores nuevos.</p>}
          <div className="grid gap-3 md:grid-cols-2">
            {Object.entries(snapshot.policy).map(([key, limit]) => (
              <label key={key} className="space-y-1 text-sm">
                <span className="block font-medium">{LABELS[key] ?? key}</span>
                <Input type="number" step={1} min={limit.min} max={limit.max}
                  value={Number.isFinite(values[key]) ? values[key] : ""}
                  disabled={save.isPending}
                  onChange={(event) => {
                    const value = event.currentTarget.value === "" ? NaN : Number(event.currentTarget.value);
                    setDraft({ revision: draft?.revision ?? snapshot.current.revision, values: { ...values, [key]: value } });
                  }} />
                <span className="block text-xs text-text-secondary">Rango: {limit.min}–{limit.max} {key.endsWith("_meters") ? "m" : "s"} · inicial: {limit.default} {key.endsWith("_meters") ? "m" : "s"}</span>
              </label>
            ))}
          </div>
          <div className="flex flex-wrap gap-2">
            <Button disabled={!draft || !valid || stale || save.isPending || query.isError} onClick={() => {
              if (window.confirm("¿Publicar los valores para esta aplicación?")) save.mutate(null);
            }}>Guardar revisión</Button>
            <Button variant="outline" disabled={!draft || save.isPending} onClick={() => setDraft(null)}>Descartar edición</Button>
            <Button variant="outline" disabled={!!draft || save.isPending || query.isError} onClick={() => restore(0)}>Restaurar valores iniciales</Button>
          </div>
          <details>
            <summary className="cursor-pointer text-sm font-medium">Historial de revisiones ({snapshot.history.length})</summary>
            <div className="mt-2 space-y-2">
              {snapshot.history.map((item) => (
                <div key={item.revision} className="flex flex-wrap items-center justify-between gap-2 rounded-lg border border-border-default p-2">
                  <span className="text-sm">Rev. {item.revision} · {new Date(item.changed_at).toLocaleString("es")}</span>
                  <Button variant="outline" size="sm" disabled={!!draft || save.isPending || query.isError || item.revision === snapshot.current.revision} onClick={() => restore(item.revision)}>Restaurar</Button>
                </div>
              ))}
            </div>
          </details>
        </>}
      </div>
    </SectionCard>
  );
}
