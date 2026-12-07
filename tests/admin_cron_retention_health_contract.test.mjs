import { readFileSync } from "node:fs";
import { test } from "node:test";
import assert from "node:assert/strict";
const read = path => readFileSync(new URL("../" + path, import.meta.url), "utf8");
const sql = read("supabase/migrations/20261207004743_system_health_cron_retention_aware_alert.sql");
const ui = read("src/features/admin/SystemHealthSection.tsx");

test("retention health preserves critical storage protection and verifies cleanup", () => {
  assert.match(sql, /history_bytes>=125000000/);
  assert.match(sql, /not coalesce\(active,false\)/);
  assert.match(sql, /interval '90 minutes'/);
  assert.match(sql, /interval '3 hours'/);
  assert.match(sql, /expired is null or expired>=5000/);
  assert.match(sql, /retention_level<>'ok'/);
  assert.doesNotMatch(sql, /cron\.schedule\(|cron\.alter_job\(|delete from cron\.job_run_details|vacuum full/i);
});

test("backlog checks reuse recent evidence and remain bounded", () => {
  assert.match(sql, /order by runid desc limit 5000/);
  assert.match(sql, /cron_retention_last_run_id/);
  assert.match(sql, /cron_retention_checked_at/);
  assert.match(sql, /interval '1 hour'/);
  assert.match(sql, /limit 5000\s*\) expired_rows/);
  assert.match(sql, /i\.code not like 'provider_%'/);
});

test("panel respects measured retention status and treats missing evidence as unknown", () => {
  const row = ui.split("\n").find(line => line.includes('label: "Historial técnico Cron"'));
  assert.ok(row);
  assert.match(row, /cron_history_bytes >= 125_000_000/);
  assert.match(row, /d\.cron_retention_status/);
  assert.match(row, /Estado de retención no confirmado/);
  assert.match(row, /"unknown"/);
  assert.doesNotMatch(row, /threshold\(/);
});
