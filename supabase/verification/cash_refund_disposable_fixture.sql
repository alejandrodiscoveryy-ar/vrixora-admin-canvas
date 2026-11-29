\set ON_ERROR_STOP on
-- Disposable synthetic Postgres database ONLY. No hosted connection.
CREATE ROLE anon; CREATE ROLE authenticated; CREATE ROLE service_role;
CREATE SCHEMA auth; CREATE SCHEMA app_private;
GRANT USAGE ON SCHEMA app_private TO authenticated;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
CREATE FUNCTION app_private.require_project_permission(uuid,text) RETURNS uuid LANGUAGE plpgsql AS $$
BEGIN
 IF auth.uid() IS DISTINCT FROM '90000000-0000-0000-0000-000000000001'::uuid OR $1 IS DISTINCT FROM '10000000-0000-0000-0000-000000000001'::uuid THEN RAISE EXCEPTION 'ACCESS_DENIED' USING ERRCODE='42501'; END IF;
 RETURN auth.uid();
END $$;
CREATE TABLE public.projects(id uuid PRIMARY KEY,slug text UNIQUE);
CREATE TABLE public.profiles(id uuid PRIMARY KEY,display_name text);
CREATE TABLE public.wallets(project_id uuid,user_id uuid,currency text NOT NULL DEFAULT 'CUP',PRIMARY KEY(project_id,user_id));
CREATE TABLE public.wallet_transactions(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), project_id uuid NOT NULL,user_id uuid NOT NULL,currency text NOT NULL,
 transaction_type text NOT NULL,amount_delta numeric NOT NULL,balance_after numeric NOT NULL,source_type text NOT NULL,source_id text NOT NULL,
 idempotency_key uuid NOT NULL,actor_id uuid,metadata jsonb NOT NULL DEFAULT '{}',real_delta numeric NOT NULL DEFAULT 0,
 promotional_delta numeric NOT NULL DEFAULT 0,impulsa_delta numeric NOT NULL DEFAULT 0,debt_delta numeric NOT NULL DEFAULT 0,debt_job_id uuid,
 reversed_ledger_id uuid,created_at timestamptz DEFAULT now(),
 UNIQUE(project_id,user_id,id), UNIQUE(project_id,idempotency_key),UNIQUE(project_id,source_type,source_id,transaction_type),
 FOREIGN KEY(project_id,user_id) REFERENCES public.wallets(project_id,user_id),
 CONSTRAINT wallet_transactions_amount_delta_check CHECK ((amount_delta <> (0)::numeric)),
CONSTRAINT wallet_transactions_commercial_subset_check CHECK ((((real_delta >= (0)::numeric) AND ((impulsa_delta >= (0)::numeric) AND (impulsa_delta <= real_delta))) OR ((real_delta <= (0)::numeric) AND ((impulsa_delta >= real_delta) AND (impulsa_delta <= (0)::numeric))))),
CONSTRAINT wallet_transactions_currency_check CHECK ((currency = 'CUP'::text)),
CONSTRAINT wallet_transactions_debt_provenance_check CHECK (((debt_delta <> (0)::numeric) = (debt_job_id IS NOT NULL))),
CONSTRAINT wallet_transactions_metadata_check CHECK ((jsonb_typeof(metadata) = 'object'::text)),
CONSTRAINT wallet_transactions_source_id_check CHECK ((btrim(source_id) <> ''::text)),
CONSTRAINT wallet_transactions_source_sign_check CHECK ((((transaction_type = 'topup'::text) AND (amount_delta > (0)::numeric) AND (real_delta >= (0)::numeric) AND (promotional_delta = (0)::numeric) AND (debt_delta <= (0)::numeric) AND (impulsa_delta = (0)::numeric) AND (reversed_ledger_id IS NULL)) OR ((transaction_type = 'referral_credit'::text) AND (promotional_delta > (0)::numeric) AND (real_delta = (0)::numeric) AND (debt_delta = (0)::numeric) AND (reversed_ledger_id IS NULL)) OR ((transaction_type = 'commission'::text) AND (amount_delta < (0)::numeric) AND (real_delta <= (0)::numeric) AND (promotional_delta <= (0)::numeric) AND (debt_delta >= (0)::numeric) AND (reversed_ledger_id IS NULL)) OR ((transaction_type = 'reversal'::text) AND (amount_delta > (0)::numeric) AND (real_delta >= (0)::numeric) AND (promotional_delta >= (0)::numeric) AND (debt_delta <= (0)::numeric) AND (reversed_ledger_id IS NOT NULL)) OR ((transaction_type = 'topup_reversal'::text) AND (amount_delta < (0)::numeric) AND (real_delta <= (0)::numeric) AND (promotional_delta = (0)::numeric) AND (debt_delta >= (0)::numeric) AND (impulsa_delta = (0)::numeric) AND (reversed_ledger_id IS NOT NULL)) OR ((transaction_type = 'impulsa_credit'::text) AND (amount_delta > (0)::numeric) AND (real_delta >= (0)::numeric) AND (promotional_delta = (0)::numeric) AND (debt_delta <= (0)::numeric) AND (impulsa_delta = real_delta) AND (reversed_ledger_id IS NULL)) OR ((transaction_type = 'impulsa_reversal'::text) AND (amount_delta < (0)::numeric) AND (real_delta < (0)::numeric) AND (promotional_delta = (0)::numeric) AND (debt_delta = (0)::numeric) AND (impulsa_delta = real_delta) AND (reversed_ledger_id IS NOT NULL)) OR ((transaction_type = 'impulsa_withdrawal'::text) AND (amount_delta < (0)::numeric) AND (real_delta < (0)::numeric) AND (promotional_delta = (0)::numeric) AND (debt_delta = (0)::numeric) AND (impulsa_delta = real_delta) AND (reversed_ledger_id IS NULL)))),
CONSTRAINT wallet_transactions_source_sum_check CHECK ((((real_delta + promotional_delta) - debt_delta) = amount_delta)),
CONSTRAINT wallet_transactions_source_type_check CHECK ((btrim(source_type) <> ''::text)),
CONSTRAINT wallet_transactions_transaction_type_check CHECK ((transaction_type = ANY (ARRAY['topup'::text, 'commission'::text, 'adjustment'::text, 'reversal'::text, 'referral_credit'::text, 'topup_reversal'::text, 'impulsa_credit'::text, 'impulsa_reversal'::text, 'impulsa_withdrawal'::text])))
);
CREATE TABLE public.topups(id uuid PRIMARY KEY,project_id uuid,user_id uuid,status text,amount numeric,currency text,ledger_transaction_id uuid,confirmed_at timestamptz,UNIQUE(project_id,user_id,id));
CREATE TABLE public.marketplace_topup_reversals(project_id uuid,topup_id uuid);
CREATE TABLE public.commission_reservations(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),project_id uuid,user_id uuid,job_id uuid,status text,amount numeric,real_reserved_amount numeric DEFAULT 0,promotional_reserved_amount numeric DEFAULT 0,credit_reserved_amount numeric DEFAULT 0,impulsa_reserved_amount numeric DEFAULT 0);
CREATE TABLE app_private.marketplace_impulsa_withdrawals(id uuid PRIMARY KEY,project_id uuid,user_id uuid,amount numeric,status text,payment_reference text);
CREATE TABLE app_private.marketplace_impulsa_rewards(project_id uuid,job_id uuid,promoter_user_id uuid,state text);
-- Functions only needed in unrelated commission debt reversal/Impulsa validation branches.
-- Test fails if unexpected debt path is invoked.
CREATE FUNCTION app_private.wallet_debt_for_job(uuid,uuid,uuid) RETURNS numeric LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'UNEXPECTED_FIXTURE_DEBT_BRANCH'; END $$;
CREATE FUNCTION app_private.wallet_open_debt_job(uuid,uuid) RETURNS uuid LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'UNEXPECTED_FIXTURE_DEBT_BRANCH'; END $$;
CREATE FUNCTION app_private.impulsa_validate_wallet_entry(public.wallet_transactions,numeric) RETURNS void LANGUAGE plpgsql AS $$ BEGIN
 IF ($1).source_type<>'fixture_impulsa' THEN RAISE EXCEPTION 'UNEXPECTED_FIXTURE_IMPULSA_BRANCH'; END IF;
END $$;
CREATE OR REPLACE FUNCTION app_private.wallet_withdrawal_hold(pid uuid, uid uuid)
 RETURNS numeric
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT coalesce(sum(w.amount),0) FROM app_private.marketplace_impulsa_withdrawals w WHERE w.project_id=pid AND w.user_id=uid AND w.status='requested'
$function$;
CREATE OR REPLACE FUNCTION app_private.wallet_impulsa_balance(pid uuid, uid uuid)
 RETURNS numeric
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT coalesce(sum(t.impulsa_delta),0) FROM public.wallet_transactions t WHERE t.project_id=pid AND t.user_id=uid
$function$;
CREATE OR REPLACE FUNCTION app_private.wallet_impulsa_available(pid uuid, uid uuid)
 RETURNS numeric
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT app_private.wallet_impulsa_balance(pid,uid)
 - coalesce((SELECT sum(r.impulsa_reserved_amount) FROM public.commission_reservations r WHERE r.project_id=pid AND r.user_id=uid AND r.status='open'),0)
 - app_private.wallet_withdrawal_hold(pid,uid)
$function$;
CREATE OR REPLACE FUNCTION app_private.wallet_debt(pid uuid, uid uuid)
 RETURNS numeric
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT coalesce(sum(t.debt_delta),0) FROM public.wallet_transactions t WHERE t.project_id=pid AND t.user_id=uid
$function$;
CREATE OR REPLACE FUNCTION app_private.marketplace_wallet_total_balance(target_project_id uuid, target_user_id uuid)
 RETURNS numeric
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select coalesce(sum(transaction.amount_delta), 0)::numeric
  from public.wallet_transactions transaction
  where transaction.project_id = target_project_id and transaction.user_id = target_user_id;
$function$;
CREATE OR REPLACE FUNCTION app_private.marketplace_wallet_reserved_balance(target_project_id uuid, target_user_id uuid)
 RETURNS numeric
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT coalesce(sum(r.amount),0)+app_private.wallet_withdrawal_hold(target_project_id,target_user_id)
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
 rh:=rh+app_private.wallet_withdrawal_hold(target_project_id,target_user_id);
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
DECLARE wc text; rb numeric; pb numeric; ib numeric; db numeric; tb numeric; debit numeric; orig public.wallet_transactions%ROWTYPE; cr public.commission_reservations%ROWTYPE; tp public.topups%ROWTYPE; wd app_private.marketplace_impulsa_withdrawals%ROWTYPE;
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
 rh:=rh+app_private.wallet_withdrawal_hold(NEW.project_id,NEW.user_id); ih:=ih+app_private.wallet_withdrawal_hold(NEW.project_id,NEW.user_id);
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
 ELSE RAISE EXCEPTION 'WALLET_SOURCE_UNCLASSIFIED_TRANSACTION' USING ERRCODE='22023'; END IF;
 IF NEW.debt_delta<0 AND NEW.debt_job_id IS NULL THEN NEW.debt_job_id:=app_private.wallet_open_debt_job(NEW.project_id,NEW.user_id); END IF;
 IF NEW.debt_delta<>0 AND NEW.debt_job_id IS NULL THEN RAISE EXCEPTION 'DEBT_ORIGIN_REQUIRED'; END IF;
 IF NEW.real_delta+NEW.promotional_delta-NEW.debt_delta<>NEW.amount_delta OR db+NEW.debt_delta<0 OR rb+NEW.real_delta<rh OR pb+NEW.promotional_delta<ph OR ib+NEW.impulsa_delta<ih OR rb+NEW.real_delta-ib-NEW.impulsa_delta<rh-ih THEN RAISE EXCEPTION 'WALLET_SOURCE_NEGATIVE_OR_RESERVED' USING ERRCODE='22023'; END IF;
 RETURN NEW;
END $function$;
CREATE TRIGGER wallet_transactions_classify_sources BEFORE INSERT ON public.wallet_transactions FOR EACH ROW EXECUTE FUNCTION app_private.marketplace_classify_wallet_transaction();
\i docs/security/tuktuk-cash-refund-engine-candidate.sql

CREATE FUNCTION pg_temp.assert_true(b boolean, msg text) RETURNS void LANGUAGE plpgsql AS $$ BEGIN IF b IS DISTINCT FROM true THEN RAISE EXCEPTION 'REFUND TEST FAILED: %',msg; END IF; END $$;
CREATE FUNCTION pg_temp.seed_topup(pid uuid,uid uuid,amt numeric) RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE tid uuid:=gen_random_uuid(); tx uuid;
BEGIN
 INSERT INTO public.wallets VALUES(pid,uid,'CUP') ON CONFLICT DO NOTHING;
 INSERT INTO public.topups(id,project_id,user_id,status,amount,currency) VALUES(tid,pid,uid,'requested',amt,'CUP');
 INSERT INTO public.wallet_transactions(project_id,user_id,currency,transaction_type,amount_delta,balance_after,source_type,source_id,idempotency_key)
 VALUES(pid,uid,'CUP','topup',amt,app_private.marketplace_wallet_total_balance(pid,uid)+amt,'topup',tid::text,gen_random_uuid()) RETURNING id INTO tx;
 UPDATE public.topups SET status='confirmed',confirmed_at=now(),ledger_transaction_id=tx WHERE id=tid;
 RETURN tid;
END $$;
CREATE FUNCTION pg_temp.refund_request(pid uuid,tid uuid,amt numeric,k uuid DEFAULT gen_random_uuid()) RETURNS jsonb LANGUAGE sql AS $$
 SELECT public.admin_create_cash_refund_v1(pid,tid,amt,'Solicitud voluntaria de prueba','Constancia sintética',k)
$$;
CREATE FUNCTION pg_temp.refund_action(pid uuid,rid uuid,ver integer,act text,ref text DEFAULT NULL) RETURNS jsonb LANGUAGE sql AS $$
 SELECT public.admin_act_cash_refund_v1(pid,rid,ver,act,'Constancia sintética',ref)
$$;
INSERT INTO public.projects VALUES('10000000-0000-0000-0000-000000000001','tuktuk-control'),('10000000-0000-0000-0000-000000000002','other');
INSERT INTO public.profiles VALUES('20000000-0000-0000-0000-000000000001','Conductor sintético A'),('20000000-0000-0000-0000-000000000002','Conductor sintético B');
DO $test$
DECLARE pid uuid:='10000000-0000-0000-0000-000000000001'; other_pid uuid:='10000000-0000-0000-0000-000000000002';
 admin uuid:='90000000-0000-0000-0000-000000000001'; u1 uuid:='20000000-0000-0000-0000-000000000001'; u2 uuid:='20000000-0000-0000-0000-000000000002';
 t1 uuid; t2 uuid; t3 uuid; t4 uuid; other_t uuid; r1 uuid; r2 uuid; r3 uuid; r4 uuid; k uuid:=gen_random_uuid(); b record; s jsonb; orig uuid;
BEGIN
 PERFORM set_config('request.jwt.claim.sub',admin::text,true);
 t1:=pg_temp.seed_topup(pid,u1,1000); t2:=pg_temp.seed_topup(pid,u1,1000); t3:=pg_temp.seed_topup(pid,u2,1000); t4:=pg_temp.seed_topup(pid,u2,300);
 other_t:=pg_temp.seed_topup(other_pid,u1,999);
 INSERT INTO public.wallet_transactions(project_id,user_id,currency,transaction_type,amount_delta,balance_after,source_type,source_id,idempotency_key)
 VALUES(pid,u1,'CUP','referral_credit',100,2100,'referral_reward',gen_random_uuid()::text,gen_random_uuid());
 INSERT INTO public.wallet_transactions(project_id,user_id,currency,transaction_type,amount_delta,balance_after,source_type,source_id,idempotency_key)
 VALUES(pid,u1,'CUP','impulsa_credit',500,2600,'fixture_impulsa',gen_random_uuid()::text,gen_random_uuid());
 PERFORM pg_temp.assert_true(app_private.marketplace_cash_refund_eligible(pid,t1)=1000,'eligible principal excludes Impulsa and promo');
 s:=pg_temp.refund_request(pid,t1,600,k); r1:=(s->>'id')::uuid;
 PERFORM pg_temp.assert_true((pg_temp.refund_request(pid,t1,600,k)->>'id')::uuid=r1,'request idempotency');
 BEGIN PERFORM pg_temp.refund_request(pid,t1,601,k); RAISE EXCEPTION 'idempotency misuse accepted'; EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'IDEMPOTENCY_KEY_REUSED_WITH_DIFFERENT_OPERATION' THEN RAISE; END IF; END;
 r2:=(pg_temp.refund_request(pid,t1,700)->>'id')::uuid;
 PERFORM pg_temp.refund_action(pid,r1,1,'approve');
 PERFORM pg_temp.assert_true(app_private.marketplace_cash_refund_hold(pid,u1)=600,'approval reserves funds');
 SELECT * INTO b FROM app_private.marketplace_wallet_source_balances(pid,u1);
 PERFORM pg_temp.assert_true(b.real_reserved_balance=600 AND b.real_available_balance=1900 AND b.promotional_balance=100 AND app_private.wallet_impulsa_available(pid,u1)=500,'cash reservation does not consume Impulsa or promotion');
 BEGIN PERFORM pg_temp.refund_action(pid,r2,1,'approve'); RAISE EXCEPTION 'overlapping reservation accepted'; EXCEPTION WHEN SQLSTATE '22023' THEN NULL; END;
 PERFORM pg_temp.refund_action(pid,r2,1,'cancel');
 PERFORM pg_temp.refund_action(pid,r1,2,'start_payment');
 PERFORM pg_temp.assert_true(app_private.marketplace_wallet_total_balance(pid,u1)=2600,'transfer initiation does not debit');
 BEGIN PERFORM pg_temp.refund_action(pid,r1,3,'cancel'); RAISE EXCEPTION 'unreconciled cancellation accepted'; EXCEPTION WHEN SQLSTATE '22023' THEN NULL; END;
 PERFORM pg_temp.refund_action(pid,r1,3,'confirm_paid','REF-TEST-1');
 PERFORM pg_temp.refund_action(pid,r1,3,'confirm_paid','ref-test-1');
 PERFORM pg_temp.assert_true((SELECT count(*)=1 FROM public.wallet_transactions WHERE transaction_type='cash_refund' AND source_id=r1::text),'paid idempotency');
 PERFORM pg_temp.assert_true((SELECT real_delta=-600 AND promotional_delta=0 AND impulsa_delta=0 FROM public.wallet_transactions WHERE transaction_type='cash_refund' AND source_id=r1::text),'debit only real cash');
 PERFORM pg_temp.assert_true(app_private.marketplace_cash_refund_hold(pid,u1)=0 AND app_private.marketplace_wallet_total_balance(pid,u1)=2000 AND app_private.marketplace_cash_refund_eligible(pid,t1)=400,'paid releases hold and subtracts principal');
 SELECT ledger_transaction_id INTO orig FROM public.topups WHERE id=t1;
 BEGIN
 INSERT INTO public.wallet_transactions(project_id,user_id,currency,transaction_type,amount_delta,balance_after,source_type,source_id,idempotency_key,metadata)
 VALUES(pid,u1,'CUP','topup_reversal',-1000,1000,'topup_reversal',t1::text,gen_random_uuid(),jsonb_build_object('original_ledger_transaction_id',orig));
 RAISE EXCEPTION 'reversal of refunded topup accepted';
 EXCEPTION WHEN SQLSTATE '22023' THEN NULL; END;
 r3:=(pg_temp.refund_request(pid,t3,800)->>'id')::uuid;
 PERFORM pg_temp.refund_action(pid,r3,1,'approve'); PERFORM pg_temp.refund_action(pid,r3,2,'start_payment');
 BEGIN PERFORM pg_temp.refund_action(pid,r3,3,'confirm_paid','REF-TEST-1'); RAISE EXCEPTION 'duplicate reference accepted'; EXCEPTION WHEN unique_violation THEN NULL; END;
 PERFORM pg_temp.assert_true(app_private.marketplace_cash_refund_hold(pid,u2)=800,'failed confirmation preserves hold');
 PERFORM pg_temp.refund_action(pid,r3,3,'reconcile_not_sent');
 PERFORM pg_temp.assert_true(app_private.marketplace_cash_refund_hold(pid,u2)=0,'verified failure releases hold');
 INSERT INTO public.commission_reservations(project_id,user_id,job_id,status,amount,real_reserved_amount) VALUES(pid,u2,gen_random_uuid(),'open',900,900);
 PERFORM pg_temp.assert_true(app_private.marketplace_cash_refund_eligible(pid,t3)=400,'existing ride reserve protects cash');
 r4:=(pg_temp.refund_request(pid,t3,400)->>'id')::uuid;
 PERFORM pg_temp.refund_action(pid,r4,1,'approve');
 PERFORM pg_temp.assert_true(app_private.marketplace_cash_refund_eligible(pid,t4)=0,'other topup cannot spend a refund reserve');
 PERFORM pg_temp.refund_action(pid,r4,2,'cancel');
 UPDATE public.commission_reservations SET status='cancelled' WHERE project_id=pid AND user_id=u2;
 SELECT ledger_transaction_id INTO orig FROM public.topups WHERE id=t4;
 INSERT INTO public.wallet_transactions(project_id,user_id,currency,transaction_type,amount_delta,balance_after,source_type,source_id,idempotency_key,metadata)
 VALUES(pid,u2,'CUP','topup_reversal',-300,1000,'topup_reversal',t4::text,gen_random_uuid(),jsonb_build_object('original_ledger_transaction_id',orig));
 INSERT INTO public.marketplace_topup_reversals VALUES(pid,t4);
 PERFORM pg_temp.assert_true(app_private.marketplace_cash_refund_eligible(pid,t4)=0,'reverted topup excluded');
 s:=public.admin_list_cash_refunds_v1(pid,'',0,0);
 PERFORM pg_temp.assert_true(jsonb_array_length(s->'topups')=3 AND jsonb_array_length(s->'refunds')=4,'paged admin listing and audit');
 PERFORM pg_temp.assert_true((SELECT count(*)=4 FROM app_private.marketplace_cash_refund_events WHERE refund_id=r1),'append-only event history');
 PERFORM pg_temp.assert_true(NOT has_function_privilege('anon','public.admin_list_cash_refunds_v1(uuid,text,integer,integer)','EXECUTE'),'anonymous denied');
 PERFORM pg_temp.assert_true(NOT has_table_privilege('authenticated','app_private.marketplace_cash_refunds','INSERT') AND NOT has_table_privilege('authenticated','app_private.marketplace_cash_refund_events','UPDATE'),'private rows cannot be mutated by clients');
 BEGIN PERFORM public.admin_list_cash_refunds_v1(other_pid,'',0,0); RAISE EXCEPTION 'cross project access'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM set_config('request.jwt.claim.sub',u1::text,true);
 BEGIN PERFORM public.admin_list_cash_refunds_v1(pid,'',0,0); RAISE EXCEPTION 'ordinary driver access'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 RAISE NOTICE 'Cash refunds: source isolation, reservations, idempotency, duplicate reference, reconciliation, reversal protection and permissions passed';
END $test$;
-- Verify the real invoker RPC path with the application role (not as postgres).
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','90000000-0000-0000-0000-000000000001',false);
SELECT jsonb_array_length(public.admin_list_cash_refunds_v1('10000000-0000-0000-0000-000000000001','',0,0)->'refunds')=4 AS rpc_invoker_ok \gset
\if :rpc_invoker_ok
\else
  \quit 1
\endif
RESET ROLE;
