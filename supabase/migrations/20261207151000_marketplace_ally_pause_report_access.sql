-- A suspended ally keeps the existing link but cannot read the private dashboard.
-- Do not change acquisition links, payments, attribution, status or access grants.
DO $migration$
DECLARE
  definition text := pg_get_functiondef('public.get_marketplace_ally_report_v1(text)'::regprocedure);
  before_clause constant text := 'and report_expires_at>now();';
  after_clause constant text := 'and status = ''active'' and report_expires_at>now();';
BEGIN
  IF position(after_clause IN definition) > 0 THEN RETURN; END IF;
  IF length(definition)-length(replace(definition,before_clause,'')) <> length(before_clause) THEN
    RAISE EXCEPTION 'Unexpected ally report definition; stopped without changing access';
  END IF;
  EXECUTE replace(definition,before_clause,after_clause);
END;
$migration$;
