import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import {
  scheduledPickupIso,
  scheduledPriceCUP,
  scheduledDurationMinutes,
} from "../src/lib/marketplace-scheduled-assignment.ts";

const view = readFileSync(
  new URL("../src/features/admin/MarketplaceCustomerCareWorkspace.tsx", import.meta.url),
  "utf8",
);
const panel = readFileSync(
  new URL("../src/features/admin/MarketplaceScheduledAssignmentPanel.tsx", import.meta.url),
  "utf8",
);

test("admin schedules civil Cuba time, including temporary UTC−4 and invalid wall times", () => {
  const now = Date.parse("2026-12-17T10:00:00Z");
  assert.equal(scheduledPickupIso("2026-12-26T09:30", now), "2026-12-26T13:30:00.000Z");
  assert.equal(scheduledPickupIso("2026-12-26T17:30", now), "2026-12-26T21:30:00.000Z");
  assert.equal(scheduledPickupIso("2026-12-17T06:00", now), null);
  assert.equal(scheduledPickupIso("2026-12-32T06:00", now), null);
  assert.equal(scheduledPickupIso("2027-08-01T06:00", now), null);
  assert.equal(scheduledPickupIso("2027-11-07T00:30", Date.parse("2027-11-06T00:00:00Z")), null);
});

test("manual CUP and estimated duration use bounded integers", () => {
  assert.equal(scheduledPriceCUP("3500"), 3500);
  for (const value of ["", "0", "-2", "1e3", "3500.5", "100001", "Infinity"]) {
    assert.equal(scheduledPriceCUP(value), null, value);
  }
  for (const value of ["4", "721", "NaN", "0", "1e2"]) {
    assert.equal(scheduledDurationMinutes(value), null, value);
  }
  assert.equal(scheduledDurationMinutes("30"), 30);
  assert.equal(scheduledDurationMinutes("720"), 720);
});

test("live quote and real-radar publish are isolated from permission-gated booking mode", () => {
  assert.match(
    view,
    /import.meta.env.VITE_ENABLE_SCHEDULED_ASSIGNMENTS === "true"\s*&& canManageMarketplace && canViewCustomers/,
  );
  assert.match(view, /"admin_marketplace_scheduled_assignments_ready"/);
  assert.match(view, /enabled: mayConfigureScheduling/);
  assert.match(
    view,
    /const maySchedule = mayConfigureScheduling && schedulingReadiness.data === true && !schedulingReadiness.isError/,
  );
  assert.match(
    view,
    /if \(scheduledMode \|\| !immediateFeatureAvailable \|\| !validPassengers \|\| !validComfort \|\| !originPoint \|\| !destinationPoint\) \{ setQuoteLoading\(false\); return; \}/,
  );
  assert.match(view, /const canPublish = !scheduledMode &&/);
  assert.match(view, /const canPrepareWhatsAppQuote = !scheduledMode &&/);
  assert.match(view, /disabled=\{scheduledMode\} value=\{scheduledMode \? "passenger" : service\}/);
  assert.match(
    panel,
    /customer\s*&&\s*routeReady\s*&&\s*origin\s*&&\s*destination\s*&&\s*selectedDriver/,
  );
  assert.match(panel, /p_driver_id: selectedDriver.id/);
  assert.match(panel, /"admin_create_marketplace_scheduled_assignment"/);
  assert.doesNotMatch(
    panel,
    /admin_publish_|route_quote|admin_register_marketplace/,
  );
});

test("rejection and expiry permit only manual reassignment to a different eligible driver", () => {
  assert.match(panel, /No se envió a la flota/);
  assert.match(panel, /item.status === "rejected" \|\| item.status === "expired"/);
  assert.match(panel, /driver.id !== reassignItem\?\.driver_id/);
  assert.match(panel, /"admin_reassign_marketplace_scheduled_assignment"/);
  assert.match(panel, /p_new_driver_id: driver/);
  assert.match(panel, /p_idempotency_key: key/);
  assert.match(panel, /window.confirm/);
  assert.doesNotMatch(panel, /automatically|auto_dispatch|publish.*radar/i);
});

test("accepted reservation opens the established job detail only when linked to a real job", () => {
  assert.match(view, /onNextSegment=\{prepareNextSegment\}\s+onOpenJob=\{onOpenJob\}/);
  assert.match(panel, /item.status === "accepted" && item.market_job_id \?/);
  assert.match(panel, /onOpenJob\(item.market_job_id\)/);
  assert.match(panel, /Todavía no hay una carrera vinculada/);
  assert.doesNotMatch(panel, /whatsapp.com|wa.me\//);
  assert.equal([...panel.matchAll(/functions\.invoke/g)].length, 1);
  assert.match(panel, /operation: "care_scheduled_route_verify_v1"/);
  assert.match(panel, /admin_record_marketplace_scheduled_customer_confirmation/);
});
