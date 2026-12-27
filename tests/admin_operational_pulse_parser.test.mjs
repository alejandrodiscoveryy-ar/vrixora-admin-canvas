import { test } from "node:test";
import assert from "node:assert/strict";
import { parseOperationalPulse } from "../src/lib/operational-pulse.ts";

const stats = { requested: 5, completed: 6, cancelled: 1, new_clients: 2 };
const valid = {
  as_of_day: "2026-01-02",
  periods: { today: stats, week: stats, month: stats },
  commissions: { generated: 1000, collected: 700, pending_credit: 200, promotional: 30, recycled_impulsa: 70, gross_jobs: 7000 },
  topups: { pending_count: 2, pending_amount: 200, confirmed_count: 3, confirmed_net: 3000 },
};
test("Three cached windows and disjoint financing sources survive parsing", () => {
  assert.deepEqual(parseOperationalPulse(valid), valid);
  // Completed can exceed requests; these are not the same cohort.
  assert.ok(parseOperationalPulse(valid).periods.today.completed > valid.periods.today.requested);
});
test("Server permission null is retained, never treated as zero", () => {
  const denied = { as_of_day: valid.as_of_day, periods: null, commissions: null,
    topups: { pending_count: 0, pending_amount: 0, confirmed_count: null, confirmed_net: null } };
  assert.deepEqual(parseOperationalPulse(denied), denied);
  assert.equal(parseOperationalPulse({...valid, periods: {today: {...stats, new_clients: null}, week: stats, month:stats}}).periods.today.new_clients,null);
});
test("Missing, negative, blank, fractional counts or mismatched finance fail closed", () => {
  for (const bad of [
    {...valid, commissions: {...valid.commissions, pending_credit: 201}},
    {...valid, commissions: {...valid.commissions, collected: -1}},
    {...valid, commissions: {...valid.commissions, recycled_impulsa: ""}},
    {...valid, periods: {today: {...stats, requested: 0.2}, week: stats, month:stats}},
    {...valid, periods: {today: {...stats, requested: null}, week: stats, month:stats}},
    {...valid, topups: {...valid.topups, confirmed_net: null}},
    {...valid, topups: undefined},
  ]) assert.throws(()=>parseOperationalPulse(bad),/INVALID_PULSE_/);
});
