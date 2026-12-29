import { useEffect, useRef, useState } from "react";
import { SectionCard } from "@/components/admin/SectionCard";
import { Button } from "@/components/ui/button";
import { getSupabaseClient } from "@/lib/supabase";
import {
  PROBE_PROJECT,
  PROBE_RPC,
  runBoundedProbe,
  type ProbeResult,
  type Stage,
} from "@/lib/tuktuk-bounded-read-probe";

export default function CapacityProbePanel({ projectId }: { projectId: string }) {
  const [confirmed, setConfirmed] = useState(false);
  const [busy, setBusy] = useState(false);
  const [stages, setStages] = useState<Stage[]>([]);
  const [result, setResult] = useState<ProbeResult | null>(null);
  const [notice, setNotice] = useState("");
  const active = useRef<AbortController | null>(null);
  useEffect(() => {
    const hidden = () => {
      if (document.hidden) active.current?.abort();
    };
    document.addEventListener("visibilitychange", hidden);
    return () => {
      document.removeEventListener("visibilitychange", hidden);
      active.current?.abort();
    };
  }, []);
  if (projectId !== PROBE_PROJECT) return null;
  async function start() {
    if (!confirmed || active.current || document.hidden || projectId !== PROBE_PROJECT) return;
    if (!navigator.locks) {
      setNotice("Este navegador no permite evitar pruebas simultáneas. No se inició.");
      return;
    }
    const ac = new AbortController();
    active.current = ac;
    setBusy(true);
    setStages([]);
    setResult(null);
    setNotice("");
    setConfirmed(false);
    try {
      await navigator.locks.request(
        "tuktuk-bounded-read-probe",
        { ifAvailable: true },
        async (lock) => {
          if (!lock) {
            setNotice("Ya existe una prueba abierta en este navegador.");
            return;
          }
          if (ac.signal.aborted) return;
          const previous = Number(localStorage.getItem("tuktuk-read-probe-last") ?? "0");
          if (!Number.isFinite(previous) || Date.now() - previous < 30 * 60_000) {
            setNotice("Debe transcurrir media hora entre pruebas.");
            return;
          }
          localStorage.setItem("tuktuk-read-probe-last", String(Date.now()));
          const client = getSupabaseClient();
          const r = await runBoundedProbe({
            signal: ac.signal,
            onStage: (stage) => setStages((list) => [...list, stage]),
            read: async (kind, signal) => {
              if (signal.aborted || document.hidden) throw Error("Prueba detenida");
              const rpc = PROBE_RPC[kind];
              const args =
                kind === "private" || kind === "open"
                  ? { p_project_id: projectId }
                  : { target_project_id: projectId };
              const { data, error } = await client.rpc(rpc, args).abortSignal(signal);
              // Do not present raw server responses, personal data or authentication material.
              if (error) throw Error("Lectura rechazada o incompleta; detener");
              return data;
            },
          });
          setResult(r);
        },
      );
    } catch {
      setNotice("No se pudo comprobar la seguridad de ejecución. No reintentar automáticamente.");
    } finally {
      active.current = null;
      setBusy(false);
    }
  }
  return (
    <SectionCard
      appearance="premium"
      density="compact"
      module="resumen"
      title="Medidor de lectura"
      description="Solo diagnóstico manual, sin carreras de prueba"
      contentClassName="p-2 sm:p-3 space-y-2"
    >
      <p className="text-xs text-muted-foreground">
        Mide 1, 2 y hasta 4 lecturas simultáneas del servicio real, una ronda por minuto. No
        certifica el máximo de carreras. Se detiene ante actividad, reservas próximas, recursos,
        errores, latencia o falta de datos. No ejecutarlo desde dos equipos a la vez.
      </p>
      <label className="flex items-start gap-2 text-sm">
        <input
          type="checkbox"
          checked={confirmed}
          disabled={busy}
          onChange={(e) => setConfirmed(e.target.checked)}
        />{" "}
        Confirmo que puedo realizar este diagnóstico sin afectar la operación.
      </label>
      <div className="flex flex-wrap gap-2">
        <Button size="sm" disabled={!confirmed || busy} onClick={() => void start()}>
          Iniciar medición
        </Button>
        {busy && (
          <Button size="sm" variant="outline" onClick={() => active.current?.abort()}>
            Detener
          </Button>
        )}
      </div>
      <div role="status" aria-live="polite" className="space-y-1 text-sm">
        {busy && <p>Evaluando la salud y los escalones. No cierres la pantalla.</p>}
        {notice && <p>{notice}</p>}
        {stages.map((s) => (
          <p key={s.concurrent}>
            {s.completed}/{s.concurrent} lecturas correctas · máx. {Math.round(s.worstMs)} ms
          </p>
        ))}
        {result && (
          <p>
            {result.stopped
              ? "Detenida: " + result.stopped
              : "Medición finalizada. Salud posterior comprobada."}{" "}
            · {result.requests} solicitudes totales.
          </p>
        )}
      </div>
    </SectionCard>
  );
}
