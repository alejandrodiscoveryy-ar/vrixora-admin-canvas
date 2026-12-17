-- Candidate only. Freeze the canonical wallet transition decision for a
-- verified private job that never goes through public fleet publication.
begin;
alter table app_private.marketplace_scheduled_commercial_links
  add column wallet_charge_snapshot boolean;

create function app_private.capture_marketplace_scheduled_wallet_snapshot(p_job_id uuid)
returns boolean language plpgsql security definer set search_path='' as $fn$
declare link app_private.marketplace_scheduled_commercial_links%rowtype;
  j public.jobs%rowtype;
  v_enabled boolean;
  v_rate numeric;
begin
  select * into link from app_private.marketplace_scheduled_commercial_links l
    where l.job_id=p_job_id and l.driver_id=auth.uid() for update;
  if not found then raise exception 'SCHEDULED_CANONICAL_LINK_REQUIRED' using errcode='42501'; end if;
  select * into j from public.jobs where project_id=link.project_id and id=link.job_id for update;
  if not found or j.is_test or j.status<>'requested' then
    raise exception 'SCHEDULED_COMMERCIAL_NOT_PENDING' using errcode='22023';
  end if;
  if not exists (select 1 from app_private.marketplace_scheduled_commercial_policy p
     where p.project_id=link.project_id and p.enabled) or not exists (
    select 1 from app_private.marketplace_scheduled_assignments a
    join app_private.marketplace_scheduled_route_proofs r
      on r.project_id=a.project_id and r.reservation_id=a.id and r.id=link.route_proof_id
    join app_private.marketplace_scheduled_customer_confirmations c
      on c.project_id=a.project_id and c.reservation_id=a.id and c.price_cup=a.price_cup
      and c.pickup_at=a.pickup_at
    join public.service_requests q
      on q.project_id=a.project_id and q.id=j.service_request_id
    where a.project_id=link.project_id and a.id=link.assignment_id and a.driver_id=link.driver_id
      and a.status='pending' and a.pickup_at>clock_timestamp()
      and a.price_cup=j.final_price and q.customer_id=a.customer_id and q.scheduled_for=a.pickup_at
  ) then raise exception 'SCHEDULED_COMMERCIAL_EVIDENCE_REQUIRED' using errcode='42501'; end if;
  select f.commission_enabled, f.commission_rate into v_enabled,v_rate
    from public.project_marketplace_financial_settings f
    where f.project_id=j.project_id for share;
  if not found or v_enabled is null or v_rate is null
     or (v_enabled and j.commission_rate_snapshot is distinct from v_rate) then
    raise exception 'SCHEDULED_WALLET_POLICY_CHANGED' using errcode='40001';
  end if;
  update app_private.marketplace_scheduled_commercial_links l
    set wallet_charge_snapshot=v_enabled
    where l.assignment_id=link.assignment_id and l.wallet_charge_snapshot is null;
  return coalesce(link.wallet_charge_snapshot,v_enabled);
end
$fn$;

create function app_private.marketplace_scheduled_job_charge_enabled(
  p_project_id uuid,p_job_id uuid,p_global_enabled boolean
) returns boolean language plpgsql stable security definer set search_path='' as $fn$
declare captured boolean;
begin
  select l.wallet_charge_snapshot into captured
    from app_private.marketplace_scheduled_commercial_links l
    where l.project_id=p_project_id and l.job_id=p_job_id;
  if not found or captured is null then
    raise exception 'SCHEDULED_WALLET_SNAPSHOT_MISSING' using errcode='42501';
  end if;
  -- Same collection decision as wallet_job_charge_enabled for real jobs,
  -- with the immutable private snapshot instead of a public publish trigger.
  return coalesce(p_global_enabled,false)
    and (not app_private.wallet_transition_active(p_project_id) or captured);
end
$fn$;
revoke all on function app_private.capture_marketplace_scheduled_wallet_snapshot(uuid),
app_private.marketplace_scheduled_job_charge_enabled(uuid,uuid,boolean)
  from public,anon,authenticated,service_role;
commit;
