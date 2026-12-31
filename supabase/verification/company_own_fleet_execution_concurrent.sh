#!/usr/bin/env bash
set -euo pipefail
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
e=$(psql -At -v ON_ERROR_STOP=1 -c "select id from app_private.tuktuk_own_fleet_execution_days_v1")
[[ "$e" =~ ^[0-9a-f-]{36}$ ]]
driver=00000000-0000-0000-0000-000000000206
key=00000000-0000-0000-0000-000000000916
PGAPPNAME=day-close-holder stdbuf -oL psql -v ON_ERROR_STOP=1 >"$d/one" 2>&1 <<SQL &
begin;
set local statement_timeout='12s';
set local role authenticated;
select set_config('request.jwt.claim.sub','$driver',true);
select public.tuktuk_fleet_close_day_v1('$e','$key','Fin de jornada',true);
\echo CLOSE_LOCKED
select pg_sleep(4);
commit;
SQL
p1=$!
for i in $(seq 1 80); do grep -q CLOSE_LOCKED "$d/one" && break; sleep .05; done
grep -q CLOSE_LOCKED "$d/one" || { cat "$d/one"; exit 1; }
PGAPPNAME=day-close-retry stdbuf -oL psql -v ON_ERROR_STOP=1 >"$d/two" 2>&1 <<SQL &
begin;
set local statement_timeout='12s';
set local role authenticated;
select set_config('request.jwt.claim.sub','$driver',true);
select public.tuktuk_fleet_close_day_v1('$e','$key','Fin de jornada',true);
commit;
SQL
p2=$!
seen=0
for i in $(seq 1 50); do
 if [[ "$(psql -At -c "select count(*) from pg_stat_activity where application_name='day-close-retry' and wait_event_type='Lock'")" == "1" ]]; then seen=1;break;fi
 sleep .05
done
[[ "$seen" == 1 ]] || { cat "$d/two"; exit 1; }
wait "$p1"
wait "$p2"
# New DB connection is equivalent to a fresh authenticated client request.
# No state is held in the browser or the preceding SQL sessions.
psql -v ON_ERROR_STOP=1 <<'SQL'
select set_config('fixture.reconnected_day',(select id::text from app_private.tuktuk_own_fleet_execution_days_v1),false);
select set_config('fixture.reconnected_project',(select project_id::text from app_private.tuktuk_own_fleet_execution_days_v1),false);
select set_config('fixture.reconnected_org',(select org_id::text from app_private.tuktuk_own_fleet_execution_days_v1),false);
select set_config('fixture.reconnected_preselection',(select preselection_id::text from app_private.tuktuk_own_fleet_execution_days_v1),false);
select set_config('fixture.reconnected_closure',(select id::text from app_private.tuktuk_own_fleet_day_closures_v1),false);
do $$begin
 if (select count(*) from app_private.tuktuk_own_fleet_day_closures_v1)<>1 or (select count(*) from app_private.tuktuk_own_fleet_stop_outcomes_v1)<>16 or (select count(*) from app_private.tuktuk_own_fleet_verified_receipts_v1)<>12 then raise exception 'duplicate close or proof overwritten';end if;
 if exists(select 1 from app_private.tuktuk_own_fleet_active_occupancies_v1 where released_at is null) or not exists(select 1 from app_private.tuktuk_own_fleet_active_occupancies_v1 o join app_private.tuktuk_own_fleet_execution_days_v1 d on d.occupancy_id=o.id join app_private.tuktuk_own_fleet_day_closures_v1 c on c.execution_id=d.id where o.released_at=c.closed_at) then raise exception 'exact custody release';end if;
 if exists(select 1 from public.job_assignments) or exists(select 1 from app_private.tuktuk_company_route_occupancies_v3) or exists(select 1 from public.tuktuk_company_memberships) or exists(select 1 from app_private.tuktuk_company_intakes_v3) then raise exception 'unexpected job or legacy side effect';end if;
end $$;
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000206',false);
do $$declare e uuid:=current_setting('fixture.reconnected_day')::uuid;x jsonb:=public.tuktuk_fleet_driver_day_read_v1(e);begin
 if x->>'state' is distinct from 'closed_incomplete' or x->>'delivered' is distinct from '11' or x->>'not_performed' is distinct from '4' or x->>'incidents' is distinct from '0' or x->>'pending' is distinct from '0' or x->>'close_reason' is distinct from 'Fin de jornada' or x->>'closed_by' is distinct from '00000000-0000-0000-0000-000000000206' or x->>'closed_at' is null then raise exception 'durable 11/4 closure';end if;
 if x->'stops'->11->>'reason' is distinct from 'not_performed' or x->'stops'->12->>'reason' is distinct from 'day_closed' or jsonb_array_length(x->'segments')<>4 or x->'actual_distance_m' is distinct from 'null'::jsonb or x->'actual_duration_s' is distinct from 'null'::jsonb then raise exception 'pending not preserved or actual invented';end if;
 if x::text ~ 'receiver_name|signature_object|photo_object|phone|wallet' then raise exception 'private projection leak';end if;
 if public.tuktuk_fleet_close_day_v1(e,'00000000-0000-0000-0000-000000000916','Fin de jornada',true)::text is distinct from current_setting('fixture.reconnected_closure') then raise exception 'closure retry';end if;
 if public.tuktuk_fleet_start_day_v1(current_setting('fixture.reconnected_preselection')::uuid,1,'00000000-0000-0000-0000-000000000915',true)<>e then raise exception 'start retry after close';end if;
 begin perform public.tuktuk_fleet_close_day_v1(e,gen_random_uuid(),'Fin de jornada',true);raise exception 'duplicate close other key';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_fleet_record_outcome_v1(e,13,gen_random_uuid(),'incident','client_absent',null,null,null,true);raise exception 'post-closure outcome accepted';exception when invalid_parameter_value then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000202',false);
do $$declare x jsonb:=public.tuktuk_fleet_planner_day_read_v1(current_setting('fixture.reconnected_project')::uuid,current_setting('fixture.reconnected_org')::uuid,current_setting('fixture.reconnected_day')::uuid);begin
 if x->>'delivered' is distinct from '11' or x->>'not_performed' is distinct from '4' then raise exception 'company-scoped closure missing';end if;
 begin perform public.tuktuk_fleet_driver_day_read_v1(current_setting('fixture.reconnected_day')::uuid);raise exception 'manager impersonated driver';exception when insufficient_privilege then null;end;
end $$;
-- 203 is dispatcher of A, not B. It should see the same scoped day.
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000203',false);
do $$begin
 if public.tuktuk_fleet_planner_day_read_v1(current_setting('fixture.reconnected_project')::uuid,current_setting('fixture.reconnected_org')::uuid,current_setting('fixture.reconnected_day')::uuid)->>'delivered' is distinct from '11' then raise exception 'own dispatcher scope';end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000205',false);
do $$begin
 begin perform public.tuktuk_fleet_planner_day_read_v1(current_setting('fixture.reconnected_project')::uuid,current_setting('fixture.reconnected_org')::uuid,current_setting('fixture.reconnected_day')::uuid);raise exception 'foreign company closure';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_fleet_planner_day_read_v1(current_setting('fixture.reconnected_project')::uuid,'00000000-0000-0000-0000-000000000302',current_setting('fixture.reconnected_day')::uuid);raise exception 'foreign day under own tenant context';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000204',false);
do $$begin
 begin perform public.tuktuk_fleet_driver_day_read_v1(current_setting('fixture.reconnected_day')::uuid);raise exception 'foreign driver closure';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','',false);
do $$begin
 begin perform public.tuktuk_fleet_driver_day_read_v1(current_setting('fixture.reconnected_day')::uuid);raise exception 'null actor read';exception when insufficient_privilege then null;end;
end $$;
reset role;
echo 'PASS exactly-once concurrent day closure + fresh authenticated reconnect: 11/4, four consecutive blocks, reason, actor/time, no real measured GPS or dispatch.'
SQL
