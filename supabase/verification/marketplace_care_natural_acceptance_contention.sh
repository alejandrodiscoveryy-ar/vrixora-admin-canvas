#!/usr/bin/env bash
set -euo pipefail
# The CI postgres service is disposable. Never use a URL/config from the app.
container="${CARE_PG_CONTAINER:?disposable CI postgres container required}"
tmp=$(mktemp -d)
holder_pid=''
contender_pid=''
cleanup(){
  rc=$?
  trap - EXIT
  if [[ -n "$holder_pid" ]]; then kill "$holder_pid" 2>/dev/null || true; fi
  if [[ -n "$contender_pid" ]]; then kill "$contender_pid" 2>/dev/null || true; fi
  docker exec "$container" psql -U postgres -d postgres -v ON_ERROR_STOP=1 -qc 'DROP DATABASE IF EXISTS care_contention WITH (FORCE)' || rc=1
  if ((rc != 0)); then cat "$tmp"/*.log 2>/dev/null || true; fi
  rm -rf "$tmp"
  exit "$rc"
}
trap cleanup EXIT
psql_session(){
  docker exec -i -e "PGAPPNAME=$1" -e "PGOPTIONS=-c statement_timeout=20000 -c lock_timeout=15000 -c idle_in_transaction_session_timeout=30000" "$container" psql -X -U postgres -d care_contention -v ON_ERROR_STOP=1 -Atq
}
query(){ printf '%s\n' "$1" | psql_session fixture_observer; }
docker exec "$container" psql -U postgres -d postgres -v ON_ERROR_STOP=1 -qc 'CREATE DATABASE care_contention TEMPLATE care_fixture'
psql_session fixture_seed < supabase/verification/marketplace_care_natural_acceptance_contention_setup.sql
p='10000000-0000-4000-8000-000000000001'
actor='10000000-0000-4000-8000-000000000002'
c1='10000000-0000-4000-8000-000000000011'
c3='10000000-0000-4000-8000-000000000013'
auth="set \"request.jwt.claim.sub\"='$actor';"
bare(){ printf "%s select public.admin_confirm_marketplace_care_quote_attested('%s',(select id from fixture_natural.ids where name='%s'),'whatsapp','ACEPTO',true)->>'status';\n" "$auth" "$p" "$1"; }
wait_for(){
  local expected="$1" sql="$2" observed=''
  for ((i=0;i<60;i++)); do
    observed=$(query "$sql")
    [[ "$observed" == "$expected" ]] && return 0
    sleep 0.15
  done
  echo "Expected $expected, observed $observed: $sql" >&2; return 1
}
start_holder(){
  mkfifo "$tmp/$1.fifo"
  # Open FIFO read/write so docker can start without deadlocking shell.
  exec 8<>"$tmp/$1.fifo"
  psql_session fixture_holder < "$tmp/$1.fifo" > "$tmp/$1-holder.log" 2>&1 &
  holder_pid=$!
  printf '%s\n' "$auth begin;" "$2" >&8
  wait_for t "select exists(select 1 from pg_stat_activity a join pg_locks l on l.pid=a.pid where a.datname='care_contention' and a.application_name='fixture_holder' and a.state='idle in transaction' and l.locktype='advisory' and l.granted)"
}
start_contender(){
  bare "$2" | psql_session fixture_contender > "$tmp/$1-contender.log" 2>&1 &
  contender_pid=$!
}
verify_wait(){
  wait_for t "select exists(select 1 from pg_stat_activity b join pg_stat_activity a on a.pid=any(pg_blocking_pids(b.pid)) where b.datname='care_contention' and b.application_name='fixture_contender' and a.application_name='fixture_holder' and b.wait_event_type='Lock' and b.wait_event in ($1))"
}
release_holder(){
  printf 'commit;\n\\q\n' >&8
  exec 8>&-
  wait "$holder_pid"
  holder_pid=''
}
expect_denial(){
  if wait "$contender_pid"; then echo "Contender unexpectedly accepted" >&2; return 1; fi
  contender_pid=''
  grep -F "$2" "$tmp/$1-contender.log"
}
start_holder insert "insert into fixture_natural.ids values('sibling',fixture_natural.natural_quote('$p','$c1','$actor',4));"
start_contender insert same
verify_wait "'advisory'"
# This operation must complete BEFORE the same-customer holder releases.
[[ "$(bare other | psql_session fixture_independent)" == accepted ]]
verify_wait "'advisory'"
release_holder
expect_denial insert CARE_BARE_ACCEPTANCE_AMBIGUOUS
[[ "$(query "select string_agg(i.name||':'||q.status||':'||coalesce(q.confirmation_evidence,''),',' order by i.name) from fixture_natural.ids i join public.marketplace_admin_whatsapp_quotes q on q.id=i.id where i.name in ('same','sibling','other')")" == 'other:accepted:ACEPTO,same:sent:,sibling:quoted:' ]]
echo 'PASS: uncommitted same-customer insert blocked bare; independent customer accepted; committed sibling reread and denied.'

# Acquire the real correction row lock and customer advisory lock; a bare
# acceptance of the old quote MUST wait and then reject the superseded row.
start_holder correction "insert into fixture_natural.ids select 'replacement',(public.admin_prepare_marketplace_care_corrected_quote('$p','$c3',gen_random_uuid(),fixture_natural.natural_proof('$p','$actor',4),1975,'Origen fixture','Destino fixture',null,(select id from fixture_natural.ids where name='correction'),'platform',null,null,'Correccion fixture')->>'id')::uuid;"
start_contender correction correction
verify_wait "'transactionid','tuple'"
release_holder
expect_denial correction WHATSAPP_QUOTE_INVALID_TRANSITION
[[ "$(query "select string_agg(i.name||':'||q.status||':'||coalesce(q.confirmation_evidence,''),',' order by i.name) from fixture_natural.ids i join public.marketplace_admin_whatsapp_quotes q on q.id=i.id where i.name in ('correction','replacement')")" == 'correction:superseded:,replacement:quoted:' ]]
[[ "$(query "$auth select (public.admin_mark_marketplace_whatsapp_quote_sent('$p',(select id from fixture_natural.ids where name='replacement'))->>'status')")" == sent ]]
[[ "$(bare replacement | psql_session fixture_independent)" == accepted ]]
[[ "$(query "select q.confirmation_channel||':'||q.confirmation_evidence||':'||(q.acceptance_facts->>'passenger_count')||':'||(q.accepted_by::text) from fixture_natural.ids i join public.marketplace_admin_whatsapp_quotes q on q.id=i.id where i.name='replacement'")" == "whatsapp:ACEPTO:4:$actor" ]]
[[ "$(query 'select count(*) from public.jobs')" == 0 ]]
echo 'PASS: real correction completes without deadlock; stale acceptance rejected; corrected quote evidence and facts intact; zero jobs.'
