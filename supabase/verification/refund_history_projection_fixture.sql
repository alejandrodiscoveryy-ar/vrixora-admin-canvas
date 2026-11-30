\set ON_ERROR_STOP on
\i supabase/verification/cash_refund_disposable_fixture.sql
ALTER TABLE public.profiles ADD COLUMN phone text;
ALTER TABLE public.wallets ADD COLUMN updated_at timestamptz DEFAULT '2026-01-01', ADD COLUMN initial_deposit_confirmed_at timestamptz, ADD COLUMN initial_deposit_amount numeric, ADD COLUMN initial_minimum_snapshot numeric;
ALTER TABLE public.topups ADD COLUMN requested_at timestamptz DEFAULT now();
CREATE TABLE public.driver_profiles(project_id uuid,user_id uuid);
CREATE TABLE public.marketplace_financial_documents(id uuid,project_id uuid,user_id uuid,issued_at timestamptz);
CREATE TABLE public.marketplace_referral_rewards(id uuid,project_id uuid,referrer_user_id uuid,qualified_at timestamptz);
INSERT INTO public.driver_profiles SELECT project_id,user_id FROM public.wallets;
CREATE OR REPLACE FUNCTION app_private.marketplace_wallet_available_balance(target_project_id uuid, target_user_id uuid)
 RETURNS numeric
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select app_private.marketplace_wallet_total_balance(target_project_id, target_user_id)
    - app_private.marketplace_wallet_reserved_balance(target_project_id, target_user_id);
$function$;
CREATE OR REPLACE FUNCTION public.admin_list_marketplace_wallet_sources(target_project_id uuid, target_limit integer DEFAULT 100, target_before_updated_at timestamp with time zone DEFAULT NULL::timestamp with time zone, target_before_user_id uuid DEFAULT NULL::uuid)
 RETURNS TABLE(user_id uuid, driver_display_name text, driver_phone text, currency text, total_balance numeric, reserved_balance numeric, available_balance numeric, initial_deposit_confirmed boolean, initial_deposit_confirmed_at timestamp with time zone, initial_deposit_amount numeric, initial_minimum_snapshot numeric, updated_at timestamp with time zone, real_balance numeric, promotional_balance numeric, real_reserved_balance numeric, promotional_reserved_balance numeric, real_available_balance numeric, promotional_available_balance numeric)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  perform app_private.require_project_permission(target_project_id,'marketplace.view');
  perform app_private.require_project_permission(target_project_id,'payments.view');
  if (target_before_updated_at is null) <> (target_before_user_id is null) then
    raise exception 'INVALID_PAGINATION_CURSOR' using errcode='22023';
  end if;
  return query
    select w.user_id,p.display_name,p.phone,w.currency,
      app_private.marketplace_wallet_total_balance(w.project_id,w.user_id),
      app_private.marketplace_wallet_reserved_balance(w.project_id,w.user_id),
      app_private.marketplace_wallet_available_balance(w.project_id,w.user_id),
      w.initial_deposit_confirmed_at is not null,w.initial_deposit_confirmed_at,
      w.initial_deposit_amount,w.initial_minimum_snapshot,w.updated_at,
      b.real_balance,b.promotional_balance,b.real_reserved_balance,
      b.promotional_reserved_balance,b.real_available_balance,b.promotional_available_balance
    from public.wallets w
    join public.profiles p on p.id=w.user_id
    cross join lateral app_private.marketplace_wallet_source_balances(w.project_id,w.user_id) b
    where w.project_id=target_project_id
      and (target_before_updated_at is null
        or (w.updated_at,w.user_id)<(target_before_updated_at,target_before_user_id))
    order by w.updated_at desc,w.user_id desc
    limit least(greatest(coalesce(target_limit,100),1),200);
end;
$function$;
CREATE OR REPLACE FUNCTION public.admin_get_marketplace_driver_financial_360(target_project_id uuid, target_driver_user_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  balances record;
  result jsonb;
begin
  perform app_private.require_project_permission(
    target_project_id,
    'payments.manage'
  );

  if not exists(
    select 1
    from public.driver_profiles d
    where d.project_id=target_project_id
      and d.user_id=target_driver_user_id
  ) then
    raise exception 'MARKETPLACE_DRIVER_NOT_FOUND' using errcode='P0002';
  end if;

  select * into balances
  from app_private.marketplace_wallet_source_balances(
    target_project_id,
    target_driver_user_id
  );

  select jsonb_build_object(
    'wallet',
      jsonb_build_object(
        'real_balance',coalesce(balances.real_balance,0),
        'promotional_balance',coalesce(balances.promotional_balance,0),
        'real_reserved_balance',coalesce(balances.real_reserved_balance,0),
        'promotional_reserved_balance',coalesce(balances.promotional_reserved_balance,0),
        'real_available_balance',coalesce(balances.real_available_balance,0),
        'promotional_available_balance',coalesce(balances.promotional_available_balance,0)
      ),
    'topups',
      coalesce(
        (
          select jsonb_agg(to_jsonb(t) order by t.requested_at desc,t.id desc)
          from public.topups t
          where t.project_id=target_project_id
            and t.user_id=target_driver_user_id
        ),
        '[]'::jsonb
      ),
    'documents',
      coalesce(
        (
          select jsonb_agg(to_jsonb(d) order by d.issued_at desc,d.id desc)
          from public.marketplace_financial_documents d
          where d.project_id=target_project_id
            and d.user_id=target_driver_user_id
        ),
        '[]'::jsonb
      ),
    'referral_credits',
      coalesce(
        (
          select jsonb_agg(to_jsonb(r) order by r.qualified_at desc,r.id desc)
          from public.marketplace_referral_rewards r
          where r.project_id=target_project_id
            and r.referrer_user_id=target_driver_user_id
        ),
        '[]'::jsonb
      ),
    'commission_total',
      coalesce(
        (
          select -sum(t.amount_delta)
          from public.wallet_transactions t
          where t.project_id=target_project_id
            and t.user_id=target_driver_user_id
            and t.transaction_type='commission'
        ),
        0
      )
  )
  into result;

  return result;
end;
$function$;
\i docs/security/tuktuk-refund-history-projection-candidate.sql
-- Existing fixture uses a single transaction timestamp. Ambiguous real snapshots must be null, not guessed.
DO $test$
DECLARE pid uuid:='10000000-0000-0000-0000-000000000001'; uid uuid:='20000000-0000-0000-0000-000000000001'; r record; j jsonb; n bigint;
BEGIN
 PERFORM set_config('request.jwt.claim.sub','90000000-0000-0000-0000-000000000001',true);
 SELECT * INTO r FROM app_private.marketplace_cash_refunds WHERE project_id=pid AND user_id=uid AND status='paid';
 j:=app_private.cash_refund_balance_snapshot_v1(pid,uid,r.ledger_transaction_id);
 PERFORM pg_temp.assert_true(j->>'real_after' IS NULL AND (j->>'total_after')::numeric=2000,'ambiguous timestamp preserves authoritative total, omits real split');
 -- Give the synthetic ledger distinct timestamps matching the known fixture order.
 ALTER TABLE public.wallet_transactions DISABLE TRIGGER wallet_transactions_classify_sources;
 UPDATE public.wallet_transactions SET created_at='2026-01-02' WHERE project_id=pid AND user_id=uid AND transaction_type<>'cash_refund';
 UPDATE public.wallet_transactions SET created_at='2026-01-03' WHERE id=r.ledger_transaction_id;
 ALTER TABLE public.wallet_transactions ENABLE TRIGGER wallet_transactions_classify_sources;
 j:=app_private.cash_refund_balance_snapshot_v1(pid,uid,r.ledger_transaction_id);
 PERFORM pg_temp.assert_true((j->>'real_before')::numeric=2500 AND (j->>'real_after')::numeric=1900 AND (j->>'total_after')::numeric=2000,'historical real split and total');
 PERFORM pg_temp.assert_true(app_private.cash_refund_balance_snapshot_v1(pid,'20000000-0000-0000-0000-000000000002',r.ledger_transaction_id) IS NULL,'wrong driver snapshot denied');
 PERFORM pg_temp.assert_true((SELECT updated_at='2026-01-03' FROM public.admin_list_marketplace_wallet_sources(pid,200,NULL,NULL) WHERE user_id=uid),'last ledger activity replaces stale wallet date');
 j:=public.admin_get_marketplace_driver_financial_360(pid,uid);
 PERFORM pg_temp.assert_true(jsonb_array_length(j->'refunds')=2 AND EXISTS(SELECT 1 FROM jsonb_array_elements(j->'refunds') x WHERE x->>'status'='paid' AND (x->'balance_snapshot'->>'real_after')::numeric=1900),'driver scoped history and snapshot');
 j:=public.admin_list_cash_refunds_v1(pid,'',0,0);
 PERFORM pg_temp.assert_true(EXISTS(SELECT 1 FROM jsonb_array_elements(j->'refunds') x WHERE x->>'status'='paid' AND (x->'balance_snapshot'->>'real_after')::numeric=1900),'global history snapshot');
 PERFORM pg_temp.assert_true(NOT has_function_privilege('authenticated','app_private.cash_refund_balance_snapshot_v1(uuid,uuid,uuid)','EXECUTE'),'helper not exposed');
 SELECT count(*) INTO n FROM public.wallet_transactions;
 PERFORM pg_temp.seed_topup(pid,uid,100);
 j:=app_private.cash_refund_balance_snapshot_v1(pid,uid,r.ledger_transaction_id);
 PERFORM pg_temp.assert_true((j->>'real_after')::numeric=1900 AND (SELECT count(*) FROM public.wallet_transactions)=n+1,'later topup does not change historical snapshot');
 PERFORM set_config('request.jwt.claim.sub',uid::text,true);
 BEGIN PERFORM public.admin_get_marketplace_driver_financial_360(pid,uid); RAISE EXCEPTION 'ordinary user accessed history'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 RAISE NOTICE 'Refund history: historical snapshots, ambiguous timestamps, later topups, last ledger date and authorization passed';
END $test$;
