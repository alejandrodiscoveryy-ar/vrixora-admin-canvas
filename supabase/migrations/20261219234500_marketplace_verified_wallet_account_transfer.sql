begin;
set local lock_timeout='3s';
create table app_private.marketplace_wallet_transfer_policy(project_id uuid primary key references public.projects(id),enabled boolean not null default false);
create table app_private.marketplace_wallet_identity_verifications(
 project_id uuid not null references public.projects(id), reference text not null,
 source_id uuid not null,destination_id uuid not null, verifier_id uuid not null,
 verified_at timestamptz not null default now(),primary key(project_id,reference)
);
create table app_private.marketplace_wallet_transfers(
 id uuid primary key default gen_random_uuid(),project_id uuid not null references public.projects(id),
 source_id uuid not null,destination_id uuid not null, actor_id uuid not null, verification_ref text not null,
 reason text not null,amount numeric(14,2) not null check(amount>0),request_key uuid not null,
 debit_id uuid not null unique,credit_id uuid not null unique,created_at timestamptz not null default now(),
 unique(project_id,request_key),unique(project_id,verification_ref),
 foreign key(project_id,verification_ref) references app_private.marketplace_wallet_identity_verifications(project_id,reference)
);
alter table app_private.marketplace_wallet_transfer_policy enable row level security;
alter table app_private.marketplace_wallet_identity_verifications enable row level security;
alter table app_private.marketplace_wallet_transfers enable row level security;
revoke all on app_private.marketplace_wallet_transfer_policy,app_private.marketplace_wallet_identity_verifications,app_private.marketplace_wallet_transfers from public,anon,authenticated,service_role;

create function app_private.marketplace_wallet_transfer_actor(p_project uuid) returns uuid
language plpgsql stable security invoker set search_path='' as $fn$
declare actor uuid;
begin
 actor:=app_private.require_project_permission(p_project,'payments.manage');
 perform app_private.require_project_permission(p_project,'marketplace.manage');
 if actor is null or not exists(select 1 from public.projects p join app_private.marketplace_wallet_transfer_policy w on p.id=w.project_id where p.id=p_project and p.slug='tuktuk-control' and w.enabled)
 then raise exception 'WALLET_TRANSFER_DISABLED' using errcode='42501'; end if;
 return actor;
end $fn$;
create function public.admin_marketplace_real_balance_transfer_ready(p_project_id uuid) returns boolean
language plpgsql stable security definer set search_path='' as $fn$
begin
 perform app_private.marketplace_wallet_transfer_actor(p_project_id); return true;
exception when insufficient_privilege then return false;
end $fn$;
create function app_private.marketplace_wallet_transfer_paid_available(p_project uuid,p_driver uuid) returns numeric
language sql stable security invoker set search_path='' as $fn$
 select greatest(0,b.real_balance-app_private.wallet_impulsa_balance(p_project,p_driver)
   -(select coalesce(sum(r.real_reserved_amount-r.impulsa_reserved_amount),0) from public.commission_reservations r where r.project_id=p_project and r.user_id=p_driver and r.status='open'))
 from app_private.marketplace_wallet_source_balances(p_project,p_driver) b
$fn$;
create function public.admin_preview_marketplace_real_balance_transfer(p_project_id uuid,p_source_driver_id uuid,p_destination_driver_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $fn$
declare a text; b text; active boolean;
begin
 perform app_private.marketplace_wallet_transfer_actor(p_project_id);
 select p.display_name into a from public.driver_profiles d join public.profiles p on p.id=d.user_id join public.wallets w on w.project_id=d.project_id and w.user_id=d.user_id and w.currency='CUP' where d.project_id=p_project_id and d.user_id=p_source_driver_id;
 if not found then raise exception 'WALLET_TRANSFER_ACCOUNT_NOT_FOUND' using errcode='P0002'; end if;
 select p.display_name,d.status='active' and d.activated_at is not null and d.suspended_at is null into b,active from public.driver_profiles d join public.profiles p on p.id=d.user_id join public.wallets w on w.project_id=d.project_id and w.user_id=d.user_id and w.currency='CUP' where d.project_id=p_project_id and d.user_id=p_destination_driver_id;
 if not found then raise exception 'WALLET_TRANSFER_ACCOUNT_NOT_FOUND' using errcode='P0002'; end if;
 return jsonb_build_object('source_driver_id',p_source_driver_id,'destination_driver_id',p_destination_driver_id,
 'source_label',a,'destination_label',b,'destination_active',active,'transferable_paid_cup',
 case when app_private.wallet_debt(p_project_id,p_source_driver_id)=0 and app_private.wallet_debt(p_project_id,p_destination_driver_id)=0
 then app_private.marketplace_wallet_transfer_paid_available(p_project_id,p_source_driver_id) else 0 end,
 'qualifies_as_initial_deposit',false);
end $fn$;
create function public.admin_record_marketplace_wallet_identity_verification(p_project_id uuid,p_source_driver_id uuid,p_destination_driver_id uuid,p_identity_verification_ref text)
returns jsonb language plpgsql security definer set search_path='' as $fn$
declare actor uuid; v app_private.marketplace_wallet_identity_verifications%rowtype;
begin
 actor:=app_private.marketplace_wallet_transfer_actor(p_project_id);
 if p_identity_verification_ref is null or p_identity_verification_ref !~ '^[A-Z0-9][A-Z0-9_-]{7,63}$' or p_source_driver_id is null or p_destination_driver_id is null or p_source_driver_id=p_destination_driver_id
 then raise exception 'WALLET_TRANSFER_INVALID_VERIFICATION' using errcode='22023'; end if;
 perform public.admin_preview_marketplace_real_balance_transfer(p_project_id,p_source_driver_id,p_destination_driver_id);
 insert into app_private.marketplace_wallet_identity_verifications(project_id,reference,source_id,destination_id,verifier_id)
 values(p_project_id,p_identity_verification_ref,p_source_driver_id,p_destination_driver_id,actor)
 on conflict do nothing;
 select * into strict v from app_private.marketplace_wallet_identity_verifications where project_id=p_project_id and reference=p_identity_verification_ref;
 if v.source_id<>p_source_driver_id or v.destination_id<>p_destination_driver_id or v.verifier_id<>actor then
 raise exception 'WALLET_TRANSFER_VERIFICATION_CONFLICT' using errcode='22023'; end if;
 return jsonb_build_object('reference',v.reference,'verified_at',v.verified_at);
end $fn$;

-- Preserve all historical constraint expressions and classifier branches.
do $patch$
declare base text; s text; role_check text; sign_check text;
begin
 select pg_get_expr(conbin,conrelid) into strict role_check from pg_constraint where conrelid='public.wallet_transactions'::regclass and conname='wallet_transactions_transaction_type_check';
 select pg_get_expr(conbin,conrelid) into strict sign_check from pg_constraint where conrelid='public.wallet_transactions'::regclass and conname='wallet_transactions_source_sign_check';
 execute format('alter table public.wallet_transactions drop constraint wallet_transactions_transaction_type_check, drop constraint wallet_transactions_source_sign_check, add constraint wallet_transactions_transaction_type_check check ((%s) or transaction_type in (''account_transfer_out'',''account_transfer_in'')), add constraint wallet_transactions_source_sign_check check ((%s) or (source_type=''account_transfer'' and real_delta=amount_delta and promotional_delta=0 and impulsa_delta=0 and debt_delta=0 and reversed_ledger_id is null and ((transaction_type=''account_transfer_in'' and amount_delta>0) or (transaction_type=''account_transfer_out'' and amount_delta<0))))',role_check,sign_check);
 select pg_get_functiondef('app_private.marketplace_classify_wallet_transaction()'::regprocedure) into base;
 s:=$branch$ IF NEW.transaction_type IN ('account_transfer_out','account_transfer_in') THEN
  IF NEW.source_type<>'account_transfer' OR db<>0 OR NOT EXISTS (
   SELECT 1 FROM app_private.marketplace_wallet_transfers t WHERE t.project_id=NEW.project_id
    AND t.id::text=NEW.source_id AND t.actor_id=NEW.actor_id
    AND ((NEW.transaction_type='account_transfer_out' AND t.debit_id=NEW.id AND t.source_id=NEW.user_id AND NEW.amount_delta=-t.amount)
      OR (NEW.transaction_type='account_transfer_in' AND t.credit_id=NEW.id AND t.destination_id=NEW.user_id AND NEW.amount_delta=t.amount)))
  THEN RAISE EXCEPTION 'WALLET_TRANSFER_LEDGER_NOT_AUTHORIZED' USING ERRCODE='42501'; END IF;
  IF NEW.transaction_type='account_transfer_out' AND rb-ib-(rh-ih) < -NEW.amount_delta THEN
   RAISE EXCEPTION 'WALLET_TRANSFER_INSUFFICIENT_PAID_FUNDS' USING ERRCODE='22023';
  END IF;
  NEW.real_delta:=NEW.amount_delta;
 ELSIF NEW.transaction_type='topup' THEN$branch$;
 if (length(base)-length(replace(base,' IF NEW.transaction_type=''topup'' THEN','')))<>length(' IF NEW.transaction_type=''topup'' THEN') then
 raise exception 'WALLET_TRANSFER_CLASSIFIER_DRIFT'; end if;
 execute replace(base,' IF NEW.transaction_type=''topup'' THEN',s);
end $patch$;

create function public.admin_transfer_marketplace_real_balance(p_project_id uuid,p_source_driver_id uuid,p_destination_driver_id uuid,p_amount_cup numeric,p_identity_verification_ref text,p_reason text,p_idempotency_key uuid)
returns jsonb language plpgsql security definer set search_path='' as $fn$
declare actor uuid; t app_private.marketplace_wallet_transfers%rowtype; v app_private.marketplace_wallet_identity_verifications%rowtype; p jsonb; replay boolean; reason_text text:=btrim(p_reason);
begin
 actor:=app_private.marketplace_wallet_transfer_actor(p_project_id);
 if p_source_driver_id is null or p_destination_driver_id is null or p_source_driver_id=p_destination_driver_id or p_idempotency_key is null or p_amount_cup is null or not(p_amount_cup between .01 and 1000000) or p_amount_cup<>round(p_amount_cup,2) or reason_text is null or char_length(reason_text) not between 8 and 300 then
 raise exception 'WALLET_TRANSFER_INVALID_REQUEST' using errcode='22023'; end if;
 perform pg_advisory_xact_lock(hashtextextended('wallet-transfer:'||p_project_id::text||':'||p_idempotency_key::text,0));
 select * into t from app_private.marketplace_wallet_transfers where project_id=p_project_id and request_key=p_idempotency_key;
 replay:=found;
 if replay then
   if row(t.source_id,t.destination_id,t.amount,t.verification_ref,t.reason,t.actor_id) is distinct from row(p_source_driver_id,p_destination_driver_id,p_amount_cup,p_identity_verification_ref,reason_text,actor) then
   raise exception 'WALLET_TRANSFER_IDEMPOTENCY_CONFLICT' using errcode='22023'; end if;
 else
   select * into v from app_private.marketplace_wallet_identity_verifications where project_id=p_project_id and reference=p_identity_verification_ref for update;
   if not found or v.source_id<>p_source_driver_id or v.destination_id<>p_destination_driver_id or v.verifier_id=actor or v.verified_at<now()-interval '7 days' then
   raise exception 'WALLET_TRANSFER_VERIFICATION_REQUIRED' using errcode='42501'; end if;
   select * into t from app_private.marketplace_wallet_transfers where project_id=p_project_id and verification_ref=p_identity_verification_ref;
   if found then
     if row(t.source_id,t.destination_id,t.amount,t.reason,t.actor_id) is distinct from row(p_source_driver_id,p_destination_driver_id,p_amount_cup,reason_text,actor) then
       raise exception 'WALLET_TRANSFER_VERIFICATION_CONSUMED' using errcode='22023';
     end if;
     return jsonb_build_object('id',t.id,'status','completed','amount_cup',t.amount,'source_driver_id',t.source_id,'destination_driver_id',t.destination_id,'repeated',true);
   end if;
   perform 1 from public.wallets w where w.project_id=p_project_id and w.user_id in(p_source_driver_id,p_destination_driver_id) order by w.user_id for update;
   p:=public.admin_preview_marketplace_real_balance_transfer(p_project_id,p_source_driver_id,p_destination_driver_id);
   if not coalesce((p->>'destination_active')::boolean,false) then raise exception 'WALLET_TRANSFER_DESTINATION_INACTIVE' using errcode='22023'; end if;
   if (p->>'transferable_paid_cup')::numeric<p_amount_cup then raise exception 'WALLET_TRANSFER_INSUFFICIENT_PAID_FUNDS' using errcode='22023'; end if;
   insert into app_private.marketplace_wallet_transfers(project_id,source_id,destination_id,actor_id,verification_ref,reason,amount,request_key,debit_id,credit_id)
   values(p_project_id,p_source_driver_id,p_destination_driver_id,actor,p_identity_verification_ref,reason_text,p_amount_cup,p_idempotency_key,gen_random_uuid(),gen_random_uuid()) returning * into t;
   insert into public.wallet_transactions(id,project_id,user_id,currency,transaction_type,amount_delta,balance_after,source_type,source_id,idempotency_key,actor_id)
   values(t.debit_id,t.project_id,t.source_id,'CUP','account_transfer_out',-t.amount,app_private.marketplace_wallet_total_balance(t.project_id,t.source_id)-t.amount,'account_transfer',t.id::text,t.debit_id,actor),
         (t.credit_id,t.project_id,t.destination_id,'CUP','account_transfer_in',t.amount,app_private.marketplace_wallet_total_balance(t.project_id,t.destination_id)+t.amount,'account_transfer',t.id::text,t.credit_id,actor);
 end if;
 return jsonb_build_object('id',t.id,'status','completed','amount_cup',t.amount,'source_driver_id',t.source_id,'destination_driver_id',t.destination_id,'repeated',replay);
end $fn$;
revoke all on function app_private.marketplace_wallet_transfer_actor(uuid),app_private.marketplace_wallet_transfer_paid_available(uuid,uuid) from public,anon,authenticated,service_role;
revoke all on function public.admin_marketplace_real_balance_transfer_ready(uuid),public.admin_preview_marketplace_real_balance_transfer(uuid,uuid,uuid),public.admin_record_marketplace_wallet_identity_verification(uuid,uuid,uuid,text),public.admin_transfer_marketplace_real_balance(uuid,uuid,uuid,numeric,text,text,uuid) from public,anon,authenticated,service_role;
grant execute on function public.admin_marketplace_real_balance_transfer_ready(uuid),public.admin_preview_marketplace_real_balance_transfer(uuid,uuid,uuid),public.admin_record_marketplace_wallet_identity_verification(uuid,uuid,uuid,text),public.admin_transfer_marketplace_real_balance(uuid,uuid,uuid,numeric,text,text,uuid) to authenticated;
commit;
