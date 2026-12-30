#!/usr/bin/env bash
# Only called against the isolated workflow PostgreSQL service.
set -euo pipefail
export PGHOST=127.0.0.1 PGUSER=postgres PGDATABASE=company_roster
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
p=(psql -XAt -v ON_ERROR_STOP=1)
actor=00000000-0000-0000-0000-000000000801
project=00000000-0000-0000-0000-000000000100
offer="$("${p[@]}" -c "select id from app_private.tuktuk_company_private_offers_v2 where driver_id='$actor'")"
[[ "$offer" =~ ^[a-f0-9-]{36}$ ]]
# Native and company both use the same advisory lock, so a second session
# waits for committed conflicting occupancy, not merely an MVCC snapshot.
cat > "$tmp/company.sql" <<SQL
begin;
select set_config('request.jwt.claim.sub','$actor',true);
select app_private.tuktuk_company_acquire_active_occupancy_v3('$offer');
\\echo COMPANY_LOCK_HELD
select pg_sleep(2);
commit;
SQL
stdbuf -oL "${p[@]}" -f "$tmp/company.sql" >"$tmp/company.log" 2>&1 & first=$!
for i in $(seq 1 50); do grep -q COMPANY_LOCK_HELD "$tmp/company.log" && break; kill -0 "$first" 2>/dev/null || { cat "$tmp/company.log"; exit 1; }; sleep .1; done
grep -q COMPANY_LOCK_HELD "$tmp/company.log"
native="insert into public.job_assignments(id,project_id,job_id,driver_user_id,vehicle_id,accepted_at,billing_mode,commission_amount_snapshot) values('00000000-0000-0000-0000-000000000777','$project','00000000-0000-0000-0000-000000000778','$actor','other-synthetic-vehicle',now(),'wallet_commission',100)"
if "${p[@]}" -c "$native" > "$tmp/native.log" 2>&1; then cat "$tmp/native.log"; exit 1; fi
wait "$first"
grep -q COMPANY_DRIVER_OR_VEHICLE_IN_SERVICE "$tmp/native.log"
# Fixture reset only. This is not an operational release API.
"${p[@]}" -c "delete from app_private.tuktuk_company_route_occupancies_v3 where offer_id='$offer'"
cat > "$tmp/native.sql" <<SQL
begin;
$native;
\\echo NATIVE_LOCK_HELD
select pg_sleep(2);
commit;
SQL
stdbuf -oL "${p[@]}" -f "$tmp/native.sql" > "$tmp/native-first.log" 2>&1 & second=$!
for i in $(seq 1 50); do grep -q NATIVE_LOCK_HELD "$tmp/native-first.log" && break; kill -0 "$second" 2>/dev/null || { cat "$tmp/native-first.log"; exit 1; }; sleep .1; done
grep -q NATIVE_LOCK_HELD "$tmp/native-first.log"
if "${p[@]}" -c "select set_config('request.jwt.claim.sub','$actor',false); select app_private.tuktuk_company_acquire_active_occupancy_v3('$offer')" > "$tmp/company-second.log" 2>&1; then cat "$tmp/company-second.log"; exit 1; fi
wait "$second"
grep -Eq 'COMPANY_DRIVER_OR_VEHICLE_IN_SERVICE|PRIVATE_OFFER_DRIVER_UNAVAILABLE' "$tmp/company-second.log"
"${p[@]}" -c "delete from public.job_assignments where id='00000000-0000-0000-0000-000000000777'"
"${p[@]}" -c "select case when exists(select 1 from app_private.tuktuk_company_route_occupancies_v3) or exists(select 1 from public.job_assignments) or exists(select 1 from public.commission_reservations) then 0 else 1 end" | grep '^1$'
echo "PASS two actual competing PostgreSQL sessions: company-first and native-first, no dual occupancy or commission."
