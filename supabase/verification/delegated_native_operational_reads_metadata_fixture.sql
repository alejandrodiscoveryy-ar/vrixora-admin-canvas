-- Metadata-only copies of reviewed installed read function bodies for isolated tests.
-- No production rows, secrets or identifiers. Never deploy this fixture.
-- body md5: 996da6af48c48edb981171628b7fff81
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

-- body md5: 30a5558eb91c341ec52a5cb1ca0f15e5
create or replace function public.admin_get_marketplace_job_radar_analysis(target_project_id uuid, target_job_id uuid) returns jsonb language plpgsql stable security definer set search_path='' as $function$
declare
 v_trace public.marketplace_job_radar_trace%rowtype;
 v_job public.jobs%rowtype;
 v_impacts jsonb;
begin
 perform app_private.require_project_permission(target_project_id,'marketplace.view');
 select * into v_job from public.jobs j
 where j.project_id=target_project_id and j.id=target_job_id and j.test_deleted_at is null;
 if not found then raise exception 'RADAR_JOB_NOT_FOUND' using errcode='P0002'; end if;
 select * into v_trace from public.marketplace_job_radar_trace t
 where t.project_id=target_project_id and t.job_id=target_job_id;

 select coalesce(jsonb_agg(jsonb_build_object(
   'driver_user_id', n.user_id,
   'radius_stage', n.data->'radar_stage',
   'radius_limit_km', n.data->'radar_radius_km',
   'distance_km_at_selection', n.data->'radar_distance_km_at_selection'
 ) order by n.created_at,n.id),'[]'::jsonb)
 into v_impacts
 from (
   select distinct on (o.user_id) o.user_id,o.data,o.created_at,o.id
   from public.notification_outbox o
   where o.project_id=target_project_id and o.kind='marketplace_job_available'
     and (o.dedupe_key='marketplace-job:'||target_job_id::text
       or o.dedupe_key like 'marketplace-job:'||target_job_id::text||':reminder:%')
   order by o.user_id,o.created_at,o.id
 ) n;

 return jsonb_build_object(
  'status',case when v_trace.job_id is null then 'unrecorded'
                when v_trace.radar_used then 'yes' else 'no' end,
  'first_evaluation_at',v_trace.first_evaluation_at,
  'first_radar_at',v_trace.first_radar_at,
  'evaluation_count',v_trace.evaluation_count,
  'total_offers_enqueued',v_trace.total_offers_enqueued,
  'radar_settings',coalesce(v_trace.radar_settings,'{}'::jsonb),
  'impacts',coalesce(v_impacts,'[]'::jsonb)
 );
end;
$function$;

-- body md5: 4ce014a01e952fa75b088f69792bab52
create or replace function public.admin_get_marketplace_overview(target_project_id uuid) returns TABLE(server_time timestamp with time zone, drivers_total bigint, drivers_active bigint, drivers_suspended bigint, drivers_trial_active bigint, drivers_post_trial_active bigint, jobs_published bigint, jobs_active bigint, jobs_incident_open bigint, jobs_incident_resolved bigint, pending_topups bigint) language plpgsql volatile security definer set search_path='' as $function$
declare can_pay boolean;
begin
  perform app_private.require_project_permission(target_project_id,'marketplace.view');
  can_pay:=app_private.has_project_permission(target_project_id,'payments.view');

  return query select
    now(),
    count(*)::bigint,
    count(*) filter(where d.status='active' and d.suspended_at is null)::bigint,
    count(*) filter(where d.status='suspended')::bigint,
    count(*) filter(
      where d.status='active' and d.suspended_at is null
        and app_private.has_active_marketplace_work_trial(d.user_id)
    )::bigint,
    count(*) filter(
      where d.status='active' and d.suspended_at is null
        and not app_private.has_active_marketplace_work_trial(d.user_id)
        and (app_private.has_confirmed_marketplace_initial_deposit(d.user_id) OR app_private.wallet_transition_active(d.project_id))
        and app_private.wallet_debt(d.project_id,d.user_id)=0
    )::bigint,
    (select count(*) from public.jobs j
      where j.project_id=target_project_id and not j.is_test
        and j.test_deleted_at is null and j.status='published' and (j.expires_at is null or j.expires_at>now()))::bigint,
    (select count(*) from public.jobs j
      where j.project_id=target_project_id and not j.is_test
        and j.test_deleted_at is null
        and j.status in ('accepted','en_route','pickup','in_progress','completed'))::bigint,
    (select count(*)
      from public.jobs j
      left join public.marketplace_incident_resolutions r
        on r.project_id=j.project_id and r.job_id=j.id
      where j.project_id=target_project_id and not j.is_test
        and j.test_deleted_at is null and j.status='incident' and r.id is null)::bigint,
    (select count(*)
      from public.marketplace_incident_resolutions r
      join public.jobs j on j.project_id=r.project_id and j.id=r.job_id
      where r.project_id=target_project_id and not j.is_test and j.test_deleted_at is null)::bigint,
    case when can_pay then
      (select count(*) from public.topups t
       where t.project_id=target_project_id and t.status='requested')::bigint
    else null end
  from public.driver_profiles d
  where d.project_id=target_project_id;
end;
$function$;

-- body md5: 0e2f3abab1726d0834b83b54a0c73fa2
create or replace function public.admin_list_marketplace_drivers(target_project_id uuid, target_limit integer, target_before_created_at timestamp with time zone, target_before_user_id uuid) returns TABLE(user_id uuid, display_name text, phone text, status text, activated_at timestamp with time zone, suspended_at timestamp with time zone, suspension_reason text, created_at timestamp with time zone, trial_started_at timestamp with time zone, trial_ends_at timestamp with time zone, trial_active boolean, initial_deposit_confirmed boolean, vehicle_id text, vehicle_name text, vehicle_status text, vehicle_category_code text, vehicle_propulsion_code text, vehicle_brand text, vehicle_model text, is_active_assignment boolean, is_available boolean, services jsonb, wallet_total_balance numeric, wallet_reserved_balance numeric, wallet_available_balance numeric) language plpgsql volatile security definer set search_path='' as $function$
declare can_pay boolean;
begin
  perform app_private.require_project_permission(target_project_id, 'marketplace.view');
  if (target_before_created_at is null) <> (target_before_user_id is null) then raise exception 'INVALID_PAGINATION_CURSOR' using errcode='22023'; end if;
  can_pay := app_private.has_project_permission(target_project_id, 'payments.view');
  return query select d.user_id, p.display_name, p.phone, d.status, d.activated_at, d.suspended_at, d.suspension_reason, d.created_at,
    t.started_at, t.ends_at, app_private.has_active_marketplace_work_trial(d.user_id), w.initial_deposit_confirmed_at is not null,
    a.vehicle_id, v.name, v.marketplace_status, v.category_code, v.propulsion_code, v.brand, v.model, a.is_active, a.is_available,
    coalesce((select jsonb_agg(s.service_code order by s.service_code) from public.vehicle_services s where s.project_id=d.project_id and s.vehicle_id=a.vehicle_id and s.enabled), '[]'::jsonb),
    case when can_pay then app_private.marketplace_wallet_total_balance(d.project_id,d.user_id) end,
    case when can_pay then app_private.marketplace_wallet_reserved_balance(d.project_id,d.user_id) end,
    case when can_pay then app_private.marketplace_wallet_available_balance(d.project_id,d.user_id) end
  from public.driver_profiles d join public.profiles p on p.id=d.user_id
  left join public.marketplace_work_trials t on t.project_id=d.project_id and t.user_id=d.user_id
  left join public.wallets w on w.project_id=d.project_id and w.user_id=d.user_id
  left join lateral (
    select a0.project_id, a0.driver_user_id, a0.vehicle_id, a0.is_active, a0.is_available
    from public.driver_vehicle_assignments a0
    join public.vehicles v0 on v0.project_id=a0.project_id and v0.id=a0.vehicle_id
    where a0.project_id=d.project_id and a0.driver_user_id=d.user_id and v0.deleted_at is null
    order by (a0.is_active and v0.marketplace_status='active') desc,
             a0.is_active desc,
             a0.updated_at desc nulls last,
             a0.vehicle_id
    limit 1
  ) a on true
  left join public.vehicles v on v.project_id=a.project_id and v.id=a.vehicle_id
  where d.project_id=target_project_id and (target_before_created_at is null or (d.created_at,d.user_id)<(target_before_created_at,target_before_user_id))
  order by d.created_at desc,d.user_id desc limit least(greatest(coalesce(target_limit,100),1),200);
end;
$function$;

-- body md5: bd16f7636273f82833841b6a6e7cf4c1
create or replace function public.admin_lookup_marketplace_dispatch_reference(target_project_id uuid, target_reference text) returns jsonb language plpgsql stable security definer set search_path='' as $function$
declare v_entry record; v_source record; v_ref text:=upper(trim(target_reference));
begin
  perform app_private.require_marketplace_care_manual_admin(target_project_id);
  if not app_private.dispatch_references_live(target_project_id)
    or v_ref is null or v_ref !~ '^TUK-[2-9A-HJ-NP-Z]{5}$' then return null; end if;
  select r.* into v_entry from app_private.marketplace_dispatch_references r
  where r.project_id=target_project_id and r.reference=v_ref;
  if not found then return null; end if;
  select * into v_source from app_private.resolve_marketplace_dispatch_reference(
    target_project_id,v_entry.entity_kind,v_entry.entity_id);
  if not found or v_source.canonical_kind is distinct from v_entry.entity_kind
    or v_source.canonical_id is distinct from v_entry.entity_id then return null; end if;
  return jsonb_build_object('reference',v_entry.reference,'entity_kind',v_entry.entity_kind,
    'entity_id',v_source.actionable_entity_id,'job_id',v_source.resolved_job_id);
end
$function$;

-- body md5: c96c4de9ba5e0dc9f827153fd52f480d
create or replace function public.admin_marketplace_dispatch_references_ready(target_project_id uuid) returns boolean language plpgsql stable security definer set search_path='' as $function$
begin
  perform app_private.require_marketplace_care_manual_admin(target_project_id);
  return app_private.dispatch_references_live(target_project_id);
exception when insufficient_privilege then return false;
end
$function$;

-- body md5: 73a06d55f7d6ae28a92a8790416718fd
create or replace function app_private.dispatch_references_live(p_project uuid) returns boolean language sql stable security invoker set search_path='' as $function$
  select exists(
    select 1 from app_private.marketplace_dispatch_reference_policy p
    where p.project_id=p_project and p.enabled
  )
$function$;

-- body md5: 8c4d897a2a4e3f6c8ce210b0401975cf
create or replace function app_private.resolve_marketplace_dispatch_reference(p_project uuid, p_kind text, p_id uuid) returns TABLE(canonical_kind text, canonical_id uuid, resolved_job_id uuid, actionable_entity_id uuid) language plpgsql stable security invoker set search_path='' as $function$
declare
  v_kind text:=p_kind;
  v_id uuid:=p_id;
  v_job uuid;
  v_request uuid;
  v_ids uuid[];
  v_previous uuid;
  v_next uuid;
  v_current uuid;
  v_seen uuid[]:='{}'::uuid[];
  v_open uuid;
  v_candidate uuid;
  v_actionable uuid;
begin
  if p_project is null or p_id is null or p_kind is null then return; end if;
  if v_kind not in ('job','request','quote','open_offer','assignment') then return; end if;

  if v_kind='request' then
    if not exists(select 1 from public.service_requests r where r.project_id=p_project and r.id=v_id)
      then return; end if;
    select j.id into v_job from public.jobs j where j.project_id=p_project and j.service_request_id=v_id;
    if v_job is null then
      return query select 'request'::text,v_id,null::uuid,v_id;
      return;
    end if;
    v_kind:='job'; v_id:=v_job;
  end if;

  if v_kind='job' then
    select j.id,j.service_request_id into v_job,v_request from public.jobs j
    where j.project_id=p_project and j.id=v_id and not j.is_test and j.test_deleted_at is null;
    if not found then return; end if;

    select o.id into v_candidate from app_private.marketplace_open_scheduled_offers o
    where o.project_id=p_project and o.job_id=v_job;
    if found then v_kind:='open_offer'; v_id:=v_candidate;
    else
      select array_agg(q.id) into v_ids from public.marketplace_admin_whatsapp_quotes q
      where q.project_id=p_project and q.job_id=v_job;
      if coalesce(cardinality(v_ids),0)>1 then return; end if;
      if cardinality(v_ids)=1 then v_kind:='quote'; v_id:=v_ids[1];
      else
        select l.assignment_id into v_candidate from app_private.marketplace_scheduled_commercial_links l
        where l.project_id=p_project and l.job_id=v_job;
        if found then v_kind:='assignment'; v_id:=v_candidate;
        else return query select 'request'::text,v_request,v_job,v_request; return;
        end if;
      end if;
    end if;
  end if;

  if v_kind='quote' then
    if not exists(select 1 from public.marketplace_admin_whatsapp_quotes q
      where q.project_id=p_project and q.id=v_id) then return; end if;
    -- Compatibility with the independent correction migration: to_jsonb
    -- yields null on the old schema. Correction links are old -> successor.
    -- Walk back to the original commercial request, never the private token.
    loop
      if v_id=any(v_seen) or cardinality(v_seen)>=64 then return; end if;
      v_seen:=array_append(v_seen,v_id);
      select array_agg(q.id) into v_ids
        from public.marketplace_admin_whatsapp_quotes q
        where q.project_id=p_project and to_jsonb(q)->>'superseded_by_quote_id'=v_id::text;
      if coalesce(cardinality(v_ids),0)>1 then return; end if;
      exit when coalesce(cardinality(v_ids),0)=0;
      v_id:=v_ids[1];
    end loop;
    -- Lookup from an earlier reference follows the committed successor chain.
    v_current:=v_id; v_seen:='{}'::uuid[];
    loop
      if v_current=any(v_seen) or cardinality(v_seen)>=64 then return; end if;
      v_seen:=array_append(v_seen,v_current);
      select q.job_id, nullif(to_jsonb(q)->>'superseded_by_quote_id','')::uuid
      into v_candidate,v_next from public.marketplace_admin_whatsapp_quotes q
      where q.project_id=p_project and q.id=v_current;
      if not found then return; end if;
      exit when v_next is null;
      v_current:=v_next;
    end loop;
    v_actionable:=v_current;
    if v_job is null then v_job:=v_candidate;
    elsif v_candidate is distinct from v_job then return;
    end if;
  elsif v_kind='assignment' then
    -- Reassignment is the same service, unlike the independently created return.
    -- A scheduled open offer's accepted assignment retains the offer identity.
    loop
      if v_id=any(v_seen) or cardinality(v_seen)>=64 then return; end if;
      v_seen:=array_append(v_seen,v_id);
      select a.reassigned_from_id into v_previous
      from app_private.marketplace_scheduled_assignments a where a.project_id=p_project and a.id=v_id;
      if not found then return; end if;
      select o.id into v_open from app_private.marketplace_open_scheduled_offers o
      where o.project_id=p_project and o.assignment_id=v_id;
      if found then v_kind:='open_offer'; v_id:=v_open; exit; end if;
      exit when v_previous is null;
      v_id:=v_previous;
    end loop;
    if v_kind='assignment' then
      with recursive descendants as (
        select a.id,a.created_at,array[a.id] path from app_private.marketplace_scheduled_assignments a
        where a.project_id=p_project and a.id=v_id
        union all
        select a.id,a.created_at,d.path||a.id from app_private.marketplace_scheduled_assignments a
        join descendants d on a.reassigned_from_id=d.id
        where a.project_id=p_project and not a.id=any(d.path) and cardinality(d.path)<64
      )
      select d.id,l.job_id into v_actionable,v_candidate from descendants d
      left join app_private.marketplace_scheduled_commercial_links l on l.project_id=p_project and l.assignment_id=d.id
      order by d.created_at desc,d.id desc limit 1;
      if v_job is null then v_job:=v_candidate; end if;
    end if;
  end if;

  if v_kind='open_offer' then
    select o.job_id into v_candidate from app_private.marketplace_open_scheduled_offers o
    where o.project_id=p_project and o.id=v_id;
    if not found then return; end if;
    if v_job is null then v_job:=v_candidate; end if;
  end if;

  if v_job is not null and not exists(select 1 from public.jobs j
    where j.project_id=p_project and j.id=v_job and not j.is_test and j.test_deleted_at is null)
    then return; end if;
  return query select v_kind,v_id,v_job,coalesce(v_actionable,v_id);
end
$function$;

-- body md5: e2ca4f9a847e88b33f6b982f6b745c1b
create or replace function public.admin_list_marketplace_jobs(target_project_id uuid, target_status text, target_service_code text, target_limit integer, target_before_created_at timestamp with time zone, target_before_job_id uuid) returns TABLE(job_id uuid, status text, service_code text, origin_text text, destination_text text, scheduled_for timestamp with time zone, final_price numeric, currency text, published_at timestamp with time zone, expires_at timestamp with time zone, created_at timestamp with time zone, customer_display_name text, customer_whatsapp_phone text, driver_user_id uuid, driver_display_name text, driver_phone text, vehicle_id text, vehicle_name text, billing_mode text, commission_amount_snapshot numeric, reservation_status text, incident_from_status text, incident_opened_at timestamp with time zone, incident_reason text, is_test boolean) language plpgsql volatile security definer set search_path='' as $function$
declare can_customers boolean; can_pay boolean;
begin
  perform app_private.require_project_permission(target_project_id,'marketplace.view');
  if (target_before_created_at is null)<>(target_before_job_id is null) then
    raise exception 'INVALID_PAGINATION_CURSOR' using errcode='22023';
  end if;

  can_customers:=app_private.has_project_permission(target_project_id,'customers.view');
  can_pay:=app_private.has_project_permission(target_project_id,'payments.view');

  return query
  select
    j.id,case when j.status='published' and j.assigned_driver_user_id is null and j.expires_at<=now() then 'expired' else j.status end,j.service_code,r.origin_text,r.destination_text,r.scheduled_for,
    j.final_price,j.currency,j.published_at,j.expires_at,j.created_at,
    case when can_customers then c.display_name end,
    case when can_customers then c.whatsapp_phone end,
    a.driver_user_id,p.display_name,p.phone,a.vehicle_id,v.name,
    case when can_pay then a.billing_mode end,
    case when can_pay then a.commission_amount_snapshot end,
    case when can_pay then cr.status end,
    j.incident_from_status,j.incident_opened_at,j.incident_reason,j.is_test
  from public.jobs j
  join public.service_requests r
    on r.project_id=j.project_id and r.id=j.service_request_id
  join public.customers c
    on c.project_id=r.project_id and c.id=r.customer_id
  left join public.job_assignments a
    on a.project_id=j.project_id and a.job_id=j.id
  left join public.commission_reservations cr
    on cr.project_id=j.project_id and cr.job_id=j.id
  left join public.profiles p on p.id=a.driver_user_id
  left join public.vehicles v
    on v.project_id=j.project_id and v.id=a.vehicle_id
  where j.project_id=target_project_id
    and j.test_deleted_at is null
    and (target_status is null or (case when j.status='published' and j.assigned_driver_user_id is null and j.expires_at<=now() then 'expired' else j.status end)=target_status)
    and (target_service_code is null or j.service_code=target_service_code)
    and (target_before_created_at is null or (j.created_at,j.id)<(target_before_created_at,target_before_job_id))
  order by j.created_at desc,j.id desc
  limit least(greatest(coalesce(target_limit,100),1),200);
end;
$function$;

-- body md5: 2ef1bb7df1fe8e6d352a926ce4542774
create or replace function app_private.require_marketplace_care_manual_admin(target_project_id uuid) returns uuid language plpgsql volatile security invoker set search_path='' as $function$
declare
  v_actor uuid;
begin
  v_actor:=app_private.require_project_permission(target_project_id,'marketplace.manage');
  perform app_private.require_project_permission(target_project_id,'customers.view');
  if not exists (select 1 from public.project_members m
    join public.projects p on p.id=m.project_id
    where m.project_id=target_project_id and m.user_id=v_actor
      and m.role in ('owner','admin') and p.slug='tuktuk-control') then
    raise exception 'CARE_MANUAL_ADMIN_REQUIRED' using errcode='42501';
  end if;
  return v_actor;
end;
$function$;
