import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
const read = (path) => readFileSync(new URL("../" + path, import.meta.url), "utf8");
const sql = read("supabase/migrations/20261220193000_tuktuk_private_driver_notices.sql");
const ui = read("src/features/admin/DriverPrivateNoticeCard.tsx");
test("scopes settings calls to the project, actor, and confirmed recipient snapshot", () => {
  assert.equal((sql.match(/require_project_permission\(target_project_id,'settings.manage'\)/g) ?? []).length, 3);
  assert.match(sql, /where id=target_preview_id and project_id=target_project_id and actor_id=actor for update/);
  assert.match(sql, /where audience.ids=draft.recipient_ids/);
  assert.match(sql, /DRIVER_NOTICE_AUDIENCE_CHANGED/);
  assert.match(sql, /DRIVER_NOTICE_PREVIEW_EXPIRED/);
});
test("uses actual verification and active assigned modalities, with no all-fleet fallback", () => {
  assert.match(sql, /marketplace_driver_identity_verified_v1/);
  assert.match(sql, /a\.project_id=pid and a\.driver_user_id=d\.user_id and a\.is_active/);
  assert.match(sql, /when 'individual' then d\.user_id::text=value/);
  assert.match(sql, /d\.suspended_at is null and d\.status <> 'suspended'/);
  assert.doesNotMatch(sql, /when 'all'/);
});
test("queues only an account-scoped announcement and makes retry idempotent", () => {
  assert.match(sql, /target_project_id,recipient,'tuktuk_driver_private_notice'/);
  assert.match(sql, /'target_audience','client'/);
  assert.match(sql, /if draft\.sent_at is not null then/);
  assert.doesNotMatch(sql, /marketplace_job_available|net\.http_post/);
});
test("shows a private recipient list and does not send while previewing or editing", () => {
  assert.match(ui, /Lista exacta de destinatarios/);
  assert.match(ui, /Confirmar envío a/);
  assert.equal((ui.match(/send\.mutate\(preview\.id\)/g) ?? []).length, 1);
  assert.match(ui, /onClick=\{\(\) => \{ resetReview\(\); review\.mutate\(\); \}\}/);
  assert.match(ui, /La entrega al dispositivo todavía no está confirmada/);
});
