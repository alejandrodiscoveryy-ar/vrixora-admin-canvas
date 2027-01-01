-- Exact installed directory function metadata; fixture only, no production records.
CREATE OR REPLACE FUNCTION public.admin_get_marketplace_customer_360(target_project_id uuid, target_customer_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  result jsonb;
begin
  perform app_private.require_project_permission(target_project_id, 'marketplace.view');
  perform app_private.require_project_permission(target_project_id, 'customers.view');

  if not exists (
    select 1
    from public.customers c
    where c.project_id = target_project_id
      and c.id = target_customer_id
  ) then
    raise exception 'MARKETPLACE_CUSTOMER_NOT_FOUND' using errcode = 'P0002';
  end if;

  with customer_jobs as (
    select
      j.id,
      case
        when j.status = 'incident' and ir.resolution = 'completed' then 'settled'
        when j.status = 'incident' and ir.resolution = 'cancelled' then 'cancelled'
        else j.status
      end as effective_status,
      j.service_code,
      coalesce(sr.vehicle_category_code, j.pricing_vehicle_category_code) as vehicle_category_code,
      j.final_price,
      j.currency,
      j.created_at,
      case
        when j.status = 'incident' and ir.resolved_at is not null then ir.resolved_at
        else j.updated_at
      end as outcome_at,
      case
        when (j.pricing_breakdown ->> 'distance_km') ~ '^[0-9]+([.][0-9]+)?$'
          then (j.pricing_breakdown ->> 'distance_km')::numeric
        else null
      end as distance_km
    from public.service_requests sr
    join public.jobs j
      on j.project_id = sr.project_id
     and j.service_request_id = sr.id
    left join public.marketplace_incident_resolutions ir
      on ir.project_id = j.project_id
     and ir.job_id = j.id
    where sr.project_id = target_project_id
      and sr.customer_id = target_customer_id
      and coalesce(j.is_test, false) = false
      and j.test_deleted_at is null
  ),
  request_summary as (
    select count(*)::bigint as requests_total
    from public.service_requests sr
    left join public.jobs j
      on j.project_id = sr.project_id
     and j.service_request_id = sr.id
    where sr.project_id = target_project_id
      and sr.customer_id = target_customer_id
      and (
        j.id is null
        or (
          coalesce(j.is_test, false) = false
          and j.test_deleted_at is null
        )
      )
  ),
  summary as (
    select
      count(*) filter (
        where effective_status in ('completed', 'settled')
      )::bigint as trips_completed,
      count(*) filter (
        where effective_status in (
          'cancelled_by_customer',
          'cancelled_by_driver',
          'cancelled'
        )
      )::bigint as cancellations,
      coalesce(sum(distance_km) filter (
        where effective_status in ('completed', 'settled')
      ), 0)::numeric as distance_km,
      coalesce(sum(final_price) filter (
        where effective_status in ('completed', 'settled')
      ), 0)::numeric as total_spent,
      coalesce(avg(final_price) filter (
        where effective_status in ('completed', 'settled')
      ), 0)::numeric as average_ticket,
      max(outcome_at) filter (
        where effective_status in ('completed', 'settled')
      ) as last_service_at
    from customer_jobs
  ),
  modality_rows as (
    select
      service_code,
      vehicle_category_code,
      count(*)::bigint as trips_completed,
      coalesce(sum(distance_km), 0)::numeric as distance_km,
      coalesce(sum(final_price), 0)::numeric as total_spent
    from customer_jobs
    where effective_status in ('completed', 'settled')
    group by service_code, vehicle_category_code
  ),
  modalities as (
    select coalesce(
      jsonb_agg(
        jsonb_build_object(
          'service_code', service_code,
          'vehicle_category_code', vehicle_category_code,
          'trips_completed', trips_completed,
          'distance_km', distance_km,
          'total_spent', total_spent
        )
        order by trips_completed desc, service_code, vehicle_category_code
      ),
      '[]'::jsonb
    ) as value
    from modality_rows
  ),
  ratings as (
    select
      count(*)::bigint as given_count,
      round(coalesce(avg(r.stars), 0)::numeric, 2) as average_given
    from public.marketplace_customer_ratings r
    join public.jobs j
      on j.project_id = r.project_id
     and j.id = r.job_id
    where r.project_id = target_project_id
      and r.customer_id = target_customer_id
      and coalesce(j.is_test, false) = false
      and j.test_deleted_at is null
  )
  select jsonb_build_object(
    'customer', jsonb_build_object(
      'id', c.id,
      'display_name', c.display_name,
      'whatsapp_phone', c.whatsapp_phone,
      'email', c.email,
      'created_at', c.created_at,
      'updated_at', c.updated_at
    ),
    'summary', jsonb_build_object(
      'requests_total', rs.requests_total,
      'trips_completed', s.trips_completed,
      'cancellations', s.cancellations,
      'distance_km', s.distance_km,
      'total_spent', s.total_spent,
      'currency', 'CUP',
      'average_ticket', s.average_ticket,
      'last_service_at', s.last_service_at
    ),
    'ratings', jsonb_build_object(
      'given_count', r.given_count,
      'average_given', r.average_given
    ),
    'modalities', m.value
  )
  into result
  from public.customers c
  cross join request_summary rs
  cross join summary s
  cross join modalities m
  cross join ratings r
  where c.project_id = target_project_id
    and c.id = target_customer_id;

  return result;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.admin_get_marketplace_driver_verifications_v1(target_project_id uuid, target_driver_user_ids uuid[])
 RETURNS TABLE(driver_user_id uuid, verified boolean, verified_at timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED' using errcode='42501'; end if;
  perform app_private.require_project_permission(target_project_id,'marketplace.view');
  if coalesce(cardinality(target_driver_user_ids),0)>200 then
    raise exception 'TOO_MANY_DRIVERS' using errcode='22023';
  end if;
  return query
    select d.user_id, v.is_verified, case when v.is_verified then r.verified_at else null end
    from public.driver_profiles d
    left join app_private.marketplace_driver_identity_reviews r
      on r.project_id=d.project_id and r.driver_user_id=d.user_id
    cross join lateral (select app_private.marketplace_driver_identity_verified_v1(d.project_id,d.user_id) as is_verified) v
    where d.project_id=target_project_id and d.user_id=any(target_driver_user_ids);
end $function$
;

CREATE OR REPLACE FUNCTION public.admin_list_marketplace_customers_v2(target_project_id uuid, target_search text DEFAULT NULL::text, target_sort text DEFAULT 'points_desc'::text, target_limit integer DEFAULT 25, target_before_created_at timestamp with time zone DEFAULT NULL::timestamp with time zone, target_before_points bigint DEFAULT NULL::bigint, target_before_customer_id uuid DEFAULT NULL::uuid)
 RETURNS TABLE(customer_id uuid, display_name text, whatsapp_phone text, created_at timestamp with time zone, jobs_total bigint, jobs_active bigint, jobs_settled bigint, last_job_at timestamp with time zone, distance_km numeric, points bigint)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  normalized_search text := nullif(btrim(target_search), '');
begin
  perform app_private.require_project_permission(
    target_project_id,
    'marketplace.view'
  );

  perform app_private.require_project_permission(
    target_project_id,
    'customers.view'
  );

  if target_sort not in ('recent', 'points_desc') then
    raise exception 'INVALID_CUSTOMER_SORT'
      using errcode = '22023';
  end if;

  if target_sort = 'recent' then
    if
      (target_before_created_at is null)
        <> (target_before_customer_id is null)
      or target_before_points is not null
    then
      raise exception 'INVALID_PAGINATION_CURSOR'
        using errcode = '22023';
    end if;
  else
    if
      (target_before_points is null)
        <> (target_before_customer_id is null)
      or target_before_created_at is not null
    then
      raise exception 'INVALID_PAGINATION_CURSOR'
        using errcode = '22023';
    end if;
  end if;

  return query
  with customer_jobs as (
    select
      c.id as customer_id,
      j.id as job_id,
      j.created_at as job_created_at,
      case
        when j.status = 'incident'
          and ir.resolution = 'completed'
          then 'settled'
        when j.status = 'incident'
          and ir.resolution = 'cancelled'
          then 'cancelled'
        else j.status
      end as effective_status,
      case
        when
          (j.pricing_breakdown ->> 'distance_km')
            ~ '^[0-9]+([.][0-9]+)?$'
        then
          (j.pricing_breakdown ->> 'distance_km')::numeric
        else null
      end as distance_km
    from public.customers c
    left join public.service_requests sr
      on sr.project_id = c.project_id
     and sr.customer_id = c.id
    left join public.jobs j
      on j.project_id = sr.project_id
     and j.service_request_id = sr.id
     and coalesce(j.is_test, false) = false
     and j.test_deleted_at is null
    left join public.marketplace_incident_resolutions ir
      on ir.project_id = j.project_id
     and ir.job_id = j.id
    where c.project_id = target_project_id
      and not exists (
        select 1 from public.marketplace_admin_test_customers tc
        where tc.project_id=c.project_id and tc.customer_id=c.id
      )
  ),
  job_summary as (
    select
      cj.customer_id,
      count(cj.job_id)::bigint as jobs_total,
      count(cj.job_id) filter (
        where cj.effective_status in (
          'accepted',
          'en_route',
          'pickup',
          'in_progress',
          'completed'
        )
      )::bigint as jobs_active,
      count(cj.job_id) filter (
        where cj.effective_status = 'settled'
      )::bigint as jobs_settled,
      max(cj.job_created_at) as last_job_at,
      coalesce(
        sum(cj.distance_km) filter (
          where cj.effective_status in ('completed', 'settled')
        ),
        0
      )::numeric as distance_km
    from customer_jobs cj
    group by cj.customer_id
  ),
  directory as (
    select
      c.id as customer_id,
      c.display_name,
      c.whatsapp_phone,
      c.created_at,
      coalesce(js.jobs_total, 0)::bigint as jobs_total,
      coalesce(js.jobs_active, 0)::bigint as jobs_active,
      coalesce(js.jobs_settled, 0)::bigint as jobs_settled,
      js.last_job_at,
      coalesce(js.distance_km, 0)::numeric as distance_km,
      floor(coalesce(js.distance_km, 0))::bigint as points
    from public.customers c
    left join job_summary js
      on js.customer_id = c.id
    where c.project_id = target_project_id
      and not exists (
        select 1 from public.marketplace_admin_test_customers tc
        where tc.project_id=c.project_id and tc.customer_id=c.id
      )
      and (
        normalized_search is null
        or c.display_name ilike '%' || normalized_search || '%'
        or c.whatsapp_phone ilike '%' || normalized_search || '%'
      )
  )
  select
    d.customer_id,
    d.display_name,
    d.whatsapp_phone,
    d.created_at,
    d.jobs_total,
    d.jobs_active,
    d.jobs_settled,
    d.last_job_at,
    d.distance_km,
    d.points
  from directory d
  where
    (
      target_sort = 'recent'
      and (
        target_before_created_at is null
        or
        (d.created_at, d.customer_id)
          < (target_before_created_at, target_before_customer_id)
      )
    )
    or
    (
      target_sort = 'points_desc'
      and (
        target_before_points is null
        or
        (d.points, d.customer_id)
          < (target_before_points, target_before_customer_id)
      )
    )
  order by
    case
      when target_sort = 'points_desc'
      then d.points
    end desc,
    case
      when target_sort = 'recent'
      then d.created_at
    end desc,
    d.customer_id desc
  limit least(
    greatest(coalesce(target_limit, 25), 1),
    100
  );
end;
$function$
;

CREATE OR REPLACE FUNCTION public.admin_update_marketplace_driver_contact_v1(target_project_id uuid, target_driver_user_id uuid, target_display_name text, target_phone text, target_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  old_profile public.profiles%rowtype;
  new_profile public.profiles%rowtype;
  why text:=nullif(btrim(target_reason),'');
begin
  perform app_private.require_project_permission(target_project_id,'marketplace.manage');
  if auth.uid() is null then raise exception 'AUTH_REQUIRED' using errcode='42501'; end if;
  if not exists(select 1 from public.driver_profiles where project_id=target_project_id
      and user_id=target_driver_user_id) then
    raise exception 'DRIVER_NOT_FOUND' using errcode='P0002';
  end if;
  if length(btrim(coalesce(target_display_name,''))) not between 2 and 120
     or coalesce(target_phone,'') !~ '^[+][1-9][0-9]{7,14}$'
     or length(coalesce(why,'')) not between 5 and 300 then
    raise exception 'INVALID_DRIVER_EDIT' using errcode='22023';
  end if;
  select * into old_profile from public.profiles where id=target_driver_user_id for update;
  if not found then raise exception 'PROFILE_NOT_FOUND' using errcode='P0002'; end if;
  update public.profiles set display_name=btrim(target_display_name),phone=target_phone,
    updated_at=now() where id=target_driver_user_id returning * into new_profile;
  insert into public.audit_events(project_id,actor_id,action,entity_type,entity_id,metadata)
  values(target_project_id,auth.uid(),'admin_edit_driver_contact','driver_profile',target_driver_user_id::text,
   jsonb_build_object('reason',why,'old',jsonb_build_object('display_name',old_profile.display_name,
    'phone',old_profile.phone),'new',jsonb_build_object('display_name',new_profile.display_name,'phone',new_profile.phone)));
  return jsonb_build_object('display_name',new_profile.display_name,'phone',new_profile.phone);
end;
$function$
;
