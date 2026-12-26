-- Issue #268, stage 1. Administrative visual-review catalog and approved
-- commercial price draft only. No dispatch, quote, category, or active tariff
-- changes. A subsequent certified runtime migration is required for enablement.
-- Existing light_car vehicles and tariffs are not modified.

CREATE TABLE app_private.marketplace_comfort_vehicle_reviews (
  review_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  project_id uuid NOT NULL REFERENCES public.projects(id) ON DELETE RESTRICT,
  vehicle_id text NOT NULL,
  vehicle_owner_user_id uuid NOT NULL,
  approved boolean NOT NULL,
  evidence_type text NOT NULL CHECK (evidence_type IN ('visual_review','revocation')),
  brand text,
  model text,
  year integer,
  photo_asset_id uuid,
  photo_reviewed boolean NOT NULL DEFAULT false,
  model_year_reviewed boolean NOT NULL DEFAULT false,
  visually_good_condition boolean NOT NULL DEFAULT false,
  reason text NOT NULL CHECK (length(btrim(reason)) BETWEEN 1 AND 1000),
  reviewed_by uuid NOT NULL,
  reviewed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  FOREIGN KEY (project_id,vehicle_id) REFERENCES public.vehicles(project_id,id) ON DELETE RESTRICT,
  CHECK (NOT approved OR (evidence_type='visual_review'
    AND nullif(btrim(brand),'') IS NOT NULL AND nullif(btrim(model),'') IS NOT NULL
    AND year IS NOT NULL AND photo_asset_id IS NOT NULL
    AND photo_reviewed AND model_year_reviewed AND visually_good_condition)),
  CHECK (approved OR evidence_type='revocation')
);
CREATE INDEX marketplace_comfort_vehicle_review_latest_idx
  ON app_private.marketplace_comfort_vehicle_reviews(project_id,vehicle_id,review_id DESC);

CREATE TABLE app_private.marketplace_comfort_tariff_drafts (
  revision_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  project_id uuid NOT NULL REFERENCES public.projects(id) ON DELETE RESTRICT,
  currency text NOT NULL DEFAULT 'USD' CHECK (currency='USD'),
  base_price_usd numeric NOT NULL,
  minimum_price_usd numeric NOT NULL,
  per_km_price_usd numeric NOT NULL,
  per_extra_passenger_price_usd numeric NOT NULL,
  per_stop_price_usd numeric NOT NULL,
  approved_by uuid NOT NULL,
  approved_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  CHECK (base_price_usd >= 0 AND minimum_price_usd > 0 AND per_km_price_usd > 0
    AND per_extra_passenger_price_usd>=0 AND per_stop_price_usd>=0
    AND base_price_usd::text NOT IN ('NaN','Infinity','-Infinity')
    AND minimum_price_usd::text NOT IN ('NaN','Infinity','-Infinity')
    AND per_km_price_usd::text NOT IN ('NaN','Infinity','-Infinity')
    AND per_extra_passenger_price_usd::text NOT IN ('NaN','Infinity','-Infinity')
    AND per_stop_price_usd::text NOT IN ('NaN','Infinity','-Infinity'))
);
CREATE INDEX marketplace_comfort_tariff_draft_latest_idx
  ON app_private.marketplace_comfort_tariff_drafts(project_id,revision_id DESC);

ALTER TABLE app_private.marketplace_comfort_vehicle_reviews ENABLE ROW LEVEL SECURITY;
ALTER TABLE app_private.marketplace_comfort_tariff_drafts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE app_private.marketplace_comfort_vehicle_reviews,app_private.marketplace_comfort_tariff_drafts
  FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON SEQUENCE app_private.marketplace_comfort_vehicle_reviews_review_id_seq,
  app_private.marketplace_comfort_tariff_drafts_revision_id_seq FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION app_private.require_comfort_admin(p_project uuid,p_permission text)
RETURNS uuid LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid();
BEGIN
  IF actor IS NULL OR NOT EXISTS(
    SELECT 1 FROM public.projects p WHERE p.id=p_project AND p.slug='tuktuk-control'
      AND (app_private.is_project_owner(p_project) OR app_private.is_project_administrator(p_project))
  ) THEN RAISE EXCEPTION 'COMFORT_ADMIN_REQUIRED' USING ERRCODE='42501'; END IF;
  RETURN app_private.require_project_permission(p_project,p_permission);
END $$;

-- True only for the exact current approved physical light_car. A photo,
-- model, year, ownership or category change invalidates the review without
-- erasing its immutable history. Photo status must still be available.
CREATE FUNCTION app_private.marketplace_comfort_vehicle_approved(p_project uuid,p_vehicle text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.vehicles v
    JOIN LATERAL (
      SELECT x.* FROM app_private.marketplace_comfort_vehicle_reviews x
      WHERE x.project_id=v.project_id AND x.vehicle_id=v.id
      ORDER BY x.review_id DESC LIMIT 1
    ) r ON true
    JOIN public.media_assets m ON m.project_id=v.project_id AND m.id=v.main_photo_asset_id
      AND m.status='available'
    WHERE v.project_id=p_project AND v.id=p_vehicle
      AND v.category_code='light_car' AND v.marketplace_status='active' AND v.deleted_at IS NULL
      AND r.approved AND r.vehicle_owner_user_id=v.owner_user_id
      AND r.brand IS NOT DISTINCT FROM v.brand AND r.model IS NOT DISTINCT FROM v.model
      AND r.year IS NOT DISTINCT FROM v.year AND r.photo_asset_id=v.main_photo_asset_id
  );
$$;

CREATE FUNCTION app_private.marketplace_comfort_eligible_count(p_project uuid)
RETURNS integer LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
  SELECT count(DISTINCT v.id)::integer
  FROM public.vehicles v
  JOIN public.driver_vehicle_assignments a ON a.project_id=v.project_id AND a.vehicle_id=v.id
    AND a.driver_user_id=v.owner_user_id AND a.is_active
  JOIN public.driver_profiles d ON d.project_id=a.project_id AND d.user_id=a.driver_user_id
    AND d.status='active' AND d.activated_at IS NOT NULL AND d.suspended_at IS NULL
  JOIN public.vehicle_services s ON s.project_id=v.project_id AND s.vehicle_id=v.id
    AND s.service_code='passenger' AND s.enabled
  WHERE v.project_id=p_project AND v.category_code='light_car'
    AND v.marketplace_status='active' AND v.deleted_at IS NULL AND v.passenger_capacity>0
    AND app_private.marketplace_onboarding_requirements_complete(d.user_id,v.id)
    AND app_private.marketplace_comfort_vehicle_approved(p_project,v.id)
$$;

CREATE FUNCTION app_private.marketplace_comfort_vehicle_review_json(p_project uuid,p_vehicle text)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
  SELECT COALESCE((
    SELECT to_jsonb(r) || jsonb_build_object(
      'review_approved',r.approved,
      'approved',app_private.marketplace_comfort_vehicle_approved(p_project,p_vehicle))
    FROM app_private.marketplace_comfort_vehicle_reviews r
    WHERE r.project_id=p_project AND r.vehicle_id=p_vehicle ORDER BY r.review_id DESC LIMIT 1
  ),jsonb_build_object('approved',false,'review_approved',false))
$$;

-- Stage one cannot enable any commercial publication. Readiness is not
-- inferred from the existence of a vehicle review or a draft price.
CREATE FUNCTION app_private.marketplace_comfort_runtime_certified()
RETURNS boolean LANGUAGE sql IMMUTABLE SET search_path='' AS $$ SELECT false $$;

CREATE FUNCTION public.admin_get_marketplace_vehicle_comfort(target_project_id uuid,target_vehicle_id text)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
BEGIN
  PERFORM app_private.require_comfort_admin(target_project_id,'marketplace.view');
  IF NOT EXISTS (SELECT 1 FROM public.vehicles WHERE project_id=target_project_id
      AND id=target_vehicle_id AND category_code='light_car' AND deleted_at IS NULL)
  THEN RAISE EXCEPTION 'COMFORT_VEHICLE_NOT_FOUND' USING ERRCODE='P0002'; END IF;
  RETURN app_private.marketplace_comfort_vehicle_review_json(target_project_id,target_vehicle_id);
END $$;

CREATE FUNCTION public.admin_set_marketplace_vehicle_comfort(
  target_project_id uuid,target_vehicle_id text,target_approved boolean,
  target_checks jsonb,target_reason text
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid; v public.vehicles%rowtype; why text:=nullif(btrim(target_reason),'');
BEGIN
  actor:=app_private.require_comfort_admin(target_project_id,'marketplace.manage');
  IF target_approved IS NULL OR why IS NULL OR length(why)>1000
    THEN RAISE EXCEPTION 'COMFORT_REVIEW_INVALID' USING ERRCODE='22023'; END IF;
  SELECT * INTO v FROM public.vehicles WHERE project_id=target_project_id AND id=target_vehicle_id
    FOR UPDATE;
  IF NOT FOUND OR v.category_code IS DISTINCT FROM 'light_car' OR v.deleted_at IS NOT NULL
    THEN RAISE EXCEPTION 'COMFORT_VEHICLE_NOT_FOUND' USING ERRCODE='P0002'; END IF;
  IF target_approved AND (
      v.marketplace_status IS DISTINCT FROM 'active' OR v.passenger_capacity IS NULL OR v.passenger_capacity<=0
      OR nullif(btrim(v.brand),'') IS NULL OR nullif(btrim(v.model),'') IS NULL OR v.year IS NULL
      OR v.main_photo_asset_id IS NULL OR NOT EXISTS(SELECT 1 FROM public.media_assets m
        WHERE m.project_id=v.project_id AND m.id=v.main_photo_asset_id AND m.status='available')
      OR jsonb_typeof(target_checks) IS DISTINCT FROM 'object'
      OR target_checks->>'evidence_type' IS DISTINCT FROM 'visual_review'
      OR target_checks->'photo_reviewed' IS DISTINCT FROM 'true'::jsonb
      OR target_checks->'model_year_reviewed' IS DISTINCT FROM 'true'::jsonb
      OR target_checks->'visually_good_condition' IS DISTINCT FROM 'true'::jsonb
    ) THEN RAISE EXCEPTION 'COMFORT_VISUAL_REVIEW_INCOMPLETE' USING ERRCODE='22023'; END IF;
  -- Verify the exact evidence shown in the review UI, not whatever photo or
  -- model happens to be current after the administrator has inspected it.
  IF target_approved AND (
      target_checks->>'expected_brand' IS DISTINCT FROM v.brand
      OR target_checks->>'expected_model' IS DISTINCT FROM v.model
      OR target_checks->'expected_year' IS DISTINCT FROM to_jsonb(v.year)
      OR target_checks->>'expected_photo_asset_id' IS DISTINCT FROM v.main_photo_asset_id::text
      OR target_checks->>'expected_owner_user_id' IS DISTINCT FROM v.owner_user_id::text
    ) THEN RAISE EXCEPTION 'COMFORT_VISUAL_REVIEW_STALE' USING ERRCODE='22023'; END IF;
  INSERT INTO app_private.marketplace_comfort_vehicle_reviews(
    project_id,vehicle_id,vehicle_owner_user_id,approved,evidence_type,brand,model,year,photo_asset_id,
    photo_reviewed,model_year_reviewed,visually_good_condition,reason,reviewed_by
  ) VALUES(target_project_id,target_vehicle_id,v.owner_user_id,target_approved,
    CASE WHEN target_approved THEN 'visual_review' ELSE 'revocation' END,
    v.brand,v.model,v.year,v.main_photo_asset_id,
    target_approved,target_approved,target_approved,why,actor);
  RETURN app_private.marketplace_comfort_vehicle_review_json(target_project_id,target_vehicle_id);
END $$;

CREATE FUNCTION public.admin_get_marketplace_comfort_settings(target_project_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE draft jsonb;
BEGIN
  PERFORM app_private.require_comfort_admin(target_project_id,'marketplace.view');
  SELECT to_jsonb(t) INTO draft FROM app_private.marketplace_comfort_tariff_drafts t
    WHERE t.project_id=target_project_id ORDER BY t.revision_id DESC LIMIT 1;
  RETURN jsonb_build_object('enabled',false,'ready',false,
    'runtime_certified',app_private.marketplace_comfort_runtime_certified(),
    'tariff_active',false,'tariff_configured',draft IS NOT NULL,'tariff',draft,
    'eligible_count',app_private.marketplace_comfort_eligible_count(target_project_id));
END $$;

-- Historical RPC name retained for UI coordination; stores ONLY a private
-- explicitly approved draft in this release. Does not publish a price.
CREATE FUNCTION public.admin_publish_marketplace_comfort_tariff(
  target_project_id uuid,target_base_price_usd numeric,target_minimum_price_usd numeric,
  target_per_km_price_usd numeric,target_per_extra_passenger_price_usd numeric,target_per_stop_price_usd numeric
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid; result app_private.marketplace_comfort_tariff_drafts%rowtype;
BEGIN
  actor:=app_private.require_comfort_admin(target_project_id,'marketplace.pricing.manage');
  IF EXISTS (SELECT 1 FROM unnest(ARRAY[target_base_price_usd,target_minimum_price_usd,
    target_per_km_price_usd,target_per_extra_passenger_price_usd,target_per_stop_price_usd]) AS n(v)
    WHERE v IS NULL OR v<0 OR v::text IN ('NaN','Infinity','-Infinity'))
    OR target_minimum_price_usd<=0 OR target_per_km_price_usd<=0
  THEN RAISE EXCEPTION 'COMFORT_TARIFF_INVALID' USING ERRCODE='22023'; END IF;
  INSERT INTO app_private.marketplace_comfort_tariff_drafts(project_id,base_price_usd,minimum_price_usd,
    per_km_price_usd,per_extra_passenger_price_usd,per_stop_price_usd,approved_by)
  VALUES(target_project_id,target_base_price_usd,target_minimum_price_usd,target_per_km_price_usd,
    target_per_extra_passenger_price_usd,target_per_stop_price_usd,actor) RETURNING * INTO result;
  RETURN to_jsonb(result) || jsonb_build_object('status','approved_draft','published',false);
END $$;

CREATE FUNCTION public.admin_set_marketplace_comfort_enabled(target_project_id uuid,target_enabled boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
  PERFORM app_private.require_comfort_admin(target_project_id,'marketplace.pricing.manage');
  IF target_enabled IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'COMFORT_RUNTIME_NOT_CERTIFIED' USING ERRCODE='22023';
  END IF;
  RETURN public.admin_get_marketplace_comfort_settings(target_project_id);
END $$;

REVOKE ALL ON FUNCTION app_private.require_comfort_admin(uuid,text),
  app_private.marketplace_comfort_vehicle_approved(uuid,text),
  app_private.marketplace_comfort_eligible_count(uuid),
  app_private.marketplace_comfort_vehicle_review_json(uuid,text),
  app_private.marketplace_comfort_runtime_certified()
  FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.admin_get_marketplace_vehicle_comfort(uuid,text),
  public.admin_set_marketplace_vehicle_comfort(uuid,text,boolean,jsonb,text),
  public.admin_get_marketplace_comfort_settings(uuid),
  public.admin_publish_marketplace_comfort_tariff(uuid,numeric,numeric,numeric,numeric,numeric),
  public.admin_set_marketplace_comfort_enabled(uuid,boolean)
  FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.admin_get_marketplace_vehicle_comfort(uuid,text),
  public.admin_set_marketplace_vehicle_comfort(uuid,text,boolean,jsonb,text),
  public.admin_get_marketplace_comfort_settings(uuid),
  public.admin_publish_marketplace_comfort_tariff(uuid,numeric,numeric,numeric,numeric,numeric),
  public.admin_set_marketplace_comfort_enabled(uuid,boolean)
  TO authenticated;
