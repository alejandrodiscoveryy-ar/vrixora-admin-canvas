#!/usr/bin/env bash
# Run only after the synthetic disposable fixture. No real connections or data.
set -euo pipefail
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
sql() { psql -X -v ON_ERROR_STOP=1 "$@"; }
wait_lock() {
  local app="$1"
  for _ in $(seq 1 50); do
    if [[ "$(sql -Atc "select count(*) from pg_stat_activity where application_name='$app' and wait_event='PgSleep'")" == 1 ]]; then return 0; fi
    sleep .1
  done
  echo 'fixture lock not held' >&2; return 1
}
# Reset the fixture driver's consent before each direction.
sql -q <<'SQL'
select set_config('fixture.actor',public.fixture_id(301)::text,false);
select app_private.driver_tuktuk_company_manual_tracking_share_v1(public.fixture_id(8001),'native fixture',false);
SQL
PGAPPNAME=fixture_manual_first sql -q >"$tmp/manual-first" 2>&1 <<'SQL' &
begin;
select set_config('fixture.actor',public.fixture_id(301)::text,false);
select app_private.driver_tuktuk_company_manual_tracking_share_v1(public.fixture_id(8001),'native fixture',true);
select pg_sleep(2);
commit;
SQL
a=$!
wait_lock fixture_manual_first
if sql -q >"$tmp/own-rejected" 2>&1 <<'SQL'
insert into app_private.tuktuk_own_fleet_active_occupancies_v1 values(public.fixture_id(8200),public.fixture_id(100),public.fixture_id(400),public.fixture_id(8201),public.fixture_id(8202),1,public.fixture_id(1002),public.fixture_id(301),null);
SQL
then echo 'own occupancy accepted while concurrent manual consent' >&2; exit 1; fi
wait "$a"
grep -q 'OWN_FLEET_MANUAL_TRACKING_CONFLICT' "$tmp/own-rejected"
sql -q <<'SQL'
select set_config('fixture.actor',public.fixture_id(301)::text,false);
select app_private.driver_tuktuk_company_manual_tracking_share_v1(public.fixture_id(8001),'native fixture',false);
SQL
PGAPPNAME=fixture_own_first sql -q >"$tmp/own-first" 2>&1 <<'SQL' &
begin;
insert into app_private.tuktuk_own_fleet_active_occupancies_v1 values(public.fixture_id(8300),public.fixture_id(100),public.fixture_id(400),public.fixture_id(8301),public.fixture_id(8302),1,public.fixture_id(1002),public.fixture_id(301),null);
select pg_sleep(2);
commit;
SQL
b=$!
wait_lock fixture_own_first
if sql -q >"$tmp/manual-rejected" 2>&1 <<'SQL'
select set_config('fixture.actor',public.fixture_id(301)::text,false);
select app_private.driver_tuktuk_company_manual_tracking_share_v1(public.fixture_id(8001),'native fixture',true);
SQL
then echo 'manual consent accepted while concurrent own occupancy' >&2; exit 1; fi
wait "$b"
grep -q 'TRACKING_FORBIDDEN' "$tmp/manual-rejected"
echo 'PASS reciprocal manual/own concurrent advisory exclusion'
