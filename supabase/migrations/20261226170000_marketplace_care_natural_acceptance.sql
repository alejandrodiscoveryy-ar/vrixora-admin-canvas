-- Natural WhatsApp acceptance: only an actually sent, current, uniquely
-- applicable quote may be confirmed by bare ACEPTO. Existing detailed
-- attestation, explicit operator facts, legacy WhatsApp and TUK references
-- are unchanged. No policy, row updates, notifications, or API calls.
do $guard$ begin
 if md5(pg_get_functiondef('public.admin_confirm_marketplace_care_quote_attested(uuid,uuid,text,text,boolean)'::regprocedure))
  <>'9a5233fa514f45d1cf628bfdfc7aba11'
 then raise exception 'CARE_NATURAL_ACCEPTANCE_DEPENDENCY_DRIFT';end if;
 if md5(pg_get_functiondef('public.admin_confirm_marketplace_whatsapp_quote(uuid,uuid,text)'::regprocedure))
  <>'f96fd401e2df14ebd05d3750f0fcbf80'
 then raise exception 'CARE_NATURAL_ACCEPTANCE_LEGACY_DEPENDENCY_DRIFT';end if;
end $guard$;

-- Serialize only when a quote can ENTER the set of applicable quotes for
-- one customer in one project. Lock all inserts, including legacy, so
-- activation or parallel legacy preparation cannot race a natural response.
-- No existing quote is changed, and no table-level runtime lock is taken.
create function app_private.lock_care_bare_acceptance_quote() returns trigger
language plpgsql set search_path='' as $fn$
begin
 if tg_op='INSERT' then
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(new.project_id::text||':'||new.customer_id::text,610240));
 elsif new.status in ('quoted','sent','accepted') and new.job_id is null
  and (old.status not in ('quoted','sent','accepted') or old.job_id is not null
   or new.project_id is distinct from old.project_id or new.customer_id is distinct from old.customer_id
   or new.quote_expires_at is distinct from old.quote_expires_at)
 then
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(new.project_id::text||':'||new.customer_id::text,610240));
 end if;
 return new;
end $fn$;
revoke all on function app_private.lock_care_bare_acceptance_quote() from public,anon,authenticated;
create trigger lock_care_bare_acceptance_quote
 before insert or update of project_id,customer_id,status,job_id,quote_expires_at
 on public.marketplace_admin_whatsapp_quotes
 for each row execute function app_private.lock_care_bare_acceptance_quote();

create or replace function public.admin_confirm_marketplace_care_quote_attested(
 target_project_id uuid,target_quote_id uuid,target_confirmation_channel text,target_confirmation_evidence text,target_confirmed_facts boolean)
returns jsonb language plpgsql security definer set search_path='' as $fn$
declare actor uuid; q public.marketplace_admin_whatsapp_quotes%rowtype;
 check_time timestamptz;
 channel text:=nullif(btrim(target_confirmation_channel),''); evidence text:=nullif(btrim(target_confirmation_evidence),'');
begin
 actor:=app_private.require_care_immediate_v2_admin(target_project_id);
 if target_confirmed_facts is not true or channel is null or channel not in ('phone','whatsapp','in_person')
  or evidence is null or char_length(evidence) not between 5 and 240
 then raise exception 'CARE_ATTESTED_CONFIRMATION_REQUIRED' using errcode='22023';end if;
 select * into q from public.marketplace_admin_whatsapp_quotes w where w.project_id=target_project_id and w.id=target_quote_id for update;
 if not found then raise exception 'WHATSAPP_QUOTE_NOT_FOUND' using errcode='P0002';end if;
 if not q.care_immediate_v2 then raise exception 'CARE_IMMEDIATE_V2_QUOTE_REQUIRED' using errcode='42501';end if;
 if q.quote_expires_at<=now() then raise exception 'WHATSAPP_QUOTE_EXPIRED' using errcode='22023';end if;
 if q.status='accepted' and q.accepted_by=actor and q.confirmation_channel=channel and q.confirmation_evidence=evidence
   and app_private.care_immediate_quote_confirmed(q) then return to_jsonb(q);end if;
 if q.status not in ('quoted','sent') then raise exception 'WHATSAPP_QUOTE_INVALID_TRANSITION' using errcode='22023';end if;
 -- Treat punctuation/emoji/spacing around bare ACEPTO as the same short
 -- response; it does not supply independent facts to disambiguate quotes.
 if regexp_replace(upper(evidence),'[^[:alnum:]]','','g')='ACEPTO' then
  if channel<>'whatsapp' or q.status<>'sent' or q.sent_at is null or q.sent_by is null or q.job_id is not null
   or exists(select 1 from public.marketplace_admin_care_jobs cj where cj.project_id=q.project_id and cj.idempotency_key=q.request_key)
  then raise exception 'CARE_BARE_ACCEPTANCE_REQUIRES_WHATSAPP_SENT' using errcode='22023';end if;
  -- A new quote for this customer cannot become applicable between our check
  -- and commit. Target row lock precedes the advisory lock, as in correction.
  if current_setting('transaction_isolation')<>'read committed' then
   raise exception 'CARE_BARE_ACCEPTANCE_RETRY_TRANSACTION' using errcode='40001';end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(q.project_id::text||':'||q.customer_id::text,610240));
  check_time:=clock_timestamp();
  if q.quote_expires_at<=check_time then raise exception 'WHATSAPP_QUOTE_EXPIRED' using errcode='22023';end if;
  -- Include old/legacy quotes too. Pending quoted, sent, or accepted without
  -- a linked job may all plausibly be the customer's intended service.
  if exists(select 1 from public.marketplace_admin_whatsapp_quotes other
   where other.project_id=q.project_id and other.customer_id=q.customer_id and other.id<>q.id
    and other.status in ('quoted','sent','accepted') and other.job_id is null
    and other.quote_expires_at>check_time)
  then raise exception 'CARE_BARE_ACCEPTANCE_AMBIGUOUS' using errcode='22023';end if;
 end if;
 -- Keep sent_at/sent_by and acceptance_excerpt unchanged. Evidence is the operator's
 -- own record of actual acceptance, not fabricated WhatsApp message or delivery.
 update public.marketplace_admin_whatsapp_quotes w set status='accepted',accepted_at=now(),accepted_by=actor,
  confirmation_channel=channel,confirmation_evidence=evidence,acceptance_facts=app_private.care_immediate_quote_facts(q)
 where w.project_id=target_project_id and w.id=q.id returning * into q;
 return to_jsonb(q);
end$fn$;

-- Prevent bypass of the checked-facts rule through the older v2 excerpt path.
CREATE OR REPLACE FUNCTION public.admin_confirm_marketplace_whatsapp_quote(target_project_id uuid, target_quote_id uuid, target_acceptance_excerpt text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_actor uuid;
  v_quote public.marketplace_admin_whatsapp_quotes%rowtype;
  v_excerpt text := nullif(btrim(target_acceptance_excerpt),'');
begin
  v_actor := app_private.require_project_permission(target_project_id,'marketplace.manage');
  perform app_private.require_project_permission(target_project_id,'customers.view');
  if v_excerpt is null or char_length(v_excerpt)<2 or char_length(v_excerpt)>240 then
    raise exception 'WHATSAPP_QUOTE_ACCEPTANCE_REQUIRED' using errcode='22023';
  end if;
  select * into v_quote from public.marketplace_admin_whatsapp_quotes q
    where q.project_id=target_project_id and q.id=target_quote_id for update;
  if not found then raise exception 'WHATSAPP_QUOTE_NOT_FOUND' using errcode='P0002'; end if;
  if v_quote.care_immediate_v2 then
    perform app_private.require_care_immediate_v2_admin(target_project_id);
    -- V2 bare acceptance must use the explicit checked-facts attestation
    -- RPC, which verifies uniqueness. Preserve ordinary detailed excerpts
    -- and the entire non-v2 legacy path.
    if regexp_replace(upper(v_excerpt),'[^[:alnum:]]','','g')='ACEPTO' then
      raise exception 'CARE_BARE_ACCEPTANCE_USE_ATTESTED' using errcode='22023';
    end if;
  end if;
  if v_quote.quote_expires_at<=now() then
    raise exception 'WHATSAPP_QUOTE_EXPIRED' using errcode='22023';
  end if;
  if v_quote.status<>'sent' then
    raise exception 'WHATSAPP_QUOTE_MUST_BE_SENT_FIRST' using errcode='22023';
  end if;
  update public.marketplace_admin_whatsapp_quotes q
    set status='accepted',accepted_at=now(),accepted_by=v_actor,
      acceptance_excerpt=v_excerpt,
      confirmation_channel=case when v_quote.care_immediate_v2 then 'whatsapp' else null end,
      confirmation_evidence=case when v_quote.care_immediate_v2 then v_excerpt else null end,
      acceptance_facts=case when v_quote.care_immediate_v2 then app_private.care_immediate_quote_facts(v_quote) else null end
    where q.id=target_quote_id and q.project_id=target_project_id
    returning * into v_quote;
  return to_jsonb(v_quote);
end;
$function$;
