#!/usr/bin/env bash
set -euo pipefail
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
p=$(psql -At -v ON_ERROR_STOP=1 -c "select project_id from app_private.tuktuk_own_fleet_execution_policy_v1 where enabled")
s=$(psql -At -v ON_ERROR_STOP=1 -c "select id from app_private.tuktuk_own_fleet_preselections_v1")
[[ "$p" =~ ^[0-9a-f-]{36}$ && "$s" =~ ^[0-9a-f-]{36}$ ]]
a=00000000-0000-0000-0000-000000000204
b=00000000-0000-0000-0000-000000000206
other=00000000-0000-0000-0000-000000000205
wait_marker() {
 for i in $(seq 1 80); do grep -q "$2" "$1" && return; sleep .05; done
 cat "$1"; exit 1
}
wait_lock() {
 local app="$1"
 for i in $(seq 1 50); do
  if [[ "$(psql -At -c "select count(*) from pg_stat_activity where application_name='$app' and wait_event_type='Lock' and wait_event='advisory'")" == "1" ]]; then return; fi
  sleep .05
 done
 echo "no advisory lock wait: $app"; exit 1
}
# Own-fleet start wins. A native acceptance with the exact same driver and
# a different native vehicle needs to wait, then fail without partial custody.
PGAPPNAME=own-fleet-race-holder stdbuf -oL psql -v ON_ERROR_STOP=1 >"$d/one" 2>&1 <<SQL &
begin;
set local statement_timeout='12s';
set local role authenticated;
select set_config('request.jwt.claim.sub','$a',true);
select app_private.tuktuk_own_fleet_acquire_occupancy_v1('$s',1,'00000000-0000-0000-0000-000000000911',true);
\echo OWN_LOCKED
select pg_sleep(4);
commit;
SQL
w1=$!
wait_marker "$d/one" OWN_LOCKED
PGAPPNAME=own-fleet-race-native stdbuf -oL psql -v ON_ERROR_STOP=1 >"$d/two" 2>&1 <<SQL &
set statement_timeout='12s';
insert into public.job_assignments(project_id,driver_user_id,vehicle_id) values('$p','$a','native-other');
SQL
w2=$!
wait_lock own-fleet-race-native
wait "$w1"
if wait "$w2"; then cat "$d/two"; exit 1; fi
grep -q OWN_FLEET_DRIVER_OR_VEHICLE_IN_SERVICE "$d/two"
# Native wins on another independent own-fleet driver.
PGAPPNAME=own-fleet-race-native-holder stdbuf -oL psql -v ON_ERROR_STOP=1 >"$d/three" 2>&1 <<SQL &
begin;
set local statement_timeout='12s';
insert into public.job_assignments(id,project_id,driver_user_id,vehicle_id) values('00000000-0000-0000-0000-000000000912','$p','$b','native-other');
\echo NATIVE_LOCKED
select pg_sleep(4);
commit;
SQL
w3=$!
wait_marker "$d/three" NATIVE_LOCKED
PGAPPNAME=own-fleet-race-own stdbuf -oL psql -v ON_ERROR_STOP=1 >"$d/four" 2>&1 <<SQL &
begin;
set local statement_timeout='12s';
set local role authenticated;
select set_config('request.jwt.claim.sub','$b',true);
select app_private.tuktuk_own_fleet_acquire_occupancy_v1('$s',2,'00000000-0000-0000-0000-000000000913',true);
commit;
SQL
w4=$!
wait_lock own-fleet-race-own
wait "$w3"
if wait "$w4"; then cat "$d/four"; exit 1; fi
grep -q OWN_FLEET_DRIVER_OR_VEHICLE_IN_SERVICE "$d/four"
psql -v ON_ERROR_STOP=1 -c "update public.job_assignments set cancelled_at=clock_timestamp() where id='00000000-0000-0000-0000-000000000912'"
# Independent own-fleet vehicle wins while a native registration of the same
# physical plate is attempting to appear. The registration advisory lock
# serializes those even though native identifiers and drivers differ.
PGAPPNAME=own-fleet-race-independent stdbuf -oL psql -v ON_ERROR_STOP=1 >"$d/five" 2>&1 <<SQL &
begin;
set local statement_timeout='12s';
set local role authenticated;
select set_config('request.jwt.claim.sub','$b',true);
select app_private.tuktuk_own_fleet_acquire_occupancy_v1('$s',2,'00000000-0000-0000-0000-000000000914',true);
\echo INDEPENDENT_LOCKED
select pg_sleep(4);
commit;
SQL
w5=$!
wait_marker "$d/five" INDEPENDENT_LOCKED
PGAPPNAME=own-fleet-race-alias stdbuf -oL psql -v ON_ERROR_STOP=1 >"$d/six" 2>&1 <<SQL &
set statement_timeout='12s';
insert into public.vehicles(project_id,id,owner_user_id,registration) values('$p','native-race-alias','$other','C-67890');
SQL
w6=$!
wait_lock own-fleet-race-alias
wait "$w5"
if wait "$w6"; then cat "$d/six"; exit 1; fi
grep -q OWN_FLEET_PHYSICAL_IN_SERVICE "$d/six"
psql -v ON_ERROR_STOP=1 <<'SQL'
do $$begin
 if (select count(*) from app_private.tuktuk_own_fleet_active_occupancies_v1 where released_at is null)<>2 or exists(select 1 from public.job_assignments where cancelled_at is null and completed_at is null) or exists(select 1 from public.vehicles where id='native-race-alias') then raise exception 'race left wrong custody';end if;
end $$;
SQL
echo 'PASS cross-mode concurrent own/native/physical registration custody (three observed advisory waits).'
