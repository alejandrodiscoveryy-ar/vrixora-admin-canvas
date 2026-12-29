import test from "node:test";
import assert from "node:assert/strict";
import {
  runBoundedProbe,
  checkHealth,
  checkPreflight,
  PROBE_RPC,
} from "../src/lib/tuktuk-bounded-read-probe.ts";
const current = "2026-12-29T01:15:00Z";
const safe = () => ({checked_at:current,private_clear:true,open_clear:true,cron_clear:true});
function health() {
  return {
    server_time: current,
    snapshot: {
      sampled_at: current,
      max_connections: 90,
      client_connections: 20,
      blocked_queries: 0,
      cron_failed_sample: 0,
      essential_cron: [{ enabled: true, last_success: current, allowed_minutes: 5 }],
    },
    provider: {
      sampled_at: current,
      http_status: 200,
      cpu_pct: 4,
      ram_pct: 35,
      cpu_iowait_pct: 0,
      disk_busy_pct: 1,
      swap_pct: 0,
    },
    logs: {
      sampled_at: current,
      window_end: current,
      status: 200,
      metrics: { api_rows: 10, status_rows: 10, http429: 0, http5xx: 0 },
    },
    operations: {
      sampled_at: current,
      published_jobs: 0,
      jobs_in_incident: 0,
      push_due_10m: 0,
      push_processing_10m: 0,
      push_failed_created_1h: 0,
    },
    incidents: [],
  };
}
function fixture(change = () => {}) {
  let time = 0;
  const calls = [];
  const ac = new AbortController();
  const read = async (kind, signal) => {
    assert.equal(signal.aborted, false);
    calls.push(kind);
    time += 10;
    let payload =
      kind === "health"
        ? health()
        : kind === "overview"
          ? [{ server_time: current, jobs_published: 0, jobs_active: 0, jobs_incident_open: 0 }]
          : safe();
    return (
      change(kind, payload, calls, () => {
        time += 1000;
      }) ?? payload
    );
  };
  return {
    calls,
    ac,
    run: () =>
      runBoundedProbe({
        read,
        signal: ac.signal,
        pause: async (ms) => {
          time += ms;
        },
        now: () => time,
      }),
  };
}
test("all RPC names are fixed authorized reads", () =>
  assert.deepEqual(Object.values(PROBE_RPC), [
    "admin_get_system_health_v5",
    "admin_get_marketplace_overview",
    "admin_get_tuktuk_capacity_preflight_v2",
  ]));
test("healthy data validates", () => assert.ok(checkHealth(health()) > 0));
test("stale and unhealthy readings fail closed", () => {
  for (const [key, value] of [
    ["cpu_pct", 40],
    ["ram_pct", 75],
    ["disk_busy_pct", 50],
    ["swap_pct", 1],
    ["sampled_at", "2026-12-29T00:00:00Z"],
  ]) {
    const x = health();
    x.provider[key] = value;
    assert.throws(() => checkHealth(x));
  }
});
test("preflight blocks unknown, stale, active, and live cron failures", () => {
  const now=Date.parse(current);
  assert.doesNotThrow(()=>checkPreflight(safe(),now));
  for(const bad of [{private_clear:false},{open_clear:null},{cron_clear:false},{checked_at:"2026-12-29T01:14:00Z"}, {checked_at:"2026-12-29T01:16:00Z"}]){
    assert.throws(()=>checkPreflight({...safe(),...bad},now));
  }
  assert.throws(()=>checkPreflight({},now));
});
test("snapshot cron compared at sample time; fresh live preflight still required", () => {
  const h=health();h.snapshot.sampled_at="2026-12-29T01:10:00Z";
  h.snapshot.essential_cron=[{enabled:true,last_success:"2026-12-29T01:09:59Z",allowed_minutes:3}];
  assert.doesNotThrow(()=>checkHealth(h));
  assert.throws(()=>checkPreflight({...safe(),cron_clear:false},Date.parse(current)),/tiempo real/);
});
test("missing or blocking live preflight stops before overview", async () => {
  for(const bad of [null,{...safe(),private_clear:false},{...safe(),cron_clear:false}]) {
    const result=await runBoundedProbe({signal:new AbortController().signal,read:async(kind)=>kind==='health'?health():bad});
    assert.equal(result.requests,2);assert.equal(result.stages.length,0);assert.ok(result.stopped);
  }
});
test("real active ride aborts before any measured read", async () => {
  const f = fixture((kind, p) => {
    if (kind === "overview") p[0].jobs_active = 1;
    return p;
  });
  const r = await f.run();
  assert.deepEqual(r.stages, []);
  assert.equal(r.requests, 3);
  assert.match(r.stopped, /Carrera real/);
});
test("a slow measured request stops immediately", async () => {
  const f = fixture((kind, p, calls, slow) => {
    if (kind === "overview" && calls.length === 4) {
      slow();
      slow();
    }
    return p;
  });
  const r = await f.run();
  assert.equal(r.requests, 4);
  assert.match(r.stopped, /tiempo/);
});
test("cancelled probe never calls network", async () => {
  const f = fixture();
  f.ac.abort();
  const r = await f.run();
  assert.equal(r.requests, 0);
  assert.ok(r.stopped);
});
test("bounded stages reach 1,2,4 and final health check", async () => {
  // time advances in the fake rate limiter only, not the parallel request clocks
  let time = 0;
  let calls = 0;
  const result = await runBoundedProbe({
    signal: new AbortController().signal,
    now: () => time,
    pause: async (ms) => (time += ms),
    read: async (kind) => {
      calls++;
      return kind === "health"
        ? health()
        : kind === "overview"
          ? [{ server_time: current, jobs_published: 0, jobs_active: 0, jobs_incident_open: 0 }]
          : safe();
    },
  });
  assert.deepEqual(
    result.stages.map((x) => x.concurrent),
    [1, 2, 4],
  );
  assert.equal(result.stopped, null);
  assert.equal(calls, 19);
  assert.equal(result.requests, 19);
});
