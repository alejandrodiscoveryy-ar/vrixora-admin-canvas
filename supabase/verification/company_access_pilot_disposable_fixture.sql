\set ON_ERROR_STOP on
-- After baseline access fixture in disposable PostgreSQL. No real identities or DDL.
reset role;
\ir ../../docs/security/tuktuk-company-access-pilot-candidate.sql
insert into auth.users(id,email,email_confirmed_at) values
 ('00000000-0000-0000-0000-000000000901','manager-pilot@example.test',now()),
 ('00000000-0000-0000-0000-000000000902','other-pilot@example.test',now());
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
select public.tuktuk_company_save_contract('00000000-0000-0000-0000-000000000100',null,'Print Market piloto sintético',250,1500,300000)->>'company_id' as ca \gset
select public.tuktuk_company_save_contract('00000000-0000-0000-0000-000000000100',null,'Otra compañía sintética',300,1500,0)->>'company_id' as cb \gset
select public.tuktuk_company_invite(:'ca','manager-pilot@example.test',48) as ia \gset
select public.tuktuk_company_invite(:'cb','manager-pilot@example.test',48) as ib \gset
select public.tuktuk_company_invite(:'ca','other-pilot@example.test',48) as io \gset
select public.tuktuk_company_prepare_access_pilot(:'ca','manager-pilot@example.test');
select public.tuktuk_company_prepare_access_pilot(:'ca','manager-pilot@example.test');
-- Actual admin provisioning RPC: no duplicate contract version, no auto-enable or invite.
select public.tuktuk_company_prepare_print_market('00000000-0000-0000-0000-000000000100','manager-pilot@example.test') as print_id \gset
select set_config('pilot.print_id',:'print_id',false);
do $$declare d jsonb;begin
 if public.tuktuk_company_prepare_print_market('00000000-0000-0000-0000-000000000100','manager-pilot@example.test')<>current_setting('pilot.print_id')::uuid then raise exception 'duplicate company created';end if;
 d:=public.tuktuk_company_print_market_pilot_status('00000000-0000-0000-0000-000000000100');
 if d->>'company_id'<>current_setting('pilot.print_id') or d->>'enabled'<>'false' or d->>'prepared'<>'true' or d->>'member_active'<>'false' then raise exception 'wrong provisioning status';end if;
 begin perform public.tuktuk_company_prepare_print_market('00000000-0000-0000-0000-000000000100','other-pilot@example.test');raise exception 'manager replaced';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_company_set_access_pilot_enabled(current_setting('pilot.print_id')::uuid,true);raise exception 'enabled without invitation';exception when invalid_parameter_value then null;end;
end $$;
select public.tuktuk_company_issue_print_market_invite(:'print_id') as print_invite \gset
select set_config('pilot.print_invite',:'print_invite',false);
reset role;
do $$begin
 if (select count(*) from app_private.tuktuk_company_contract_versions where company_id=current_setting('pilot.print_id')::uuid)<>1 then raise exception 'duplicate version';end if;
 if (select count(*) from app_private.tuktuk_company_invitations where company_id=current_setting('pilot.print_id')::uuid)<>1 then raise exception 'unexpected invite';end if;
end $$;
select set_config('pilot.ca',:'ca',false),set_config('pilot.cb',:'cb',false),set_config('pilot.ia',:'ia',false),set_config('pilot.ib',:'ib',false),set_config('pilot.io',:'io',false);
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000901',false);
do $$begin
 if public.tuktuk_company_access_pilot_context(current_setting('pilot.ca')::uuid) is not null then raise exception 'disabled pilot visible';end if;
 begin perform public.tuktuk_company_print_market_pilot_status('00000000-0000-0000-0000-000000000100');raise exception 'manager read admin status';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_company_prepare_print_market('00000000-0000-0000-0000-000000000100','manager-pilot@example.test');raise exception 'manager provisioned own access';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_company_issue_print_market_invite(current_setting('pilot.print_id')::uuid);raise exception 'manager minted invite';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_company_access_pilot_claim(current_setting('pilot.ca')::uuid,current_setting('pilot.ia')::uuid);raise exception 'disabled invite claimed';exception when insufficient_privilege then null;end;
 if has_table_privilege('authenticated','public.tuktuk_company_accounts','SELECT') or has_table_privilege('authenticated','public.tuktuk_company_memberships','SELECT') or has_function_privilege('authenticated','public.tuktuk_company_claim(uuid)','execute') or has_table_privilege('authenticated','app_private.tuktuk_company_access_pilots','INSERT') or has_function_privilege('anon','public.tuktuk_company_access_pilot_context(uuid)','execute') or has_function_privilege('authenticated','public.tuktuk_company_price_preview(uuid,integer,integer)','execute') then raise exception 'policy exposed';end if;
end $$;
reset role;
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
select public.tuktuk_company_set_access_pilot_enabled(:'ca',true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000902',false);
do $$begin
 if public.tuktuk_company_access_pilot_context(current_setting('pilot.ca')::uuid) is not null then raise exception 'other actor context';end if;
 begin perform public.tuktuk_company_prepare_access_pilot(current_setting('pilot.ca')::uuid,'other-pilot@example.test');raise exception 'manager self config';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_company_set_access_pilot_enabled(current_setting('pilot.ca')::uuid,false);raise exception 'manager self toggle';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_company_access_pilot_claim(current_setting('pilot.ca')::uuid,current_setting('pilot.io')::uuid);raise exception 'other eligible invite claimed in pilot';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000901',false);
do $$begin
 if public.tuktuk_company_access_pilot_context(current_setting('pilot.ca')::uuid) is not null then raise exception 'preclaim context visible';end if;
 begin perform public.tuktuk_company_access_pilot_claim(current_setting('pilot.ca')::uuid,current_setting('pilot.ib')::uuid);raise exception 'cross-company invite';exception when insufficient_privilege then null;end;
end $$;
select public.tuktuk_company_access_pilot_claim(:'ca',:'ia');
do $$declare d jsonb;begin
 d:=public.tuktuk_company_access_pilot_context(current_setting('pilot.ca')::uuid);
 if d is null or d->>'id'<>current_setting('pilot.ca') or d->>'name'<>'Print Market piloto sintético' or d-array['id','project_id','name']::text[]<>'{}'::jsonb then raise exception 'context projection invalid';end if;
 if public.tuktuk_company_access_pilot_context(current_setting('pilot.cb')::uuid) is not null then raise exception 'outside pilot context';end if;
 begin perform public.tuktuk_company_access_pilot_claim(current_setting('pilot.ca')::uuid,current_setting('pilot.ia')::uuid);raise exception 'invite replay';exception when insufficient_privilege then null;end;
end $$;
-- Even if same identity legitimately joins another company, pilot context never lists it.
do $$begin begin perform public.tuktuk_company_claim(current_setting('pilot.ib')::uuid);raise exception 'legacy claim bypass';exception when insufficient_privilege then null;end;end $$;
do $$begin
 if public.tuktuk_company_access_pilot_context(current_setting('pilot.cb')::uuid) is not null then raise exception 'other tenant available through pilot';end if;
end $$;
reset role;
do $$begin
 if exists(select 1 from public.project_members where user_id='00000000-0000-0000-0000-000000000901') then raise exception 'native project membership minted';end if;
 if to_regclass('public.tuktuk_company_orders') is not null or to_regclass('public.jobs') is not null then raise exception 'operational objects created';end if;
end $$;
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
do $$begin
 if public.tuktuk_company_access_pilot_context(current_setting('pilot.ca')::uuid) is not null then raise exception 'admin bypass in company pilot';end if;
end $$;
select public.tuktuk_company_set_access_pilot_enabled(:'ca',false);
select public.tuktuk_company_revoke_member(:'ca','00000000-0000-0000-0000-000000000901');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000901',false);
do $$begin
 if public.tuktuk_company_access_pilot_context(current_setting('pilot.ca')::uuid) is not null then raise exception 'revoked access still visible';end if;
end $$;
reset role;
\echo PASS: access-only pilot disabled-by-default, exact company/user/claim, no admin/project membership, revocation, no operational objects.
