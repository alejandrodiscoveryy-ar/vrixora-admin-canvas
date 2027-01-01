-- Metadata-only exact native reporting functions; no production data.
CREATE OR REPLACE FUNCTION public.admin_get_operational_pulse_v1(target_project_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$
;

CREATE OR REPLACE FUNCTION public.admin_get_system_health_v2(target_project_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare d jsonb;
begin
  perform app_private.require_project_permission(target_project_id,'settings.manage');
  if not exists(select 1 from public.projects where id=target_project_id and slug='tuktuk-control') then
    raise exception 'PERMISSION_DENIED:system_health' using errcode='42501';
  end if;
  select snapshot into d from app_private.system_health_samples_v2 order by sampled_at desc limit 1;
  return jsonb_build_object('server_time',clock_timestamp(),'snapshot',d,
    'incidents',(select coalesce(jsonb_agg(to_jsonb(i)-'acknowledged_by' order by i.opened_at desc),'[]'::jsonb) from (
      select * from app_private.system_health_incidents_v2 order by (resolved_at is null) desc,opened_at desc limit 40) i),
    'history',(select coalesce(jsonb_agg(jsonb_build_object('at',sampled_at,'database_bytes',snapshot->'database_bytes','client_connections',snapshot->'client_connections','blocked_queries',snapshot->'blocked_queries') order by sampled_at),'[]'::jsonb) from (
      select * from app_private.system_health_samples_v2 where sampled_at>=now()-interval '24 hours' and extract(minute from sampled_at)::int % 30=0 order by sampled_at desc limit 49) h));
end $function$
;

CREATE OR REPLACE FUNCTION public.admin_get_system_health_v3(target_project_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare base jsonb; provider jsonb;
begin
 base:=public.admin_get_system_health_v2(target_project_id);
 select metrics||jsonb_build_object('sampled_at',completed_at) into provider from app_private.system_health_provider_v3 where completed_at is not null order by requested_at desc limit 1;
 return base||jsonb_build_object('provider',provider,'provider_history',(select coalesce(jsonb_agg(h.metrics||jsonb_build_object('sampled_at',h.completed_at) order by h.requested_at),'[]'::jsonb) from (
   select requested_at,completed_at,metrics from app_private.system_health_provider_v3 where completed_at is not null and requested_at>=now()-interval '24 hours' and extract(minute from requested_at)::int%15=0 order by requested_at desc limit 100)h));
end $function$
;

CREATE OR REPLACE FUNCTION public.admin_get_system_health_v4(target_project_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare base jsonb; ops jsonb;
begin
 base:=public.admin_get_system_health_v3(target_project_id);
 select metrics||jsonb_build_object('sampled_at',sampled_at) into ops from app_private.system_health_operations_v4 order by sampled_at desc limit 1;
 return base||jsonb_build_object('operations',ops);
end $function$
;

CREATE OR REPLACE FUNCTION public.admin_get_system_health_v5(target_project_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare base jsonb; logs jsonb;
begin
 base:=public.admin_get_system_health_v4(target_project_id);
 select jsonb_build_object('window_end',window_end,'sampled_at',sampled_at,'status',status,'metrics',metrics) into logs
 from app_private.system_health_logs_v5 order by window_end desc limit 1;
 -- Exclude the still-open ingestion window (5 minutes of log lag).
 return base||jsonb_build_object('logs',logs,'log_coverage_7d',(
   select jsonb_build_object(
     'expected',336,
     'valid',count(*) filter (where status=200 and metrics is not null),
     'missing',336-count(*) filter (where status=200 and metrics is not null)
   )
   from app_private.system_health_logs_v5
   where window_end > now()-interval '7 days 5 minutes'
     and window_end <= now()-interval '5 minutes'
 ));
end $function$
;

CREATE OR REPLACE FUNCTION public.admin_list_business_audit_events(target_project_id uuid, target_from timestamp with time zone, target_to timestamp with time zone, target_limit integer DEFAULT 2000)
 RETURNS TABLE(id bigint, actor_id uuid, actor_email text, actor_name text, actor_role text, action text, action_label text, area text, importance text, entity_type text, entity_label text, entity_id text, reason text, metadata jsonb, ip_address text, user_agent text, created_at timestamp with time zone, total_count bigint)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  perform app_private.require_project_permission(
    target_project_id,
    'audit.view'
  );

  if target_from is null
     or target_to is null
     or target_from >= target_to then
    raise exception 'INVALID_AUDIT_PERIOD'
      using errcode = '22023';
  end if;

  return query
  with business_events as (
    select
      event.id,
      event.actor_id,
      profile.email as actor_email_value,
      coalesce(
        nullif(btrim(profile.display_name), ''),
        nullif(split_part(profile.email, '@', 1), ''),
        case when event.actor_id is null then 'Sistema' else 'Usuario' end
      ) as actor_name_value,
      case
        when event.actor_id is null then 'system'
        when member.role is not null then member.role
        else 'external'
      end as actor_role_value,
      event.action,
      event.entity_type,
      event.entity_id,
      event.metadata,
      event.ip_address,
      event.user_agent,
      event.created_at
    from public.audit_events event
    left join public.profiles profile
      on profile.id = event.actor_id
    left join public.project_members member
      on member.project_id = event.project_id
     and member.user_id = event.actor_id
    where event.project_id = target_project_id
      and event.created_at >= target_from
      and event.created_at < target_to

      -- Ruido histórico: validación técnica de licencia.
      and not (
        event.action = 'update'
        and event.entity_type = 'licenses'
        and (
          (
            coalesce(event.metadata->'new', '{}'::jsonb)
              - 'last_validation'
              - 'updated_at'
          )
          =
          (
            coalesce(event.metadata->'old', '{}'::jsonb)
              - 'last_validation'
              - 'updated_at'
          )
        )
      )

      -- Actualizaciones que solo cambian updated_at tampoco son una operación empresarial.
      and not (
        event.action = 'update'
        and (
          coalesce(event.metadata->'new', '{}'::jsonb) - 'updated_at'
        )
        =
        (
          coalesce(event.metadata->'old', '{}'::jsonb) - 'updated_at'
        )
      )

      -- Una confirmación de pago puede actualizar pago, licencia y prefactura
      -- dentro de la misma transacción. Para Auditoría empresarial se muestra
      -- como una sola operación: el pago confirmado.

      and not (
        event.entity_type = 'licenses'
        and event.action = 'update'
        and exists (
          select 1
          from public.audit_events payment_event
          where payment_event.project_id = event.project_id
            and payment_event.entity_type = 'payments'
            and payment_event.action = 'insert'
            and payment_event.metadata#>>'{new,license_id}' = event.entity_id
            and payment_event.actor_id is not distinct from event.actor_id
            and abs(
              extract(epoch from (payment_event.created_at - event.created_at))
            ) <= 5
        )
      )

      and not (
        event.entity_type = 'preinvoices'
        and event.action = 'update'
        and event.metadata#>>'{new,status}' = 'paid'
        and exists (
          select 1
          from public.audit_events payment_event
          where payment_event.project_id = event.project_id
            and payment_event.entity_type = 'payments'
            and payment_event.action = 'insert'
            and payment_event.metadata#>>'{new,preinvoice_id}' = event.entity_id
            and payment_event.actor_id is not distinct from event.actor_id
            and abs(
              extract(epoch from (payment_event.created_at - event.created_at))
            ) <= 5
        )
      )

      and not (
        event.entity_type = 'payments'
        and event.action = 'update'
        and exists (
          select 1
          from public.audit_events payment_event
          where payment_event.project_id = event.project_id
            and payment_event.entity_type = 'payments'
            and payment_event.action = 'insert'
            and payment_event.entity_id = event.entity_id
            and payment_event.actor_id is not distinct from event.actor_id
            and abs(
              extract(epoch from (payment_event.created_at - event.created_at))
            ) <= 5
        )
      )

      -- P0-E ya genera un evento semántico de anulación.
      -- Ocultamos el UPDATE técnico del mismo pago para no duplicar la operación.
      and not (
        event.entity_type = 'payments'
        and event.action = 'update'
        and event.metadata#>>'{new,status}' = 'cancelled'
        and coalesce(event.metadata#>>'{old,status}', '') in ('paid', 'complimentary')
        and exists (
          select 1
          from public.audit_events semantic_event
          where semantic_event.project_id = event.project_id
            and semantic_event.action = 'payment_cancelled_safe'
            and semantic_event.entity_id = event.entity_id
            and abs(
              extract(
                epoch from (semantic_event.created_at - event.created_at)
              )
            ) <= 120
        )
      )

      -- La prefactura cancelada como consecuencia del mismo pago queda
      -- representada dentro del evento semántico de anulación.
      and not (
        event.entity_type = 'preinvoices'
        and event.action = 'update'
        and event.metadata#>>'{new,status}' = 'cancelled'
        and exists (
          select 1
          from public.audit_events semantic_event
          where semantic_event.project_id = event.project_id
            and semantic_event.action = 'payment_cancelled_safe'
            and semantic_event.entity_id =
              event.metadata#>>'{new,paid_payment_id}'
            and abs(
              extract(
                epoch from (semantic_event.created_at - event.created_at)
              )
            ) <= 120
        )
      )

      -- Lo mismo para la corrección de licencia causada por una anulación segura.
      and not (
        event.entity_type = 'licenses'
        and event.action = 'update'
        and exists (
          select 1
          from public.audit_events semantic_event
          where semantic_event.project_id = event.project_id
            and semantic_event.action = 'payment_cancelled_safe'
            and semantic_event.metadata#>>'{payment,license_id}' =
              event.entity_id
            and abs(
              extract(
                epoch from (semantic_event.created_at - event.created_at)
              )
            ) <= 120
        )
      )
  ),
  classified as (
    select
      business_event.*,
      case
        when business_event.entity_type in (
          'payments',
          'payment',
          'preinvoices',
          'billing_receipts'
        ) then 'cobros'

        when business_event.entity_type in (
          'licenses',
          'license_plans',
          'license_devices'
        ) then 'licencias'

        when business_event.entity_type in (
          'commercial_leads',
          'commercial_campaigns',
          'referral_relationships',
          'referral_reward_ledger'
        ) then 'comercial'

        when business_event.entity_type = 'profiles'
          then 'clientes'

        when business_event.entity_type in (
          'projects',
          'project_members',
          'project_whatsapp_settings',
          'project_exchange_settings',
          'project_test_settings',
          'project_referral_settings'
        ) then 'administracion'

        else 'otros'
      end as area_value,

      case
        when business_event.entity_type in ('payments', 'payment')
          then 'Pago'
        when business_event.entity_type = 'preinvoices'
          then 'Prefactura'
        when business_event.entity_type = 'billing_receipts'
          then 'Documento de cobro'
        when business_event.entity_type = 'licenses'
          then 'Licencia'
        when business_event.entity_type = 'license_plans'
          then 'Plan'
        when business_event.entity_type = 'license_devices'
          then 'Dispositivo'
        when business_event.entity_type = 'profiles'
          then 'Cliente'
        when business_event.entity_type = 'commercial_leads'
          then 'Seguimiento comercial'
        when business_event.entity_type = 'commercial_campaigns'
          then 'Campaña'
        when business_event.entity_type = 'referral_relationships'
          then 'Referido'
        when business_event.entity_type = 'referral_reward_ledger'
          then 'Beneficio de referido'
        when business_event.entity_type = 'project_members'
          then 'Equipo y permisos'
        when business_event.entity_type = 'project_exchange_settings'
          then 'Tasa de cambio'
        when business_event.entity_type = 'project_whatsapp_settings'
          then 'WhatsApp'
        when business_event.entity_type = 'project_test_settings'
          then 'Modo de pruebas'
        when business_event.entity_type = 'project_referral_settings'
          then 'Configuración de referidos'
        when business_event.entity_type = 'projects'
          then 'Proyecto'
        else business_event.entity_type
      end as entity_label_value,

      case
        when business_event.action = 'payment_cancelled_safe'
          then 'critical'

        when business_event.entity_type = 'project_members'
          and business_event.action in ('insert', 'update', 'delete')
          then 'critical'

        when business_event.entity_type = 'project_exchange_settings'
          and business_event.action = 'update'
          then 'critical'

        when business_event.entity_type in ('payments', 'payment')
          and business_event.action = 'delete'
          then 'critical'

        when business_event.entity_type in (
          'payments',
          'payment',
          'preinvoices',
          'licenses',
          'license_plans',
          'referral_relationships',
          'referral_reward_ledger',
          'projects'
        ) then 'important'

        else 'normal'
      end as importance_value
    from business_events business_event
  ),
  decorated as (
    select
      classified.*,
      case
        when classified.action = 'payment_cancelled_safe'
          then 'Pago anulado'
        when classified.action = 'delete_inactive_plan'
          then 'Plan eliminado'
        when classified.entity_type in ('payments', 'payment')
          and classified.action = 'insert'
          and classified.metadata#>>'{new,status}' = 'paid'
          then 'Pago confirmado'

        when classified.entity_type in ('payments', 'payment')
          and classified.action = 'insert'
          then 'Pago registrado'

        when classified.action = 'insert'
          then 'Creación de ' || lower(classified.entity_label_value)
        when classified.action = 'update'
          then 'Actualización de ' || lower(classified.entity_label_value)
        when classified.action = 'delete'
          then 'Eliminación de ' || lower(classified.entity_label_value)
        else initcap(replace(classified.action, '_', ' '))
      end as action_label_value
    from classified
  )
  select
    decorated.id,
    decorated.actor_id,
    decorated.actor_email_value,
    decorated.actor_name_value,
    decorated.actor_role_value,
    decorated.action,
    decorated.action_label_value,
    decorated.area_value,
    decorated.importance_value,
    decorated.entity_type,
    decorated.entity_label_value,
    decorated.entity_id,
    nullif(btrim(decorated.metadata->>'reason'), ''),
    decorated.metadata,
    decorated.ip_address,
    decorated.user_agent,
    decorated.created_at,
    count(*) over() as total_count
  from decorated
  order by decorated.created_at desc, decorated.id desc
  limit least(
    greatest(coalesce(target_limit, 2000), 1),
    5000
  );
end;
$function$
;


-- Exact native company reads; geometry/GPS provider fixture is synthetic.
CREATE OR REPLACE FUNCTION app_private.tuktuk_company_admin_intake_details_v3(p_project uuid, p_intake uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if not app_private.tuktuk_company_manager(p_project) or not exists(select 1 from app_private.tuktuk_company_intakes_v3 where id=p_intake and project_id=p_project) then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 return (select coalesce(jsonb_agg(jsonb_build_object('parcel_key',d.parcel_key,'recipient_name',d.recipient_name,'phone',d.phone,'alternate_phone',d.alternate_phone,'address',d.address,'reference',d.reference,'weight_g',d.weight_g,'length_mm',d.length_mm,'width_mm',d.width_mm,'height_mm',d.height_mm,'window_from',d.window_from,'window_until',d.window_until,'reviewed_load',to_jsonb(l)-'intake_id'-'parcel_key') order by d.parcel_key),'[]'::jsonb) from app_private.tuktuk_company_intake_parcels_v3 d left join app_private.tuktuk_company_intake_loads_v3 l on l.intake_id=d.intake_id and l.parcel_key=d.parcel_key where d.intake_id=p_intake);
end $function$
;

CREATE OR REPLACE FUNCTION app_private.tuktuk_company_admin_intakes_v3(p_project uuid, p_limit integer DEFAULT 25)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if not app_private.tuktuk_company_manager(p_project) then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 if p_limit is null or p_limit not between 1 and 50 then raise exception 'INTAKE_INVALID_LIMIT' using errcode='22023';end if;
 return (select coalesce(jsonb_agg(jsonb_build_object('intake_id',i.id,'company_name',c.name,'created_at',i.created_at,'deliveries',stats.n,'unmeasured',case when r.intake_id is null then stats.m else 0 end,'originally_unmeasured',stats.m,'state',case when r.intake_id is not null then 'measurements_reviewed' else 'pending_load_review' end) order by i.created_at desc),'[]'::jsonb)
 from (select * from app_private.tuktuk_company_intakes_v3 where project_id=p_project order by created_at desc limit p_limit)i join public.tuktuk_company_accounts c on c.id=i.company_id
 cross join lateral(select count(*) n,count(*) filter(where weight_g is null or length_mm is null or width_mm is null or height_mm is null) m from app_private.tuktuk_company_intake_parcels_v3 d where d.intake_id=i.id)stats
 left join app_private.tuktuk_company_intake_reviews_v3 r on r.intake_id=i.id);
end $function$
;

CREATE OR REPLACE FUNCTION app_private.admin_tuktuk_company_tracking_position_v1(p_project uuid, p_company uuid, p_execution uuid, p_day date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if not app_private.tuktuk_company_manager(p_project) or p_execution is null or p_day is null or p_day<>(now() at time zone 'America/Havana')::date
 or (p_company is not null and not exists(select 1 from public.tuktuk_company_accounts where id=p_company and project_id=p_project and active)) then raise exception 'TRACKING_FORBIDDEN' using errcode='42501';end if;
 return coalesce(app_private.tuktuk_company_tracking_position_core_v1(p_project,p_company,p_execution,p_day),app_private.tuktuk_company_manual_tracking_position_v1(p_project,p_company,p_execution,p_day),app_private.tuktuk_own_fleet_tracking_position_v2(p_project,p_company,p_execution,p_day,false));
end $function$
;

CREATE OR REPLACE FUNCTION app_private.admin_tuktuk_company_tracking_v1(p_project uuid, p_company uuid, p_day date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if not app_private.tuktuk_company_manager(p_project) or p_day is null or p_day<>(now() at time zone 'America/Havana')::date
 or (p_company is not null and not exists(select 1 from public.tuktuk_company_accounts where id=p_company and project_id=p_project and active)) then
  raise exception 'TRACKING_FORBIDDEN' using errcode='42501';end if;
 return app_private.tuktuk_company_tracking_with_own_v2(p_project,p_company,p_day,false,app_private.tuktuk_company_tracking_merge_manual_v1(p_project,p_company,p_day));
end $function$
;

CREATE OR REPLACE FUNCTION public.admin_tuktuk_company_intake_details_v3(p_project uuid, p_intake uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$select app_private.tuktuk_company_admin_intake_details_v3($1,$2)$function$
;

CREATE OR REPLACE FUNCTION public.admin_tuktuk_company_intake_list_v3(p_project uuid, p_limit integer DEFAULT 25)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$select app_private.tuktuk_company_admin_intakes_v3($1,$2)$function$
;

CREATE OR REPLACE FUNCTION public.admin_tuktuk_company_tracking_position_v1(p_project uuid, p_company uuid, p_execution uuid, p_day date)
 RETURNS jsonb
 LANGUAGE sql
 SET search_path TO ''
AS $function$select app_private.admin_tuktuk_company_tracking_position_v1($1,$2,$3,$4)$function$
;

CREATE OR REPLACE FUNCTION public.admin_tuktuk_company_tracking_v1(p_project uuid, p_company uuid, p_day date)
 RETURNS jsonb
 LANGUAGE sql
 SET search_path TO ''
AS $function$select app_private.admin_tuktuk_company_tracking_v1($1,$2,$3)$function$
;
