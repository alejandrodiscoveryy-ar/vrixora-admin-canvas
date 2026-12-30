\set ON_ERROR_STOP on
-- Disposable PostgreSQL only, after the cross-session baseline. Native
-- job_assignments columns and guard bodies match the audited live catalog.
-- Comfort eligibility dependencies and audit sink here are synthetic so no
-- production jobs, customer data or wallet RPCs are touched.
alter table public.job_assignments
 add column if not exists acceptance_idempotency_key uuid not null default gen_random_uuid(),
 add column if not exists created_at timestamptz not null default now(),
 add column if not exists updated_at timestamptz not null default now(),
 add column if not exists trial_started_at_snapshot timestamptz,
 add column if not exists trial_ends_at_snapshot timestamptz;
alter table public.job_assignments alter column commission_amount_snapshot type numeric(14,2);
create table app_private.marketplace_comfort_runtime_policy(project_id uuid primary key);
create table app_private.fixture_comfort_job_flags(project_id uuid,job_id uuid,eligible boolean,primary key(project_id,job_id));
create function app_private.marketplace_comfort_job_is_comfort(uuid,uuid) returns boolean language sql stable as $$select exists(select 1 from app_private.fixture_comfort_job_flags where project_id=$1 and job_id=$2)$$;
create function app_private.marketplace_comfort_job_eligible(uuid,uuid,text,uuid) returns boolean language sql stable as $$select coalesce((select eligible from app_private.fixture_comfort_job_flags where project_id=$1 and job_id=$4),false)$$;
CREATE OR REPLACE FUNCTION app_private.guard_marketplace_comfort_job_assignment()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  IF NOT EXISTS(SELECT 1 FROM app_private.marketplace_comfort_runtime_policy p WHERE p.project_id=NEW.project_id OR (TG_OP='UPDATE' AND p.project_id=OLD.project_id)) THEN RETURN NEW; END IF;
  IF TG_OP='UPDATE' THEN
    IF (NEW.project_id,NEW.job_id,NEW.driver_user_id,NEW.vehicle_id) IS DISTINCT FROM (OLD.project_id,OLD.job_id,OLD.driver_user_id,OLD.vehicle_id)
      AND (app_private.marketplace_comfort_job_is_comfort(OLD.project_id,OLD.job_id) OR app_private.marketplace_comfort_job_is_comfort(NEW.project_id,NEW.job_id))
      THEN RAISE EXCEPTION 'COMFORT_ASSIGNMENT_IMMUTABLE' USING ERRCODE='22023'; END IF;
    RETURN NEW;
  END IF;
  IF app_private.marketplace_comfort_job_is_comfort(NEW.project_id,NEW.job_id) THEN
    PERFORM 1 FROM app_private.marketplace_comfort_runtime_policy p
      WHERE p.project_id=NEW.project_id FOR SHARE;
    PERFORM 1 FROM public.vehicles v WHERE v.project_id=NEW.project_id AND v.id=NEW.vehicle_id FOR SHARE;
    IF NOT app_private.marketplace_comfort_job_eligible(NEW.project_id,NEW.driver_user_id,NEW.vehicle_id,NEW.job_id)
      THEN RAISE EXCEPTION 'COMFORT_VEHICLE_NOT_APPROVED' USING ERRCODE='22023'; END IF;
  END IF;
  RETURN NEW;
END $function$;

CREATE OR REPLACE FUNCTION app_private.protect_job_assignment_provenance()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$ begin if new.id is distinct from old.id or new.project_id is distinct from old.project_id or new.job_id is distinct from old.job_id or new.driver_user_id is distinct from old.driver_user_id or new.vehicle_id is distinct from old.vehicle_id or new.acceptance_idempotency_key is distinct from old.acceptance_idempotency_key or new.accepted_at is distinct from old.accepted_at or new.created_at is distinct from old.created_at or new.billing_mode is distinct from old.billing_mode or new.commission_amount_snapshot is distinct from old.commission_amount_snapshot or new.trial_started_at_snapshot is distinct from old.trial_started_at_snapshot or new.trial_ends_at_snapshot is distinct from old.trial_ends_at_snapshot then raise exception 'JOB_ASSIGNMENT_PROVENANCE_IMMUTABLE' using errcode='42501'; end if; return new; end; $function$;

CREATE OR REPLACE FUNCTION app_private.set_updated_at()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  new.updated_at = now();
  return new;
end;
$function$;
create trigger comfort_job_assignment_guard before insert or update of project_id, job_id, driver_user_id, vehicle_id on public.job_assignments for each row execute function app_private.guard_marketplace_comfort_job_assignment();
create trigger job_assignments_protect_provenance before update on public.job_assignments for each row execute function app_private.protect_job_assignment_provenance();
create trigger job_assignments_set_updated_at before update on public.job_assignments for each row execute function app_private.set_updated_at();
create table app_private.fixture_native_audit(id uuid,event text);
create function app_private.fixture_native_audit() returns trigger language plpgsql as $$begin insert into app_private.fixture_native_audit values(new.id,TG_OP);return new;end$$;
create trigger audit_marketplace_job_assignments after insert or update on public.job_assignments for each row execute function app_private.fixture_native_audit();
drop trigger company_native_active_assignment_interlock_v3 on public.job_assignments;
update app_private.tuktuk_company_private_dispatch_policy_v2 set enabled=false;
\ir ../migrations/20261230134221_tuktuk_company_native_trigger_attach_disabled_v7.sql
begin;
do $test$
declare project uuid:='00000000-0000-0000-0000-000000000100'; actor uuid:='00000000-0000-0000-0000-000000000801'; other_actor uuid:='00000000-0000-0000-0000-000000000802'; aid uuid:=gen_random_uuid(); job uuid:=gen_random_uuid(); blocker uuid:=gen_random_uuid(); comfort_job uuid:=gen_random_uuid(); off uuid; vehicle text;
begin
 -- Disabled path leaves ordinary insert, reservation, audit, finish and provenance intact.
 insert into public.job_assignments(id,project_id,job_id,driver_user_id,vehicle_id,accepted_at,billing_mode,commission_amount_snapshot)
 values(aid,project,job,actor,'fixture-moto',now(),'wallet_commission',100);
 insert into public.commission_reservations(project_id,job_id,amount) values(project,job,100);
 if not exists(select 1 from app_private.fixture_native_audit where id=aid and event='INSERT') then raise exception 'native audit lost'; end if;
 begin update public.job_assignments set acceptance_idempotency_key=gen_random_uuid() where id=aid;raise exception 'native provenance weakened';exception when insufficient_privilege then null;end;
 update public.job_assignments set completed_at=now() where id=aid;
 if not exists(select 1 from app_private.fixture_native_audit where id=aid and event='UPDATE') then raise exception 'native finish lost'; end if;
 -- Comfort policy remains effective before the added trigger.
 insert into app_private.marketplace_comfort_runtime_policy values(project);
 insert into app_private.fixture_comfort_job_flags values(project,comfort_job,false);
 begin insert into public.job_assignments(id,project_id,job_id,driver_user_id,vehicle_id,accepted_at,billing_mode,commission_amount_snapshot)
 values(gen_random_uuid(),project,comfort_job,actor,'fixture-moto',now(),'wallet_commission',100);raise exception 'unapproved comfort allowed';exception when invalid_parameter_value then if sqlerrm not like '%COMFORT_VEHICLE_NOT_APPROVED%' then raise;end if;end;
 update app_private.fixture_comfort_job_flags set eligible=true where job_id=comfort_job;
 insert into public.job_assignments(id,project_id,job_id,driver_user_id,vehicle_id,accepted_at,billing_mode,commission_amount_snapshot)
 values(gen_random_uuid(),project,comfort_job,actor,'fixture-moto',now(),'wallet_commission',100);
 update public.job_assignments set cancelled_at=now() where job_id=comfort_job;
 -- Synthetic active custody while new offers OFF still fails closed, and
 -- a failed ordinary assignment cannot create a commission or audit.
 select id,vehicle_id into strict off,vehicle from app_private.tuktuk_company_private_offers_v2 where driver_id=actor;
 insert into app_private.tuktuk_company_route_occupancies_v3(offer_id,project_id,driver_id,vehicle_id) values(off,project,actor,vehicle);
 begin
 insert into public.job_assignments(id,project_id,job_id,driver_user_id,vehicle_id,accepted_at,billing_mode,commission_amount_snapshot)
 values(blocker,project,gen_random_uuid(),other_actor,vehicle,now(),'wallet_commission',100);
 insert into public.commission_reservations(project_id,job_id,amount) values(project,blocker,100);
 raise exception 'conflicting native assignment admitted';
 exception when insufficient_privilege then if sqlerrm not like '%COMPANY_DRIVER_OR_VEHICLE_IN_SERVICE%' then raise;end if;end;
 if exists(select 1 from public.job_assignments where id=blocker) or exists(select 1 from public.commission_reservations where job_id=blocker) or exists(select 1 from app_private.fixture_native_audit where id=blocker) then raise exception 'native side effect leaked';end if;
 if (select count(*) from public.commission_reservations where project_id=project)<>1 then raise exception 'native commission duplicated';end if;
end $test$;
rollback;
\echo PASS: disabled exact-shape attach, existing native provenance and Comfort guard, audit/commission rollback under synthetic custody.
