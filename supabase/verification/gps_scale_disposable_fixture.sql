-- Disposable benchmark fixture ONLY. Never execute against hosted Supabase.
-- Schema subset: GPS, presence, permissions and arrival trigger dependencies.
CREATE SCHEMA auth;
CREATE SCHEMA app_private;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$
 SELECT nullif(current_setting('request.jwt.claim.sub',true),'')::uuid;
$$;
CREATE TABLE public.projects(id uuid PRIMARY KEY,slug text UNIQUE);
CREATE TABLE public.driver_profiles(project_id uuid,user_id uuid,status text,activated_at timestamptz,suspended_at timestamptz,suspension_reason text,PRIMARY KEY(project_id,user_id));
CREATE TABLE public.vehicles(project_id uuid,id text,marketplace_status text,deleted_at timestamptz,PRIMARY KEY(project_id,id));
CREATE TABLE public.driver_vehicle_assignments(project_id uuid,driver_user_id uuid,vehicle_id text,is_active boolean,accepting_jobs boolean,PRIMARY KEY(project_id,driver_user_id,vehicle_id));
CREATE TABLE public.marketplace_driver_locations(project_id uuid,driver_user_id uuid,vehicle_id text,latitude numeric,longitude numeric,accuracy_m numeric,heading_degrees numeric,speed_mps numeric,captured_at timestamptz,received_at timestamptz,updated_at timestamptz,PRIMARY KEY(project_id,driver_user_id));
CREATE TABLE public.jobs(id uuid PRIMARY KEY,project_id uuid,assigned_driver_user_id uuid,assigned_vehicle_id text,status text,test_deleted_at timestamptz,service_request_id uuid,created_at timestamptz,state_version integer DEFAULT 0);
CREATE INDEX jobs_assigned_driver_status_idx ON public.jobs(project_id,assigned_driver_user_id,status) WHERE assigned_driver_user_id IS NOT NULL;
CREATE INDEX jobs_assigned_driver_vehicle_idx ON public.jobs(project_id,assigned_driver_user_id,assigned_vehicle_id) WHERE assigned_driver_user_id IS NOT NULL;
CREATE TABLE public.marketplace_incident_resolutions(id uuid PRIMARY KEY,project_id uuid,job_id uuid,UNIQUE(project_id,job_id));
CREATE TABLE public.service_requests(project_id uuid,id uuid,details jsonb,PRIMARY KEY(project_id,id));
CREATE TABLE public.job_events(project_id uuid,job_id uuid,from_status text,to_status text,action text,actor_kind text,actor_user_id uuid,operation_idempotency_key uuid,metadata jsonb);
CREATE TABLE app_private.marketplace_driver_presence_v2(project_id uuid,driver_user_id uuid,vehicle_id text,last_contact_at timestamptz,coverage_latitude numeric,coverage_longitude numeric,coverage_captured_at timestamptz,PRIMARY KEY(project_id,driver_user_id,vehicle_id));
CREATE TABLE app_private.marketplace_driver_last_confirmed_gps_v1(project_id uuid,driver_user_id uuid,vehicle_id text,latitude numeric,longitude numeric,accuracy_m numeric,captured_at timestamptz,received_at timestamptz,saved_at timestamptz DEFAULT now(),PRIMARY KEY(project_id,driver_user_id,vehicle_id));
CREATE TABLE app_private.marketplace_arrival_proximity(project_id uuid,job_id uuid,driver_user_id uuid,vehicle_id text,first_captured_at timestamptz,last_captured_at timestamptz,PRIMARY KEY(project_id,job_id));
-- No arrival transitions are benchmarked; fail loudly if such a path is exercised.
CREATE FUNCTION app_private.marketplace_job_transition_allowed(text,text,text) RETURNS boolean LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'Arrival transition outside this benchmark scope'; END; $$;
-- Function snapshots from the audited server, changing only the fixed project ID
-- in the arrival trigger to the synthetic fixture ID.
CREATE OR REPLACE FUNCTION app_private.capture_marketplace_presence_v2()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  IF EXISTS (SELECT 1 FROM public.projects p WHERE p.id=NEW.project_id AND p.slug='tuktuk-control')
     AND NEW.latitude BETWEEN 18 AND 24.5 AND NEW.longitude BETWEEN -85.5 AND -73 THEN
    INSERT INTO app_private.marketplace_driver_presence_v2 AS p
      (project_id,driver_user_id,vehicle_id,last_contact_at,coverage_latitude,coverage_longitude,coverage_captured_at)
    VALUES (NEW.project_id,NEW.driver_user_id,NEW.vehicle_id,NEW.received_at,
      round(NEW.latitude / 0.003)*0.003,round(NEW.longitude / 0.003)*0.003,NEW.captured_at)
    ON CONFLICT (project_id,driver_user_id,vehicle_id) DO UPDATE
      SET last_contact_at=greatest(p.last_contact_at,EXCLUDED.last_contact_at),
          coverage_latitude=EXCLUDED.coverage_latitude,
          coverage_longitude=EXCLUDED.coverage_longitude,
          coverage_captured_at=EXCLUDED.coverage_captured_at
      WHERE p.coverage_captured_at IS NULL OR EXCLUDED.coverage_captured_at >= p.coverage_captured_at;
  END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_my_tuktuk_conductor_app_access()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  actor uuid := auth.uid();
  current_status text;
  suspended_on timestamptz;
  current_reason text;
  blocked boolean;
BEGIN
  IF actor IS NULL THEN
    RAISE EXCEPTION 'AUTHENTICATION_REQUIRED' USING errcode='42501';
  END IF;

  SELECT d.status, d.suspended_at, d.suspension_reason
    INTO current_status, suspended_on, current_reason
  FROM public.driver_profiles d
  JOIN public.projects p ON p.id=d.project_id
  WHERE p.slug='tuktuk-control' AND d.user_id=actor
  LIMIT 1;

  blocked := coalesce(current_status='suspended' OR suspended_on IS NOT NULL, false);

  RETURN jsonb_build_object(
    'suspended', blocked,
    'reason', CASE WHEN blocked THEN nullif(btrim(current_reason), '') ELSE NULL END
  );
END;
$function$;

CREATE OR REPLACE FUNCTION app_private.lock_marketplace_presence_assignment_v2()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE working boolean;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.projects p WHERE p.id=NEW.project_id AND p.slug='tuktuk-control') THEN
    RETURN NEW;
  END IF;
  SELECT a.accepting_jobs INTO working
  FROM public.driver_vehicle_assignments a
  JOIN public.driver_profiles d ON d.project_id=a.project_id AND d.user_id=a.driver_user_id
  JOIN public.vehicles v ON v.project_id=a.project_id AND v.id=a.vehicle_id
  WHERE a.project_id=NEW.project_id AND a.driver_user_id=NEW.driver_user_id AND a.vehicle_id=NEW.vehicle_id
    AND a.is_active AND d.status='active' AND d.activated_at IS NOT NULL AND d.suspended_at IS NULL
    AND v.marketplace_status='active' AND v.deleted_at IS NULL
  FOR UPDATE OF a;
  IF NOT FOUND THEN RAISE EXCEPTION 'DRIVER_LOCATION_NOT_ALLOWED' USING ERRCODE='42501'; END IF;
  IF NOT working AND NOT EXISTS (
    SELECT 1 FROM public.jobs j
    LEFT JOIN public.marketplace_incident_resolutions r ON r.project_id=j.project_id AND r.job_id=j.id
    WHERE j.project_id=NEW.project_id AND j.assigned_driver_user_id=NEW.driver_user_id
      AND j.assigned_vehicle_id=NEW.vehicle_id AND j.test_deleted_at IS NULL
      AND (j.status IN ('accepted','en_route','pickup','in_progress') OR (j.status='incident' AND r.id IS NULL))
  ) THEN
    RAISE EXCEPTION 'DRIVER_LOCATION_NOT_ALLOWED' USING ERRCODE='42501';
  END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION app_private.marketplace_autopickup_from_driver_location()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  j record;
  pickup_lat double precision;
  pickup_lon double precision;
  first_seen_at timestamptz;
  new_dist double precision;
  dlat double precision;
  dlon double precision;
  a double precision;
  updated_job uuid;
begin
  -- Solo la actualizacion de una posicion REAL, reciente y con precision aceptable.
  if tg_op <> 'UPDATE'
     or new.project_id <> '00000000-0000-0000-0000-000000000001'::uuid
     or new.vehicle_id is distinct from old.vehicle_id
     or new.captured_at <= old.captured_at
     or new.captured_at < now() - interval '45 seconds'
     or new.captured_at > now() + interval '15 seconds'
     then
    return new;
  end if;

  for j in
    select source_job.id, r.details
    from public.jobs source_job
    join public.service_requests r
      on r.project_id=source_job.project_id and r.id=source_job.service_request_id
    where source_job.project_id=new.project_id
      and source_job.assigned_driver_user_id=new.driver_user_id
      and source_job.assigned_vehicle_id=new.vehicle_id
      and source_job.status='en_route'
      and source_job.test_deleted_at is null
    order by source_job.created_at desc
    limit 2
  loop
    if coalesce(j.details #>> '{route_origin,lat}','') !~ '^-?[0-9]+([.][0-9]+)?$'
       or coalesce(j.details #>> '{route_origin,lon}','') !~ '^-?[0-9]+([.][0-9]+)?$' then
      continue;
    end if;
    pickup_lat := (j.details #>> '{route_origin,lat}')::double precision;
    pickup_lon := (j.details #>> '{route_origin,lon}')::double precision;
    if pickup_lat not between -90 and 90 or pickup_lon not between -180 and 180 then
      continue;
    end if;

    -- Haversine en metros, sin PostGIS y sin aproximar latitudes altas.
    dlat := radians(new.latitude::double precision - pickup_lat);
    dlon := radians(new.longitude::double precision - pickup_lon);
    a := power(sin(dlat/2),2) + cos(radians(pickup_lat)) *
         cos(radians(new.latitude::double precision)) * power(sin(dlon/2),2);
    new_dist := 2 * 6371000 * asin(least(1.0,sqrt(greatest(0.0,a))));
    if new.accuracy_m is null or new.accuracy_m > 35 or new_dist > 90 then
      delete from app_private.marketplace_arrival_proximity
        where project_id=new.project_id and job_id=j.id;
      continue;
    end if;

    insert into app_private.marketplace_arrival_proximity as tracked(
      project_id,job_id,driver_user_id,vehicle_id,
      first_captured_at,last_captured_at
    ) values (
      new.project_id,j.id,new.driver_user_id,new.vehicle_id,
      new.captured_at,new.captured_at
    ) on conflict (project_id,job_id) do update
      set driver_user_id=excluded.driver_user_id,
          vehicle_id=excluded.vehicle_id,
          first_captured_at=case
            when tracked.driver_user_id is distinct from excluded.driver_user_id
              or tracked.vehicle_id is distinct from excluded.vehicle_id
              or excluded.last_captured_at <= tracked.last_captured_at
              or excluded.last_captured_at >
                  tracked.first_captured_at + interval '120 seconds'
            then excluded.first_captured_at
            else tracked.first_captured_at
          end,
          last_captured_at=excluded.last_captured_at
    returning first_captured_at into first_seen_at;

    if new.captured_at < first_seen_at + interval '12 seconds' then
      continue;
    end if;

    if not app_private.marketplace_job_transition_allowed('en_route','pickup','driver') then
      return new;
    end if;

    updated_job := null;
    update public.jobs
       set status='pickup', state_version=state_version+1
     where id=j.id and project_id=new.project_id and status='en_route'
       and assigned_driver_user_id=new.driver_user_id
       and assigned_vehicle_id=new.vehicle_id
       and test_deleted_at is null
     returning id into updated_job;

    if updated_job is not null then
      insert into public.job_events(
        project_id,job_id,from_status,to_status,action,
        actor_kind,actor_user_id,operation_idempotency_key,metadata
      ) values(
        new.project_id,updated_job,'en_route','pickup','mark_pickup',
        'system',new.driver_user_id,gen_random_uuid(),
        jsonb_build_object('arrival_source','gps','accuracy_m',new.accuracy_m,
          'distance_m',round(new_dist::numeric,1),'captured_at',new.captured_at)
      );
    end if;
    exit;
  end loop;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION app_private.remember_marketplace_driver_last_gps_v1()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if new.captured_at is null or new.latitude is null or new.longitude is null then
    return new;
  end if;

  insert into app_private.marketplace_driver_last_confirmed_gps_v1
    (project_id,driver_user_id,vehicle_id,latitude,longitude,accuracy_m,captured_at,received_at)
  values
    (new.project_id,new.driver_user_id,new.vehicle_id,new.latitude,new.longitude,
     new.accuracy_m,new.captured_at,new.received_at)
  on conflict (project_id,driver_user_id,vehicle_id) do update
    set latitude = excluded.latitude,
        longitude = excluded.longitude,
        accuracy_m = excluded.accuracy_m,
        captured_at = excluded.captured_at,
        received_at = excluded.received_at,
        saved_at = now()
    where excluded.captured_at >= app_private.marketplace_driver_last_confirmed_gps_v1.captured_at;
  return new;
end;
$function$;

CREATE TRIGGER marketplace_autopickup_driver_location AFTER UPDATE OF latitude, longitude, captured_at ON public.marketplace_driver_locations FOR EACH ROW EXECUTE FUNCTION app_private.marketplace_autopickup_from_driver_location();
CREATE TRIGGER marketplace_presence_v2_capture AFTER INSERT OR UPDATE OF latitude, longitude, captured_at, received_at ON public.marketplace_driver_locations FOR EACH ROW EXECUTE FUNCTION app_private.capture_marketplace_presence_v2();
CREATE TRIGGER marketplace_presence_v2_lock BEFORE INSERT OR UPDATE OF latitude, longitude, captured_at, received_at ON public.marketplace_driver_locations FOR EACH ROW EXECUTE FUNCTION app_private.lock_marketplace_presence_assignment_v2();
CREATE TRIGGER marketplace_remember_last_confirmed_gps_v1 AFTER INSERT OR UPDATE OF latitude, longitude, captured_at, received_at ON public.marketplace_driver_locations FOR EACH ROW EXECUTE FUNCTION app_private.remember_marketplace_driver_last_gps_v1();
INSERT INTO public.projects VALUES('00000000-0000-0000-0000-000000000001','tuktuk-control');
