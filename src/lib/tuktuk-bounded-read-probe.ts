// Explicit, read-only microprobe. Never generates traffic on mount or writes data.
export const PROBE_PROJECT = "dfb41cea-a812-46f2-b511-7a60bd3d78af";
export const PROBE_TIERS = [1, 2, 4] as const;
export const PROBE_RPC = {
  health: "admin_get_system_health_v5",
  overview: "admin_get_marketplace_overview",
  private: "admin_list_marketplace_scheduled_assignments",
  open: "admin_list_marketplace_open_scheduled_offers",
} as const;
type Kind = keyof typeof PROBE_RPC;
type Row = Record<string, unknown>;
export type Stage = { concurrent: number; completed: number; worstMs: number; timingsMs: number[] };
export type ProbeResult = { stages: Stage[]; requests: number; stopped: string | null };
export type ProbeRead = (kind: Kind, signal: AbortSignal) => Promise<unknown>;
const row = (x: unknown): Row => {
  if (!x || typeof x !== "object" || Array.isArray(x)) throw Error("Respuesta incompleta");
  return x as Row;
};
const n = (x: unknown): number => {
  if (typeof x !== "number" || !Number.isFinite(x) || x < 0) throw Error("Métrica inválida");
  return x;
};
const ts = (x: unknown): number => {
  if (typeof x !== "string" || !Number.isFinite(Date.parse(x)))
    throw Error("Fecha de telemetría inválida");
  return Date.parse(x);
};
function fresh(now: number, value: unknown, limit: number) {
  const age = now - ts(value);
  if (age < -30_000 || age > limit) throw Error("Telemetría desactualizada");
}
export function checkHealth(payload: unknown, previousSwap = 0) {
  const h = row(payload),
    now = ts(h.server_time),
    s = row(h.snapshot),
    p = row(h.provider),
    logs = row(h.logs),
    m = row(logs.metrics),
    o = row(h.operations);
  fresh(now, s.sampled_at, 720_000);
  fresh(now, p.sampled_at, 720_000);
  fresh(now, o.sampled_at, 720_000);
  fresh(now, logs.sampled_at, 4_200_000);
  fresh(now, logs.window_end, 4_200_000);
  if (
    p.http_status !== 200 ||
    logs.status !== 200 ||
    n(m.api_rows) === 0 ||
    n(m.status_rows) !== n(m.api_rows)
  )
    throw Error("Cobertura de salud insuficiente");
  if (!Array.isArray(h.incidents) || h.incidents.some((i) => !row(i).resolved_at))
    throw Error("Incidencia de salud abierta");
  if (
    n(p.cpu_pct) >= 40 ||
    n(p.ram_pct) >= 75 ||
    n(p.cpu_iowait_pct) >= 20 ||
    n(p.disk_busy_pct) >= 50 ||
    n(p.swap_pct) > previousSwap ||
    n(p.swap_pct) !== 0
  )
    throw Error("Presión en recursos");
  if (
    n(s.max_connections) === 0 ||
    n(s.client_connections) / n(s.max_connections) >= 0.75 ||
    n(s.blocked_queries) > 0 ||
    n(s.cron_failed_sample) > 0 ||
    n(m.http429) > 0 ||
    n(m.http5xx) > 0
  )
    throw Error("Bloqueo, conexiones o errores recientes");
  if (
    n(o.published_jobs) > 0 ||
    n(o.jobs_in_incident) > 0 ||
    n(o.push_due_10m) > 0 ||
    n(o.push_processing_10m) > 0 ||
    n(o.push_failed_created_1h) > 0
  )
    throw Error("Operación real pendiente");
  if (
    !Array.isArray(s.essential_cron) ||
    s.essential_cron.length === 0 ||
    s.essential_cron.some((c) => {
      const v = row(c);
      return v.enabled !== true || now - ts(v.last_success) > n(v.allowed_minutes) * 60_000;
    })
  )
    throw Error("Tareas esenciales sin confirmar");
  return now;
}
export function checkOverview(raw: unknown) {
  if (!Array.isArray(raw) || raw.length !== 1) throw Error("Operación sin confirmar");
  const r = row(raw[0]);
  ts(r.server_time);
  if (n(r.jobs_published) || n(r.jobs_active) || n(r.jobs_incident_open))
    throw Error("Carrera real activa");
}
export function checkSchedule(raw: unknown, now: number, kind: "private" | "open") {
  const cap = kind === "private" ? 200 : 100;
  if (!Array.isArray(raw) || raw.length >= cap) throw Error("Reservas no comprobables");
  const known =
    kind === "private"
      ? ["pending", "accepted", "rejected", "expired", "cancelled"]
      : ["draft", "open", "claiming", "claimed", "cancelled"];
  const active = kind === "private" ? ["pending", "accepted"] : ["open", "claiming", "claimed"];
  for (const item of raw) {
    const x = row(item),
      status = String(x.status);
    if (!known.includes(status)) throw Error("Estado de reserva desconocido");
    if (active.includes(status) && ts(x.pickup_at) <= now + 45 * 60_000)
      throw Error("Reserva activa o próxima");
  }
}
type Options = {
  read: ProbeRead;
  signal: AbortSignal;
  onStage?: (s: Stage) => void;
  pause?: (ms: number, signal: AbortSignal) => Promise<void>;
  now?: () => number;
};
function wait(ms: number, signal: AbortSignal) {
  return new Promise<void>((resolve, reject) => {
    if (signal.aborted) {
      reject(Error("Detenido"));
      return;
    }
    const abort = () => {
      clearTimeout(t);
      reject(Error("Detenido"));
    };
    const t = setTimeout(() => {
      signal.removeEventListener("abort", abort);
      resolve();
    }, ms);
    signal.addEventListener("abort", abort, { once: true });
  });
}
export async function runBoundedProbe({
  read,
  signal,
  onStage,
  pause = wait,
  now = () => performance.now(),
}: Options): Promise<ProbeResult> {
  const result: ProbeResult = { stages: [], requests: 0, stopped: null };
  const started = now(),
    sent: number[] = [];
  const internal = new AbortController();
  const combined = AbortSignal.any([signal, internal.signal, AbortSignal.timeout(240_000)]);
  async function request(kind: Kind) {
    const stamp = now();
    if (combined.aborted || stamp - started >= 240_000) throw Error("Tiempo máximo o cancelación");
    while (sent.length && stamp - sent[0] >= 60_000) sent.shift();
    if (sent.length >= 12 || result.requests >= 24) throw Error("Límite de solicitudes");
    sent.push(stamp);
    result.requests++;
    const local = AbortSignal.any([combined, AbortSignal.timeout(4000)]);
    return read(kind, local);
  }
  async function gate() {
    const serverTime = checkHealth(await request("health"));
    checkSchedule(await request("private"), serverTime, "private");
    checkSchedule(await request("open"), serverTime, "open");
    checkOverview(await request("overview"));
  }
  try {
    let baseline = 0;
    for (const concurrent of PROBE_TIERS) {
      if (concurrent !== 1) await pause(60_100, combined);
      await gate();
      const timingsMs = await Promise.all(
        Array.from({ length: concurrent }, async () => {
          const t = now();
          try {
            checkOverview(await request("overview"));
            const ms = now() - t;
            if (ms >= 2000 || (baseline > 0 && ms >= 2 * baseline))
              throw Error("Corte por tiempo de respuesta");
            return ms;
          } catch (e) {
            internal.abort();
            throw e;
          }
        }),
      );
      if (concurrent === 1) baseline = Math.max(1, timingsMs[0]);
      const stage: Stage = {
        concurrent,
        completed: timingsMs.length,
        worstMs: Math.max(...timingsMs),
        timingsMs,
      };
      result.stages.push(stage);
      onStage?.(stage);
    }
    // Confirm recovery; no extra load if stopped. Max 23 requests per successful run.
    await gate();
  } catch (e) {
    internal.abort();
    result.stopped = e instanceof Error ? e.message : "Prueba detenida";
  }
  return result;
}
