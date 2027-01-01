-- SOURCE-ONLY financial safety candidate. No grants or new financial records.
begin;
set local lock_timeout='3s';
set local statement_timeout='30s';
-- Pin exact installed canonical confirmation body before any schema change.
do $preflight$
begin
 if (select md5(prosrc) from pg_proc where oid='public.admin_confirm_marketplace_topup(uuid,uuid,uuid)'::regprocedure)<>'f2fcf0be4210e738bf9e6617d9a88f1d'
 or (select md5(prosrc) from pg_proc where oid='public.admin_confirm_marketplace_topup_with_reference(uuid,uuid,uuid,text)'::regprocedure)<>'43089717b1fdf9b1ebb79a82763b5495'
 or exists(select 1 from pg_proc p where p.oid in ('public.admin_confirm_marketplace_topup(uuid,uuid,uuid)'::regprocedure,'public.admin_confirm_marketplace_topup_with_reference(uuid,uuid,uuid,text)'::regprocedure)
   and (not p.prosecdef or p.provolatile<>'v' or pg_get_userbyid(p.proowner)<>'postgres' or not (p.proconfig @> array['search_path=""']) or p.proacl::text<>'{postgres=X/postgres,authenticated=X/postgres}'))
 then raise exception 'TOPUP_CONFIRMATION_NATIVE_DRIFT';end if;
 -- Both historical canonical pathways must be collision-free. Aggregate
 -- test only, no reference values copied into migration or logs.
 if exists(
  with all_refs as (
   select project_id,topup_id,regexp_replace(upper(btrim(payment_reference)),'[^A-Z0-9]','','g') normalized from app_private.marketplace_topup_received_references
   union select project_id,id,regexp_replace(upper(btrim(reference)),'[^A-Z0-9]','','g') normalized from public.topups
   where status in ('confirmed','reconciled') and method='transfer' and reference is not null
  )
  select 1 from all_refs where nullif(normalized,'') is not null group by project_id,normalized having count(distinct topup_id)>1
 ) then raise exception 'TOPUP_HISTORICAL_REFERENCE_COLLISION_REQUIRES_REVIEW';end if;
end $preflight$;
-- Preserve original reference for receipt. Normalize case, whitespace and
-- separators only for duplicate prevention. Blank historical values aren't
-- silently deleted or rewritten.
create unique index marketplace_topup_received_reference_normalized_v1
 on app_private.marketplace_topup_received_references(project_id,(regexp_replace(upper(btrim(payment_reference)),'[^A-Z0-9]','','g')))
 where nullif(regexp_replace(upper(btrim(payment_reference)),'[^A-Z0-9]','','g'),'') is not null;
create function app_private.marketplace_assert_unique_topup_bank_reference_v1(p_project uuid,p_topup uuid,p_legacy_reference text)
returns void language plpgsql volatile security definer set search_path='' as $$
declare raw_reference text; normalized text;
begin
 select v.payment_reference into raw_reference from app_private.marketplace_topup_received_references v where v.project_id=p_project and v.topup_id=p_topup;
 raw_reference:=coalesce(nullif(btrim(raw_reference),''),nullif(btrim(p_legacy_reference),''));
 normalized:=nullif(regexp_replace(upper(raw_reference),'[^A-Z0-9]','','g'),'');
 if normalized is null then raise exception 'PAYMENT_REFERENCE_REQUIRED_FOR_CONFIRMATION' using errcode='22023';end if;
 -- Serialize every canonical confirmation (including the older reference
 -- path) by exact normalized reference. No cross-topup DML or lock order
 -- inversion; only the current native topup/wallet already is locked.
 perform pg_advisory_xact_lock(hashtextextended(p_project::text||':bank-reference:'||normalized,0));
 if exists(select 1 from app_private.marketplace_topup_received_references v where v.project_id=p_project and v.topup_id<>p_topup
   and regexp_replace(upper(btrim(v.payment_reference)),'[^A-Z0-9]','','g')=normalized)
 or exists(select 1 from public.topups t where t.project_id=p_project and t.id<>p_topup and t.method='transfer' and t.status in ('confirmed','reconciled')
   and regexp_replace(upper(btrim(t.reference)),'[^A-Z0-9]','','g')=normalized)
 then raise exception 'PAYMENT_REFERENCE_ALREADY_USED_FOR_ANOTHER_TOPUP' using errcode='22023';end if;
end $$;
revoke all on function app_private.marketplace_assert_unique_topup_bank_reference_v1(uuid,uuid,text) from public,anon,authenticated,service_role;
-- Existing admin confirmation, wallet locking, ledger idempotency and
-- receipt remain intact. No role/permission changes. Only a duplicate check
-- is added before the existing credit. Replay branch remains unchanged.
do $native_patch$
declare original text; needle text:='prior_balance:=app_private.marketplace_wallet_total_balance(';
begin
 original:=pg_get_functiondef('public.admin_confirm_marketplace_topup(uuid,uuid,uuid)'::regprocedure);
 if (length(original)-length(replace(original,needle,'')))/length(needle)<>1 then raise exception 'TOPUP_CONFIRMATION_NATIVE_DRIFT';end if;
 execute replace(original,needle,'if topup_record.method=''transfer'' then perform app_private.marketplace_assert_unique_topup_bank_reference_v1(target_project_id,topup_record.id,topup_record.reference);end if;'||chr(10)||'  '||needle);
end $native_patch$;
commit;
