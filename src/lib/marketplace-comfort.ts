/** The commercial Confort option is not a physical vehicle category. */
export const COMFORT_CHECK_KEYS = [
  "photo_reviewed",
  "model_year_reviewed",
  "visually_good_condition",
] as const;
export type ComfortCheck = (typeof COMFORT_CHECK_KEYS)[number];
export type ComfortChecks = Record<ComfortCheck, boolean>;

export const COMFORT_TARIFF_KEYS = [
  "base_price_usd",
  "minimum_price_usd",
  "per_km_price_usd",
  "per_extra_passenger_price_usd",
  "per_stop_price_usd",
] as const;
export type ComfortTariffKey = (typeof COMFORT_TARIFF_KEYS)[number];
export type ComfortTariffDraft = Record<ComfortTariffKey, string>;

export function emptyComfortChecks(): ComfortChecks {
  return Object.fromEntries(COMFORT_CHECK_KEYS.map((key) => [key, false])) as ComfortChecks;
}

export function emptyComfortTariff(): ComfortTariffDraft {
  return Object.fromEntries(COMFORT_TARIFF_KEYS.map((key) => [key, ""])) as ComfortTariffDraft;
}

export function comfortChecksComplete(value: ComfortChecks): boolean {
  return COMFORT_CHECK_KEYS.every((key) => value[key] === true);
}

/** Empty means unknown, never zero. Explicit zero is allowed only for base and optional extras. */
export function parseComfortTariff(
  draft: ComfortTariffDraft,
): Record<ComfortTariffKey, number> | null {
  const rows = COMFORT_TARIFF_KEYS.map((key) => {
    const raw = draft[key].trim();
    const valid = /^\d+(?:[.,]\d{1,6})?$/.test(raw);
    return [key, valid ? Number(raw.replace(",", ".")) : NaN] as const;
  });
  const result = Object.fromEntries(rows) as Record<ComfortTariffKey, number>;
  if (rows.some(([, value]) => !Number.isFinite(value) || value < 0)) return null;
  if (result.minimum_price_usd <= 0 || result.per_km_price_usd <= 0) return null;
  return result;
}

export function canEnableComfort(value: {
  enabled: boolean;
  ready: boolean;
  runtime_certified: boolean;
  tariff_active: boolean;
  eligible_count: number;
}): boolean {
  return (
    value.enabled === false &&
    value.ready === true &&
    value.runtime_certified === true &&
    value.tariff_active === true &&
    Number.isInteger(value.eligible_count) &&
    value.eligible_count > 0
  );
}
