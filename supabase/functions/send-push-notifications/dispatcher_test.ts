import { deepStrictEqual as equal, ok } from "node:assert/strict";
import dispatcher from "./index.ts";
import { FakeAdmin } from "./test_support/fake_admin.ts";

// Synthetic RSA account and fetch responses only; tests run WITHOUT network permission.
const key = await crypto.subtle.generateKey({ name: "RSASSA-PKCS1-v1_5", modulusLength: 2048,
  publicExponent: new Uint8Array([1, 0, 1]), hash: "SHA-256" }, true, ["sign", "verify"]);
const bytes = new Uint8Array(await crypto.subtle.exportKey("pkcs8", key.privateKey));
const encoded = btoa(String.fromCharCode(...bytes));
Deno.env.set("FIREBASE_SERVICE_ACCOUNT_JSON", JSON.stringify({ project_id: "synthetic-project",
  client_email: "synthetic@example.invalid", private_key: "-----BEGIN PRIVATE KEY-----\n" + encoded + "\n-----END PRIVATE KEY-----" }));
Deno.env.set("TUKTUK_PUSH_DISPATCH_SECRET", "synthetic-dispatch-secret");
const kinds = ["daily_exchange_rate", "exchange_rate_update", "app_announcement", "app_update", "new_subscription", "marketplace_job_available"];
const allowedKinds = [...kinds, "marketplace_job_direct_assigned", "marketplace_job_cancelled", "marketplace_gps_recovery", "admin_marketplace_cancellation", "admin_marketplace_new_job", "admin_marketplace_new_driver", "admin_marketplace_pending_job", "admin_marketplace_pickup", "admin_system_health"];
const originalFetch = globalThis.fetch;
function setup(events = kinds, healthEligible = true) {
  const db = new FakeAdmin(), messages: Record<string, any>[] = [], order: string[] = [];
  db.tables.notification_outbox = events.map((kind, index) => ({
    id: index + 1, project_id: "dfb41cea-a812-46f2-b511-7a60bd3d78af", user_id: "synthetic-user",
    kind, notification_date: "2026-10-11", title: kind, body: "synthetic-body", data: kind === "marketplace_job_available" ? { job_id: "12345678-1234-4123-8123-123456789012" } : {},
    claim_id: "claim-" + index, attempt_count: 1, delivery_status: "processing",
  }));
  db.tables.jobs = [{
    service_request: { vehicle_category_code: null },
    id: "12345678-1234-4123-8123-123456789012", project_id: "dfb41cea-a812-46f2-b511-7a60bd3d78af",
    status: "published", assigned_driver_user_id: null, expires_at: null, test_deleted_at: null,
  }];
  db.tables.push_device_tokens = ["admin", "client"].map(scope => ({
    id: scope, token: "synthetic-" + scope, platform: "android", user_id: "synthetic-user",
    project_id: "dfb41cea-a812-46f2-b511-7a60bd3d78af", enabled: true, app_scope: scope,
  }));
  let claimed = false;
  db.onRpc = (name, args) => {
    order.push(name);
    if (name === "tuktuk_gps_reminder_current_v1") {
      equal(args.target_notification_id, 1);
      equal(args.target_project_id, db.tables.notification_outbox[0].project_id);
      return { data: healthEligible, error: null };
    }
    if (name === "system_health_push_recipient_v1") return { data: healthEligible, error: null };
    if (name === "claim_push_notification_batch") {
      equal(args.allowed_kinds, allowedKinds);
      equal(args.lease_seconds, 300); equal(args.max_attempts, 5);
      return { data: claimed ? [] : (claimed = true, db.tables.notification_outbox.map(row => ({ ...row }))), error: null };
    }
    return { data: [], error: null };
  };
  let response = () => Response.json({ name: "synthetic-message" });
  globalThis.fetch = async (input, init) => {
    const url = String(input);
    if (url === "https://oauth2.googleapis.com/token") return Response.json({ access_token: "synthetic-oauth" });
    if (!url.startsWith("https://fcm.googleapis.com/v1/projects/synthetic-project/messages:send")) throw new Error("Unexpected network destination");
    const message = JSON.parse(String(init?.body)).message;
    messages.push(message); order.push(message.data.kind);
    return response();
  };
  return { db, messages, order, setResponse: (value: typeof response) => { response = value; } };
}
function req(values = {}, secret = "synthetic-dispatch-secret") {
  return new Request("http://localhost/dispatcher", { method: "POST",
    headers: { "x-tuktuk-dispatch-secret": secret }, body: JSON.stringify(values) });
}
async function run(db: FakeAdmin, request = req()) {
  return await dispatcher.fetch(request, { supabaseAdmin: db });
}
Deno.test("dispatcher: six operative events preserve payload and default admin/client audience", async () => {
  const { db, messages } = setup();
  try {
    const result = await run(db); equal(result.status, 200);
    const summary = await result.json(); equal(summary.sent, 6); equal(summary.customer.claimed, 0);
    equal(messages.map(message => message.data.kind), kinds);
    for (const message of messages) {
      equal(message.token, message.data.kind === "new_subscription" ? "synthetic-admin" : "synthetic-client");
      equal(message.notification, { title: message.data.kind, body: "synthetic-body" });
      equal(message.android.notification.channel_id,
        message.data.kind === "marketplace_job_available" ? "tuktuk_nuevas_carreras_v1" : "tuktuk_general");
    }
  } finally { globalThis.fetch = originalFetch; }
});
Deno.test("dispatcher: cancellation alerts use correct audience and never new-job channel", async () => {
  const { db, messages } = setup(["marketplace_job_cancelled", "admin_marketplace_cancellation"]);
  db.tables.notification_outbox[0].data = { job_id: "12345678-1234-4123-8123-123456789012" };
  db.tables.notification_outbox[1].data = { target_audience: "admin", job_id: "12345678-1234-4123-8123-123456789012" };
  db.tables.push_device_tokens[0].platform = "web";
  try {
    equal((await (await run(db)).json()).sent, 2);
    const driver = messages.find(message => message.data.kind === "marketplace_job_cancelled");
    const admin = messages.find(message => message.data.kind === "admin_marketplace_cancellation");
    equal(driver?.token, "synthetic-client");
    equal(driver?.android.notification.channel_id, "tuktuk_general");
    equal(admin?.token, "synthetic-admin");
    ok(admin?.webpush);
  } finally { globalThis.fetch = originalFetch; }
});
Deno.test("dispatcher: audience and platform override preserve current v16 filters", async () => {
  const { db, messages } = setup(["app_announcement"]);
  db.tables.notification_outbox[0].data = { target_audience: "admin", target_platform: "web" };
  db.tables.push_device_tokens[0].platform = "web";
  try { await run(db); equal(messages.length, 1); equal(messages[0].token, "synthetic-admin");
    ok(messages[0].webpush); equal(messages[0].notification, undefined);
  } finally { globalThis.fetch = originalFetch; }
});
Deno.test("dispatcher: invalid audience falls back to v16 default", async () => {
  const { db, messages } = setup(["new_subscription"]);
  db.tables.notification_outbox[0].data = { target_audience: "unauthorized-scope" };
  try { await run(db); equal(messages[0].token, "synthetic-admin"); }
  finally { globalThis.fetch = originalFetch; }
});
Deno.test("dispatcher: missing/wrong secret, invalid limits and method never claim or send", async () => {
  const { db, messages } = setup();
  try {
    equal((await run(db, req({}, ""))).status, 401);
    equal((await run(db, req({}, "wrong"))).status, 401);
    equal((await run(db, req({ limit: 501 }))).status, 400);
    equal((await run(db, new Request("http://localhost/"))).status, 405);
    equal(messages.length, 0); equal(db.calls.length, 0);
  } finally { globalThis.fetch = originalFetch; }
});
Deno.test("dispatcher: transient, invalid token and exhausted retries retain Conductor semantics", async () => {
  for (const mode of ["transient", "invalid", "exhausted"]) {
    const { db, setResponse } = setup(["marketplace_job_available"]);
    if (mode === "exhausted") db.tables.notification_outbox[0].attempt_count = 5;
    setResponse(() => Response.json({ error: { details: [{ errorCode: mode === "invalid" ? "UNREGISTERED" : "UNAVAILABLE" }] } }, { status: mode === "invalid" ? 404 : 503 }));
    try {
      const summary = await (await run(db)).json();
      equal(summary.failed, 1);
      equal(db.tables.notification_outbox[0].delivery_status, mode === "transient" ? "pending" : "failed");
      equal(db.tables.push_device_tokens[1].enabled, mode !== "invalid");
      equal(db.tables.notification_outbox[0].claim_id, null);
    } finally { globalThis.fetch = originalFetch; }
  }
});
Deno.test("dispatcher: no target token skips, partial delivery retains success", async () => {
  const empty = setup(["exchange_rate_update"]); empty.db.tables.push_device_tokens = [];
  try { equal((await (await run(empty.db)).json()).skipped, 1); equal(empty.messages.length, 0); }
  finally { globalThis.fetch = originalFetch; }
  const partial = setup(["exchange_rate_update"]);
  partial.db.tables.push_device_tokens.push({ ...partial.db.tables.push_device_tokens[1], id: "second", token: "synthetic-second" });
  let count = 0; partial.setResponse(() => ++count === 1 ? Response.json({}) : Response.json({ error: { status: "UNAVAILABLE" } }, { status: 503 }));
  try { equal((await (await run(partial.db)).json()).sent, 1); equal(partial.db.tables.notification_outbox[0].delivery_status, "sent"); }
  finally { globalThis.fetch = originalFetch; }
});
Deno.test("dispatcher: saturated Cliente runs after Conductor using the same OAuth/FCM sender", async () => {
  const { db, order, messages } = setup(["marketplace_job_available"]);
  const originalRpc = db.onRpc;
  const leases = Array.from({ length: 1000 }, (_, i) => ({
    delivery_id: i + 1, claim_uuid: "customer-claim-" + i, subscription_id: "customer-" + i,
    fcm_token: "synthetic-customer-" + i, rate_history_id: 7, current_rate: 410, previous_rate: 400, attempt_number: 1,
  }));
  db.tables.marketplace_customer_eltoque_push_subscriptions = leases.map(row => ({ id: row.subscription_id, fcm_token: row.fcm_token, enabled: true, expires_at: new Date(Date.now() + 86400000).toISOString() }));
  db.tables.marketplace_customer_eltoque_push_deliveries = leases.map(row => ({ id: row.delivery_id, status: "sending", claim_id: row.claim_uuid, claimed_until: new Date(Date.now() + 240000).toISOString() }));
  db.onRpc = (name, args) => {
    if (name !== "marketplace_customer_eltoque_push_claim") return originalRpc(name, args);
    order.push(name); return { data: leases.slice(0, args.batch_limit), error: null };
  };
  try {
    const summary = await (await run(db)).json();
    equal(summary.sent, 1); ok(summary.customer.sent > 0 && summary.customer.sent <= 100);
    equal(messages[0].data.kind, "marketplace_job_available");
    ok(order.indexOf("marketplace_job_available") < order.indexOf("marketplace_customer_eltoque_push_claim"));
    const customer = messages[1]; equal(customer.data.kind, "customer_exchange_rate_update");
    equal(customer.notification, undefined); ok(customer.webpush); equal(customer.data.rate_history_id, "7");
  } finally { globalThis.fetch = originalFetch; }
});
Deno.test("dispatcher: Cliente failure cannot fail completed Conductor delivery", async () => {
  const { db } = setup(["marketplace_job_available"]);
  const original = db.onRpc;
  db.onRpc = (name, args) => {
    if (name === "marketplace_customer_eltoque_push_claim") throw new Error("Cliente unavailable");
    return original(name, args);
  };
  try { const result = await run(db); equal(result.status, 200);
    const summary = await result.json(); equal(summary.sent, 1); equal(summary.customer.unavailable, true);
  } finally { globalThis.fetch = originalFetch; }
});

Deno.test("dispatcher: no enviar recordatorio de carrera aceptada o cancelada", async () => {
  for (const status of ["cancelled_by_customer", "accepted"]) {
    const { db, messages } = setup(["marketplace_job_available"]);
    db.tables.jobs[0].status = status;
    try {
      const summary = await (await run(db)).json();
      equal(summary.skipped, 1); equal(messages.length, 0);
      equal(db.tables.notification_outbox[0].delivery_status, "skipped");
    } finally { globalThis.fetch = originalFetch; }
  }
});
Deno.test("dispatcher: fallo de lectura de carrera deja aviso pendiente para reintento", async () => {
  const { db, messages } = setup(["marketplace_job_available"]);
  db.failures.add("jobs");
  try {
    const summary = await (await run(db)).json();
    equal(summary.failed, 1); equal(messages.length, 0);
    equal(db.tables.notification_outbox[0].delivery_status, "pending");
  } finally { globalThis.fetch = originalFetch; }
});
Deno.test("dispatcher: carrera con asignacion deja de notificar aunque figure publicada", async () => {
  const { db, messages } = setup(["marketplace_job_available"]);
  db.tables.job_assignments = [{
    id: "fake-acceptance", project_id: db.tables.jobs[0].project_id,
    job_id: db.tables.jobs[0].id,
  }];
  try {
    const summary = await (await run(db)).json();
    equal(summary.skipped, 1); equal(messages.length, 0);
  } finally { globalThis.fetch = originalFetch; }
});
Deno.test("dispatcher: recordatorio vencido nunca se envia", async () => {
  const { db, messages } = setup(["marketplace_job_available"]);
  db.tables.notification_outbox[0].data.reminder_index = 1;
  db.tables.notification_outbox[0].data.reminder_expires_at = new Date(Date.now() - 60_000).toISOString();
  try {
    const summary = await (await run(db)).json();
    equal(summary.skipped, 1); equal(messages.length, 0);
  } finally { globalThis.fetch = originalFetch; }
});
Deno.test("dispatcher: solo recordatorio vigente y conductor elegible genera FCM", async () => {
  const { db, messages } = setup(["marketplace_job_available"]);
  db.tables.notification_outbox[0].data.reminder_index = 1;
  db.tables.notification_outbox[0].data.reminder_expires_at = new Date(Date.now() + 30_000).toISOString();
  const original = db.onRpc;
  db.onRpc = (name, args) => name === "marketplace_reminder_recipient_eligible"
    ? { data: true, error: null } : original(name, args);
  try {
    const summary = await (await run(db)).json();
    equal(summary.sent, 1); equal(messages.length, 1);
    equal(messages[0].android.notification.channel_id, "tuktuk_nuevas_carreras_v1");
  } finally { globalThis.fetch = originalFetch; }
});
Deno.test("health alerts use only authorized admin web devices even if payload requests client", async () => {
  for (const eligible of [true,false]) {
    const { db, messages } = setup(["admin_system_health"],eligible);
    db.tables.push_device_tokens[0].platform = "web";
    db.tables.push_device_tokens[1].platform = "web";
    db.tables.notification_outbox[0].data = { target_audience:"client",target_platform:"android",stage:"opened" };
    try {
      const response=await run(db);
      equal(response.status,200);
      equal(messages.length,eligible?1:0);
      if (eligible) {
        equal(messages[0].token,"synthetic-admin");
        ok(messages[0].webpush.notification);
        ok(messages[0].webpush.fcm_options.link.endsWith("/salud"));
        equal(messages[0].android,undefined);
      } else equal(db.tables.notification_outbox[0].delivery_status,"skipped");
    } finally { globalThis.fetch=originalFetch; }
  }
});

Deno.test("dispatcher: exhausted device lookup failures become terminal rather than unclaimable pending", async () => {
  for (const attempt of [4,5]) {
    const {db,messages}=setup(["daily_exchange_rate"]);
    db.tables.notification_outbox[0].attempt_count=attempt;
    db.failures.add("push_device_tokens");
    try {
      await run(db);
      equal(messages.length,0);
      equal(db.tables.notification_outbox[0].delivery_status,attempt===5?"failed":"pending");
      equal(db.tables.notification_outbox[0].claim_id,null);
    } finally { globalThis.fetch=originalFetch; }
  }
});

Deno.test("GPS: only a current interruption can reach a driver and never rings as a job", async () => {
  for (const eligible of [true, false]) {
    const { db, messages } = setup(["marketplace_gps_recovery"], eligible);
    db.tables.notification_outbox[0].data = { target_audience: "admin" };
    db.tables.push_device_tokens.push({ ...db.tables.push_device_tokens[1],
      id: "web", token: "synthetic-web", platform: "web" });
    try {
      equal((await run(db)).status, 200);
      equal(messages.length, eligible ? 2 : 0);
      if (eligible) {
        const android = messages.find(m => m.token === "synthetic-client");
        const web = messages.find(m => m.token === "synthetic-web");
        equal(android?.android.notification.channel_id, "tuktuk_general");
        equal(android?.android.ttl, "300s");
        equal(android?.data.kind, "marketplace_gps_recovery");
        equal(web?.webpush.headers.TTL, "300");
        equal(web?.webpush.notification, undefined);
      } else {
        equal(db.tables.notification_outbox[0].delivery_status, "skipped");
      }
    } finally { globalThis.fetch = originalFetch; }
  }
});

Deno.test("GPS: transient availability error defers delivery without sending", async () => {
  const { db, messages } = setup(["marketplace_gps_recovery"]);
  const original = db.onRpc;
  db.onRpc = (name, args) => name === "tuktuk_gps_reminder_current_v1"
    ? { data: null, error: { code: "timeout" } } : original(name, args);
  try {
    equal((await run(db)).status, 200);
    equal(messages.length, 0);
    equal(db.tables.notification_outbox[0].delivery_status, "pending");
  } finally { globalThis.fetch = originalFetch; }
});

Deno.test("Confort: authoritative original and reminder never reach any unversioned token", async () => {
  const { db, messages } = setup(["marketplace_job_available", "marketplace_job_available"]);
  db.tables.jobs[0].pricing_vehicle_category_code = "comfort";
  db.tables.notification_outbox[0].data.commercial_tier = "ordinary";
  db.tables.notification_outbox[0].data.test_broadcast = true;
  db.tables.notification_outbox[1].data.reminder_index = 1;
  db.tables.notification_outbox[1].data.reminder_expires_at = new Date(Date.now() + 60_000).toISOString();
  db.tables.push_device_tokens.push({
    ...db.tables.push_device_tokens[1], id: "web", token: "synthetic-web", platform: "web",
  });
  try {
    const summary = await (await run(db)).json();
    equal(summary.sent, 0);
    equal(summary.skipped, 2);
    equal(messages.length, 0);
    equal(db.tables.notification_outbox.map(row => row.delivery_status), ["skipped", "skipped"]);
    ok(db.calls.every(call => call.table !== "push_device_tokens"));
    ok(db.calls.every(call => call.rpc !== "marketplace_reminder_recipient_eligible"));
    ok(db.tables.push_device_tokens.every(token => token.enabled === true));
  } finally { globalThis.fetch = originalFetch; }
});

Deno.test("Confort: ordinary Auto is not suppressed by untrusted outbox tier", async () => {
  const { db, messages } = setup(["marketplace_job_available"]);
  db.tables.jobs[0].pricing_vehicle_category_code = "light_car";
  db.tables.notification_outbox[0].data.commercial_tier = "comfort";
  try {
    const summary = await (await run(db)).json();
    equal(summary.sent, 1);
    equal(messages.length, 1);
    equal(messages[0].token, "synthetic-client");
    equal(db.tables.notification_outbox[0].delivery_status, "sent");
  } finally { globalThis.fetch = originalFetch; }
});

Deno.test("Confort: either authoritative alias suppresses original and reminder without extra queries", async () => {
  for (const [price, request] of [["light_car", "comfort"], ["comfort", "light_car"], ["comfort", "comfort"]]) {
    const { db, messages } = setup(["marketplace_job_available", "marketplace_job_available"]);
    db.tables.jobs[0].pricing_vehicle_category_code = price;
    db.tables.jobs[0].service_request = { vehicle_category_code: request };
    db.tables.notification_outbox[1].data.reminder_index = 1;
    try {
      const summary = await (await run(db)).json();
      equal(summary.skipped, 2);
      equal(messages.length, 0);
      equal(db.calls.filter(c => c.table === "jobs").length, 2);
      ok(db.calls.every(c => c.table !== "service_requests" && c.table !== "push_device_tokens"));
    } finally { globalThis.fetch = originalFetch; }
  }
});
Deno.test("Confort: missing or malformed authoritative request category defers rather than pushes", async () => {
  for (const request of [undefined, null, [], {}, { vehicle_category_code: 42 }]) {
    const { db, messages } = setup(["marketplace_job_available"]);
    db.tables.jobs[0].pricing_vehicle_category_code = "light_car";
    db.tables.jobs[0].service_request = request;
    try {
      const summary = await (await run(db)).json();
      equal(summary.failed, 1);
      equal(messages.length, 0);
      equal(db.tables.notification_outbox[0].delivery_status, "pending");
      equal(db.calls.filter(c => c.table === "jobs").length, 1);
      ok(db.calls.every(c => c.table !== "service_requests" && c.table !== "push_device_tokens"));
    } finally { globalThis.fetch = originalFetch; }
  }
});

Deno.test("direct assignment: only the assigned driver's client receives the alert; stale notices are skipped", async () => {
  for (const mode of ["active", "different-driver", "cancelled", "test", "unavailable"]) {
    const { db, messages } = setup(["marketplace_job_direct_assigned"]);
    db.tables.notification_outbox[0].data = { job_id: "12345678-1234-4123-8123-123456789012", target_audience: "admin" };
    db.tables.jobs[0].assigned_driver_user_id = mode === "different-driver" ? "other-driver" : "synthetic-user";
    db.tables.jobs[0].status = mode === "cancelled" ? "cancelled_by_customer" : mode === "unavailable" ? "published" : "accepted";
    db.tables.jobs[0].is_test = mode === "test";
    try {
      const summary = await (await run(db)).json();
      equal(summary.sent, mode === "active" ? 1 : 0);
      equal(messages.length, mode === "active" ? 1 : 0);
      if (mode === "active") {
        equal(messages[0].token, "synthetic-client");
        equal(messages[0].android.notification.channel_id, "tuktuk_general");
      } else {
        equal(db.tables.notification_outbox[0].delivery_status, "skipped");
      }
    } finally { globalThis.fetch = originalFetch; }
  }
});
