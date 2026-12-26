#!/usr/bin/env bash
# Disposable Postgres service only. Seed comes from marketplace_dispatch_references_fixture.sql.
set -euo pipefail
: "${DISPATCH_PG_CONTAINER:?disposable PostgreSQL container ID required}"
: "${DISPATCH_PG_DATABASE:=dispatch_fixture}"
[[ "$DISPATCH_PG_DATABASE" == dispatch_fixture ]] || { echo "Refusing non-fixture database"; exit 1; }
psql_fixture() {
 docker exec "$DISPATCH_PG_CONTAINER" psql -X -U postgres -d "$DISPATCH_PG_DATABASE" -qAt -v ON_ERROR_STOP=1 "$@"
}
project=10000000-0000-0000-0000-000000000001
actor=20000000-0000-0000-0000-000000000001
source_id=30000000-0000-0000-0000-000000000009
[[ "$(psql_fixture -c "select count(*) from app_private.marketplace_dispatch_references where entity_id='$source_id'")" == 0 ]]
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
call() {
 psql_fixture -c "begin; set local role authenticated; set local \"request.jwt.claim.sub\"='$actor';
 select public.admin_get_marketplace_dispatch_reference('$project','quote','$source_id');
 select pg_sleep(1); commit"
}
call > "$tmp/one" 2>&1 &
one=$!
call > "$tmp/two" 2>&1 &
two=$!
set +e
wait "$one"; one_rc=$?
wait "$two"; two_rc=$?
set -e
cat "$tmp/one" "$tmp/two"
[[ "$one_rc" == 0 && "$two_rc" == 0 ]]
ref1=$(grep -Ex 'TUK-[2-9A-HJ-NP-Z]{5}' "$tmp/one")
ref2=$(grep -Ex 'TUK-[2-9A-HJ-NP-Z]{5}' "$tmp/two")
[[ "$ref1" == "$ref2" ]]
[[ "$(psql_fixture -c "select count(*) from app_private.marketplace_dispatch_references where entity_id='$source_id' and reference='$ref1'")" == 1 ]]
echo "Concurrent authenticated allocation returned one reference to both transactions: $ref1"
