import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";

const read = p => readFileSync(new URL("../" + p, import.meta.url), "utf8");
const admin = p => read("src/features/admin/" + p);

test("periodic financial administration reads are five minutes; mutation invalidation remains", () => {
  const s = admin("PagosSection.tsx");
  assert.equal((s.match(/refetchInterval: 5 \* 60_000/g) || []).length, 4);
  for (const key of ["admin-payments", "payment-renewal-audit", "admin-licenses", "admin-preinvoices"]) {
    assert.ok(s.includes('invalidateQueries({ queryKey: ["' + key + '", projectId]'));
  }
});

test("non-live analytics poll at lower frequency", () => {
  for (const f of ["MarketplaceImpulsaCommunicationAnalytics.tsx","MarketplaceTuktukOfficialAnalytics.tsx"]) {
    assert.match(admin(f), /refetchInterval:15\*60_000,refetchIntervalInBackground:false,refetchOnWindowFocus:false/);
  }
  assert.match(admin("MarketplaceDriverConsistencyPanel.tsx"), /refetchInterval: enabled \? 10 \* 60_000 : false/);
  assert.equal((admin("MarketplaceAlliesPanel.tsx").match(/refetchInterval: 10 \* 60_000/g) || []).length, 3);
});

test("signed portraits keep their renewal interval; releases with pending deliveries retain one-minute polling", () => {
  assert.match(admin("MarketplaceImpulsaCommunicationAnalytics.tsx"), /refetchInterval:12\*60_000/);
  assert.match(admin("AppReleaseSettingsCard.tsx"), /pending_drivers === 0 \? 15 \* 60_000 : 60_000/);
});

test("health display matches production collector frequency and retains failure detection", () => {
  const s=admin("SystemHealthSection.tsx");
  assert.match(s,/const REFRESH_MS = 300_000/);
  assert.match(s,/Muestras del servidor · Panel 5 min/);
  assert.match(s,/refetchIntervalInBackground: false/);
  assert.match(s,/retry: false/);
});


test("bulk fleet and wallet reads are bounded and do not focus-refetch or immediately retry", () => {
  const f=admin("MarketplaceFleetPulse.tsx");
  assert.match(f,/staleTime: 5 \* 60_000/);
  assert.match(f,/refetchInterval: \(query\) => query.state.status === "error" \? 10 \* 60_000 : 5 \* 60_000/);
  assert.match(f,/refetchOnWindowFocus: false/);
  assert.match(f,/retry: false/);
  assert.match(f,/signal.aborted/);
  assert.match(f,/onClick=\{\(\) => void fleet.refetch\(\)\}/);
  const s=admin("MarketplaceSection.tsx");
  assert.match(s,/enabled: tab === "conductores",\s+staleTime: 2 \* 60_000,\s+refetchOnWindowFocus: false,\s+retry: false/);
  assert.match(s,/tab !== "billeteras" \? false : query.state.status === "error" \? 10 \* 60_000 : 5 \* 60_000/);
  assert.match(s,/tab === "resumen" \? 3 \* 60_000 : 60_000/);
});
