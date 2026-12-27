import { readFile } from "node:fs/promises";
const { PGlite } = await import(process.env.PGLITE_MODULE || "@electric-sql/pglite");
const db = new PGlite();
const fixture = await readFile(new URL("./admin_operational_pulse_fixture.sql", import.meta.url), "utf8");
const migration = await readFile(new URL("../migrations/20261227124520_admin_operational_pulse_v1.sql", import.meta.url), "utf8");
const havanaMigration = await readFile(new URL("../migrations/20261104003627_tuktuk_havana_official_time_v3.sql", import.meta.url), "utf8");
const helper = havanaMigration.match(/create or replace function app_private\.marketplace_havana_official_time\([\s\S]*?\$fn\$;/)?.[0];
if (!helper) throw Error("Havana helper source not found");
const [pre, post] = fixture.split("-- @HAVANA_HELPER@");
const [setup, checks] = post.split("-- @MIGRATION@");
try {
  await db.exec(pre);
  await db.exec(helper);
  await db.exec(setup);
  await db.exec(migration);
  await db.exec(checks);
  console.log("PASS real SQL: official time boundaries, event dedup, ledger allocation/reversals, topups, tenant and permission boundaries");
} finally { await db.close(); }
