\set ON_ERROR_STOP on
reset role;
\ir ../../docs/security/tuktuk-company-personal-selection-candidate.sql
-- Previous roster fixture left only a synthetic conflict; remove it in disposable DB.
delete from app_private.marketplace_open_scheduled_offers;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
do $$declare d jsonb; c uuid:=current_setting('vquote.ca')::uuid; a uuid:=current_setting('roster.approval')::uuid; other uuid:=gen_random_uuid();begin
 d:=app_private.tuktuk_company_personal_selection_preview('00000000-0000-0000-0000-000000000100',a,'00000000-0000-0000-0000-000000000801','fixture-moto');
 if d->>'requires_requote'<>'false' or d->>'candidate_only'<>'true' or (d->>'service_day')::date<>(select (depart_at at time zone 'America/Havana')::date from public.tuktuk_company_route_plans where id=current_setting('vquote.plan')::uuid) then raise exception 'first daily support wrong';end if;
 if app_private.tuktuk_company_daily_helper_expected(c,other,300000,c,a,300000)<>0 or app_private.tuktuk_company_daily_helper_expected(c,a,300000,c,a,300000)<>300000 then raise exception 'same-day helper repeated';end if;
 begin perform app_private.tuktuk_company_daily_helper_expected(other,other,300000,c,a,300000);raise exception 'cross-company payer selected';exception when invalid_parameter_value then null;end;
 begin perform app_private.tuktuk_company_personal_selection_preview('00000000-0000-0000-0000-000000000100',a,'00000000-0000-0000-0000-000000000802','fixture-unverified');raise exception 'unverified selected';exception when insufficient_privilege then null;end;
 if has_function_privilege('authenticated','app_private.tuktuk_company_record_personal_selection(uuid,uuid,uuid,text,uuid)','execute') or has_function_privilege('service_role','app_private.tuktuk_company_personal_selection_preview(uuid,uuid,uuid,text)','execute') then raise exception 'native selection exposed';end if;
end $$;
-- Same company, same driver/day, other route already used allowance: accepted legacy
-- quote counted per route. Do not mutate it or accept duplicate support.
do $$declare a uuid:=current_setting('roster.approval')::uuid; other_approval uuid; c uuid:=current_setting('vquote.ca')::uuid; d date; q jsonb;begin
 begin
  other_approval:=app_private.tuktuk_company_dispatch_approve(c,current_setting('vquote.order')::uuid,current_setting('vquote.plan')::uuid,current_setting('vquote.proof3')::uuid,current_setting('vquote.qid3')::uuid,current_setting('vquote.r1')::uuid,gen_random_uuid());
  select (depart_at at time zone 'America/Havana')::date into d from public.tuktuk_company_route_plans where id=current_setting('vquote.plan')::uuid;
  insert into app_private.tuktuk_company_daily_helper_candidates(project_id,driver_id,service_day,company_id,first_approval_id,helper_gross_cup_cents)
  values('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000801',d,c,other_approval,300000);
  q:=app_private.tuktuk_company_personal_selection_preview('00000000-0000-0000-0000-000000000100',a,'00000000-0000-0000-0000-000000000801','fixture-moto');
  if q->>'requires_requote'<>'true' or (q->>'expected_helper_cup_cents')::bigint<>0 then raise exception 'duplicate helper not detected';end if;
  begin perform app_private.tuktuk_company_record_personal_selection('00000000-0000-0000-0000-000000000100',a,'00000000-0000-0000-0000-000000000801','fixture-moto',gen_random_uuid());raise exception 'duplicate helper recorded';exception when invalid_parameter_value then null;end;
  if exists(select 1 from app_private.tuktuk_company_personal_selection_candidates) then raise exception 'requote mutated selection';end if;
  raise exception 'rollback synthetic prior allocation' using errcode='P0002';
 exception when no_data_found then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',false);
do $$begin
 begin perform app_private.tuktuk_company_record_personal_selection('00000000-0000-0000-0000-000000000100',current_setting('roster.approval')::uuid,'00000000-0000-0000-0000-000000000801','fixture-moto',gen_random_uuid());raise exception 'company assigned driver';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
select app_private.tuktuk_company_record_personal_selection('00000000-0000-0000-0000-000000000100',current_setting('roster.approval')::uuid,'00000000-0000-0000-0000-000000000801','fixture-moto','00000000-0000-0000-0000-000000000871');
select app_private.tuktuk_company_record_personal_selection('00000000-0000-0000-0000-000000000100',current_setting('roster.approval')::uuid,'00000000-0000-0000-0000-000000000801','fixture-moto','00000000-0000-0000-0000-000000000871');
do $$begin
 begin perform app_private.tuktuk_company_record_personal_selection('00000000-0000-0000-0000-000000000100',current_setting('roster.approval')::uuid,'00000000-0000-0000-0000-000000000802','fixture-unverified','00000000-0000-0000-0000-000000000871');raise exception 'selection key swapped';exception when invalid_parameter_value then null;end;
 begin perform app_private.tuktuk_company_record_personal_selection('00000000-0000-0000-0000-000000000100',current_setting('roster.approval')::uuid,'00000000-0000-0000-0000-000000000801','fixture-moto',gen_random_uuid());raise exception 'duplicate selection';exception when invalid_parameter_value then null;end;
 if (select count(*) from app_private.tuktuk_company_daily_helper_candidates)<>1 or (select count(*) from app_private.tuktuk_company_personal_selection_candidates)<>1 then raise exception 'daily allocation/selection duplicate';end if;
 if (select driver_net_cup_cents from app_private.tuktuk_company_personal_selection_candidates)<>(select driver_net_cup_cents from app_private.tuktuk_company_quote_route_lines where quote_id=current_setting('vquote.qid3')::uuid and route_id=current_setting('vquote.r2')::uuid) or exists(select 1 from app_private.tuktuk_company_native_offers) or exists(select 1 from public.wallet_transactions) or exists(select 1 from public.commission_reservations) then raise exception 'selection mutated native or price';end if;
end $$;
\echo PASS: exact personal selection candidate, one Havana-day helper, cross-company conflict, fresh accepted quote required for duplicate support, no native job/finance changes.
