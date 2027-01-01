#!/usr/bin/env bash
set -euo pipefail
[[ "${PGHOST:-}" == "127.0.0.1" && "${PGDATABASE:-}" == "direct_assignment_fixture" ]]
psql_cmd=(psql -X -qAt -v ON_ERROR_STOP=1)
project=00000000-0000-4000-8000-000000000001
admin=00000000-0000-4000-8000-000000000004
driver1=00000000-0000-4000-8000-000000000002
driver2=00000000-0000-4000-8000-000000000006
race=$("${psql_cmd[@]}" -c "select md5('direct-job:7')::uuid")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
# Two independent PostgreSQL sessions contend for the same real job lock.
# Assert both orderings: the operation that acquires it first must win.
for first in admin driver; do
  if [[ "$first" == "driver" ]]; then
    race=$("${psql_cmd[@]}" -c "select public.direct_fixture_job(8)")
    "${psql_cmd[@]}" -c "update public.driver_vehicle_assignments set is_available=true where vehicle_id in ('veh-1','veh-2')"
  fi
  admin_sql="begin; set local role authenticated; select set_config('app.test_actor','$admin',true); select public.admin_assign_marketplace_job_attested_v1('$project','$race','$driver1','veh-1',1000,'phone','Consentimiento sintético concurrente',true,gen_random_uuid());"
  driver_sql="begin; set local role authenticated; select set_config('app.test_actor','$driver2',true); select public.accept_job_v2('$race','veh-2',gen_random_uuid());"
  if [[ "$first" == "admin" ]]; then win="$admin_sql"; lose="$driver_sql"; expected="$driver1"; else win="$driver_sql"; lose="$admin_sql"; expected="$driver2"; fi
  # The winner holds the row lock after assignment; verify the worker reaches
  # the marker before starting the second independent session.
  (
    printf '%s\n' "$win" "\\echo WINNER_LOCKED" "select pg_sleep(1.2);" "commit;" | "${psql_cmd[@]}" >"$tmp/win-$first.log" 2>&1
  ) &
  winner_pid=$!
  for n in $(seq 1 50); do grep -q WINNER_LOCKED "$tmp/win-$first.log" && break; sleep .05; done
  grep -q WINNER_LOCKED "$tmp/win-$first.log" || { cat "$tmp/win-$first.log"; exit 1; }
  set +e
  printf '%s\n' "$lose" "commit;" | "${psql_cmd[@]}" >"$tmp/lose-$first.log" 2>&1
  loser_status=$?
  set -e
  wait "$winner_pid"
  if [[ "$loser_status" -eq 0 ]] || ! grep -q 'JOB_NOT_AVAILABLE' "$tmp/lose-$first.log"; then
    cat "$tmp/lose-$first.log"; exit 1
  fi
  count=$("${psql_cmd[@]}" -c "select (select count(*) from public.job_assignments where job_id='$race' and driver_user_id='$expected')::text||':'||(select count(*) from public.commission_reservations where job_id='$race' and amount=150)::text||':'||(select count(*) from public.job_events where job_id='$race')::text")
  [[ "$count" == "1:1:1" ]]
done
echo 'PASS: independent PostgreSQL sessions, both admin-first and driver-first, one assignment/event/commission.'
