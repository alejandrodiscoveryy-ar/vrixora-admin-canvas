\set ON_ERROR_STOP on
CREATE SCHEMA app_private;
CREATE TABLE public.projects(id uuid PRIMARY KEY, slug text NOT NULL UNIQUE);
CREATE TABLE public.profiles(id uuid PRIMARY KEY);
CREATE TABLE public.vehicles(project_id uuid NOT NULL,id text NOT NULL,owner_user_id uuid NOT NULL,name text,registration text,initial_odometer numeric,created_at timestamptz,deleted_at timestamptz,PRIMARY KEY(project_id,id));
CREATE TABLE public.sync_entities(user_id uuid,entity_type text,entity_id text,vehicle_id text,payload jsonb,deleted_at timestamptz);
INSERT INTO public.projects VALUES('00000000-0000-0000-0000-000000000001','tuktuk-control');
INSERT INTO public.profiles VALUES('00000000-0000-0000-0000-000000000010'),('00000000-0000-0000-0000-000000000020'),('00000000-0000-0000-0000-000000000030');
CREATE OR REPLACE FUNCTION app_private.tuktuk_prevent_additional_marketplace_vehicle()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
BEGIN
  IF NEW.deleted_at IS NOT NULL OR NEW.id NOT LIKE 'marketplace-%' THEN
    RETURN NEW;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.projects p
    WHERE p.id=NEW.project_id AND p.slug='tuktuk-control'
  ) THEN
    RETURN NEW;
  END IF;

  -- Coincide con el bloqueo de create_my_marketplace_vehicle, previene carreras.
  PERFORM pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(
      'tuktuk:marketplace-vehicle-create:' ||
      NEW.project_id::text || ':' || NEW.owner_user_id::text, 0
    )
  );

  IF EXISTS (
    SELECT 1 FROM public.vehicles v
    WHERE v.project_id=NEW.project_id
      AND v.owner_user_id=NEW.owner_user_id
      AND v.deleted_at IS NULL
  ) THEN
    RAISE EXCEPTION 'TUKTUK_ONE_VEHICLE_PER_DRIVER'
      USING ERRCODE='23514';
  END IF;

  RETURN NEW;
END
$function$;
CREATE OR REPLACE FUNCTION app_private.project_legacy_vehicle_from_sync_entity(legacy_sync_entity sync_entities)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  tuktuk_project_id uuid;
  legacy_vehicle_id text;
  legacy_name text;
  legacy_registration text;
  legacy_initial_odometer numeric;
  legacy_created_at timestamptz;
  legacy_deleted_at timestamptz;
  payload_deleted_at text;
begin
  -- Keep the historical ID byte-for-byte; only blank IDs are ineligible.
  legacy_vehicle_id := legacy_sync_entity.entity_id;
  if legacy_vehicle_id is null or btrim(legacy_vehicle_id) = '' then
    return;
  end if;

  select project.id
  into tuktuk_project_id
  from public.projects project
  where project.slug = 'tuktuk-control';

  if tuktuk_project_id is null then
    return;
  end if;

  if not exists (
    select 1 from public.profiles profile where profile.id = legacy_sync_entity.user_id
  ) then
    return;
  end if;

  -- JSON extraction is harmless for a non-object payload. Casts are deliberately guarded
  -- so malformed historical data never breaks an otherwise valid Control synchronization.
  legacy_name := nullif(btrim(legacy_sync_entity.payload ->> 'name'), '');
  legacy_registration := nullif(btrim(legacy_sync_entity.payload ->> 'registration'), '');

  if nullif(btrim(legacy_sync_entity.payload ->> 'initialOdometer'), '')
       ~ '^[0-9]+(\.[0-9]+)?$' then
    begin
      legacy_initial_odometer := btrim(legacy_sync_entity.payload ->> 'initialOdometer')::numeric;
    exception
      when numeric_value_out_of_range then
        legacy_initial_odometer := null;
    end;
  end if;

  if nullif(btrim(legacy_sync_entity.payload ->> 'createdAt'), '') is not null then
    begin
      legacy_created_at := (legacy_sync_entity.payload ->> 'createdAt')::timestamptz;
    exception
      when others then
        legacy_created_at := null;
    end;
  end if;

  -- sync_entities.deleted_at is authoritative when present. A valid payload timestamp
  -- is used only when the sync row has no deletion timestamp.
  legacy_deleted_at := legacy_sync_entity.deleted_at;
  payload_deleted_at := nullif(btrim(legacy_sync_entity.payload ->> 'deletedAt'), '');
  if legacy_deleted_at is null and payload_deleted_at is not null then
    begin
      legacy_deleted_at := payload_deleted_at::timestamptz;
    exception
      when others then
        legacy_deleted_at := null;
    end;
  end if;

  insert into public.vehicles as target_vehicle (
    project_id,
    id,
    owner_user_id,
    name,
    registration,
    initial_odometer,
    created_at,
    deleted_at
  ) values (
    tuktuk_project_id,
    legacy_vehicle_id,
    legacy_sync_entity.user_id,
    legacy_name,
    legacy_registration,
    legacy_initial_odometer,
    coalesce(legacy_created_at, now()),
    legacy_deleted_at
  )
  on conflict (project_id, id) do update
  set name = excluded.name,
      registration = excluded.registration,
      initial_odometer = excluded.initial_odometer,
      deleted_at = excluded.deleted_at
  -- A legacy client must never be able to reassign an existing relational vehicle
  -- simply by submitting another user's text vehicle ID.
  where target_vehicle.owner_user_id = excluded.owner_user_id;
end;
$function$;
CREATE TRIGGER tuktuk_prevent_duplicate_marketplace_vehicle BEFORE INSERT ON public.vehicles FOR EACH ROW WHEN (NEW.deleted_at IS NULL AND NEW.id LIKE 'marketplace-%') EXECUTE FUNCTION app_private.tuktuk_prevent_additional_marketplace_vehicle();
CREATE FUNCTION app_private.fixture_project() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN PERFORM app_private.project_legacy_vehicle_from_sync_entity(NEW); RETURN NEW; END $$;
CREATE TRIGGER fixture_project AFTER INSERT OR UPDATE ON public.sync_entities FOR EACH ROW WHEN (NEW.entity_type='vehicle') EXECUTE FUNCTION app_private.fixture_project();
INSERT INTO public.vehicles(project_id,id,owner_user_id,name) VALUES('00000000-0000-0000-0000-000000000001','marketplace-a','00000000-0000-0000-0000-000000000010','Original');
DO $$ BEGIN
 BEGIN
  INSERT INTO public.sync_entities VALUES('00000000-0000-0000-0000-000000000010','vehicle','marketplace-a','marketplace-a','{"name":"Actualizado"}',null);
  RAISE EXCEPTION 'baseline did not reproduce';
 EXCEPTION WHEN check_violation THEN
  IF SQLERRM <> 'TUKTUK_ONE_VEHICLE_PER_DRIVER' THEN RAISE; END IF;
 END;
 IF EXISTS(SELECT FROM public.sync_entities) THEN RAISE EXCEPTION 'baseline transaction not rolled back'; END IF;
END $$;
\ir ../../docs/security/tuktuk-existing-vehicle-sync-candidate.sql
INSERT INTO public.sync_entities VALUES('00000000-0000-0000-0000-000000000010','vehicle','marketplace-a','marketplace-a','{"name":"Actualizado"}',null);
DO $$ BEGIN
 IF (SELECT name FROM public.vehicles WHERE id='marketplace-a') <> 'Actualizado' THEN RAISE EXCEPTION 'same ID update failed'; END IF;
 BEGIN
  INSERT INTO public.sync_entities VALUES('00000000-0000-0000-0000-000000000010','vehicle','marketplace-b','marketplace-b','{"name":"Segundo"}',null);
  RAISE EXCEPTION 'second vehicle allowed';
 EXCEPTION WHEN check_violation THEN
  IF SQLERRM <> 'TUKTUK_ONE_VEHICLE_PER_DRIVER' THEN RAISE; END IF;
 END;
 IF (SELECT count(*) FROM public.vehicles WHERE owner_user_id='00000000-0000-0000-0000-000000000010' AND deleted_at IS NULL) <> 1 THEN RAISE EXCEPTION 'vehicle count changed'; END IF;
END $$;
-- Another actor cannot overwrite or reassign the existing relational vehicle.
INSERT INTO public.sync_entities VALUES('00000000-0000-0000-0000-000000000020','vehicle','marketplace-a','marketplace-a','{"name":"Unrelated"}',null);
DO $$ BEGIN
 IF (SELECT name FROM public.vehicles WHERE id='marketplace-a') <> 'Actualizado' OR (SELECT owner_user_id FROM public.vehicles WHERE id='marketplace-a') <> '00000000-0000-0000-0000-000000000010' THEN RAISE EXCEPTION 'ownership changed'; END IF;
END $$;
-- Retired vehicle cannot be resurrected if another vehicle remains active.
INSERT INTO public.vehicles(project_id,id,owner_user_id,deleted_at) VALUES('00000000-0000-0000-0000-000000000001','marketplace-retired','00000000-0000-0000-0000-000000000010',now());
DO $$ BEGIN
 BEGIN
  INSERT INTO public.sync_entities VALUES('00000000-0000-0000-0000-000000000010','vehicle','marketplace-retired','marketplace-retired','{"name":"Retired"}',null);
  RAISE EXCEPTION 'retired vehicle resurrected';
 EXCEPTION WHEN check_violation THEN
  IF SQLERRM <> 'TUKTUK_ONE_VEHICLE_PER_DRIVER' THEN RAISE; END IF;
 END;
END $$;
INSERT INTO public.sync_entities VALUES('00000000-0000-0000-0000-000000000030','vehicle','marketplace-new','marketplace-new','{"name":"First"}',null);
DO $$ BEGIN
 IF NOT EXISTS(SELECT FROM public.vehicles WHERE id='marketplace-new' AND owner_user_id='00000000-0000-0000-0000-000000000030') THEN RAISE EXCEPTION 'first vehicle denied'; END IF;
END $$;
SELECT 'EXISTING_VEHICLE_SYNC_PASS' AS result;
