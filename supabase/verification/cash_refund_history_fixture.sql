\set ON_ERROR_STOP on
-- Run after the disposable cash refund ledger fixture in the SAME psql session.
ALTER TABLE public.profiles ADD COLUMN phone text;
ALTER TABLE public.wallets ADD COLUMN initial_deposit_confirmed_at timestamptz, ADD COLUMN initial_deposit_amount numeric, ADD COLUMN initial_minimum_snapshot numeric, ADD COLUMN updated_at timestamptz NOT NULL DEFAULT '2026-01-01';
ALTER TABLE public.topups ADD COLUMN requested_at timestamptz DEFAULT now();
CREATE TABLE public.driver_profiles(project_id uuid,user_id uuid);
CREATE TABLE public.marketplace_financial_documents(id uuid,project_id uuid,user_id uuid,issued_at timestamptz);
CREATE TABLE public.marketplace_referral_rewards(id uuid,project_id uuid,referrer_user_id uuid,qualified_at timestamptz);
INSERT INTO public.driver_profiles SELECT project_id,user_id FROM public.wallets;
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
CREATE OR REPLACE FUNCTION app_private.marketplace_wallet_available_balance(target_project_id uuid, target_user_id uuid)
 RETURNS numeric
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select app_private.marketplace_wallet_total_balance(target_project_id, target_user_id)
    - app_private.marketplace_wallet_reserved_balance(target_project_id, target_user_id);
$function$;
\i docs/security/tuktuk-cash-refund-history-candidate.sql
SELECT set_config('request.jwt.claim.sub','90000000-0000-0000-0000-000000000001',false);
-- Original synthetic fixture's movements share one transaction timestamp.
-- Historical splits must be unknown instead of falsely inferred.
SELECT pg_temp.assert_true((app_private.marketplace_cash_refund_history_item(id)->>'real_before') IS NULL,'ambiguous historical timestamp returns unknown')
FROM app_private.marketplace_cash_refunds WHERE status='paid';

INSERT INTO public.profiles VALUES('20000000-0000-0000-0000-000000000003','Conductor sintético C',NULL);
INSERT INTO public.driver_profiles VALUES('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000003');
SELECT pg_temp.seed_topup('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000003',1000) AS tid \gset
INSERT INTO public.wallet_transactions(project_id,user_id,currency,transaction_type,amount_delta,balance_after,source_type,source_id,idempotency_key)
VALUES('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000003','CUP','referral_credit',200,1200,'referral_reward',gen_random_uuid()::text,gen_random_uuid());
SELECT (pg_temp.refund_request('10000000-0000-0000-0000-000000000001',:'tid',500)->>'id') AS rid \gset
SELECT pg_temp.refund_action('10000000-0000-0000-0000-000000000001',:'rid',1,'approve');
SELECT pg_temp.refund_action('10000000-0000-0000-0000-000000000001',:'rid',2,'start_payment');
SELECT pg_temp.refund_action('10000000-0000-0000-0000-000000000001',:'rid',3,'confirm_paid','HISTORY-TEST-REF');
-- A later topup must not alter the paid refund's historical balance.
SELECT pg_temp.seed_topup('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000003',250);
SELECT pg_temp.assert_true((s->>'real_before')::numeric=1000 AND (s->>'real_after')::numeric=500 AND (s->>'promotional_after')::numeric=200 AND (s->>'net_after')::numeric=700,'historical amounts remain unchanged after new topup')
FROM (SELECT app_private.marketplace_cash_refund_history_item(:'rid') s) q;
SELECT pg_temp.assert_true((s->'wallet'->>'real_balance')::numeric=750 AND (s->'refunds'->0->>'real_after')::numeric=500,'financial 360 returns current and historical balance separately')
FROM (SELECT public.admin_get_marketplace_driver_financial_360('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000003') s) q;
SELECT pg_temp.assert_true((s->>'real_before')::numeric=1000 AND (s->>'net_after')::numeric=700,'refund module reads historical summary')
FROM (SELECT jsonb_array_elements(public.admin_list_cash_refunds_v1('10000000-0000-0000-0000-000000000001','',0,0)->'refunds') s) q WHERE s->>'id'=:'rid';
SELECT pg_temp.assert_true(updated_at=(SELECT max(created_at) FROM public.wallet_transactions WHERE project_id='10000000-0000-0000-0000-000000000001' AND user_id='20000000-0000-0000-0000-000000000003'),'wallet inventory date tracks last ledger movement')
FROM public.admin_list_marketplace_wallet_sources('10000000-0000-0000-0000-000000000001',200,NULL,NULL) WHERE user_id='20000000-0000-0000-0000-000000000003';
SELECT pg_temp.assert_true(NOT has_function_privilege('authenticated','app_private.marketplace_cash_refund_history_item(uuid)','EXECUTE') AND NOT has_function_privilege('anon','app_private.marketplace_cash_refund_history_item(uuid)','EXECUTE'),'private projection not callable by clients');
DO $$
BEGIN
 PERFORM set_config('request.jwt.claim.sub','20000000-0000-0000-0000-000000000003',true);
 BEGIN
  PERFORM public.admin_get_marketplace_driver_financial_360('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000003');
  RAISE EXCEPTION 'ordinary driver accessed administrative history';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
\echo 'Refund history: exact amounts, ambiguity, later activity, UI contracts, permissions passed'
