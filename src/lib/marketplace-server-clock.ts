// Server UTC is independent of a workstation's timezone and wall clock.
// With a bounded round trip, use a conservative upper estimate of "now".
// The database still validates every write against its own current time.
export const SERVER_CLOCK_MAX_RTT_MS = 5_000;
export const SERVER_CLOCK_MAX_AGE_MS = 60_000;

export type ServerClockSample = Readonly<{
  serverAtReceiptMs: number;
  receivedMonotonicMs: number;
}>;

export function createServerClockSample(
  value: unknown,
  sentMonotonicMs: number,
  receivedMonotonicMs: number,
): ServerClockSample | null {
  if (typeof value !== "string" ||
      !/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?(?:Z|[+-]\d{2}:\d{2})$/.test(value)) return null;
  const server = Date.parse(value);
  const roundTrip = receivedMonotonicMs - sentMonotonicMs;
  if (!Number.isFinite(server) || !Number.isFinite(roundTrip) ||
      sentMonotonicMs < 0 || roundTrip < 0 || roundTrip > SERVER_CLOCK_MAX_RTT_MS) return null;
  return { serverAtReceiptMs: server + roundTrip, receivedMonotonicMs };
}

export function currentServerTime(
  sample: ServerClockSample | null,
  monotonicMs: number,
): number | null {
  if (!sample) return null;
  const elapsed = monotonicMs - sample.receivedMonotonicMs;
  if (!Number.isFinite(elapsed) || elapsed < 0 || elapsed > SERVER_CLOCK_MAX_AGE_MS) return null;
  const current = sample.serverAtReceiptMs + elapsed;
  return Number.isFinite(current) ? current : null;
}
