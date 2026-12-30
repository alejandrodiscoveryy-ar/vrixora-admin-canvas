\set ON_ERROR_STOP on
-- Synthetic authoritative verification and transfer ledger shapes, no hosted database.
create table app_private.marketplace_driver_promo_profiles(project_id uuid,driver_user_id uuid,revoked_at timestamptz,primary key(project_id,driver_user_id));
insert into app_private.marketplace_driver_promo_profiles(project_id,driver_user_id,revoked_at)
 select project_id,driver_user_id,null from app_private.marketplace_impulsa_applications where status='approved';
alter table public.wallet_transactions add column id uuid default gen_random_uuid(),add column transaction_type text;
create table app_private.marketplace_wallet_transfers(id uuid primary key,project_id uuid,source_id uuid,destination_id uuid,amount numeric,debit_id uuid,credit_id uuid);
create table app_private.fixture_company_impulsa_funds(project_id uuid,user_id uuid,amount numeric);
create function app_private.marketplace_wallet_transfer_paid_available(p_project uuid,p_driver uuid) returns numeric language sql stable as $$
 select greatest(0,b.real_available_balance-coalesce((select sum(i.amount) from app_private.fixture_company_impulsa_funds i where i.project_id=p_project and i.user_id=p_driver),0))
 from app_private.marketplace_wallet_source_balances(p_project,p_driver) b
$$;
\ir ../migrations/20261230125254_tuktuk_company_authoritative_eligibility_disabled_v6.sql
begin;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',true);
do $$
declare p uuid:='00000000-0000-0000-0000-000000000100';a uuid:='00000000-0000-0000-0000-000000000801';b uuid:='00000000-0000-0000-0000-000000000802';x uuid:=gen_random_uuid();debit uuid:=gen_random_uuid();credit uuid:=gen_random_uuid();q jsonb;
begin
 update app_private.marketplace_impulsa_applications set status='pending' where project_id=p and driver_user_id=b;
 q:=app_private.tuktuk_company_admin_verified_roster(p,current_setting('v2.appr1')::uuid,'',20);
 if not exists(select 1 from jsonb_array_elements(q->'candidates') z where z->>'driver_id'=b::text) then raise exception 'actual verified member excluded by pending application';end if;
 update app_private.marketplace_driver_promo_profiles set revoked_at=now() where project_id=p and driver_user_id=b;
 q:=app_private.tuktuk_company_admin_verified_roster(p,current_setting('v2.appr1')::uuid,'',20);
 if exists(select 1 from jsonb_array_elements(q->'candidates') z where z->>'driver_id'=b::text) then raise exception 'revoked member admitted';end if;
 update app_private.marketplace_impulsa_applications set status='approved' where project_id=p and driver_user_id=b;
 q:=app_private.tuktuk_company_admin_verified_roster(p,current_setting('v2.appr1')::uuid,'',20);
 if exists(select 1 from jsonb_array_elements(q->'candidates') z where z->>'driver_id'=b::text) then raise exception 'approved application replaced revoked membership';end if;
 update app_private.marketplace_driver_promo_profiles set revoked_at=null where project_id=p and driver_user_id=b;
 insert into app_private.fixture_company_impulsa_funds values(p,b,1000);
 if app_private.tuktuk_company_paid_active_v2(p,b) then raise exception 'Impulsa-only funds accepted';end if;
 delete from app_private.fixture_company_impulsa_funds;
 delete from public.topups where project_id=p and user_id=b;
 delete from public.wallet_transactions where project_id=p and user_id=b;
 insert into app_private.marketplace_wallet_transfers values(x,p,a,b,1000,debit,credit);
 insert into public.wallet_transactions(project_id,source_id,source_type,amount_delta,user_id,currency,real_delta,id,transaction_type) values(p,x::text,'account_transfer',1000,b,'CUP',1000,credit,'account_transfer_in');
 if app_private.tuktuk_company_paid_active_v2(p,b) then raise exception 'unpaired transfer admitted';end if;
 insert into public.wallet_transactions(project_id,source_id,source_type,amount_delta,user_id,currency,real_delta,id,transaction_type) values(p,x::text,'account_transfer',-1000,a,'CUP',-1000,debit,'account_transfer_out');
 if not app_private.tuktuk_company_paid_active_v2(p,b) then raise exception 'audited transferred paid balance excluded';end if;
 insert into app_private.fixture_company_real_holds values(p,b,1000);
 if app_private.tuktuk_company_paid_active_v2(p,b) then raise exception 'reserved transferred funds admitted';end if;
 if has_function_privilege('authenticated','app_private.tuktuk_company_paid_active_v2(uuid,uuid)','execute') or has_function_privilege('service_role','public.service_tuktuk_company_osm_capacity_refs_v4(uuid,uuid,uuid,uuid)','execute') then raise exception 'premature grant';end if;
end $$;
rollback;
\echo PASS current membership independent of application, revocation denies, paid transfer requires exact paired ledger, held/Impulsa funds denied.
