import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
const s = readFileSync(new URL("../src/features/admin/MarketplaceSection.tsx", import.meta.url),"utf8");
test("Overview fetches only in tabs where it is displayed",()=>{
  const part=s.split("const overview = useQuery(")[1].split("const jobs =")[0];
  assert.match(part,/enabled: tab === "resumen" \|\| tab === "trabajos"/);
});
test("Historical radar stops polling, active radar retains its interval",()=>{
  const part=s.split("function JobRadarShortcut(")[1].split("const state = analysis")[0];
  assert.match(part,/refetchInterval: historical \? false : 30_000/);
  assert.match(part,/refetchIntervalInBackground: false/);
  assert.match(s,/jobStatus=\{job.status\}/);
});
test("Driver photo lookup uses stable set of visible driver IDs",()=>{
  assert.match(s,/const driverMediaIds = Array.from\(new Set\(visibleDriverRows.map\(\(row\) => row.userId\)\)\).sort\(\)/);
});
