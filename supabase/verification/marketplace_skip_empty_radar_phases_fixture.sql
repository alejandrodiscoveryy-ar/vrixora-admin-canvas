\set ON_ERROR_STOP on
-- Disposable PostgreSQL only. Fake drivers and mocked push; no network access.
BEGIN;
CREATE SCHEMA app_private;
CREATE SCHEMA net;
CREATE SCHEMA vault;
CREATE TABLE vault.decrypted_secrets(name text,decrypted_secret text);
CREATE TABLE public.jobs(id uuid PRIMARY KEY,project_id uuid NOT NULL,status text NOT NULL,published_at timestamptz,created_at timestamptz NOT NULL DEFAULT now(),is_test boolean DEFAULT false,test_deleted_at timestamptz,expires_at timestamptz);
CREATE TABLE public.project_marketplace_dispatch_settings(project_id uuid PRIMARY KEY,enabled boolean DEFAULT true,radius_search_enabled boolean DEFAULT true,apply_to_test_jobs boolean DEFAULT true,radius_1_enabled boolean DEFAULT true,radius_2_enabled boolean DEFAULT true,radius_3_enabled boolean DEFAULT true,radius_1_km numeric DEFAULT 1,radius_2_km numeric DEFAULT 2,radius_3_km numeric DEFAULT 6,expansion_enabled boolean DEFAULT true,expansion_seconds integer DEFAULT 30,allow_outside_max_radius boolean DEFAULT true,updated_at timestamptz DEFAULT now());
CREATE TABLE public.marketplace_job_radar_trace(project_id uuid,job_id uuid,first_evaluation_at timestamptz,last_evaluation_at timestamptz,evaluation_count integer,radar_used boolean,first_radar_at timestamptz,radar_settings jsonb,total_offers_enqueued integer DEFAULT 0,PRIMARY KEY(project_id,job_id));
CREATE TABLE public.driver_vehicle_assignments(project_id uuid,driver_user_id uuid,vehicle_id text,is_active boolean DEFAULT true,is_available boolean DEFAULT true,accepting_jobs boolean DEFAULT true);
CREATE TABLE public.notification_outbox(project_id uuid,user_id uuid,kind text,notification_date date,dedupe_key text,title text,body text,data jsonb,UNIQUE(project_id,user_id,kind,dedupe_key));
CREATE TABLE app_private.marketplace_driver_promo_settings(project_id uuid,profiles_enabled boolean,priority_enabled boolean);
CREATE TABLE app_private.marketplace_driver_promo_attribution(project_id uuid,job_id uuid,driver_user_id uuid,phase text,priority_until timestamptz,source_code text);
CREATE TABLE public.fixture_candidates(job_id uuid,driver_id uuid,stage integer,delay_rating boolean DEFAULT false,excluded boolean DEFAULT false,visible boolean DEFAULT true);
CREATE TABLE public.fixture_push_calls(n integer);
CREATE FUNCTION net.http_post(url text,headers jsonb,body jsonb,timeout_milliseconds integer) RETURNS bigint LANGUAGE plpgsql AS $$ BEGIN INSERT INTO public.fixture_push_calls VALUES(1); RETURN 1; END $$;
CREATE FUNCTION app_private.marketplace_job_offer_key(pid uuid,jid uuid) RETURNS text LANGUAGE sql STABLE AS $$ SELECT jid::text $$;
CREATE FUNCTION app_private.marketplace_retry_excludes_driver(pid uuid,jid uuid,uid uuid) RETURNS boolean LANGUAGE sql STABLE AS $$ SELECT EXISTS(SELECT 1 FROM public.fixture_candidates c WHERE c.job_id=jid AND c.driver_id=uid AND c.excluded) $$;
CREATE FUNCTION app_private.marketplace_driver_can_view_job(pid uuid,uid uuid,vid text,jid uuid) RETURNS boolean LANGUAGE sql STABLE AS $$ SELECT EXISTS(SELECT 1 FROM public.fixture_candidates c WHERE c.job_id=jid AND c.driver_id=uid AND c.visible) $$;
CREATE FUNCTION app_private.marketplace_promo_preferred_eligible(jid uuid,uid uuid,code text) RETURNS boolean LANGUAGE sql STABLE AS $$ SELECT true $$;
-- Stub only the pre-existing nominal stage calculation. The two changed
-- production functions below are loaded unmodified from the migration.
CREATE FUNCTION app_private.marketplace_promo_base_candidate_state(pid uuid,uid uuid,vid text,jid uuid)
RETURNS TABLE(policy_enabled boolean,allowed boolean,distance_km numeric,radius_stage integer,radius_limit_km numeric,rating_average numeric,rating_count bigint,rating_preferred boolean,eligible_from timestamptz,rating_score numeric,tie_breaker text) LANGUAGE sql STABLE AS $$
 SELECT s.enabled, now() >= due.t, CASE WHEN c.stage<4 THEN c.stage::numeric ELSE NULL END,c.stage,
 CASE c.stage WHEN 1 THEN 1::numeric WHEN 2 THEN 2::numeric WHEN 3 THEN 6::numeric ELSE NULL END,
 4.5::numeric,5::bigint,NOT c.delay_rating,due.t,4.5::numeric,'rating_then_distance'::text
 FROM public.fixture_candidates c JOIN public.jobs j ON j.id=c.job_id
 JOIN public.project_marketplace_dispatch_settings s ON s.project_id=j.project_id
 CROSS JOIN LATERAL (SELECT CASE WHEN (NOT s.expansion_enabled AND c.stage>1) OR (c.stage=4 AND NOT s.allow_outside_max_radius) THEN NULL ELSE j.published_at+make_interval(secs=>s.expansion_seconds*(c.stage-1+CASE WHEN c.delay_rating THEN 1 ELSE 0 END)) END AS t) due
 WHERE c.job_id=jid AND c.driver_id=uid AND j.project_id=pid
$$;
\ir ../migrations/20261129184000_marketplace_skip_empty_radar_phases.sql
DO $$
DECLARE p uuid:='10000000-0000-0000-0000-000000000001'; j uuid;
 a uuid:='20000000-0000-0000-0000-000000000001'; b uuid:='20000000-0000-0000-0000-000000000002'; c uuid:='20000000-0000-0000-0000-000000000003'; n integer;
BEGIN
 INSERT INTO public.project_marketplace_dispatch_settings(project_id) VALUES(p);
 INSERT INTO public.driver_vehicle_assignments(project_id,driver_user_id,vehicle_id) VALUES(p,a,'a'),(p,b,'b'),(p,c,'c');
 -- All three rings empty; final wave immediately, excluding retry driver.
 j:='30000000-0000-0000-0000-000000000001';
 INSERT INTO public.jobs(id,project_id,status,published_at) VALUES(j,p,'published',now());
 INSERT INTO public.fixture_candidates(job_id,driver_id,stage,excluded) VALUES(j,a,4,false),(j,b,4,false),(j,c,4,true);
 IF app_private.enqueue_marketplace_job_offer_wave(j)<>2 THEN RAISE EXCEPTION 'final wave should offer exactly two'; END IF;
 IF (SELECT acceleration_seconds FROM public.marketplace_job_radar_trace WHERE job_id=j)<>90 THEN RAISE EXCEPTION 'expected 90 seconds'; END IF;
 IF NOT (SELECT allowed FROM app_private.marketplace_dispatch_candidate_state(p,a,'a',j)) THEN RAISE EXCEPTION 'offered driver not eligible'; END IF;
 IF (SELECT allowed FROM app_private.marketplace_dispatch_candidate_state(p,c,'c',j)) THEN RAISE EXCEPTION 'retry excluded driver eligible'; END IF;
 IF app_private.enqueue_marketplace_job_offer_wave(j)<>0 THEN RAISE EXCEPTION 'duplicate offer'; END IF;
 IF (SELECT count(*) FROM public.fixture_push_calls)<>1 THEN RAISE EXCEPTION 'duplicate push'; END IF;
 -- A populated first ring retains its window; empty ring 2 is skipped.
 j:='30000000-0000-0000-0000-000000000002';
 INSERT INTO public.jobs(id,project_id,status,published_at) VALUES(j,p,'published',now());
 INSERT INTO public.fixture_candidates(job_id,driver_id,stage) VALUES(j,a,1),(j,b,3);
 IF app_private.enqueue_marketplace_job_offer_wave(j)<>1 THEN RAISE EXCEPTION 'first wave priority'; END IF;
 IF (SELECT allowed FROM app_private.marketplace_dispatch_candidate_state(p,b,'b',j)) THEN RAISE EXCEPTION 'far driver premature'; END IF;
 UPDATE public.jobs SET published_at=now()-interval '30 seconds' WHERE id=j;
 IF app_private.enqueue_marketplace_job_offer_wave(j)<>1 THEN RAISE EXCEPTION 'second ring should be skipped'; END IF;
 IF NOT (SELECT allowed FROM app_private.marketplace_dispatch_candidate_state(p,b,'b',j)) THEN RAISE EXCEPTION 'third ring not eligible'; END IF;
 -- Rating creates an occupied window even if the physical ring is empty.
 j:='30000000-0000-0000-0000-000000000003';
 INSERT INTO public.jobs(id,project_id,status,published_at) VALUES(j,p,'published',now()-interval '30 seconds');
 INSERT INTO public.fixture_candidates(job_id,driver_id,stage,delay_rating) VALUES(j,a,1,true),(j,b,3,false);
 IF app_private.enqueue_marketplace_job_offer_wave(j)<>1 THEN RAISE EXCEPTION 'rating window must not be skipped'; END IF;
 IF (SELECT allowed FROM app_private.marketplace_dispatch_candidate_state(p,b,'b',j)) THEN RAISE EXCEPTION 'rating priority lost'; END IF;
 -- Promo priority blocks acceleration, even with final-stage candidates.
 j:='30000000-0000-0000-0000-000000000004';
 INSERT INTO public.jobs(id,project_id,status,published_at) VALUES(j,p,'published',now());
 INSERT INTO public.fixture_candidates(job_id,driver_id,stage) VALUES(j,a,4),(j,b,4);
 INSERT INTO app_private.marketplace_driver_promo_settings VALUES(p,true,true);
 INSERT INTO app_private.marketplace_driver_promo_attribution VALUES(p,j,a,'preferred',now()+interval '60 seconds','fixture');
 IF app_private.enqueue_marketplace_job_offer_wave(j)<>1 THEN RAISE EXCEPTION 'promo priority lost'; END IF;
 IF (SELECT allowed FROM app_private.marketplace_dispatch_candidate_state(p,b,'b',j)) THEN RAISE EXCEPTION 'promo exclusion lost'; END IF;
 -- Empty fleet: no notifications or acceleration. Outside disabled: no final wave.
 j:='30000000-0000-0000-0000-000000000005';
 INSERT INTO public.jobs(id,project_id,status,published_at) VALUES(j,p,'published',now());
 IF app_private.enqueue_marketplace_job_offer_wave(j)<>0 THEN RAISE EXCEPTION 'empty fleet'; END IF;
 UPDATE public.project_marketplace_dispatch_settings SET allow_outside_max_radius=false,updated_at=now()+interval '1 second' WHERE project_id=p;
 INSERT INTO public.fixture_candidates(job_id,driver_id,stage) VALUES(j,a,4);
 IF app_private.enqueue_marketplace_job_offer_wave(j)<>0 THEN RAISE EXCEPTION 'outside disabled'; END IF;
 -- Changing settings invalidates earlier offsets.
 IF (SELECT allowed FROM app_private.marketplace_dispatch_candidate_state(p,a,'a','30000000-0000-0000-0000-000000000001')) THEN RAISE EXCEPTION 'stale configuration acceleration'; END IF;
 RAISE NOTICE 'PASS: empty rings, shared eligibility, occupied window, rating, promo, retries, deduplication, empty fleet, settings';
END $$;
ROLLBACK;
