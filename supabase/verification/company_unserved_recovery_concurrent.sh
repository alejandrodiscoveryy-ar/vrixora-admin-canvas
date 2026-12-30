#!/usr/bin/env bash
# Test against the throwaway GitHub Actions PostgreSQL instance only.
set -euo pipefail
p=(psql -h 127.0.0.1 -U postgres -d company_roster -v ON_ERROR_STOP=1)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
wait_state() {
  local app=$1 typ=$2 ev=$3
  for _ in $(seq 1 40); do
    if [[ $("${p[@]}" -Atc "select count(*) from pg_stat_activity where application_name='$app' and wait_event_type='$typ' and (wait_event='$ev' or '$ev'='*')") == 1 ]]; then return 0; fi
    sleep .1
  done
  echo "Expected concurrent state not observed: $app $typ $ev" >&2
  return 1
}
# Winner completes the actual business transition, holding its transaction lock.
PGAPPNAME=recovery_cancel_winner "${p[@]}" >"$tmp/cancel-winner" 2>&1 <<'SQL' &
begin;
set local statement_timeout='12s';
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',true);
select app_private.tuktuk_company_cancel_unserved_order_v7('00000000-0000-0000-0000-000000000100',order_id,'Concurrent cancellation wins',gen_random_uuid()) from app_private.fixture_recovery_race where label='cancel_first';
select pg_sleep(5);
commit;
SQL
winner=$!
wait_state recovery_cancel_winner Timeout PgSleep
PGAPPNAME=recovery_accept_loser "${p[@]}" >"$tmp/accept-loser" 2>&1 <<'SQL' &
begin;
set local statement_timeout='12s';
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000803',true);
do $$begin
 begin
  perform app_private.tuktuk_company_private_offer_response_v2(offer_id,true,gen_random_uuid()) from app_private.fixture_recovery_race where label='cancel_first';
  raise exception 'Concurrent cancellation failed to block acceptance';
 exception when invalid_parameter_value then
  if sqlerrm not like '%PRIVATE_OFFER_ALREADY_DECIDED%' then raise;end if;
 end;
end $$;
commit;
SQL
loser=$!
wait_state recovery_accept_loser Lock '*'
wait "$winner" || { cat "$tmp/cancel-winner"; exit 1; }
wait "$loser" || { cat "$tmp/accept-loser"; exit 1; }
PGAPPNAME=recovery_accept_winner "${p[@]}" >"$tmp/accept-winner" 2>&1 <<'SQL' &
begin;
set local statement_timeout='12s';
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000803',true);
do $$begin
 if (select app_private.tuktuk_company_private_offer_response_v2(offer_id,true,gen_random_uuid()) from app_private.fixture_recovery_race where label='accept_first') <> 'accepted_pending_native' then raise exception 'Expected acceptance';end if;
end $$;
select pg_sleep(5);
commit;
SQL
winner=$!
wait_state recovery_accept_winner Timeout PgSleep
PGAPPNAME=recovery_cancel_loser "${p[@]}" >"$tmp/cancel-loser" 2>&1 <<'SQL' &
begin;
set local statement_timeout='12s';
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',true);
do $$begin
 begin
  perform app_private.tuktuk_company_cancel_unserved_order_v7('00000000-0000-0000-0000-000000000100',order_id,'Concurrent acceptance wins',gen_random_uuid()) from app_private.fixture_recovery_race where label='accept_first';
  raise exception 'Accepted offer improperly cancelled';
 exception when invalid_parameter_value then
  if sqlerrm not like '%RECOVERY_CUSTODY_REQUIRES_INCIDENT%' then raise;end if;
 end;
end $$;
commit;
SQL
loser=$!
wait_state recovery_cancel_loser Lock '*'
wait "$winner" || { cat "$tmp/accept-winner"; exit 1; }
wait "$loser" || { cat "$tmp/cancel-loser"; exit 1; }
"${p[@]}" <<'SQL'
do $$begin
 if not exists(select 1 from app_private.fixture_recovery_race r join app_private.tuktuk_company_order_cancellations_v7 c on c.order_id=r.order_id where r.label='cancel_first') or exists(select 1 from app_private.fixture_recovery_race r join app_private.tuktuk_company_order_cancellations_v7 c on c.order_id=r.order_id where r.label='accept_first') then raise exception 'Concurrent cancellation ledger mismatch';end if;
 if (select count(*) from app_private.fixture_recovery_race r join app_private.tuktuk_company_private_offer_events_v2 e on e.offer_id=r.offer_id)<>2 then raise exception 'More than one terminal offer event';end if;
 if not exists(select 1 from app_private.fixture_recovery_race r join app_private.tuktuk_company_private_offer_events_v2 e on e.offer_id=r.offer_id where r.label='cancel_first' and e.event='cancelled') or not exists(select 1 from app_private.fixture_recovery_race r join app_private.tuktuk_company_private_offer_events_v2 e on e.offer_id=r.offer_id where r.label='accept_first' and e.event='accepted_pending_native') then raise exception 'Concurrent winner state mismatch';end if;
 if exists(select 1 from app_private.fixture_recovery_race r join app_private.tuktuk_company_execution_links e on e.order_id=r.order_id) then raise exception 'Race activated execution';end if;
end $$;
SQL
echo 'PASS: both cancellation/acceptance lock interleavings, immutable terminal state, no execution.'
