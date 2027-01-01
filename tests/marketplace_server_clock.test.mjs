import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createServerClockSample, currentServerTime, SERVER_CLOCK_MAX_RTT_MS, SERVER_CLOCK_MAX_AGE_MS } from "../src/lib/marketplace-server-clock.ts";
import { scheduledPickupIso } from "../src/lib/marketplace-scheduled-assignment.ts";
import { formatHavanaLocalInput, havanaDateTimeToIso } from "../src/lib/havana-official-time.ts";

const server = Date.parse("2027-01-01T14:25:20.000Z");
const valid = "2027-01-01T10:28";
const expired = "2027-01-01T10:24";
const anchor = createServerClockSample("2027-01-01T14:25:20.000+00:00", 100, 150);

test("a PC wall clock one hour ahead or behind cannot reject a valid Cuba pickup or accept an expired one", () => {
  assert.ok(anchor);
  const localDateNow = Date.now;
  try {
    for (const offset of [-3600000, 3600000]) {
      Date.now = () => server + offset;
      const now = currentServerTime(anchor, 200);
      assert.equal(now, server + 100);
      assert.equal(formatHavanaLocalInput(new Date(now)), "2027-01-01T10:25");
      assert.equal(scheduledPickupIso(valid, now), "2027-01-01T14:28:00.000Z");
      assert.equal(scheduledPickupIso(expired, now), null);
    }
  } finally {
    Date.now = localDateNow;
  }
});

test("monotonic elapsed time alone advances authoritative UTC, including expiry", () => {
  assert.equal(currentServerTime(anchor, 50), null, "monotonic rollback");
  assert.equal(currentServerTime(anchor, 150 + SERVER_CLOCK_MAX_AGE_MS), server + 50 + SERVER_CLOCK_MAX_AGE_MS);
  assert.equal(currentServerTime(anchor, 151 + SERVER_CLOCK_MAX_AGE_MS), null);
  const nearPickup = createServerClockSample("2027-01-01T14:27:59.000Z", 100, 150);
  assert.ok(scheduledPickupIso(valid, currentServerTime(nearPickup, 150)));
  assert.equal(scheduledPickupIso(valid, currentServerTime(nearPickup, 1200)), null);
});

test("missing, invalid, unzoned, reversed or delayed clock samples fail closed", () => {
  for (const data of [null, undefined, "", "2027-01-01T14:25:20", "2027-01-01", "date invalid", 123, {}]) {
    assert.equal(createServerClockSample(data, 0, 100), null);
  }
  assert.equal(createServerClockSample("2027-01-01T14:25:20Z", 200, 100), null);
  assert.equal(createServerClockSample("2027-01-01T14:25:20Z", 0, SERVER_CLOCK_MAX_RTT_MS + 1), null);
  assert.equal(createServerClockSample("2027-01-01T14:25:20Z", -1, 0), null);
  assert.equal(scheduledPickupIso(valid, null), null);
  assert.equal(scheduledPickupIso(valid, NaN), null);
});

test("official civil conversion, horizon, midnight and ambiguous time stay unchanged", () => {
  assert.equal(havanaDateTimeToIso("2027-01-01T10:28"), "2027-01-01T14:28:00.000Z");
  assert.equal(havanaDateTimeToIso("2027-01-02T00:00"), "2027-01-02T04:00:00.000Z");
  assert.equal(scheduledPickupIso("2027-01-01T10:25", Date.parse("2027-01-01T14:25:00Z")), null);
  const boundary = Date.parse("2027-01-01T14:25:00Z");
  assert.equal(scheduledPickupIso("2027-06-30T10:25", boundary), "2027-06-30T14:25:00.000Z");
  assert.equal(scheduledPickupIso("2027-06-30T10:26", boundary), null);
  assert.equal(havanaDateTimeToIso("2027-11-07T00:30"), null);
  assert.equal(havanaDateTimeToIso("2027-02-30T10:25"), null);
});

test("both reservation entry points use server clock and recheck before confirmation writes", () => {
  for (const name of ["MarketplaceScheduledAssignmentPanel", "MarketplaceOpenScheduledOffersPanel"]) {
    const ui = readFileSync(new URL("../src/features/admin/" + name + ".tsx", import.meta.url), "utf8");
    assert.doesNotMatch(ui, /Date\.now\(/);
    assert.match(ui, /useMarketplaceServerClock\(active\)/);
    assert.match(ui, /scheduledPickupIso\(pickup,\s*clock\.now\)/);
    assert.match(ui, /clock\.current\(\)/);
    assert.match(ui, /Actualizar hora/);
  }
  const hook = readFileSync(new URL("../src/lib/use-marketplace-server-clock.ts", import.meta.url), "utf8");
  assert.doesNotMatch(hook, /Date\.now\(/);
  assert.match(hook, /performance\.now\(\)/);
  assert.match(hook, /marketplace_server_time_v1/);
  assert.match(hook, /visibilitychange/);
  assert.match(hook, /AbortController/);
});
