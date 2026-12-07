-- Distinguish suspended access only after verifying a valid, unexpired private link.
-- Do not return any dashboard data for a suspended ally; old clients still fail closed.
DO $migration$
DECLARE
  definition text := pg_get_functiondef('public.get_marketplace_ally_report_v1(text)'::regprocedure);
  before_clause constant text := $anchor$and status = 'active' and report_expires_at>now();
  if not found then return null; end if;$anchor$;
  after_clause constant text := $replacement$and report_expires_at>now();
  if not found then return null; end if;
  if partner.status is distinct from 'active' then
    raise exception using errcode='PT403', message='ALLY_REPORT_SUSPENDED';
  end if;$replacement$;
BEGIN
  IF position(after_clause IN definition) > 0 THEN RETURN; END IF;
  IF length(definition)-length(replace(definition,before_clause,'')) <> length(before_clause) THEN
    RAISE EXCEPTION 'Unexpected ally report definition; stopped without changing access';
  END IF;
  EXECUTE replace(definition,before_clause,after_clause);
END;
$migration$;
