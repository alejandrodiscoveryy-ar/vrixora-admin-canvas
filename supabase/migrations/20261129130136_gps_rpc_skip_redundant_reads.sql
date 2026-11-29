-- Preserve RPC signature, ACL, authorization and all GPS triggers.
DO $guard$
BEGIN
  IF md5(pg_get_functiondef('public.update_my_marketplace_driver_location(text,numeric,numeric,numeric,numeric,numeric,timestamptz)'::regprocedure)) <> 'd4013f3c20b1b55a5a5e73a07d6532cb' THEN
    RAISE EXCEPTION 'GPS RPC changed since review';
  END IF;
END
$guard$;

CREATE OR REPLACE FUNCTION public.update_my_marketplace_driver_location(target_vehicle_id text, target_latitude numeric, target_longitude numeric, target_accuracy_m numeric DEFAULT NULL::numeric, target_heading_degrees numeric DEFAULT NULL::numeric, target_speed_mps numeric DEFAULT NULL::numeric, target_captured_at timestamp with time zone DEFAULT now())
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  actor uuid := auth.uid();
  pid uuid;
  captured timestamptz := coalesce(target_captured_at, now());
  result public.marketplace_driver_locations%rowtype;
begin
  if actor is null then
    raise exception 'AUTHENTICATION_REQUIRED'
      using errcode = '42501';
  end if;

  if target_vehicle_id is null
     or nullif(btrim(target_vehicle_id), '') is null
     or target_latitude is null
     or target_longitude is null
     or target_latitude not between -90 and 90
     or target_longitude not between -180 and 180
     or (
       target_accuracy_m is not null
       and (target_accuracy_m < 0 or target_accuracy_m > 5000)
     )
     or (
       target_heading_degrees is not null
       and (target_heading_degrees < 0 or target_heading_degrees >= 360)
     )
     or (
       target_speed_mps is not null
       and (target_speed_mps < 0 or target_speed_mps > 100)
     ) then
    raise exception 'DRIVER_LOCATION_INVALID'
      using errcode = '22023';
  end if;

  -- TUKTUK_GPS_CLOCK_SKEW_1H_FIX_20261104:
  -- Solo desplazar +/- 3600 segundos, con margen de 120 segundos.
  -- El resto de las validaciones de tiempo siguen siendo obligatorias.
  if (captured > now() + interval '5 minutes'
      or captured < now() - interval '10 minutes')
     and abs(abs(extract(epoch from (captured - now()))) - 3600) <= 120 then
    captured := captured + case
      when captured > now() then interval '-1 hour'
      else interval '1 hour'
    end;
  end if;

  if captured > now() + interval '5 minutes'
     or captured < now() - interval '10 minutes' then
    raise exception 'DRIVER_LOCATION_TIMESTAMP_INVALID'
      using errcode = '22023';
  end if;

  select p.id
    into strict pid
  from public.projects p
  where p.slug = 'tuktuk-control';

  -- El registro guarda una sola posicion por conductor; no purgar por antiguedad.

  if not exists (
    select 1
    from public.driver_vehicle_assignments a
    join public.driver_profiles d
      on d.project_id = a.project_id
     and d.user_id = a.driver_user_id
    join public.vehicles v
      on v.project_id = a.project_id
     and v.id = a.vehicle_id
    where a.project_id = pid
      and a.driver_user_id = actor
      and a.vehicle_id = target_vehicle_id
      and a.is_active
      and d.status = 'active'
      and d.activated_at is not null
      and d.suspended_at is null
      and v.marketplace_status = 'active'
      and v.deleted_at is null
      -- Working drivers do not need an active-job lookup; preserve the incident exception.
      and case when a.accepting_jobs then true else exists (
    select 1
    from public.jobs j
    left join public.marketplace_incident_resolutions ir
      on ir.project_id = j.project_id
     and ir.job_id = j.id
    where j.project_id = pid
      and j.assigned_driver_user_id = actor
      and j.assigned_vehicle_id = target_vehicle_id
      and j.test_deleted_at is null
      and (
        j.status in ('accepted','en_route','pickup','in_progress')
        or (j.status = 'incident' and ir.id is null)
      )
  )
      end
  ) then
    raise exception 'DRIVER_LOCATION_NOT_ALLOWED'
      using errcode = '42501';
  end if;

  insert into public.marketplace_driver_locations(
    project_id,
    driver_user_id,
    vehicle_id,
    latitude,
    longitude,
    accuracy_m,
    heading_degrees,
    speed_mps,
    captured_at,
    received_at,
    updated_at
  )
  values(
    pid,
    actor,
    target_vehicle_id,
    target_latitude,
    target_longitude,
    target_accuracy_m,
    target_heading_degrees,
    target_speed_mps,
    captured,
    now(),
    now()
  )
  on conflict (project_id, driver_user_id) do update
  set vehicle_id = excluded.vehicle_id,
      latitude = excluded.latitude,
      longitude = excluded.longitude,
      accuracy_m = excluded.accuracy_m,
      heading_degrees = excluded.heading_degrees,
      speed_mps = excluded.speed_mps,
      captured_at = excluded.captured_at,
      received_at = now(),
      updated_at = now()
  where excluded.captured_at >= public.marketplace_driver_locations.captured_at
  returning * into result;

  -- Read the existing row only when the upsert rejected an older fix.
  if not found then
    select l.*
      into result
    from public.marketplace_driver_locations l
    where l.project_id = pid
      and l.driver_user_id = actor;
  end if;

  -- A rejected out-of-order fix previously returned the old location as a
  -- successful RPC. Flutter then claimed GPS had been confirmed despite no
  -- replacement. Signal the failure without moving the saved location back.
  if result.captured_at > captured then
    raise exception 'DRIVER_LOCATION_STALE_FIX_REJECTED'
      using errcode = '22023';
  end if;

  return jsonb_build_object(
    'driver_user_id', result.driver_user_id,
    'vehicle_id', result.vehicle_id,
    'latitude', result.latitude,
    'longitude', result.longitude,
    'accuracy_m', result.accuracy_m,
    'heading_degrees', result.heading_degrees,
    'speed_mps', result.speed_mps,
    'captured_at', result.captured_at,
    'server_time', now()
  );
end;
$function$;
