import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import assert from 'node:assert/strict';
const ui = readFileSync('src/features/admin/AdminOperationalAlerts.tsx','utf8');
const push = readFileSync('src/lib/admin-push.ts','utf8');
const sw = readFileSync('public/sw.js','utf8');
const core = readFileSync('supabase/functions/send-push-notifications/core.ts','utf8');
const dispatcher = readFileSync('supabase/functions/send-push-notifications/index.ts','utf8');
test('Expired alarms are pruned without backend traffic, while pending jobs remain separately actionable', () => {
  assert.match(ui,/RECENT_ALERT_MS = 10 \* 60_000/);
  const source = ui.match(/function isRecentAlert\(alert: OperationalAlert, now = Date\.now\(\)\) \{([\s\S]*?)\n\}/)[1];
  const fresh = new Function('alert','now','RECENT_ALERT_MS',source);
  const now = Date.parse('2026-12-27T12:00:00Z');
  const check = (age) => fresh({occurredAt: new Date(now-age).toISOString()},now,600000);
  assert.equal(check(599999), true);
  assert.equal(check(600000), false);
  assert.equal(check(-60001), false);
  assert.equal(fresh({occurredAt:'invalid'},now,600000),false);
  assert.match(ui,/setAlerts\(\(previous\) => previous\.filter\(\(alert\) => isRecentAlert\(alert\)\)\)/);
  assert.match(ui,/notification\.tag\.startsWith\("vrixora:admin_"\)/);
  assert.match(ui,/setPending\(currentPending\)/);
  assert.match(ui,/previousJobStatuses\.has\(job\.jobId\)/);
});
test('Admin notification TTL is limited; stale queued retries never masquerade as recent', () => {
  assert.match(dispatcher,/row\.kind\.startsWith\("admin_"\).*Date\.now\(\) - createdAt >= 600_000/);
  assert.match(dispatcher,/output\.event_created_at = row\.created_at/);
  assert.match(core,/TTL: String\(Math\.max\(0, Math\.min\(600,/);
  for(const code of [core,push,sw]) assert.match(code,/requireInteraction: false/);
  assert.match(push,/Date\.now\(\) - timestamp >= 10 \* 60_000/);
});
test('Driver directory polling is cached for two minutes without delaying dispatch fallback', () => {
  assert.match(ui,/POLL_INTERVAL_MS = 20_000/);
  assert.match(ui,/DRIVER_ALERT_POLL_INTERVAL_MS = 120_000/);
  assert.match(ui,/lastDriverReadAt === 0 \|\| nowBeforeRead - lastDriverReadAt >= DRIVER_ALERT_POLL_INTERVAL_MS/);
  assert.match(ui,/driverReadDue && !driverReadRunning/);
  assert.match(ui,/void supabaseServices\.marketplace\.listDrivers/);
  assert.match(ui,/const jobs = await supabaseServices\.marketplace\.listJobs/);
  assert.match(ui,/supabaseServices\.marketplace\.listJobs\(projectId/);
});
