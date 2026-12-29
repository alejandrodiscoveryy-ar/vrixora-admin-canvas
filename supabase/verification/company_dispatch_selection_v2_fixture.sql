\set ON_ERROR_STOP on
-- Run after company_quote_revision_v2_fixture.sql in the same disposable PG17.
\ir ../../docs/security/tuktuk-company-dispatch-selection-v2-candidate.sql
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000241',false);
do $$begin
 begin perform app_private.tuktuk_company_select_accepted_revision_v2('00000000-0000-0000-0000-000000000100',current_setting('v2.rev2')::uuid,gen_random_uuid());raise exception 'foreign actor selected';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
do $$begin
 begin perform app_private.tuktuk_company_select_accepted_revision_v2('00000000-0000-0000-0000-000000000100',current_setting('v2.rev1')::uuid,gen_random_uuid());raise exception 'old/unaccepted revision selected';exception when invalid_parameter_value then null;end;
 begin
  insert into app_private.tuktuk_company_personal_selection_candidates(approval_id,company_id,project_id,driver_id,vehicle_id,service_day,request_key,actor,accepted_quote_id,accepted_digest,helper_gross_cup_cents,driver_net_cup_cents)
  select l.approval_id,q.company_id,q.project_id,l.driver_id,l.vehicle_id,l.service_day,gen_random_uuid(),auth.uid(),q.v1_quote_id,decode('00','hex'),l.helper_cup_cents,l.net_cup_cents from app_private.tuktuk_company_quote_revision_lines_v2 l join app_private.tuktuk_company_quote_revisions_v2 q on q.id=l.revision_id where l.revision_id=current_setting('v2.rev2')::uuid limit 1;
  raise exception 'legacy selection bypassed revision';
 exception when invalid_parameter_value then null;end;
 -- Disable the second driver in deterministic lock order; the first route must roll back too.
 update app_private.fixture_driver_finance set verified=false where driver_id='00000000-0000-0000-0000-000000000802';
 begin perform app_private.tuktuk_company_select_accepted_revision_v2('00000000-0000-0000-0000-000000000100',current_setting('v2.rev2')::uuid,gen_random_uuid());raise exception 'ineligible driver selected';exception when insufficient_privilege then null;end;
 if exists(select 1 from app_private.tuktuk_company_dispatch_selections_v2) or exists(select 1 from app_private.tuktuk_company_daily_helper_candidates) then raise exception 'partial selection leaked';end if;
 update app_private.fixture_driver_finance set verified=true where driver_id='00000000-0000-0000-0000-000000000802';
end $$;
select app_private.tuktuk_company_select_accepted_revision_v2('00000000-0000-0000-0000-000000000100',current_setting('v2.rev2')::uuid,'00000000-0000-0000-0000-000000000894');
do $$begin
 if app_private.tuktuk_company_select_accepted_revision_v2('00000000-0000-0000-0000-000000000100',current_setting('v2.rev2')::uuid,'00000000-0000-0000-0000-000000000894')<>current_setting('v2.rev2')::uuid then raise exception 'retry not idempotent';end if;
 if (select count(*) from app_private.tuktuk_company_dispatch_selections_v2)<>2 or (select count(*) from app_private.tuktuk_company_daily_helper_candidates)<>2
 or exists(select 1 from app_private.tuktuk_company_dispatch_selections_v2 s join app_private.tuktuk_company_quote_revision_lines_v2 l using(revision_id,route_id) where row(s.driver_id,s.vehicle_id,s.helper_cup_cents,s.net_cup_cents) is distinct from row(l.driver_id,l.vehicle_id,l.helper_cup_cents,l.net_cup_cents)) then raise exception 'v2 selection mismatch';end if;
 begin perform app_private.tuktuk_company_select_accepted_revision_v2('00000000-0000-0000-0000-000000000100',current_setting('v2.rev2')::uuid,gen_random_uuid());raise exception 're-selected accepted revision';exception when invalid_parameter_value then null;end;
 begin perform app_private.tuktuk_company_propose_revision_v2('00000000-0000-0000-0000-000000000100',current_setting('vquote.order')::uuid,current_setting('v2.inputs')::jsonb,gen_random_uuid());raise exception 'revised after selection';exception when invalid_parameter_value then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000801',false);
do $$declare t jsonb;begin
 begin perform app_private.tuktuk_company_selected_ticket_v2('00000000-0000-0000-0000-000000000100',current_setting('v2.appr1')::uuid,'fixture-tricycle');raise exception 'wrong driver saw ticket';exception when insufficient_privilege then null;end;
 t:=app_private.tuktuk_company_selected_ticket_v2('00000000-0000-0000-0000-000000000100',current_setting('v2.appr2')::uuid,'fixture-moto');
 if (t->>'net_cup_cents')::bigint<>(select net_cup_cents from app_private.tuktuk_company_dispatch_selections_v2 where approval_id=current_setting('v2.appr2')::uuid) or t::text like '%commission%' or t::text like '%gross%' or t::text like '%USD%' then raise exception 'ticket leaked or mismatched %',t;end if;
 if exists(select 1 from public.jobs) or exists(select 1 from public.job_assignments) or exists(select 1 from public.wallet_transactions) or exists(select 1 from app_private.tuktuk_company_native_offers) then raise exception 'unexpected native operation';end if;
 if has_function_privilege('authenticated','app_private.tuktuk_company_select_accepted_revision_v2(uuid,uuid,uuid)','execute') or has_function_privilege('authenticated','app_private.tuktuk_company_selected_ticket_v2(uuid,uuid,text)','execute') then raise exception 'v2 dispatch prematurely exposed';end if;
end $$;
\echo PASS: atomic personal selection on exact accepted v2, stale v1 and revision guard, rollback, private candidate ticket and no native/financial mutations.
