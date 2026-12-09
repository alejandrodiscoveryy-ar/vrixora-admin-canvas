import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";

const read = (path) => readFileSync(new URL(path, import.meta.url), "utf8");
const gateway = read("../supabase/functions/marketplace-map-admin-gateway/index.ts");
const page = read("../src/features/admin/MarketplaceOperationalMap.tsx");
const api = read("../src/lib/marketplace-map.ts");

test("map avatars use authorized RPCs, never direct service SELECT on protected profiles", () => {
  const block = gateway
    .split('if (operation === "operational_driver_avatars") {')[1]
    ?.split('if (operation === "operational_map_config") {')[0];
  assert.ok(block, "operational avatar endpoint exists");
  assert.match(block, /admin_get_marketplace_operational_map/);
  assert.match(block, /admin_get_marketplace_driver_consistency/);
  assert.match(block, /target_days: 30/);
  assert.match(block, /admin_get_marketplace_driver_media_batch_v1/);
  assert.match(block, /target_project_id: projectId/);
  assert.match(block, /include_vehicles: false/);
  assert.doesNotMatch(block, /admin_get_marketplace_driver_360/);
  assert.match(block, /\.from\("media_assets"\)/);
  assert.doesNotMatch(block, /\.from\("driver_profiles"\)/);
  assert.doesNotMatch(block, /\.from\("profiles"\)/);
});

test("historical drivers not currently on the map are included in the avatar roster", () => {
  const block = gateway
    .split('if (operation === "operational_driver_avatars") {')[1]
    ?.split('if (operation === "operational_map_config") {')[0];
  assert.ok(block.includes("[...operationalDrivers, ...historicalDrivers]"));
  assert.ok(block.includes(".filter((value) => /^[0-9a-f-]{36}$/i.test(value))"));
  assert.match(block, /for \(let offset = 0; offset < driverIds\.length; offset \+= 24\)/);
});

test("uploaded driver portrait has priority over Google and keeps a fallback URL", () => {
  const block = gateway
    .split('if (operation === "operational_driver_avatars") {')[1]
    ?.split('if (operation === "operational_map_config") {')[0];
  assert.match(block, /avatar_url: uploadedPhotoUrl \?\? googleAvatar/);
  assert.match(block, /google_avatar_url: googleAvatar/);
  assert.match(api, /googleAvatarUrl: nullableString\(row\.google_avatar_url\)/);
  assert.match(
    page,
    /fallbackUrl=\{driverAvatars\.data\?\.\[driver\.driverUserId\]\?\.googleAvatarUrl \?\? null\}/,
  );
});

test("operational portraits use deduplicated sequential Storage batches", () => {
  const block = gateway
    .split('if (operation === "operational_driver_avatars") {')[1]
    ?.split('if (operation === "operational_map_config") {')[0];
  assert.match(block, /createSignedUrlsByPath/);
  assert.doesNotMatch(block, /\.createSignedUrl\(/);
  assert.match(block, /signedByPath\.get\(asset\.storage_path\)/);
  assert.match(page, /staleTime: 13 \* 60_000/);
  assert.match(page, /refetchInterval: 14 \* 60_000/);
});

test("failed driver image tries the next URL and then shows initials", () => {
  assert.match(page, /const \[failedUrls, setFailedUrls\] = useState/);
  assert.match(page, /url && !failedUrls\.has\(url\)/);
  assert.match(page, /fallbackUrl && !failedUrls\.has\(fallbackUrl\)/);
  assert.match(page, /onError=\{\(\) => setFailedUrls/);
  assert.doesNotMatch(page, /event\.currentTarget\.style\.display = "none"/);
});
