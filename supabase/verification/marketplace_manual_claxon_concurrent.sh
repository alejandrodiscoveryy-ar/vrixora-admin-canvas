#!/usr/bin/env bash
# Only disposable PG17 CI.
set -euo pipefail
[[ "${PGHOST:-}" == "127.0.0.1" && "${PGDATABASE:-}" == "claxon_fixture" ]]
d="$(mktemp -d)"
trap 'rm -rf "$d"' EXIT
for n in 1 2; do
 psql -v ON_ERROR_STOP=1 -At <<'SQL' >"$d/$n" &
set role authenticated;
select set_config('app.test_actor','00000000-0000-4000-8000-000000000002',false);
select (public.advance_my_marketplace_job(md5('claxon-fixture-job:11')::uuid,'mark_pickup','00000000-0000-0000-0000-000000000508')).status;
SQL
 pids[$n]=$!
done
wait "${pids[1]}"
wait "${pids[2]}"
grep -qx in_progress "$d/1"
grep -qx in_progress "$d/2"
psql -v ON_ERROR_STOP=1 -Atc "select public.claxon_fixture_assert(md5('claxon-fixture-job:11')::uuid,'in_progress',1,1,1)"
echo "PASS concurrent same-job claxon retry, exactly one arrival alert and one start"
# Two exact trigger/RPC transactions with the lock owner deliberately established
# first in each direction. No invented GPS state: the actual GPS trigger observes
# two valid captured_at readings, using synthetic coordinates/driver only.
prepare_race(){
 local n="$1"
 psql -v ON_ERROR_STOP=1 -At <<SQL
select public.claxon_fixture_job($n,'en_route');
delete from public.marketplace_driver_locations;
insert into public.marketplace_driver_locations values('dfb41cea-a812-46f2-b511-7a60bd3d78af','00000000-0000-4000-8000-000000000002','veh-1',now()-interval '30 seconds',23.1,-82.4,10);
update public.marketplace_driver_locations set captured_at=now()-interval '14 seconds';
select public.claxon_fixture_assert(md5('claxon-fixture-job:'||$n::text)::uuid,'en_route',0,0,0);
SQL
}
manual_transaction(){
 local n="$1" hold="$2"
 stdbuf -oL psql -v ON_ERROR_STOP=1 -At <<SQL
begin;
set role authenticated;
select set_config('app.test_actor','00000000-0000-4000-8000-000000000002',true);
select (public.advance_my_marketplace_job(md5('claxon-fixture-job:'||$n::text)::uuid,'mark_pickup',md5('claxon-race-key:'||$n::text)::uuid)).status;
\echo LOCK_HELD
select pg_sleep($hold);
commit;
SQL
}
gps_transaction(){
 local hold="$1"
 stdbuf -oL psql -v ON_ERROR_STOP=1 -At <<SQL
begin;
update public.marketplace_driver_locations set captured_at=clock_timestamp()-interval '1 second';
\echo LOCK_HELD
select pg_sleep($hold);
commit;
SQL
}
wait_marker(){
 local file="$1"
 for i in $(seq 1 100); do grep -qx LOCK_HELD "$file" && return 0; sleep .05; done
 echo "Lock-owner session did not reach hold point" >&2
 cat "$file" >&2
 return 1
}
assert_race(){
 local n="$1" source="$2"
 psql -v ON_ERROR_STOP=1 -At <<SQL
select public.claxon_fixture_assert(md5('claxon-fixture-job:'||$n::text)::uuid,'in_progress',1,1,1);
do \$\$begin
 if (select actor_kind from public.job_events where job_id=md5('claxon-fixture-job:'||$n::text)::uuid and action='mark_pickup')<>'$source' then raise exception 'Unexpected race winner';end if;
end\$\$;
SQL
 # Retry exactly the same explicit manual intent: no new events or notices.
 manual_transaction "$n" 0 >/dev/null
 psql -v ON_ERROR_STOP=1 -Atc "select public.claxon_fixture_assert(md5('claxon-fixture-job:$n')::uuid,'in_progress',1,1,1)"
}
prepare_race 12
manual_transaction 12 1 >"$d/manual-first" & first=$!
wait_marker "$d/manual-first"
gps_transaction 0 >"$d/gps-second" & second=$!
wait "$first"; wait "$second"
assert_race 12 driver
prepare_race 13
gps_transaction 1 >"$d/gps-first" & first=$!
wait_marker "$d/gps-first"
manual_transaction 13 0 >"$d/manual-second" & second=$!
wait "$first"; wait "$second"
assert_race 13 system
echo "PASS exact manual/GPS both lock orders and repeat, no duplicate event or admin pickup notice"
