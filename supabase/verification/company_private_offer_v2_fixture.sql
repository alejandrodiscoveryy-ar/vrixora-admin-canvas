\set ON_ERROR_STOP on
reset role;
-- Minimal synthetic source shapes matching the existing active-label financial rule only.
alter table public.wallet_transactions add column user_id uuid,add column currency text,add column real_delta numeric;
create table public.topups(id uuid primary key,project_id uuid,user_id uuid,status text,currency text);
create table public.marketplace_topup_reversals(project_id uuid,topup_id uuid);
-- Synthetic canonical real-availability interface. Actual source balance subtracts all real holds.
create table app_private.fixture_company_real_holds(project_id uuid,user_id uuid,amount numeric);
create function app_private.marketplace_wallet_source_balances(target_project_id uuid,target_user_id uuid)
returns table(real_balance numeric,promotional_balance numeric,real_reserved_balance numeric,promotional_reserved_balance numeric,real_available_balance numeric,promotional_available_balance numeric)
language sql stable as $$select r,500,h,0,r-h,500 from (select coalesce(sum(real_delta),0) r from public.wallet_transactions where project_id=target_project_id and user_id=target_user_id)x cross join (select coalesce(sum(amount),0) h from app_private.fixture_company_real_holds where project_id=target_project_id and user_id=target_user_id)y$$;
\ir ../../docs/security/tuktuk-company-private-offer-v2-candidate.sql
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',false);
do $$begin
 begin perform app_private.tuktuk_company_issue_private_offer_v2('00000000-0000-0000-0000-000000000100',current_setting('v2.appr1')::uuid,gen_random_uuid());raise exception 'company sent offer';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
do $$begin
 if jsonb_array_length(app_private.tuktuk_company_admin_verified_roster('00000000-0000-0000-0000-000000000100',current_setting('v2.appr1')::uuid,'',20)->'candidates')<>0 then raise exception 'unpaid roster leak';end if;
 begin perform app_private.tuktuk_company_issue_private_offer_v2('00000000-0000-0000-0000-000000000100',current_setting('v2.appr1')::uuid,gen_random_uuid());raise exception 'promotional/uncorroborated balance eligible';exception when insufficient_privilege then null;end;
end $$;
insert into public.topups values
('00000000-0000-0000-0000-000000000981','00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000801','confirmed','CUP'),
('00000000-0000-0000-0000-000000000982','00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000802','confirmed','CUP');
insert into public.wallet_transactions(project_id,source_id,source_type,amount_delta,user_id,currency,real_delta) values
('00000000-0000-0000-0000-000000000100','fixture-topup-1','topup',1000,'00000000-0000-0000-0000-000000000801','CUP',1000),
('00000000-0000-0000-0000-000000000100','fixture-topup-2','topup',1000,'00000000-0000-0000-0000-000000000802','CUP',1000);
insert into public.marketplace_topup_reversals values('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000982');
do $$begin
 begin perform app_private.tuktuk_company_issue_private_offer_v2('00000000-0000-0000-0000-000000000100',current_setting('v2.appr1')::uuid,gen_random_uuid());raise exception 'reversed recharge eligible';exception when insufficient_privilege then null;end;
end $$;
delete from public.marketplace_topup_reversals;
insert into app_private.fixture_company_real_holds values('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000802',1000);
do $$begin
 if exists(select 1 from jsonb_array_elements(app_private.tuktuk_company_admin_verified_roster('00000000-0000-0000-0000-000000000100',current_setting('v2.appr1')::uuid,'',20)->'candidates') x where x->>'driver_id'='00000000-0000-0000-0000-000000000802') then raise exception 'reserved real funds roster leak';end if;
 begin perform app_private.tuktuk_company_issue_private_offer_v2('00000000-0000-0000-0000-000000000100',current_setting('v2.appr1')::uuid,gen_random_uuid());raise exception 'real balance fully reserved eligible';exception when insufficient_privilege then null;end;
end $$;
delete from app_private.fixture_company_real_holds;
do $$begin
 if not exists(select 1 from jsonb_array_elements(app_private.tuktuk_company_admin_verified_roster('00000000-0000-0000-0000-000000000100',current_setting('v2.appr1')::uuid,'',20)->'candidates') x where x->>'driver_id'='00000000-0000-0000-0000-000000000802' and x->>'vehicle_id'='fixture-tricycle') then raise exception 'paid verified roster missing';end if;
end $$;
select app_private.tuktuk_company_issue_private_offer_v2('00000000-0000-0000-0000-000000000100',current_setting('v2.appr1')::uuid,'00000000-0000-0000-0000-000000000991') offer1 \gset
select app_private.tuktuk_company_issue_private_offer_v2('00000000-0000-0000-0000-000000000100',current_setting('v2.appr2')::uuid,'00000000-0000-0000-0000-000000000992') offer2 \gset
select set_config('offer.v2.one',:'offer1',false),set_config('offer.v2.two',:'offer2',false);
do $$begin
 if app_private.tuktuk_company_issue_private_offer_v2('00000000-0000-0000-0000-000000000100',current_setting('v2.appr1')::uuid,'00000000-0000-0000-0000-000000000991')<>current_setting('offer.v2.one')::uuid then raise exception 'issue retry failed';end if;
 begin perform app_private.tuktuk_company_issue_private_offer_v2('00000000-0000-0000-0000-000000000100',current_setting('v2.appr1')::uuid,gen_random_uuid());raise exception 'duplicate issue';exception when invalid_parameter_value then null;end;
 if jsonb_array_length(app_private.tuktuk_company_my_private_offers_v2(25))<>0 then raise exception 'admin received driver offer';end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000801',false);
do $$declare t jsonb;begin
 t:=app_private.tuktuk_company_my_private_offers_v2(25);
 if jsonb_array_length(t)<>1 or t->0->>'offer_id'<>current_setting('offer.v2.two') or t->0->>'state'<>'pending' or t->0->>'native_assignment'<>'false' or t::text like '%commission%' or t::text like '%address%' or t::text like '%phone%' or t::text like '%gross%' then raise exception 'wrong private projection %',t;end if;
 begin perform app_private.tuktuk_company_private_offer_response_v2(current_setting('offer.v2.one')::uuid,true,gen_random_uuid());raise exception 'different driver accepted';exception when insufficient_privilege then null;end;
 insert into app_private.fixture_company_real_holds values('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000801',1000);
 begin perform app_private.tuktuk_company_private_offer_response_v2(current_setting('offer.v2.two')::uuid,true,gen_random_uuid());raise exception 'reserved real funds accepted';exception when insufficient_privilege then null;end;
 delete from app_private.fixture_company_real_holds;
 update public.wallet_transactions set real_delta=0 where user_id='00000000-0000-0000-0000-000000000801';
 begin perform app_private.tuktuk_company_private_offer_response_v2(current_setting('offer.v2.two')::uuid,true,gen_random_uuid());raise exception 'stale paid state accepted';exception when insufficient_privilege then null;end;
 if exists(select 1 from app_private.tuktuk_company_private_offer_events_v2) then raise exception 'failed acceptance left event';end if;
 update public.wallet_transactions set real_delta=1000 where user_id='00000000-0000-0000-0000-000000000801';
 if app_private.tuktuk_company_private_offer_response_v2(current_setting('offer.v2.two')::uuid,true,'00000000-0000-0000-0000-000000000993')<>'accepted_pending_native' then raise exception 'acceptance missing';end if;
 if app_private.tuktuk_company_private_offer_response_v2(current_setting('offer.v2.two')::uuid,true,'00000000-0000-0000-0000-000000000993')<>'accepted_pending_native' then raise exception 'acceptance retry';end if;
 begin perform app_private.tuktuk_company_private_offer_response_v2(current_setting('offer.v2.two')::uuid,false,gen_random_uuid());raise exception 'accepted offer changed response';exception when invalid_parameter_value then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000802',false);
do $$begin
 if app_private.tuktuk_company_private_offer_response_v2(current_setting('offer.v2.one')::uuid,false,'00000000-0000-0000-0000-000000000994')<>'declined' then raise exception 'decline missing';end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
do $$begin
 begin perform app_private.tuktuk_company_cancel_private_offer_v2('00000000-0000-0000-0000-000000000100',current_setting('offer.v2.two')::uuid,gen_random_uuid());raise exception 'cancel after acceptance before policy';exception when invalid_parameter_value then null;end;
 if (select count(*) from app_private.tuktuk_company_private_offer_events_v2)<>2 or (select count(*) from public.wallet_transactions)<>2 or (select sum(real_delta) from public.wallet_transactions)<>2000 or exists(select 1 from public.jobs) or exists(select 1 from public.job_assignments) or exists(select 1 from public.commission_reservations) or exists(select 1 from app_private.tuktuk_company_native_offers) or exists(select 1 from app_private.tuktuk_company_net_payable_candidates) then raise exception 'native financial effects';end if;
 if has_function_privilege('authenticated','app_private.tuktuk_company_private_offer_response_v2(uuid,boolean,uuid)','execute') or has_function_privilege('authenticated','app_private.tuktuk_company_my_private_offers_v2(integer)','execute') or has_table_privilege('authenticated','app_private.tuktuk_company_private_offers_v2','SELECT') then raise exception 'premature grants';end if;
end $$;
\echo PASS: selected paid/verified driver only, immutable response, stale balance reject, no native job or second debit.
