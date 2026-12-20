import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import {
  buildFcmMessage, DRIVER_PRIVATE_NOTICE_KIND, TUKTUK_CONDUCTOR_ANDROID_PACKAGE,
} from "../supabase/functions/send-push-notifications/core.ts";
const worker = readFileSync(new URL("../supabase/functions/send-push-notifications/index.ts", import.meta.url), "utf8");
test("new kind can only be claimed by the opted-in worker and selects Android in the Conductor token path", () => {
  assert.match(worker, /Deno\.env\.get\("TUKTUK_DRIVER_PRIVATE_NOTICE_PUSH_ENABLED"\) === "true"\s*\? \[DRIVER_PRIVATE_NOTICE_KIND\] : \[\]/);
  assert.match(worker, /row.kind === DRIVER_PRIVATE_NOTICE_KIND \? "android"/);
  assert.match(worker, /\(gpsRecovery \|\| row.kind === DRIVER_PRIVATE_NOTICE_KIND\) \? "client"/);
  assert.match(worker, /from\("push_device_tokens"\)/);
  assert.match(worker, /eq\("project_id", row.project_id\)\.eq\("user_id", row.user_id\)/);
  assert.match(worker, /\.eq\("app_scope", targetAudience\)/);
  assert.match(worker, /deviceQuery\.eq\("platform", targetPlatform\)/);
});
test("payload cannot be presented to web, iOS, or another Android package", () => {
  for (const platform of ["web", "ios"]) {
    assert.throws(() => buildFcmMessage(platform, "other-app", "title", "body", {}, DRIVER_PRIVATE_NOTICE_KIND));
  }
  const message = buildFcmMessage("android", "test-token", "title", "body",
    { target_platform: "web", package_name: "other.app" }, DRIVER_PRIVATE_NOTICE_KIND);
  assert.equal(TUKTUK_CONDUCTOR_ANDROID_PACKAGE, "com.alejandrocruz.tuktukcontrol");
  assert.equal(message.android.restricted_package_name, TUKTUK_CONDUCTOR_ANDROID_PACKAGE);
  const unrelated = buildFcmMessage("android", "existing", "title", "body", {}, "app_update");
  assert.equal(unrelated.android.restricted_package_name, undefined);
});
