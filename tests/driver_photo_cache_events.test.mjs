import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
const hook = readFileSync("src/hooks/useDriverPhotoCacheEvents.ts", "utf8");
const page = readFileSync("src/features/admin/MarketplaceSection.tsx", "utf8");
const sql = readFileSync("supabase/migrations/20261209180000_driver_photo_cache_events.sql", "utf8");
test("photo events are private and project permission checked", () => {
  assert.match(hook, /config: \{ private: true \}/);
  assert.match(sql, /on realtime\.messages for select to authenticated/);
  assert.match(sql, /app_private\.has_project_permission\(/);
  assert.match(sql, /'marketplace\.view'/);
  assert.match(sql, /jsonb_build_object\('driver_user_id', new\.user_id\)/);
  assert.match(sql, /old\.photo_asset_id is distinct from new\.photo_asset_id/);
  assert.doesNotMatch(sql, /for insert to authenticated/);
});
test("only affected driver fetched, inactive caches don't make network requests", () => {
  assert.match(hook, /getMarketplaceDirectoryDriverMedia\(projectId, \[driverId\]\)/);
  assert.match(hook, /key\[1\] !== projectId/);
  assert.match(hook, /!queries\.some\(\(query\) => query\.isActive\(\)\)/);
  assert.match(hook, /refetchType: "none"/);
  assert.match(hook, /client\.removeChannel\(channel\)/);
  assert.match(hook, /\.\.\.old,/);
  assert.match(hook, /dataUpdatedAt/);
});
test("existing polling budget remains intact and events are scoped to photo views", () => {
  assert.match(page, /useDriverPhotoCacheEvents\(projectId, permissions\.includes\("marketplace\.view"\) && \(tab === "conductores" \|\| Boolean\(driver360Id\)\)\)/);
  assert.match(page, /staleTime: 10 \* 60_000,\s+refetchInterval: 10 \* 60_000/);
  assert.match(page, /refetchIntervalInBackground: false/);
  assert.doesNotMatch(hook, /setInterval\(/);
});
