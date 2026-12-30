-- Explicit project owner may complete their own recorded identity verification.
-- Other admins retain two-person approval; no unauthenticated or service-role bypass.
CREATE OR REPLACE FUNCTION public.admin_transfer_marketplace_real_balance(p_project_id uuid, p_source_driver_id uuid, p_destination_driver_id uuid, p_amount_cup numeric, p_identity_verification_ref text, p_reason text, p_idempotency_key uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
   if not found or v.source_id<>p_source_driver_id or v.destination_id<>p_destination_driver_id or (v.verifier_id=actor and not exists(select 1 from public.project_members m where m.project_id=p_project_id and m.user_id=actor and m.role::text='owner')) or v.verified_at<now()-interval '7 days' then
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
end $function$;
