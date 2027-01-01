import { readFileSync } from "node:fs";
const root = new URL("../../", import.meta.url);
const read = (path) => readFileSync(new URL(path, root), "utf8");
const source = read("supabase/migrations/20261226233100_marketplace_comfort_runtime_dark.sql");
const extract = (name) => {
  const start = source.indexOf("CREATE FUNCTION " + name + "(");
  const first = source.indexOf("$function$", start);
  const last = source.indexOf("$function$", first + 10);
  if (start < 0 || first < 0 || last < 0) throw Error("Missing exact baseline " + name);
  return source.slice(start, last + 10) + ";";
};
const baseline = [extract("app_private.accept_job_comfort_core"),extract("public.accept_job_v2"),
  "REVOKE ALL ON FUNCTION public.accept_job_v2(uuid,text,uuid) FROM PUBLIC,anon,service_role; GRANT EXECUTE ON FUNCTION public.accept_job_v2(uuid,text,uuid) TO authenticated;"].join("\n");
if (process.argv.includes("--emit-baseline")) {
  process.stdout.write(baseline);
} else {
  const { PGlite } = await import(process.env.PGLITE_MODULE || "@electric-sql/pglite");
  const db = new PGlite();
  try {
    await db.exec(read("supabase/verification/marketplace_settlement_fixture.sql").replace("create extension if not exists pgcrypto;", ""));
    await db.exec(read("supabase/verification/marketplace_direct_assignment_fixture_extra.sql"));
    await db.exec(baseline);
    await db.exec(read("docs/security/tuktuk-marketplace-direct-assignment-candidate.sql"));
    await db.exec(read("supabase/verification/marketplace_direct_assignment_cases.sql"));
    console.log("PASS: isolated actual canonical core, driver/admin identity, consent, price, race loser, terminal/scheduled/test/expired, funds, exact commission and outbox, ACL and idempotency.");
  } finally { await db.close(); }
}
