-- Metadata-only snapshot of deployed canonical functions (2027-01-01).
-- NO production rows, identifiers, credentials or deployment. Fixture only.
-- prosrc md5: a52ea7645ac595ce417ce2251a96e224
create or replace function public.admin_get_marketplace_driver_360(target_project_id uuid, target_driver_user_id uuid) returns jsonb language plpgsql stable security definer set search_path='' as $function$
declare
  driver_row public.driver_profiles%rowtype;
  result jsonb;
begin
  perform app_private.require_project_permission(
    target_project_id,
    'marketplace.view'
  );

  select * into driver_row
  from public.driver_profiles d
  where d.project_id=target_project_id
    and d.user_id=target_driver_user_id;

  if not found then
    raise exception 'MARKETPLACE_DRIVER_NOT_FOUND' using errcode='P0002';
  end if;

  select jsonb_build_object(
    'account',
      (
        select to_jsonb(p)
        from public.profiles p
        where p.id=target_driver_user_id
      ),
    'driver',
      to_jsonb(driver_row),
    'vehicles',
      coalesce(
        (
          select jsonb_agg(
            jsonb_build_object(
              'vehicle',to_jsonb(v),
              'assignment',to_jsonb(a),
              'services',
                coalesce(
                  (
                    select jsonb_agg(to_jsonb(vs) order by vs.service_code)
                    from public.vehicle_services vs
                    where vs.project_id=v.project_id
                      and vs.vehicle_id=v.id
                  ),
                  '[]'::jsonb
                )
            )
            order by a.created_at,v.id
          )
          from public.driver_vehicle_assignments a
          join public.vehicles v
            on v.project_id=a.project_id and v.id=a.vehicle_id
          where a.project_id=target_project_id
            and a.driver_user_id=target_driver_user_id
        ),
        '[]'::jsonb
      ),
    'promotion',
      (
        select to_jsonb(t)
        from public.marketplace_work_trials t
        where t.project_id=target_project_id
          and t.user_id=target_driver_user_id
      ),
    'jobs_summary',
      jsonb_build_object(
        'total',
          (
            select count(*)
            from public.jobs j
            where j.project_id=target_project_id
              and j.assigned_driver_user_id=target_driver_user_id
              and j.test_deleted_at is null
              and not j.is_test
          ),
        'completed_or_settled',
          (
            select count(*)
            from public.jobs j
            where j.project_id=target_project_id
              and j.assigned_driver_user_id=target_driver_user_id
              and j.test_deleted_at is null
              and not j.is_test
              and j.status in ('completed','settled')
          ),
        'active',
          (
            select count(*)
            from public.jobs j
            where j.project_id=target_project_id
              and j.assigned_driver_user_id=target_driver_user_id
              and j.test_deleted_at is null
              and not j.is_test
              and j.status in ('accepted','en_route','pickup','in_progress','incident')
          )
      ),
    'referral',
      jsonb_build_object(
        'code',
          (
            select c.code
            from public.project_referral_codes c
            where c.project_id=target_project_id
              and c.user_id=target_driver_user_id
            limit 1
          ),
        'referred_count',
          (
            select count(*)
            from public.referral_relationships r
            where r.project_id=target_project_id
              and r.referrer_user_id=target_driver_user_id
          ),
        'rewarded_count',
          (
            select count(*)
            from public.marketplace_referral_rewards r
            where r.project_id=target_project_id
              and r.referrer_user_id=target_driver_user_id
          )
      ),
    'ratings',
      jsonb_build_object(
        'count',
          (
            select count(*)
            from public.marketplace_driver_customer_ratings r
            where r.project_id=target_project_id
              and r.driver_user_id=target_driver_user_id
              and exists (select 1 from public.jobs history_job where history_job.project_id=r.project_id and history_job.id=r.job_id and history_job.test_deleted_at is null and not history_job.is_test)
          ),
        'average',
          (
            select round(avg(r.stars)::numeric,2)
            from public.marketplace_driver_customer_ratings r
            where r.project_id=target_project_id
              and r.driver_user_id=target_driver_user_id
              and exists (select 1 from public.jobs history_job where history_job.project_id=r.project_id and history_job.id=r.job_id and history_job.test_deleted_at is null and not history_job.is_test)
          )
      ),
    'incidents',
      (
        select count(*)
        from public.jobs j
        where j.project_id=target_project_id
          and j.assigned_driver_user_id=target_driver_user_id
              and j.test_deleted_at is null
              and not j.is_test
          and j.status='incident'
      )
  )
  into result;

  return result;
end;
$function$;

-- prosrc md5: 996da6af48c48edb981171628b7fff81
create or replace function public.admin_get_marketplace_job_detail(target_project_id uuid, target_job_id uuid) returns jsonb language plpgsql volatile security definer set search_path='' as $function$
declare can_customers boolean; can_pay boolean; result jsonb;
begin
  perform app_private.require_project_permission(target_project_id, 'marketplace.view'); can_customers:=app_private.has_project_permission(target_project_id,'customers.view'); can_pay:=app_private.has_project_permission(target_project_id,'payments.view');
  select jsonb_build_object(
    'job',jsonb_build_object('job_id',j.id,'status',case when j.status='published' and j.assigned_driver_user_id is null and j.expires_at<=now() then 'expired' else j.status end,'service_code',j.service_code,'final_price',j.final_price,'currency',j.currency,'published_at',j.published_at,'expires_at',j.expires_at,'created_at',j.created_at,'incident_from_status',j.incident_from_status,'incident_opened_at',j.incident_opened_at,'incident_reason',j.incident_reason),
    'service_request',jsonb_build_object('service_code',sr.service_code,'origin_text',sr.origin_text,'destination_text',sr.destination_text,'scheduled_for',sr.scheduled_for,'passenger_count',sr.passenger_count,'cargo_weight_kg',sr.cargo_weight_kg,'cargo_volume_m3',sr.cargo_volume_m3,'cargo_length_cm',sr.cargo_length_cm,'cargo_width_cm',sr.cargo_width_cm,'cargo_height_cm',sr.cargo_height_cm,'required_body_type',sr.required_body_type,'created_at',sr.created_at,'customer_id',case when can_customers then sr.customer_id end,'notes',case when can_customers then sr.notes end),
    'assignment',case when a.id is null then null else jsonb_build_object('driver_user_id',a.driver_user_id,'vehicle_id',a.vehicle_id,'accepted_at',a.accepted_at,'completed_at',a.completed_at,'cancelled_at',a.cancelled_at,'billing_mode',case when can_pay then a.billing_mode end,'commission_amount_snapshot',case when can_pay then a.commission_amount_snapshot end) end,
    'timeline',coalesce((select jsonb_agg(jsonb_build_object('event_id',e.id,'from_status',e.from_status,'to_status',e.to_status,'action',e.action,'actor_kind',e.actor_kind,'actor_user_id',e.actor_user_id,'reason',e.reason,'created_at',e.created_at,'customer_id',case when can_customers then e.customer_id end,'metadata',case when e.action='incident_resolved' then jsonb_build_object('resolution',e.metadata->'resolution','resolution_id',e.metadata->'resolution_id') else '{}'::jsonb end) order by e.created_at,e.id) from public.job_events e where e.project_id=j.project_id and e.job_id=j.id),'[]'::jsonb),
    'incident_resolution',case when ir.id is null then null else jsonb_build_object('resolution_id',ir.id,'resolution',ir.resolution,'resolution_note',ir.resolution_note,'resolved_at',ir.resolved_at,'resolved_by',ir.resolved_by,'ledger_transaction_id',case when can_pay then ir.ledger_transaction_id end) end,
    'customer',case when can_customers then jsonb_build_object('customer_id',c.id,'display_name',c.display_name,'whatsapp_phone',c.whatsapp_phone) else null end,
    'financial',case when can_pay and cr.id is not null then jsonb_build_object('reservation_id',cr.id,'reservation_status',cr.status,'amount',cr.amount,'currency',cr.currency,'opened_at',cr.opened_at,'consumed_at',cr.consumed_at,'released_at',cr.released_at,'release_reason',cr.release_reason,'ledger_transaction_id',cr.ledger_transaction_id) else null end)
  into result from public.jobs j join public.service_requests sr on sr.project_id=j.project_id and sr.id=j.service_request_id join public.customers c on c.project_id=sr.project_id and c.id=sr.customer_id
  left join public.job_assignments a on a.project_id=j.project_id and a.job_id=j.id left join public.commission_reservations cr on cr.project_id=j.project_id and cr.job_id=j.id left join public.marketplace_incident_resolutions ir on ir.project_id=j.project_id and ir.job_id=j.id
  where j.project_id=target_project_id and j.id=target_job_id;
  if result is null then raise exception 'JOB_NOT_FOUND' using errcode='P0002'; end if; return result;
end;
$function$;
