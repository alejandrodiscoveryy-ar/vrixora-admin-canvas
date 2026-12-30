\set ON_ERROR_STOP on
\ir ../../docs/security/tuktuk-company-private-dispatch-api-candidate.sql
-- The previous synthetic private-offer fixture has one accepted-pending and one declined.
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000801',false);
do $$begin
 if app_private.tuktuk_company_private_dispatch_ready_v2() then raise exception 'default gate open';end if;
 if has_function_privilege('authenticated','public.driver_list_tuktuk_company_private_offers_v2(integer)','execute') then raise exception 'premature grant';end if;
end $$;
insert into app_private.tuktuk_company_private_dispatch_policy_v2 values('00000000-0000-0000-0000-000000000100',true);
do $$declare q jsonb;begin
 if not app_private.tuktuk_company_private_dispatch_ready_v2() then raise exception 'verified funded driver denied';end if;
 q:=app_private.tuktuk_company_private_dispatch_list_v2(25);
 if jsonb_array_length(q)<>1 or q->0->>'offer_id'<>current_setting('offer.v2.two') or q::text like '%support_cup_cents%' or q::text like '%gross%' or q::text like '%phone%' then raise exception 'projection leaked %',q;end if;
 begin perform app_private.tuktuk_company_private_dispatch_respond_v2(current_setting('offer.v2.one')::uuid,true,gen_random_uuid());raise exception 'different driver response';exception when insufficient_privilege then null;end;
 insert into app_private.fixture_company_real_holds values('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000801',1000);
 if app_private.tuktuk_company_private_dispatch_ready_v2() then raise exception 'reserved real funds ready';end if;
 delete from app_private.fixture_company_real_holds;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
do $$begin
 if app_private.tuktuk_company_private_dispatch_ready_v2() then raise exception 'admin is driver';end if;
 if exists(select 1 from public.jobs) or exists(select 1 from public.commission_reservations) then raise exception 'native effect';end if;
end $$;
\echo PASS: selected-only private driver RPC, independent default-deny gate, net-only projection and real available balance.
