-- Read-only presentation contracts. No ledger rows or wallet balances are changed.
BEGIN;
SET LOCAL lock_timeout='3s';
SET LOCAL statement_timeout='30s';
DO $guard$
BEGIN
 IF md5(pg_get_functiondef('public.admin_list_marketplace_wallet_sources(uuid,integer,timestamptz,uuid)'::regprocedure)) <> '55e61b07495b815667231b4c6e3502b7' THEN RAISE EXCEPTION 'REFUND_HISTORY_BASE_DRIFT:admin_list_marketplace_wallet_sources'; END IF;
 IF md5(pg_get_functiondef('public.admin_get_marketplace_driver_financial_360(uuid,uuid)'::regprocedure)) <> 'e5b7ecb156dcd769d50bf783fb24a046' THEN RAISE EXCEPTION 'REFUND_HISTORY_BASE_DRIFT:admin_get_marketplace_driver_financial_360'; END IF;
 IF md5(pg_get_functiondef('app_private.admin_list_cash_refunds_v1(uuid,text,integer,integer)'::regprocedure)) <> '1b356e341365fc7e407b495b69defbce' THEN RAISE EXCEPTION 'REFUND_HISTORY_BASE_DRIFT:admin_list_cash_refunds_v1'; END IF;
END $guard$;
CREATE FUNCTION app_private.marketplace_cash_refund_history_item(rid uuid) RETURNS jsonb
LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$
 SELECT jsonb_build_object(
   'id',r.id,'topup_id',r.topup_id,'amount',r.amount,'currency',r.currency,
   'status',r.status,'reason',r.reason,'created_at',r.created_at,'paid_at',r.paid_at,
   'payment_reference',r.payment_reference,'ledger_transaction_id',r.ledger_transaction_id,
   'real_before',CASE WHEN r.status='paid' AND t.id IS NOT NULL AND s.same_timestamp=1 THEN s.real_before END,
   'real_after',CASE WHEN r.status='paid' AND t.id IS NOT NULL AND s.same_timestamp=1 THEN s.real_before+t.real_delta END,
   'promotional_after',CASE WHEN r.status='paid' AND t.id IS NOT NULL AND s.same_timestamp=1 THEN s.promo_before+t.promotional_delta END,
   'net_after',CASE WHEN r.status='paid' THEN t.balance_after END
 )
 FROM app_private.marketplace_cash_refunds r
 LEFT JOIN public.wallet_transactions t ON t.id=r.ledger_transaction_id AND t.project_id=r.project_id AND t.user_id=r.user_id AND t.transaction_type='cash_refund' AND t.source_type='cash_refund' AND t.source_id=r.id::text
 LEFT JOIN LATERAL (
   SELECT coalesce(sum(x.real_delta) FILTER (WHERE x.created_at<t.created_at),0) real_before,
     coalesce(sum(x.promotional_delta) FILTER (WHERE x.created_at<t.created_at),0) promo_before,
     count(*) FILTER (WHERE x.created_at=t.created_at) same_timestamp
   FROM public.wallet_transactions x
   WHERE x.project_id=t.project_id AND x.user_id=t.user_id AND x.created_at<=t.created_at
 ) s ON t.id IS NOT NULL
 WHERE r.id=rid
$$;
REVOKE ALL ON FUNCTION app_private.marketplace_cash_refund_history_item(uuid) FROM PUBLIC,anon,authenticated,service_role;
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
    'refunds', coalesce((
      select jsonb_agg(app_private.marketplace_cash_refund_history_item(r.id) order by r.created_at desc,r.id desc)
      from app_private.marketplace_cash_refunds r
      where r.project_id=target_project_id and r.user_id=target_driver_user_id
    ),'[]'::jsonb),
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
      w.initial_deposit_amount,w.initial_minimum_snapshot,activity.last_at,
      b.real_balance,b.promotional_balance,b.real_reserved_balance,
      b.promotional_reserved_balance,b.real_available_balance,b.promotional_available_balance
    from public.wallets w
    join public.profiles p on p.id=w.user_id
    cross join lateral app_private.marketplace_wallet_source_balances(w.project_id,w.user_id) b
    cross join lateral (select greatest(w.updated_at,(select max(t.created_at) from public.wallet_transactions t where t.project_id=w.project_id and t.user_id=w.user_id)) as last_at) activity
    where w.project_id=target_project_id
      and (target_before_updated_at is null
        or (activity.last_at,w.user_id)<(target_before_updated_at,target_before_user_id))
    order by activity.last_at desc,w.user_id desc
    limit least(greatest(coalesce(target_limit,100),1),200);
end;
$function$;
CREATE OR REPLACE FUNCTION app_private.admin_list_cash_refunds_v1(pid uuid, search_term text, topup_offset integer, refund_offset integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE q text:=left(btrim(coalesce(search_term,'')),100);
BEGIN
 PERFORM app_private.require_project_permission(pid,'payments.view');
 IF NOT EXISTS(SELECT 1 FROM public.projects WHERE id=pid AND slug='tuktuk-control') THEN RAISE EXCEPTION 'CASH_REFUND_INVALID_PROJECT'; END IF;
 IF topup_offset IS NULL OR refund_offset IS NULL OR topup_offset NOT BETWEEN 0 AND 100000 OR refund_offset NOT BETWEEN 0 AND 100000 THEN RAISE EXCEPTION 'CASH_REFUND_INVALID_PAGE'; END IF;
 RETURN jsonb_build_object(
 'topups',coalesce((SELECT jsonb_agg(to_jsonb(t)||jsonb_build_object('eligible',app_private.marketplace_cash_refund_eligible(pid,t.id)) ORDER BY t.confirmed_at DESC,t.id) FROM (
 SELECT t.id,t.user_id,p.display_name,t.amount,t.confirmed_at FROM public.topups t LEFT JOIN public.profiles p ON p.id=t.user_id
 WHERE t.project_id=pid AND t.status='confirmed' AND t.currency='CUP' AND NOT EXISTS(SELECT 1 FROM public.marketplace_topup_reversals r WHERE r.project_id=pid AND r.topup_id=t.id)
 AND (q='' OR p.display_name ILIKE '%'||q||'%' OR t.id::text=q) ORDER BY t.confirmed_at DESC,t.id LIMIT 51 OFFSET topup_offset
 ) t),'[]'::jsonb),
 'refunds',coalesce((SELECT jsonb_agg(to_jsonb(r)-'request_key'||app_private.marketplace_cash_refund_history_item(r.id)||jsonb_build_object('events',coalesce((SELECT jsonb_agg(to_jsonb(e) ORDER BY e.id) FROM app_private.marketplace_cash_refund_events e WHERE e.refund_id=r.id),'[]'::jsonb)) ORDER BY r.created_at DESC,r.id) FROM (
 SELECT r.*,p.display_name FROM app_private.marketplace_cash_refunds r LEFT JOIN public.profiles p ON p.id=r.user_id
 WHERE r.project_id=pid AND (q='' OR p.display_name ILIKE '%'||q||'%' OR r.id::text=q OR r.topup_id::text=q) ORDER BY r.created_at DESC,r.id LIMIT 51 OFFSET refund_offset
 ) r),'[]'::jsonb));
END $function$;
COMMIT;
