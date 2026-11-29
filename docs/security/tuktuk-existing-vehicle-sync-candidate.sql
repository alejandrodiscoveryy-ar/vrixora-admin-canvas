-- Candidate: permit idempotent upsert of the same vehicle; never a different active vehicle.
-- Do not run on production before authorization and regression validation.
DO $$ BEGIN
  IF md5(pg_get_functiondef('app_private.tuktuk_prevent_additional_marketplace_vehicle()'::regprocedure)) <> 'f7b09864de12bed202f3f310efb5e653' THEN
    RAISE EXCEPTION 'VEHICLE_GUARD_CHANGED';
  END IF;
END $$;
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
      AND v.id <> NEW.id
  ) THEN
    RAISE EXCEPTION 'TUKTUK_ONE_VEHICLE_PER_DRIVER'
      USING ERRCODE='23514';
  END IF;

  RETURN NEW;
END
$function$;
