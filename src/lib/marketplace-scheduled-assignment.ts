import { havanaDateTimeToIso } from "./havana-official-time.ts";

export const MAX_RESERVATION_DAYS = 180;
export const MAX_RESERVATION_PRICE_CUP = 100_000;
export const MIN_RESERVATION_DURATION_MINUTES = 5;
export const MAX_RESERVATION_DURATION_MINUTES = 720;

export function scheduledPickupIso(local: string, now: number | null): string | null {
  if (now === null || !Number.isFinite(now)) return null;
  const iso = havanaDateTimeToIso(local);
  if (!iso) return null;
  const ms = Date.parse(iso);
  return ms > now && ms <= now + MAX_RESERVATION_DAYS * 86_400_000 ? iso : null;
}

export function scheduledPriceCUP(value: string): number | null {
  if (!/^\d+$/.test(value)) return null;
  const price = Number(value);
  return Number.isSafeInteger(price) && price > 0 && price <= MAX_RESERVATION_PRICE_CUP
    ? price
    : null;
}

export function scheduledDurationMinutes(value: string): number | null {
  if (!/^\d+$/.test(value)) return null;
  const duration = Number(value);
  return Number.isSafeInteger(duration) &&
    duration >= MIN_RESERVATION_DURATION_MINUTES &&
    duration <= MAX_RESERVATION_DURATION_MINUTES
    ? duration
    : null;
}
