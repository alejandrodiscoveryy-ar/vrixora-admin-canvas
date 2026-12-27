-- Compact, read-only project-scoped summary for Pulso. No ledger or ride writes.
-- Requests, first real completion and cancellations have separate event dates.
-- Use the existing official Cuba-time compatibility function (tzdb 2026f).
create or replace function public.admin_get_operational_pulse_v1(target_project_id uuid)
returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  can_analytics boolean;
  can_customers boolean;
  can_payments boolean;
  can_manage_payments boolean;
  local_today date := app_private.marketplace_havana_official_time(now(),'America/Havana')::date;
  t_today timestamptz;
  t_week timestamptz;
  t_month timestamptz;
  t_until timestamptz;
  periods jsonb := null;
  commissions jsonb := null;
  topup_summary jsonb := null;
begin
  perform app_private.require_project_permission(target_project_id, 'marketplace.view');
  can_analytics := app_private.has_project_permission(target_project_id, 'analytics.view');
  can_customers := app_private.has_project_permission(target_project_id, 'customers.view');
  can_payments := app_private.has_project_permission(target_project_id, 'payments.view');
  can_manage_payments := can_payments and app_private.has_project_permission(target_project_id, 'payments.manage');

  if can_analytics then
    -- Find each local midnight individually. The official helper is the
    -- canonical time conversion. UTC-04 is preferred only when it actually
    -- maps to the required midnight (also resolves an ambiguous fall-back
    -- midnight to the earliest instance); otherwise use native Havana.
    with local_dates(period, day) as (
      values ('today', local_today), ('week', local_today-6),
             ('month', local_today-29), ('until', local_today+1)
    ), starts as (
      select d.period, case
        when app_private.marketplace_havana_official_time(
          d.day::timestamp at time zone 'Etc/GMT+4','America/Havana') = d.day::timestamp
          then d.day::timestamp at time zone 'Etc/GMT+4'
        else d.day::timestamp at time zone 'America/Havana'
      end as boundary from local_dates d
    )
    select max(boundary) filter (where period='today'),
      max(boundary) filter (where period='week'),
      max(boundary) filter (where period='month'),
      max(boundary) filter (where period='until')
    into t_today,t_week,t_month,t_until
    from starts;

    with windows(period, start_at) as (values ('today', t_today), ('week', t_week), ('month', t_month)),
    requested as (
      select j.created_at from public.jobs j
      where j.project_id = target_project_id and not coalesce(j.is_test,false)
        and j.test_deleted_at is null and j.created_at >= t_month and j.created_at < t_until
    ), events_in_range as materialized (
      select e.job_id, e.to_status, e.created_at
      from public.job_events e
      join public.jobs j on j.project_id=e.project_id and j.id=e.job_id
      where e.project_id=target_project_id and e.created_at >= t_month and e.created_at < t_until
        and not coalesce(j.is_test,false) and j.test_deleted_at is null
        and (e.to_status in ('completed','settled') or e.to_status in ('cancelled_by_customer','cancelled_by_driver'))
    ), completions as (
      select e.job_id, min(e.created_at) as completed_at
      from events_in_range e
      where e.to_status in ('completed','settled')
        and not exists (
          select 1 from public.job_events older
          where older.project_id=target_project_id and older.job_id=e.job_id
            and older.to_status in ('completed','settled') and older.created_at < t_month
        )
      group by e.job_id
    ), cancellations as (
      select job_id, created_at from events_in_range
      where to_status in ('cancelled_by_customer','cancelled_by_driver')
    )
    select jsonb_object_agg(w.period, jsonb_build_object(
      'requested', (select count(*) from requested r where r.created_at >= w.start_at),
      'completed', (select count(*) from completions c where c.completed_at >= w.start_at),
      'cancelled', (select count(distinct c.job_id) from cancellations c where c.created_at >= w.start_at),
      'new_clients', case when can_customers then
        (select count(*) from public.customers c where c.project_id=target_project_id
          and c.created_at>=w.start_at and c.created_at<t_until) else null end
      ))
    into periods from windows w;
  end if;

  if can_analytics and can_payments then
    -- Only actual consumed commission ledger charges, excluding any reversed
    -- charge. Cash is -real + Impulsa excluded, plus attributed cash debt
    -- repayment (net of reversed topups). Promo and recycled Impulsa are not
    -- cash. A partially repaid debt contributes both collected and outstanding.
    with consumed as materialized (
      select t.user_id, t.debt_job_id, t.amount_delta, t.real_delta,
        t.promotional_delta, t.impulsa_delta, t.debt_delta
      from public.commission_reservations r
      join public.jobs j on j.project_id=r.project_id and j.id=r.job_id
      join public.wallet_transactions t on t.project_id=r.project_id
        and t.id=r.ledger_transaction_id and t.user_id=r.user_id
      where r.project_id=target_project_id and r.status='consumed'
        and j.status='settled' and not coalesce(j.is_test,false) and j.test_deleted_at is null
        and t.transaction_type='commission' and t.source_type='job_commission' and t.currency='CUP'
        and not exists (select 1 from public.wallet_transactions rev
          where rev.project_id=t.project_id and rev.reversed_ledger_id=t.id)
    ), allocated as (
      select c.*, coalesce(repayments.cash,0) as cash_repaid,
        coalesce(repayments.impulsa,0) as impulsa_repaid
      from consumed c
      left join lateral (
        select -sum(x.debt_delta) filter (where x.transaction_type in ('topup','topup_reversal')) as cash,
          -sum(x.debt_delta) filter (where x.transaction_type='impulsa_credit') as impulsa
        from public.wallet_transactions x
        where x.project_id=target_project_id and x.user_id=c.user_id
          and x.debt_job_id=c.debt_job_id and x.currency='CUP'
          and x.transaction_type in ('topup','topup_reversal','impulsa_credit')
      ) repayments on c.debt_job_id is not null
    )
    select jsonb_build_object(
      'generated', coalesce(sum(-a.amount_delta),0),
      'collected', coalesce(sum(-a.real_delta + a.impulsa_delta + a.cash_repaid),0),
      'pending_credit', coalesce(sum(a.debt_delta - a.cash_repaid - a.impulsa_repaid),0),
      'promotional', coalesce(sum(-a.promotional_delta),0),
      'recycled_impulsa', coalesce(sum(-a.impulsa_delta + a.impulsa_repaid),0),
      'gross_jobs', (select coalesce(sum(j.final_price),0) from public.jobs j
        where j.project_id=target_project_id and j.status='settled' and j.currency='CUP'
          and not coalesce(j.is_test,false) and j.test_deleted_at is null)
    ) into commissions from allocated a;
  end if;

  if can_payments then
    -- Exactly the authorized aggregate, not the raw list of topups/documents
    -- (which contains personal and payment data). Net approved topups are
    -- disjoint from commission receipts; never add them to commissions.
    select jsonb_build_object(
      'pending_count', count(*) filter (where t.status='requested'),
      'pending_amount', coalesce(sum(t.amount) filter (where t.status='requested'),0),
      'confirmed_count', null,
      'confirmed_net', null
    ) into topup_summary
    from public.topups t
    where t.project_id=target_project_id and t.currency='CUP';
    if can_manage_payments then
      topup_summary := topup_summary || (
        select jsonb_build_object(
          'confirmed_count', count(*), 'confirmed_net', coalesce(sum(t.amount),0))
        from public.topups t
        where t.project_id=target_project_id and t.currency='CUP' and t.status in ('confirmed','reconciled')
          and not exists (select 1 from public.marketplace_financial_documents d
            where d.project_id=t.project_id and d.topup_id=t.id and d.document_type='credit_note')
      );
    end if;
  end if;

  return jsonb_build_object('as_of_day',local_today,'periods',periods,
    'commissions',commissions,'topups',topup_summary);
end;
$$;

revoke all on function public.admin_get_operational_pulse_v1(uuid) from public, anon, authenticated;
grant execute on function public.admin_get_operational_pulse_v1(uuid) to authenticated;
