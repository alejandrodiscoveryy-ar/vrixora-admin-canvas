// The server counts unique, real jobs assigned to a driver. Never use a page
// of history, cancellation event count, or a missing field as a denominator.
const count = (value, field) => {
  const parsed = typeof value === "number" || (typeof value === "string" && /^\d+$/.test(value))
    ? Number(value) : NaN;
  if (!Number.isSafeInteger(parsed) || parsed < 0) {
    throw new Error(`Invalid driver activity metric: ${field}`);
  }
  return parsed;
};
const optionalCount = (value, field) => value == null ? null : count(value, field);

export function parseDriverActivitySummary(raw) {
  const ratingAverage = raw.rating_average == null ? null : Number(raw.rating_average);
  if (ratingAverage != null && (!Number.isFinite(ratingAverage) || ratingAverage < 1 || ratingAverage > 5)) {
    throw new Error("Invalid driver activity rating");
  }
  return {
    services: count(raw.services, "services"),
    completed: count(raw.completed, "completed"),
    active: count(raw.active, "active"),
    incidents: count(raw.incidents, "incidents"),
    cancelled: count(raw.cancelled, "cancelled"),
    cancelledByDriver: optionalCount(raw.cancelled_by_driver, "cancelled_by_driver"),
    cancelledByCustomer: optionalCount(raw.cancelled_by_customer, "cancelled_by_customer"),
    cancelledOther: optionalCount(raw.cancelled_other, "cancelled_other"),
    testServices: count(raw.test_services, "test_services"),
    ratingCount: count(raw.rating_count, "rating_count"),
    ratingAverage,
  };
}

export function driverFulfillment(summary) {
  if (!summary || summary.cancelledByDriver == null) return null;
  // Explicit cancellation by the driver describes an outcome, not fault.
  // Customer cancellations and unresolved/unknown outcomes are not assessed.
  const resolved = summary.completed + summary.cancelledByDriver;
  return {
    completed: summary.completed,
    resolved,
    percent: resolved > 0 ? Math.round(summary.completed / resolved * 100) : null,
  };
}
