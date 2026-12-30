create table if not exists public.project_members(project_id uuid,user_id uuid,role text);
create or replace function app_private.require_project_permission(uuid,text) returns uuid language plpgsql as $$
begin
 if auth.uid() not in ('90000000-0000-0000-0000-000000000001'::uuid,'90000000-0000-0000-0000-000000000002'::uuid,'90000000-0000-0000-0000-000000000003'::uuid) or auth.uid() is null or $1<>'10000000-0000-0000-0000-000000000001'::uuid then
 raise exception 'ACCESS_DENIED' using errcode='42501'; end if;
 return auth.uid();
end $$;
do $$
declare p uuid:='10000000-0000-0000-0000-000000000001'; a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid();
 verifier text:='90000000-0000-0000-0000-000000000001'; operator text:='90000000-0000-0000-0000-000000000002';
 k uuid:=gen_random_uuid(); j uuid; t jsonb; repeated jsonb; denied boolean;
begin
 perform pg_temp.add_driver(a,'wallet-transfer-source'); perform pg_temp.add_driver(b,'wallet-transfer-dest');
 perform pg_temp.confirm_topup(a,1000);
 perform set_config('request.jwt.claim.sub',verifier,true);
 perform pg_temp.check_true(not public.admin_marketplace_real_balance_transfer_ready(p),'flag disabled');
 insert into app_private.marketplace_wallet_transfer_policy values(p,true);
 perform pg_temp.check_true(public.admin_marketplace_real_balance_transfer_ready(p),'flag enabled');
 perform set_config('request.jwt.claim.sub',a::text,true);
 perform pg_temp.check_true(not public.admin_marketplace_real_balance_transfer_ready(p),'driver cannot access RPC');
 perform set_config('request.jwt.claim.sub',verifier,true);
 perform public.admin_record_marketplace_wallet_identity_verification(p,a,b,'FIXTURE-123');
 denied:=false;
 begin perform public.admin_transfer_marketplace_real_balance(p,a,b,500,'FIXTURE-123','change fixture account',k);
 exception when insufficient_privilege then denied:=true; end;
 perform pg_temp.check_true(denied,'verifier cannot transfer');
 perform set_config('request.jwt.claim.sub',a::text,true);
 j:=pg_temp.publish_real(2000,false); perform public.accept_job(j,'wallet-transfer-source',gen_random_uuid());
 perform set_config('request.jwt.claim.sub',operator,true);
 perform pg_temp.check_true((public.admin_preview_marketplace_real_balance_transfer(p,a,b)->>'transferable_paid_cup')::numeric=700,'available minus commission hold');
 denied:=false;
 begin perform public.admin_transfer_marketplace_real_balance(p,a,b,701,'FIXTURE-123','change fixture account',k);
 exception when invalid_parameter_value then denied:=true; end;
 perform pg_temp.check_true(denied,'cannot spend hold');
 t:=public.admin_transfer_marketplace_real_balance(p,a,b,700,'FIXTURE-123','change fixture account',k);
 repeated:=public.admin_transfer_marketplace_real_balance(p,a,b,700,'FIXTURE-123','change fixture account',gen_random_uuid());
 perform pg_temp.check_true(t->>'status'='completed' and repeated->>'id'=t->>'id' and (repeated->>'repeated')::boolean,'reference replay safe');
 perform pg_temp.check_true(app_private.marketplace_wallet_total_balance(p,a)=300 and app_private.marketplace_wallet_total_balance(p,b)=700,'balances conserved');
 perform pg_temp.check_true((select count(*)=2 and sum(amount_delta)=0 and sum(real_delta)=0 and sum(promotional_delta)=0 and sum(debt_delta)=0 and sum(impulsa_delta)=0 from public.wallet_transactions where source_id=t->>'id'),'paired exact ledger entries');
 perform pg_temp.check_true((select count(*)=0 from public.topups where user_id=b),'no deposit falsely recorded');
end $$;
-- Owner role is modelled explicitly in the disposable fixture only.
do $$
declare p uuid:='10000000-0000-0000-0000-000000000001'; a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); o uuid:='90000000-0000-0000-0000-000000000003'; k uuid:=gen_random_uuid(); result jsonb; repeated jsonb;
begin
 insert into public.project_members(project_id,user_id,role) values(p,o,'owner');
 perform pg_temp.add_driver(a,'wallet-owner-source'); perform pg_temp.add_driver(b,'wallet-owner-destination'); perform pg_temp.confirm_topup(a,1000);
 perform set_config('request.jwt.claim.sub',o::text,true);
 perform public.admin_record_marketplace_wallet_identity_verification(p,a,b,'OWNER-FIXTURE-1');
 result:=public.admin_transfer_marketplace_real_balance(p,a,b,1000,'OWNER-FIXTURE-1','owner authorized fixture transfer',k);
 repeated:=public.admin_transfer_marketplace_real_balance(p,a,b,1000,'OWNER-FIXTURE-1','owner authorized fixture transfer',k);
 perform pg_temp.check_true(result->>'status'='completed' and repeated->>'id'=result->>'id' and (repeated->>'repeated')::boolean,'owner self authorization idempotent');
 perform pg_temp.check_true(app_private.marketplace_wallet_total_balance(p,a)=0 and app_private.marketplace_wallet_total_balance(p,b)=1000,'owner transfer conserves funds');
 perform pg_temp.check_true((select count(*)=2 and sum(amount_delta)=0 and sum(real_delta)=0 from public.wallet_transactions where source_id=result->>'id'),'exactly two owner ledger entries');
end $$;
