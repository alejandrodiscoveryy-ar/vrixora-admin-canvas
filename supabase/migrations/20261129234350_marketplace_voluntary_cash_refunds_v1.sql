-- CANDIDATO: ejecutar únicamente en PostgreSQL desechable hasta revisión.
-- No se aplica automáticamente en producción. Issue backend #4 / PR #451.
BEGIN;
SET LOCAL lock_timeout = '3s';
SET LOCAL statement_timeout = '30s';
DO $guard$
BEGIN
 IF md5(pg_get_functiondef('app_private.marketplace_classify_wallet_transaction()'::regprocedure)) <> 'd5ac94e7e761f5da5380f9130352b87f' THEN RAISE EXCEPTION 'CASH_REFUND_BASE_DRIFT:marketplace_classify_wallet_transaction'; END IF;
 IF md5(pg_get_functiondef('app_private.marketplace_wallet_reserved_balance(uuid,uuid)'::regprocedure)) <> '595e30d0d76eb8da320fabe08aace7c9' THEN RAISE EXCEPTION 'CASH_REFUND_BASE_DRIFT:marketplace_wallet_reserved_balance'; END IF;
 IF md5(pg_get_functiondef('app_private.marketplace_wallet_source_balances(uuid,uuid)'::regprocedure)) <> '4dea8a3ecd760abe1431b1bcf646432d' THEN RAISE EXCEPTION 'CASH_REFUND_BASE_DRIFT:marketplace_wallet_source_balances'; END IF;
 IF (SELECT md5(pg_get_constraintdef(oid)) FROM pg_constraint WHERE conrelid='public.wallet_transactions'::regclass AND conname='wallet_transactions_transaction_type_check') IS DISTINCT FROM '3024857e346194675dd6c933a1548ae3' THEN RAISE EXCEPTION 'CASH_REFUND_CONSTRAINT_DRIFT:wallet_transactions_transaction_type_check'; END IF;
 IF (SELECT md5(pg_get_constraintdef(oid)) FROM pg_constraint WHERE conrelid='public.wallet_transactions'::regclass AND conname='wallet_transactions_source_sign_check') IS DISTINCT FROM 'fb5f24e824f360798c7f9a998aa75e7b' THEN RAISE EXCEPTION 'CASH_REFUND_CONSTRAINT_DRIFT:wallet_transactions_source_sign_check'; END IF;
 IF NOT has_schema_privilege('authenticated','app_private','USAGE') OR has_schema_privilege('anon','app_private','USAGE') THEN RAISE EXCEPTION 'CASH_REFUND_PRIVATE_SCHEMA_PERMISSIONS_CHANGED'; END IF;
END $guard$;
CREATE TABLE app_private.marketplace_cash_refunds (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 project_id uuid NOT NULL, user_id uuid NOT NULL, topup_id uuid NOT NULL,
 amount numeric(14,2) NOT NULL CHECK(amount>0 AND amount<=100000000),
 currency text NOT NULL DEFAULT 'CUP' CHECK(currency='CUP'),
 status text NOT NULL DEFAULT 'requested' CHECK(status IN ('requested','reserved','paying','paid','cancelled')),
 version integer NOT NULL DEFAULT 1 CHECK(version>0),
 request_key uuid NOT NULL, reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 1 AND 500),
 evidence_note text NOT NULL CHECK(length(btrim(evidence_note)) BETWEEN 1 AND 500),
 created_by uuid NOT NULL, created_at timestamptz NOT NULL DEFAULT now(),
 updated_by uuid NOT NULL, updated_at timestamptz NOT NULL DEFAULT now(),
 payment_reference text, paid_at timestamptz, ledger_transaction_id uuid,
 UNIQUE(project_id,request_key),
 FOREIGN KEY(project_id,user_id,topup_id) REFERENCES public.topups(project_id,user_id,id) ON DELETE RESTRICT,
 FOREIGN KEY(project_id,user_id,ledger_transaction_id) REFERENCES public.wallet_transactions(project_id,user_id,id) ON DELETE RESTRICT,
 CHECK((status='paid')=(paid_at IS NOT NULL AND payment_reference IS NOT NULL AND ledger_transaction_id IS NOT NULL)),
 CHECK(status='paid' OR (paid_at IS NULL AND payment_reference IS NULL AND ledger_transaction_id IS NULL))
);
CREATE UNIQUE INDEX marketplace_cash_refund_payment_reference ON app_private.marketplace_cash_refunds(project_id,lower(btrim(payment_reference))) WHERE status='paid';
CREATE INDEX marketplace_cash_refund_wallet_hold ON app_private.marketplace_cash_refunds(project_id,user_id) WHERE status IN ('reserved','paying');
CREATE INDEX marketplace_cash_refund_topup ON app_private.marketplace_cash_refunds(project_id,topup_id);
CREATE TABLE app_private.marketplace_cash_refund_events (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 refund_id uuid NOT NULL REFERENCES app_private.marketplace_cash_refunds(id) ON DELETE RESTRICT,
 actor_id uuid NOT NULL, action text NOT NULL, from_status text, to_status text NOT NULL,
 note text NOT NULL CHECK(length(note)<=500), created_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE app_private.marketplace_cash_refunds ENABLE ROW LEVEL SECURITY;
ALTER TABLE app_private.marketplace_cash_refund_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON app_private.marketplace_cash_refunds,app_private.marketplace_cash_refund_events FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION app_private.marketplace_cash_refund_hold(pid uuid,uid uuid) RETURNS numeric
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT coalesce(sum(amount),0) FROM app_private.marketplace_cash_refunds WHERE project_id=pid AND user_id=uid AND status IN ('reserved','paying')
$$;
REVOKE ALL ON FUNCTION app_private.marketplace_cash_refund_hold(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
ALTER TABLE public.wallet_transactions DROP CONSTRAINT wallet_transactions_transaction_type_check, ADD CONSTRAINT wallet_transactions_transaction_type_check CHECK (((transaction_type = ANY (ARRAY['topup'::text, 'commission'::text, 'adjustment'::text, 'reversal'::text, 'referral_credit'::text, 'topup_reversal'::text, 'impulsa_credit'::text, 'impulsa_reversal'::text, 'impulsa_withdrawal'::text]))) OR (transaction_type='cash_refund'));
ALTER TABLE public.wallet_transactions DROP CONSTRAINT wallet_transactions_source_sign_check, ADD CONSTRAINT wallet_transactions_source_sign_check CHECK (((((transaction_type = 'topup'::text) AND (amount_delta > (0)::numeric) AND (real_delta >= (0)::numeric) AND (promotional_delta = (0)::numeric) AND (debt_delta <= (0)::numeric) AND (impulsa_delta = (0)::numeric) AND (reversed_ledger_id IS NULL)) OR ((transaction_type = 'referral_credit'::text) AND (promotional_delta > (0)::numeric) AND (real_delta = (0)::numeric) AND (debt_delta = (0)::numeric) AND (reversed_ledger_id IS NULL)) OR ((transaction_type = 'commission'::text) AND (amount_delta < (0)::numeric) AND (real_delta <= (0)::numeric) AND (promotional_delta <= (0)::numeric) AND (debt_delta >= (0)::numeric) AND (reversed_ledger_id IS NULL)) OR ((transaction_type = 'reversal'::text) AND (amount_delta > (0)::numeric) AND (real_delta >= (0)::numeric) AND (promotional_delta >= (0)::numeric) AND (debt_delta <= (0)::numeric) AND (reversed_ledger_id IS NOT NULL)) OR ((transaction_type = 'topup_reversal'::text) AND (amount_delta < (0)::numeric) AND (real_delta <= (0)::numeric) AND (promotional_delta = (0)::numeric) AND (debt_delta >= (0)::numeric) AND (impulsa_delta = (0)::numeric) AND (reversed_ledger_id IS NOT NULL)) OR ((transaction_type = 'impulsa_credit'::text) AND (amount_delta > (0)::numeric) AND (real_delta >= (0)::numeric) AND (promotional_delta = (0)::numeric) AND (debt_delta <= (0)::numeric) AND (impulsa_delta = real_delta) AND (reversed_ledger_id IS NULL)) OR ((transaction_type = 'impulsa_reversal'::text) AND (amount_delta < (0)::numeric) AND (real_delta < (0)::numeric) AND (promotional_delta = (0)::numeric) AND (debt_delta = (0)::numeric) AND (impulsa_delta = real_delta) AND (reversed_ledger_id IS NOT NULL)) OR ((transaction_type = 'impulsa_withdrawal'::text) AND (amount_delta < (0)::numeric) AND (real_delta < (0)::numeric) AND (promotional_delta = (0)::numeric) AND (debt_delta = (0)::numeric) AND (impulsa_delta = real_delta) AND (reversed_ledger_id IS NULL)))) OR (transaction_type='cash_refund' AND amount_delta<0 AND real_delta=amount_delta AND promotional_delta=0 AND debt_delta=0 AND impulsa_delta=0 AND reversed_ledger_id IS NULL));
CREATE OR REPLACE FUNCTION app_private.marketplace_wallet_reserved_balance(target_project_id uuid, target_user_id uuid)
 RETURNS numeric
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT coalesce(sum(r.amount),0)+app_private.wallet_withdrawal_hold(target_project_id,target_user_id)+app_private.marketplace_cash_refund_hold(target_project_id,target_user_id)
 FROM public.commission_reservations r WHERE r.project_id=target_project_id AND r.user_id=target_user_id AND r.status='open'
$function$;
CREATE OR REPLACE FUNCTION app_private.marketplace_wallet_source_balances(target_project_id uuid, target_user_id uuid)
 RETURNS TABLE(real_balance numeric, promotional_balance numeric, real_reserved_balance numeric, promotional_reserved_balance numeric, real_available_balance numeric, promotional_available_balance numeric)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE rt numeric; pt numeric; rh numeric; ph numeric; dh numeric; ih numeric; it numeric;
BEGIN
 SELECT coalesce(sum(t.real_delta),0),coalesce(sum(t.promotional_delta),0),coalesce(sum(t.impulsa_delta),0) INTO rt,pt,it FROM public.wallet_transactions t WHERE t.project_id=target_project_id AND t.user_id=target_user_id;
 SELECT coalesce(sum(r.real_reserved_amount),0),coalesce(sum(r.promotional_reserved_amount),0),coalesce(sum(r.credit_reserved_amount),0),coalesce(sum(r.impulsa_reserved_amount),0)
 INTO rh,ph,dh,ih FROM public.commission_reservations r WHERE r.project_id=target_project_id AND r.user_id=target_user_id AND r.status='open';
 rh:=rh+app_private.wallet_withdrawal_hold(target_project_id,target_user_id)+app_private.marketplace_cash_refund_hold(target_project_id,target_user_id);
 ih:=ih+app_private.wallet_withdrawal_hold(target_project_id,target_user_id);
 IF rt<0 OR pt<0 OR it<0 OR it>rt OR rh<0 OR ph<0 OR dh<0 OR ih<0 OR rh>rt OR ph>pt OR ih>it OR rh-ih>rt-it
 OR rh+ph+dh<>app_private.marketplace_wallet_reserved_balance(target_project_id,target_user_id) THEN RAISE EXCEPTION 'WALLET_SOURCE_RESERVATION_INTEGRITY_FAILURE' USING ERRCODE='22023'; END IF;
 RETURN QUERY SELECT rt,pt,rh,ph,rt-rh,pt-ph;
END $function$;
CREATE OR REPLACE FUNCTION app_private.marketplace_classify_wallet_transaction()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE wc text; rb numeric; pb numeric; ib numeric; db numeric; tb numeric; debit numeric; orig public.wallet_transactions%ROWTYPE; cr public.commission_reservations%ROWTYPE; tp public.topups%ROWTYPE; wd app_private.marketplace_impulsa_withdrawals%ROWTYPE; rf app_private.marketplace_cash_refunds%ROWTYPE;
 rh numeric; ph numeric; ih numeric; repay numeric; outstanding numeric; paid_cash numeric; paid_impulsa numeric;
BEGIN
 SELECT currency INTO wc FROM public.wallets WHERE project_id=NEW.project_id AND user_id=NEW.user_id FOR UPDATE;
 IF NOT FOUND OR NEW.currency<>wc OR wc<>'CUP' THEN RAISE EXCEPTION 'WALLET_SOURCE_WALLET_INVALID' USING ERRCODE='22023'; END IF;
 IF NEW.real_delta<>0 OR NEW.promotional_delta<>0 OR NEW.impulsa_delta<>0 OR NEW.debt_delta<>0 OR NEW.debt_job_id IS NOT NULL OR NEW.reversed_ledger_id IS NOT NULL THEN RAISE EXCEPTION 'WALLET_SOURCE_FIELDS_SERVER_ONLY' USING ERRCODE='42501'; END IF;
 SELECT coalesce(sum(t.real_delta),0),coalesce(sum(t.promotional_delta),0),coalesce(sum(t.impulsa_delta),0),coalesce(sum(t.debt_delta),0),coalesce(sum(t.amount_delta),0)
 INTO rb,pb,ib,db,tb FROM public.wallet_transactions t WHERE t.project_id=NEW.project_id AND t.user_id=NEW.user_id;
 IF rb<0 OR pb<0 OR ib<0 OR ib>rb OR db<0 OR rb+pb-db<>tb OR NEW.balance_after<>tb+NEW.amount_delta THEN RAISE EXCEPTION 'WALLET_SOURCE_LEDGER_BALANCE_MISMATCH' USING ERRCODE='22023'; END IF;
 SELECT coalesce(sum(r.real_reserved_amount),0),coalesce(sum(r.promotional_reserved_amount),0),coalesce(sum(r.impulsa_reserved_amount),0)
 INTO rh,ph,ih FROM public.commission_reservations r WHERE r.project_id=NEW.project_id AND r.user_id=NEW.user_id AND r.status='open';
 rh:=rh+app_private.wallet_withdrawal_hold(NEW.project_id,NEW.user_id)+app_private.marketplace_cash_refund_hold(NEW.project_id,NEW.user_id); ih:=ih+app_private.wallet_withdrawal_hold(NEW.project_id,NEW.user_id);
 IF NEW.transaction_type='topup' THEN
  IF NEW.amount_delta<=0 OR NEW.source_type<>'topup' THEN RAISE EXCEPTION 'WALLET_SOURCE_INVALID_TOPUP'; END IF;
  SELECT * INTO tp FROM public.topups t WHERE t.project_id=NEW.project_id AND t.user_id=NEW.user_id AND t.id::text=NEW.source_id AND t.status='requested' AND t.amount=NEW.amount_delta AND t.currency=NEW.currency;
  IF NOT FOUND THEN RAISE EXCEPTION 'WALLET_SOURCE_TOPUP_NOT_VERIFIED'; END IF;
  repay:=least(db,NEW.amount_delta); NEW.debt_delta:=-repay; NEW.real_delta:=NEW.amount_delta-repay;
 ELSIF NEW.transaction_type='referral_credit' THEN
  IF NEW.amount_delta<=0 OR NEW.source_type NOT IN ('referral_reward','legacy_referral_transition') THEN RAISE EXCEPTION 'WALLET_SOURCE_INVALID_PROMOTIONAL_CREDIT'; END IF;
  NEW.promotional_delta:=NEW.amount_delta;
 ELSIF NEW.transaction_type='impulsa_credit' THEN
  PERFORM app_private.impulsa_validate_wallet_entry(NEW,rb);
  repay:=least(db,NEW.amount_delta); NEW.debt_delta:=-repay; NEW.real_delta:=NEW.amount_delta-repay; NEW.impulsa_delta:=NEW.real_delta;
 ELSIF NEW.transaction_type='commission' THEN
  debit:=-NEW.amount_delta;
  IF debit<=0 OR NEW.source_type<>'job_commission' THEN RAISE EXCEPTION 'WALLET_SOURCE_INVALID_COMMISSION'; END IF;
  SELECT * INTO cr FROM public.commission_reservations r WHERE r.project_id=NEW.project_id AND r.user_id=NEW.user_id AND r.job_id::text=NEW.source_id AND r.status='open' AND r.amount=debit;
  IF NOT FOUND OR db>0 THEN RAISE EXCEPTION 'WALLET_SOURCE_RESERVATION_NOT_FOUND_OR_DEBT'; END IF;
  NEW.real_delta:=-cr.real_reserved_amount; NEW.promotional_delta:=-cr.promotional_reserved_amount; NEW.impulsa_delta:=-cr.impulsa_reserved_amount;
  NEW.debt_delta:=cr.credit_reserved_amount;
  -- A confirmed topup/referral/earning received during the trip can cover
  -- more of the originally unfunded amount. Never take someone else's hold.
  rh:=rh-cr.real_reserved_amount; ph:=ph-cr.promotional_reserved_amount; ih:=ih-cr.impulsa_reserved_amount;
  repay:=least(NEW.debt_delta,pb-cr.promotional_reserved_amount-ph);
  NEW.promotional_delta:=NEW.promotional_delta-repay; NEW.debt_delta:=NEW.debt_delta-repay;
  repay:=least(NEW.debt_delta,rb-ib-(cr.real_reserved_amount-cr.impulsa_reserved_amount)-(rh-ih));
  NEW.real_delta:=NEW.real_delta-repay; NEW.debt_delta:=NEW.debt_delta-repay;
  repay:=least(NEW.debt_delta,ib-cr.impulsa_reserved_amount-ih);
  NEW.real_delta:=NEW.real_delta-repay; NEW.impulsa_delta:=NEW.impulsa_delta-repay; NEW.debt_delta:=NEW.debt_delta-repay;
  IF NEW.debt_delta>0 THEN NEW.debt_job_id:=cr.job_id; END IF;
 ELSIF NEW.transaction_type='reversal' THEN
  IF NEW.amount_delta<=0 OR NEW.source_type<>'job_commission_reversal' THEN RAISE EXCEPTION 'WALLET_SOURCE_INVALID_REVERSAL'; END IF;
  SELECT * INTO orig FROM public.wallet_transactions t WHERE t.id=(NEW.metadata->>'original_ledger_transaction_id')::uuid AND t.project_id=NEW.project_id AND t.user_id=NEW.user_id AND t.transaction_type='commission' AND t.source_id=NEW.source_id AND t.source_type='job_commission';
  IF NOT FOUND OR NEW.amount_delta<>-orig.amount_delta THEN RAISE EXCEPTION 'WALLET_SOURCE_REVERSAL_MISMATCH'; END IF;
  NEW.reversed_ledger_id:=orig.id; NEW.real_delta:=-orig.real_delta; NEW.promotional_delta:=-orig.promotional_delta; NEW.impulsa_delta:=-orig.impulsa_delta;
  IF orig.debt_delta>0 THEN
   outstanding:=app_private.wallet_debt_for_job(NEW.project_id,NEW.user_id,orig.debt_job_id);
   SELECT -coalesce(sum(x.debt_delta) FILTER(WHERE x.transaction_type IN ('topup','topup_reversal')),0),-coalesce(sum(x.debt_delta) FILTER(WHERE x.transaction_type='impulsa_credit'),0)
   INTO paid_cash,paid_impulsa FROM public.wallet_transactions x WHERE x.project_id=NEW.project_id AND x.user_id=NEW.user_id AND x.debt_job_id=orig.debt_job_id;
   IF outstanding<0 OR paid_cash<0 OR paid_impulsa<0 OR outstanding+paid_cash+paid_impulsa<>orig.debt_delta THEN RAISE EXCEPTION 'DEBT_REVERSAL_PROVENANCE_MISMATCH'; END IF;
   NEW.real_delta:=NEW.real_delta+paid_cash+paid_impulsa; NEW.impulsa_delta:=NEW.impulsa_delta+paid_impulsa; NEW.debt_delta:=-outstanding;
   IF outstanding>0 THEN NEW.debt_job_id:=orig.debt_job_id; END IF;
  END IF;
 ELSIF NEW.transaction_type='topup_reversal' THEN
  IF NEW.amount_delta>=0 OR NEW.source_type<>'topup_reversal' THEN RAISE EXCEPTION 'WALLET_SOURCE_INVALID_TOPUP_REVERSAL'; END IF;
  SELECT * INTO orig FROM public.wallet_transactions t WHERE t.id=(NEW.metadata->>'original_ledger_transaction_id')::uuid AND t.project_id=NEW.project_id AND t.user_id=NEW.user_id AND t.transaction_type='topup' AND t.source_type='topup' AND t.source_id=NEW.source_id;
  IF NOT FOUND OR NEW.amount_delta<>-orig.amount_delta THEN RAISE EXCEPTION 'WALLET_SOURCE_TOPUP_REVERSAL_MISMATCH'; END IF;
  IF EXISTS(SELECT 1 FROM app_private.marketplace_cash_refunds r WHERE r.project_id=NEW.project_id AND r.user_id=NEW.user_id AND r.topup_id::text=NEW.source_id AND r.status IN ('reserved','paying','paid')) THEN RAISE EXCEPTION 'TOPUP_HAS_CASH_REFUND' USING ERRCODE='22023'; END IF;
  NEW.reversed_ledger_id:=orig.id; NEW.real_delta:=NEW.amount_delta;
  IF orig.debt_delta<0 AND EXISTS(SELECT 1 FROM public.wallet_transactions c WHERE c.project_id=NEW.project_id AND c.user_id=NEW.user_id AND c.transaction_type='commission' AND c.debt_job_id=orig.debt_job_id AND NOT EXISTS(SELECT 1 FROM public.wallet_transactions rev WHERE rev.project_id=c.project_id AND rev.reversed_ledger_id=c.id)) THEN
   -- Never undo cash backing an already paid commercial reward or reopen a
   -- debt while a different ride/withdrawal is reserved. Explicit correction first.
   IF EXISTS(SELECT 1 FROM app_private.marketplace_impulsa_rewards q WHERE q.project_id=NEW.project_id AND q.job_id=orig.debt_job_id AND q.state IN ('credited','reversal_pending'))
   OR EXISTS(SELECT 1 FROM public.commission_reservations r WHERE r.project_id=NEW.project_id AND r.user_id=NEW.user_id AND r.status='open')
   OR app_private.wallet_withdrawal_hold(NEW.project_id,NEW.user_id)>0 THEN RAISE EXCEPTION 'DEBT_PAYMENT_CORRECTION_REQUIRES_RECONCILIATION' USING ERRCODE='22023'; END IF;
   NEW.debt_delta:=-orig.debt_delta; NEW.debt_job_id:=orig.debt_job_id; NEW.real_delta:=-orig.real_delta;
  END IF;
 ELSIF NEW.transaction_type='impulsa_reversal' THEN
  PERFORM app_private.impulsa_validate_wallet_entry(NEW,ib-ih);
  NEW.real_delta:=NEW.amount_delta; NEW.impulsa_delta:=NEW.amount_delta; NEW.reversed_ledger_id:=(NEW.metadata->>'original_ledger_transaction_id')::uuid;
 ELSIF NEW.transaction_type='impulsa_withdrawal' THEN
  SELECT * INTO wd FROM app_private.marketplace_impulsa_withdrawals w WHERE w.id::text=NEW.source_id AND w.project_id=NEW.project_id AND w.user_id=NEW.user_id AND w.status='requested';
  IF NOT FOUND OR NEW.source_type<>'impulsa_withdrawal' OR NEW.amount_delta<>-wd.amount OR db<>0 OR NEW.actor_id IS NULL OR EXISTS(SELECT 1 FROM app_private.marketplace_impulsa_rewards q WHERE q.project_id=NEW.project_id AND q.promoter_user_id=NEW.user_id AND q.state='reversal_pending') THEN RAISE EXCEPTION 'IMPULSA_WITHDRAWAL_INVALID' USING ERRCODE='22023'; END IF;
  NEW.real_delta:=NEW.amount_delta; NEW.impulsa_delta:=NEW.amount_delta; rh:=rh-wd.amount; ih:=ih-wd.amount;
 ELSIF NEW.transaction_type='cash_refund' THEN
  PERFORM app_private.require_project_permission(NEW.project_id,'payments.manage');
  PERFORM app_private.require_project_permission(NEW.project_id,'payments.correct');
  SELECT * INTO rf FROM app_private.marketplace_cash_refunds r WHERE r.project_id=NEW.project_id AND r.user_id=NEW.user_id AND r.id::text=NEW.source_id AND r.status='paying';
  IF NOT FOUND OR NEW.source_type<>'cash_refund' OR NEW.amount_delta<>-rf.amount OR NEW.idempotency_key<>rf.id OR NEW.actor_id IS DISTINCT FROM auth.uid() OR nullif(btrim(NEW.metadata->>'payment_reference'),'') IS NULL THEN RAISE EXCEPTION 'CASH_REFUND_LEDGER_INVALID' USING ERRCODE='22023'; END IF;
  NEW.real_delta:=NEW.amount_delta; rh:=rh-rf.amount;
 ELSE RAISE EXCEPTION 'WALLET_SOURCE_UNCLASSIFIED_TRANSACTION' USING ERRCODE='22023'; END IF;
 IF NEW.debt_delta<0 AND NEW.debt_job_id IS NULL THEN NEW.debt_job_id:=app_private.wallet_open_debt_job(NEW.project_id,NEW.user_id); END IF;
 IF NEW.debt_delta<>0 AND NEW.debt_job_id IS NULL THEN RAISE EXCEPTION 'DEBT_ORIGIN_REQUIRED'; END IF;
 IF NEW.real_delta+NEW.promotional_delta-NEW.debt_delta<>NEW.amount_delta OR db+NEW.debt_delta<0 OR rb+NEW.real_delta<rh OR pb+NEW.promotional_delta<ph OR ib+NEW.impulsa_delta<ih OR rb+NEW.real_delta-ib-NEW.impulsa_delta<rh-ih THEN RAISE EXCEPTION 'WALLET_SOURCE_NEGATIVE_OR_RESERVED' USING ERRCODE='22023'; END IF;
 RETURN NEW;
END $function$;
-- Funds attributable to a confirmed real topup, excluding other holds and Impulsa.
CREATE FUNCTION app_private.marketplace_cash_refund_eligible(pid uuid, tid uuid) RETURNS numeric
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE tp public.topups%ROWTYPE; principal numeric; used_amount numeric; b record;
BEGIN
 SELECT * INTO tp FROM public.topups WHERE project_id=pid AND id=tid AND status='confirmed' AND currency='CUP';
 IF NOT FOUND THEN RETURN 0; END IF;
 SELECT t.real_delta INTO principal FROM public.wallet_transactions t WHERE t.project_id=pid AND t.user_id=tp.user_id AND t.id=tp.ledger_transaction_id AND t.transaction_type='topup' AND t.source_type='topup' AND t.source_id=tid::text;
 IF NOT FOUND OR principal<=0 OR EXISTS(SELECT 1 FROM public.marketplace_topup_reversals r WHERE r.project_id=pid AND r.topup_id=tid)
 OR EXISTS(SELECT 1 FROM public.wallet_transactions t WHERE t.project_id=pid AND t.user_id=tp.user_id AND t.transaction_type='topup_reversal' AND t.source_id=tid::text)
 OR app_private.wallet_debt(pid,tp.user_id)<>0 THEN RETURN 0; END IF;
 SELECT coalesce(sum(amount),0) INTO used_amount FROM app_private.marketplace_cash_refunds WHERE project_id=pid AND topup_id=tid AND status IN ('reserved','paying','paid');
 SELECT * INTO b FROM app_private.marketplace_wallet_source_balances(pid,tp.user_id);
 RETURN greatest(0,least(principal-used_amount,b.real_available_balance-app_private.wallet_impulsa_available(pid,tp.user_id)));
END $$;
REVOKE ALL ON FUNCTION app_private.marketplace_cash_refund_eligible(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
-- All mutations acquire the same wallet row lock as the existing ledger.
CREATE FUNCTION app_private.admin_create_cash_refund_v1(pid uuid,tid uuid,amt numeric,why text,evidence text,req_key uuid) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid; uid uuid; rf app_private.marketplace_cash_refunds%ROWTYPE;
BEGIN
 actor:=app_private.require_project_permission(pid,'payments.manage');
 PERFORM app_private.require_project_permission(pid,'payments.correct');
 IF NOT EXISTS(SELECT 1 FROM public.projects WHERE id=pid AND slug='tuktuk-control') THEN RAISE EXCEPTION 'CASH_REFUND_INVALID_PROJECT'; END IF;
 IF req_key IS NULL OR amt IS NULL OR amt<=0 OR amt>100000000 OR amt<>round(amt,2) OR nullif(btrim(why),'') IS NULL OR length(why)>500 OR nullif(btrim(evidence),'') IS NULL OR length(evidence)>500 THEN RAISE EXCEPTION 'CASH_REFUND_INVALID_REQUEST' USING ERRCODE='22023'; END IF;
 SELECT user_id INTO uid FROM public.topups WHERE project_id=pid AND id=tid;
 IF NOT FOUND THEN RAISE EXCEPTION 'CASH_REFUND_TOPUP_NOT_FOUND'; END IF;
 PERFORM 1 FROM public.wallets WHERE project_id=pid AND user_id=uid FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'WALLET_NOT_FOUND'; END IF;
 SELECT * INTO rf FROM app_private.marketplace_cash_refunds WHERE project_id=pid AND request_key=req_key;
 IF FOUND THEN
  IF rf.topup_id<>tid OR rf.amount<>amt OR rf.reason<>btrim(why) OR rf.evidence_note<>btrim(evidence) THEN RAISE EXCEPTION 'IDEMPOTENCY_KEY_REUSED_WITH_DIFFERENT_OPERATION'; END IF;
  RETURN to_jsonb(rf)-'request_key';
 END IF;
 IF app_private.marketplace_cash_refund_eligible(pid,tid)<amt THEN RAISE EXCEPTION 'CASH_REFUND_INSUFFICIENT_AVAILABLE' USING ERRCODE='22023'; END IF;
 INSERT INTO app_private.marketplace_cash_refunds(project_id,user_id,topup_id,amount,request_key,reason,evidence_note,created_by,updated_by)
 VALUES(pid,uid,tid,amt,req_key,btrim(why),btrim(evidence),actor,actor) RETURNING * INTO rf;
 INSERT INTO app_private.marketplace_cash_refund_events(refund_id,actor_id,action,to_status,note) VALUES(rf.id,actor,'request','requested',btrim(why));
 RETURN to_jsonb(rf)-'request_key';
END $$;
CREATE FUNCTION app_private.admin_act_cash_refund_v1(pid uuid,rid uuid,expected integer,action_name text,note text,bank_ref text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid; uid uuid; rf app_private.marketplace_cash_refunds%ROWTYPE; next_status text; tx uuid; ref text:=nullif(btrim(bank_ref),'');
BEGIN
 actor:=app_private.require_project_permission(pid,'payments.manage');
 PERFORM app_private.require_project_permission(pid,'payments.correct');
 IF NOT EXISTS(SELECT 1 FROM public.projects WHERE id=pid AND slug='tuktuk-control') THEN RAISE EXCEPTION 'CASH_REFUND_INVALID_PROJECT'; END IF;
 IF expected IS NULL OR nullif(btrim(note),'') IS NULL OR length(note)>500 OR length(coalesce(ref,''))>120 THEN RAISE EXCEPTION 'CASH_REFUND_INVALID_ACTION' USING ERRCODE='22023'; END IF;
 SELECT user_id INTO uid FROM app_private.marketplace_cash_refunds WHERE project_id=pid AND id=rid;
 IF NOT FOUND THEN RAISE EXCEPTION 'CASH_REFUND_NOT_FOUND'; END IF;
 PERFORM 1 FROM public.wallets WHERE project_id=pid AND user_id=uid FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'WALLET_NOT_FOUND'; END IF;
 SELECT * INTO rf FROM app_private.marketplace_cash_refunds WHERE project_id=pid AND id=rid FOR UPDATE;
 IF action_name='confirm_paid' AND rf.status='paid' AND lower(rf.payment_reference)=lower(ref) THEN RETURN to_jsonb(rf)-'request_key'; END IF;
 IF rf.version<>expected THEN RAISE EXCEPTION 'CASH_REFUND_CHANGED' USING ERRCODE='40001'; END IF;
 IF action_name='approve' AND rf.status='requested' THEN
  IF app_private.marketplace_cash_refund_eligible(pid,rf.topup_id)<rf.amount THEN RAISE EXCEPTION 'CASH_REFUND_INSUFFICIENT_AVAILABLE' USING ERRCODE='22023'; END IF;
  next_status:='reserved';
 ELSIF action_name='start_payment' AND rf.status='reserved' THEN next_status:='paying';
 ELSIF action_name='cancel' AND rf.status IN ('requested','reserved') THEN next_status:='cancelled';
 ELSIF action_name='reconcile_not_sent' AND rf.status='paying' THEN next_status:='cancelled';
 ELSIF action_name='confirm_paid' AND rf.status='paying' THEN
  IF ref IS NULL THEN RAISE EXCEPTION 'CASH_REFUND_REFERENCE_REQUIRED' USING ERRCODE='22023'; END IF;
  -- Reference only: no card/account numbers or credentials.
  IF EXISTS(SELECT 1 FROM app_private.marketplace_cash_refunds x WHERE x.project_id=pid AND x.status='paid' AND lower(x.payment_reference)=lower(ref))
  OR EXISTS(SELECT 1 FROM app_private.marketplace_impulsa_withdrawals x WHERE x.project_id=pid AND x.status='paid' AND lower(btrim(x.payment_reference))=lower(ref)) THEN RAISE EXCEPTION 'CASH_REFUND_DUPLICATE_REFERENCE' USING ERRCODE='23505'; END IF;
  INSERT INTO public.wallet_transactions(project_id,user_id,currency,transaction_type,amount_delta,balance_after,source_type,source_id,idempotency_key,actor_id,metadata)
  VALUES(pid,uid,'CUP','cash_refund',-rf.amount,app_private.marketplace_wallet_total_balance(pid,uid)-rf.amount,'cash_refund',rf.id::text,rf.id,actor,jsonb_build_object('payment_reference',ref,'topup_id',rf.topup_id))
  RETURNING id INTO tx;
  next_status:='paid';
 ELSE RAISE EXCEPTION 'CASH_REFUND_INVALID_TRANSITION' USING ERRCODE='22023';
 END IF;
 IF next_status<>'paid' AND ref IS NOT NULL THEN RAISE EXCEPTION 'CASH_REFUND_UNEXPECTED_REFERENCE' USING ERRCODE='22023'; END IF;
 INSERT INTO app_private.marketplace_cash_refund_events(refund_id,actor_id,action,from_status,to_status,note)
 VALUES(rf.id,actor,action_name,rf.status,next_status,btrim(note));
 UPDATE app_private.marketplace_cash_refunds SET status=next_status,version=version+1,updated_at=now(),updated_by=actor,
  payment_reference=CASE WHEN next_status='paid' THEN ref ELSE NULL END,
  paid_at=CASE WHEN next_status='paid' THEN now() ELSE NULL END,
  ledger_transaction_id=tx WHERE id=rf.id RETURNING * INTO rf;
 RETURN to_jsonb(rf)-'request_key';
END $$;
CREATE FUNCTION app_private.admin_list_cash_refunds_v1(pid uuid,search_term text,topup_offset integer,refund_offset integer) RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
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
 'refunds',coalesce((SELECT jsonb_agg(to_jsonb(r)-'request_key'||jsonb_build_object('events',coalesce((SELECT jsonb_agg(to_jsonb(e) ORDER BY e.id) FROM app_private.marketplace_cash_refund_events e WHERE e.refund_id=r.id),'[]'::jsonb)) ORDER BY r.created_at DESC,r.id) FROM (
 SELECT r.*,p.display_name FROM app_private.marketplace_cash_refunds r LEFT JOIN public.profiles p ON p.id=r.user_id
 WHERE r.project_id=pid AND (q='' OR p.display_name ILIKE '%'||q||'%' OR r.id::text=q OR r.topup_id::text=q) ORDER BY r.created_at DESC,r.id LIMIT 51 OFFSET refund_offset
 ) r),'[]'::jsonb));
END $$;
-- Private definer implementations; exposed RPCs are invoker-only.
REVOKE ALL ON FUNCTION app_private.admin_create_cash_refund_v1(uuid,uuid,numeric,text,text,uuid),app_private.admin_act_cash_refund_v1(uuid,uuid,integer,text,text,text),app_private.admin_list_cash_refunds_v1(uuid,text,integer,integer) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION app_private.admin_create_cash_refund_v1(uuid,uuid,numeric,text,text,uuid),app_private.admin_act_cash_refund_v1(uuid,uuid,integer,text,text,text),app_private.admin_list_cash_refunds_v1(uuid,text,integer,integer) TO authenticated;
CREATE FUNCTION public.admin_create_cash_refund_v1(target_project_id uuid,target_topup_id uuid,target_amount numeric,target_reason text,target_evidence text,target_key uuid) RETURNS jsonb
 LANGUAGE sql SECURITY INVOKER SET search_path='' AS $$ SELECT app_private.admin_create_cash_refund_v1($1,$2,$3,$4,$5,$6) $$;
CREATE FUNCTION public.admin_act_cash_refund_v1(target_project_id uuid,target_id uuid,target_version integer,target_action text,target_note text,target_reference text) RETURNS jsonb
 LANGUAGE sql SECURITY INVOKER SET search_path='' AS $$ SELECT app_private.admin_act_cash_refund_v1($1,$2,$3,$4,$5,$6) $$;
CREATE FUNCTION public.admin_list_cash_refunds_v1(target_project_id uuid,target_search text,target_topup_offset integer,target_refund_offset integer) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$ SELECT app_private.admin_list_cash_refunds_v1($1,$2,$3,$4) $$;
REVOKE ALL ON FUNCTION public.admin_create_cash_refund_v1(uuid,uuid,numeric,text,text,uuid),public.admin_act_cash_refund_v1(uuid,uuid,integer,text,text,text),public.admin_list_cash_refunds_v1(uuid,text,integer,integer) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.admin_create_cash_refund_v1(uuid,uuid,numeric,text,text,uuid),public.admin_act_cash_refund_v1(uuid,uuid,integer,text,text,text),public.admin_list_cash_refunds_v1(uuid,text,integer,integer) TO authenticated;
COMMIT;
