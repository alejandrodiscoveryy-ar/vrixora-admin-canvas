-- Exact native metadata definitions; fixture only, no records.
CREATE OR REPLACE FUNCTION public.admin_confirm_marketplace_topup(target_project_id uuid, target_topup_id uuid, target_confirmation_idempotency_key uuid)
 RETURNS topups
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  actor uuid;
  topup_record public.topups%rowtype;
  wallet_record public.wallets%rowtype;
  transaction_id uuid;
  prior_balance numeric;
  receipt public.marketplace_financial_documents%rowtype;
begin
  actor:=app_private.require_project_permission(
    target_project_id,
    'payments.manage'
  );

  if target_confirmation_idempotency_key is null then
    raise exception 'IDEMPOTENCY_KEY_REQUIRED' using errcode='22023';
  end if;

  select * into topup_record
  from public.topups
  where id=target_topup_id and project_id=target_project_id
  for update;

  if not found then
    raise exception 'TOPUP_NOT_FOUND' using errcode='P0002';
  end if;

  select * into wallet_record
  from public.wallets
  where project_id=topup_record.project_id
    and user_id=topup_record.user_id
  for update;

  if not found then
    raise exception 'WALLET_NOT_FOUND' using errcode='P0002';
  end if;

  if topup_record.status in ('confirmed','reconciled') then
    if topup_record.confirmation_idempotency_key
       is distinct from target_confirmation_idempotency_key then
      raise exception 'IDEMPOTENCY_KEY_REUSED_WITH_DIFFERENT_OPERATION'
        using errcode='22023';
    end if;

    perform app_private.issue_marketplace_topup_receipt(
      target_project_id,
      topup_record.id,
      coalesce(topup_record.confirmed_by,actor),
      target_confirmation_idempotency_key
    );

    return topup_record;
  end if;

  if topup_record.status='rejected' then
    raise exception 'REJECTED_TOPUP_CANNOT_BE_CONFIRMED'
      using errcode='22023';
  end if;

  -- A transfer must have bank evidence before any wallet credit or receipt.
  -- Older transfer requests may retain their original reference.
  if topup_record.method='transfer'
     and nullif(btrim(topup_record.reference),'') is null
     and not exists (
       select 1 from app_private.marketplace_topup_received_references v
       where v.project_id=target_project_id and v.topup_id=topup_record.id
         and nullif(btrim(v.payment_reference),'') is not null
     ) then
    raise exception 'PAYMENT_REFERENCE_REQUIRED_FOR_CONFIRMATION'
      using errcode='22023';
  end if;

  prior_balance:=app_private.marketplace_wallet_total_balance(
    target_project_id,
    topup_record.user_id
  );

  insert into public.wallet_transactions(
    project_id,user_id,currency,transaction_type,amount_delta,balance_after,
    source_type,source_id,idempotency_key,actor_id,metadata
  )
  values(
    target_project_id,
    topup_record.user_id,
    topup_record.currency,
    'topup',
    topup_record.amount,
    prior_balance+topup_record.amount,
    'topup',
    topup_record.id::text,
    target_confirmation_idempotency_key,
    actor,
    jsonb_build_object('topup_id',topup_record.id)
  )
  returning id into transaction_id;

  update public.topups
  set status='confirmed',
      confirmation_idempotency_key=target_confirmation_idempotency_key,
      ledger_transaction_id=transaction_id,
      confirmed_by=actor,
      confirmed_at=now(),
      updated_at=now()
  where id=topup_record.id and project_id=target_project_id
  returning * into topup_record;

  receipt:=app_private.issue_marketplace_topup_receipt(
    target_project_id,
    topup_record.id,
    actor,
    target_confirmation_idempotency_key
  );

  return topup_record;
end;
$function$
;
revoke all on function public.admin_confirm_marketplace_topup(uuid, uuid, uuid) from public,anon,authenticated,service_role;
grant execute on function public.admin_confirm_marketplace_topup(uuid, uuid, uuid) to authenticated;

CREATE OR REPLACE FUNCTION public.admin_confirm_marketplace_topup_with_reference(target_project_id uuid, target_topup_id uuid, target_confirmation_idempotency_key uuid, target_payment_reference text)
 RETURNS topups
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  actor uuid;
  record_to_confirm public.topups%rowtype;
  normalized_reference text := nullif(btrim(target_payment_reference),'');
  saved_reference text;
begin
  actor := app_private.require_project_permission(target_project_id, 'payments.manage');
  if target_confirmation_idempotency_key is null then
    raise exception 'IDEMPOTENCY_KEY_REQUIRED' using errcode='22023';
  end if;
  if normalized_reference is null or length(normalized_reference)>160 then
    raise exception 'PAYMENT_REFERENCE_REQUIRED' using errcode='22023';
  end if;
  select * into record_to_confirm from public.topups
    where id=target_topup_id and project_id=target_project_id for update;
  if not found then raise exception 'TOPUP_NOT_FOUND' using errcode='P0002'; end if;
  if record_to_confirm.method <> 'transfer' then
    raise exception 'PAYMENT_REFERENCE_ONLY_FOR_TRANSFER' using errcode='22023';
  end if;
  if record_to_confirm.status='rejected' then
    raise exception 'REJECTED_TOPUP_CANNOT_BE_CONFIRMED' using errcode='22023';
  end if;
  if record_to_confirm.status in ('confirmed','reconciled')
     and record_to_confirm.confirmation_idempotency_key is distinct from target_confirmation_idempotency_key then
    raise exception 'IDEMPOTENCY_KEY_REUSED_WITH_DIFFERENT_OPERATION' using errcode='22023';
  end if;
  select payment_reference into saved_reference
    from app_private.marketplace_topup_received_references
    where project_id=target_project_id and topup_id=target_topup_id;
  if saved_reference is null and record_to_confirm.status='requested' then
    insert into app_private.marketplace_topup_received_references
      (project_id,topup_id,payment_reference,recorded_by)
      values (target_project_id,target_topup_id,normalized_reference,actor);
  elsif saved_reference is distinct from normalized_reference then
    raise exception 'PAYMENT_REFERENCE_ALREADY_RECORDED' using errcode='22023';
  end if;
  -- Both reference recording and financial confirmation commit or roll back together.
  return public.admin_confirm_marketplace_topup(
    target_project_id,target_topup_id,target_confirmation_idempotency_key
  );
end;
$function$
;
revoke all on function public.admin_confirm_marketplace_topup_with_reference(uuid, uuid, uuid, text) from public,anon,authenticated,service_role;
grant execute on function public.admin_confirm_marketplace_topup_with_reference(uuid, uuid, uuid, text) to authenticated;
