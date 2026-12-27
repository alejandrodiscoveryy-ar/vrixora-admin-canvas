export type PulsePeriod = "today" | "week" | "month";
type PeriodStats = { requested: number; completed: number; cancelled: number; new_clients: number | null };
type Commissions = {
  generated: number; collected: number; pending_credit: number;
  promotional: number; recycled_impulsa: number; gross_jobs: number;
};
type Topups = {
  pending_count: number; pending_amount: number;
  confirmed_count: number | null; confirmed_net: number | null;
};
export type OperationalPulse = {
  as_of_day: string;
  periods: Record<PulsePeriod, PeriodStats> | null;
  commissions: Commissions | null;
  topups: Topups | null;
};
function object(value: unknown): Record<string, unknown> {
  if (!value || typeof value !== "object" || Array.isArray(value)) throw Error("INVALID_PULSE_DATA");
  return value as Record<string, unknown>;
}
function numeric(value: unknown): number {
  if ((typeof value !== "number" && (typeof value !== "string" || !value.trim())) ||
    !Number.isFinite(Number(value)) || Number(value) < 0) throw Error("INVALID_PULSE_DATA");
  return Number(value);
}
function count(value: unknown): number {
  const n = numeric(value);
  if (!Number.isSafeInteger(n)) throw Error("INVALID_PULSE_DATA");
  return n;
}
function period(value: unknown): PeriodStats {
  const r = object(value);
  return { requested: count(r.requested), completed: count(r.completed), cancelled: count(r.cancelled),
    new_clients: r.new_clients === null ? null : count(r.new_clients) };
}
export function parseOperationalPulse(raw: unknown): OperationalPulse {
  const r = object(raw);
  if (typeof r.as_of_day !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(r.as_of_day)) throw Error("INVALID_PULSE_DATA");
  const result: OperationalPulse = { as_of_day: r.as_of_day, periods: null, commissions: null, topups: null };
  if (r.periods !== null) {
    const p = object(r.periods);
    result.periods = { today: period(p.today), week: period(p.week), month: period(p.month) };
  }
  if (r.commissions !== null) {
    const c = object(r.commissions);
    const commissions = {
      generated: numeric(c.generated), collected: numeric(c.collected), pending_credit: numeric(c.pending_credit),
      promotional: numeric(c.promotional), recycled_impulsa: numeric(c.recycled_impulsa), gross_jobs: numeric(c.gross_jobs),
    };
    // Reject impossible financial totals rather than claiming they are zero or cash.
    const covered = commissions.collected + commissions.pending_credit + commissions.promotional + commissions.recycled_impulsa;
    if (Math.abs(covered - commissions.generated) > 0.011) throw Error("INVALID_PULSE_FINANCE");
    result.commissions = commissions;
  }
  if (r.topups !== null) {
    const t = object(r.topups);
    if ((t.confirmed_count === null) !== (t.confirmed_net === null)) throw Error("INVALID_PULSE_FINANCE");
    result.topups = { pending_count: count(t.pending_count), pending_amount: numeric(t.pending_amount),
      confirmed_count: t.confirmed_count === null ? null : count(t.confirmed_count),
      confirmed_net: t.confirmed_net === null ? null : numeric(t.confirmed_net) };
  }
  return result;
}
