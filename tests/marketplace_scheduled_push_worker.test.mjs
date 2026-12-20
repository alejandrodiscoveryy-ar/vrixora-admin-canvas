import { readFileSync } from "node:fs";
import { runInNewContext } from "node:vm";
import test from "node:test";
import assert from "node:assert/strict";

const source = readFileSync(new URL("../supabase/functions/send-push-notifications/index.ts", import.meta.url), "utf8");
const core = readFileSync(new URL("../supabase/functions/send-push-notifications/core.ts", import.meta.url), "utf8");
const privateKindDeclaration = core.split("\n").find((line) => line.startsWith("export const DRIVER_PRIVATE_NOTICE_KIND = "));
const rules = privateKindDeclaration.slice("export ".length) + "\n" + source.slice(source.indexOf("const SCHEDULED_ASSIGNMENT_PUSH_ENABLED"), source.indexOf("const AUTH_HEADER"));
const validationStart = source.indexOf("      if (SCHEDULED_ASSIGNMENT_KINDS.includes(row.kind))");
const guard = source.slice(validationStart, source.indexOf("      const gpsRecovery", validationStart));
const row = {kind: "marketplace_scheduled_assignment_reminder", project_id: "project", claim_id: "lease", id: 42};

test("only explicit edge opt-in adds private kinds to both claim and pending count", () => {
  for (const value of [undefined, "", "false", "TRUE", "0", "true"]) {
    const kinds = runInNewContext(rules + "; ALLOWED_KINDS", {Deno: {env: {get: (name) => name === "TUKTUK_SCHEDULED_ASSIGNMENT_PUSH_ENABLED" ? value : undefined}}});
    assert.equal(kinds.includes(row.kind), value === "true");
    assert.equal(kinds.includes("marketplace_scheduled_assignment_offer"), value === "true");
    assert.ok(kinds.includes("marketplace_job_available"));
  }
  assert.match(source, /allowed_kinds: ALLOWED_KINDS/);
  assert.match(source, /\.in\("kind", ALLOWED_KINDS\)/);
});

test("worker guard blocks recipient lookup and fake FCM before permission", async () => {
  assert.ok(validationStart > 0 && validationStart < source.indexOf('from("push_device_tokens")'));
  for (const [enabled, current, error, expected] of [
    [false, true, false, []],
    [true, false, false, ["rpc", "skip"]],
    [true, false, true, ["rpc", "retry"]],
    [true, true, false, ["rpc", "recipient", "fake-fcm"]],
  ]) {
    const calls = [];
    const ctx = {
      Deno: {env: {get: (name) => enabled && name === "TUKTUK_SCHEDULED_ASSIGNMENT_PUSH_ENABLED" ? "true" : undefined}},
      row, admin: {rpc: async (name, args) => {
        calls.push("rpc");
        assert.equal(name, "marketplace_scheduled_push_current");
        assert.equal(args.p_claim_id, "lease");
        assert.equal(args.p_notification_id, 42);
        assert.equal(args.p_project_id, "project");
        return {data: current, error};
      }},
      finishRow: async () => calls.push("skip"),
      releaseForRetry: async () => calls.push("retry"),
      lookupRecipients: () => calls.push("recipient"),
      fakeFcm: () => calls.push("fake-fcm"),
    };
    await runInNewContext(rules + "; (async () => {" + guard + ";lookupRecipients(); fakeFcm();})()", ctx);
    assert.deepEqual(calls, expected);
  }
});
