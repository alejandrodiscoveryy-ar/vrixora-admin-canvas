// No production connection: fresh disposable Postgres/WASM, only clock function.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createRequire } from "node:module";
const { PGlite } = createRequire(process.env.CLOCK_PGLITE_PACKAGE ?? import.meta.url)("@electric-sql/pglite");
const db = new PGlite();
try {
  await db.exec("create role anon nologin; create role authenticated nologin; create role service_role nologin;");
  await db.exec(readFileSync(new URL("../migrations/20270101142842_marketplace_server_time_v1.sql", import.meta.url), "utf8"));
  const {rows:[permissions]}=await db.query(`
    select has_function_privilege('anon','public.marketplace_server_time_v1()','execute') as anon,
      has_function_privilege('authenticated','public.marketplace_server_time_v1()','execute') as authenticated,
      has_function_privilege('service_role','public.marketplace_server_time_v1()','execute') as service,
      (select prosecdef from pg_proc where oid='public.marketplace_server_time_v1()'::regprocedure) as definer
  `);
  assert.deepEqual(permissions,{anon:false,authenticated:true,service:false,definer:false});
  await db.exec("set role authenticated");
  const {rows:[clock]}=await db.query("select to_jsonb(public.marketplace_server_time_v1()) as clock, clock_timestamp() as actual");
  assert.equal(typeof clock.clock,"string");
  assert.ok(Math.abs(Date.parse(clock.clock)-new Date(clock.actual).getTime())<1000);
  await db.exec("reset role; set role anon");
  await assert.rejects(db.query("select public.marketplace_server_time_v1()"), /permission denied/);
  console.log("Disposable SQL: signed-in caller receives UTC, anonymous denied, no SECURITY DEFINER.");
} finally { await db.close(); }
