-- SOURCE-ONLY candidate. Not a migration. No callable operation or enabled policy seed.
-- Exact constraint preimages from read-only PostgreSQL 17 production metadata.
begin;
create table app_private.tuktuk_company_native_origin_policy(project_id uuid primary key, enabled boolean not null default false);
alter table app_private.tuktuk_company_native_origin_policy enable row level security;
revoke all on app_private.tuktuk_company_native_origin_policy from public,anon,authenticated,service_role;
alter table public.jobs add column company_dispatch_approval_id uuid unique references app_private.tuktuk_company_dispatch_approvals(id);
alter table public.jobs drop constraint jobs_commission_rate_snapshot_check;
alter table public.jobs add constraint jobs_commission_rate_snapshot_check check(
 (company_dispatch_approval_id is null and commission_rate_snapshot>0 and commission_rate_snapshot<=1)
 or (company_dispatch_approval_id is not null and commission_rate_snapshot=0));
alter table public.job_assignments drop constraint job_assignments_billing_mode_check;
alter table public.job_assignments add constraint job_assignments_billing_mode_check check(
 (billing_mode='wallet_commission' and commission_amount_snapshot>0 and trial_started_at_snapshot is null and trial_ends_at_snapshot is null)
 or (billing_mode='trial_free' and commission_amount_snapshot=0 and trial_started_at_snapshot is not null and trial_ends_at_snapshot is not null and trial_ends_at_snapshot>trial_started_at_snapshot and accepted_at>=trial_started_at_snapshot and accepted_at<trial_ends_at_snapshot)
 or (billing_mode in ('platform_free','company_net_paid') and commission_amount_snapshot=0 and trial_started_at_snapshot is null and trial_ends_at_snapshot is null));
-- Native cancellation/incident settlement is intentionally not extended here. It remains blocked
-- until custody/partial/refund policy and explicit native completion transaction are implemented.
create function app_private.tuktuk_company_native_origin_guard()
returns trigger language plpgsql security definer set search_path='' as $$
declare a app_private.tuktuk_company_dispatch_approvals%rowtype; net bigint;
begin
 if tg_op='UPDATE' and new.company_dispatch_approval_id is distinct from old.company_dispatch_approval_id then raise exception 'COMPANY_ORIGIN_IMMUTABLE' using errcode='42501';end if;
 if new.company_dispatch_approval_id is null then return new;end if;
 if tg_op='INSERT' and not exists(select 1 from app_private.tuktuk_company_native_origin_policy p where p.project_id=new.project_id and p.enabled) then raise exception 'COMPANY_NATIVE_DISABLED' using errcode='42501';end if;
 select * into a from app_private.tuktuk_company_dispatch_approvals where id=new.company_dispatch_approval_id and project_id=new.project_id;
 if not found then raise exception 'COMPANY_ORIGIN_FORBIDDEN' using errcode='42501';end if;
 select l.driver_net_cup_cents into net from app_private.tuktuk_company_quote_route_lines l
 join app_private.tuktuk_company_verified_acceptances v on v.company_id=l.company_id and v.project_id=l.project_id and v.order_id=l.order_id and v.quote_id=l.quote_id
 where l.quote_id=a.quote_id and l.route_id=a.route_id and l.company_id=a.company_id and l.project_id=a.project_id and l.order_id=a.order_id
 and v.proof_id=a.proof_id and v.plan_id=a.plan_id;
 if not found or net<=0 or new.final_price<>net::numeric/100 or new.recommended_price<>new.final_price or new.currency<>'CUP' or new.commission_rate_snapshot<>0 or new.is_test or new.test_deleted_at is not null or new.service_code not in ('cargo','courier') then raise exception 'COMPANY_ORIGIN_PRICE_MISMATCH' using errcode='22023';end if;
 -- Independent read/notify/accept/finish wrappers are STILL unimplemented. Keeping new
 -- company rows permanently non-published is the safety interlock of this module.
 if new.status in ('published','accepted','en_route','pickup','in_progress','completed','settled','incident') then raise exception 'COMPANY_NATIVE_ROUTING_NOT_READY' using errcode='42501';end if;
 return new;
end $$;
create trigger company_native_origin_guard before insert or update on public.jobs for each row execute function app_private.tuktuk_company_native_origin_guard();
create function app_private.tuktuk_company_native_assignment_guard()
returns trigger language plpgsql security definer set search_path='' as $$
declare marked boolean;
begin
 select j.company_dispatch_approval_id is not null into marked from public.jobs j where j.project_id=new.project_id and j.id=new.job_id;
 if not found then raise exception 'COMPANY_ASSIGNMENT_JOB_MISSING' using errcode='42501';end if;
 if tg_op='UPDATE' and (new.billing_mode='company_net_paid' or old.billing_mode='company_net_paid') and new.billing_mode is distinct from old.billing_mode then raise exception 'COMPANY_BILLING_IMMUTABLE' using errcode='42501';end if;
 if marked or new.billing_mode='company_net_paid' then
   if not marked or new.billing_mode<>'company_net_paid' or new.commission_amount_snapshot<>0 then raise exception 'COMPANY_ASSIGNMENT_MODE_MISMATCH' using errcode='22023';end if;
   -- No callable acceptance implementation in this interlock; disallow new assignments.
   if tg_op='INSERT' then raise exception 'COMPANY_NATIVE_ROUTING_NOT_READY' using errcode='42501';end if;
 end if;
 return new;
end $$;
create trigger company_native_assignment_guard before insert or update on public.job_assignments for each row execute function app_private.tuktuk_company_native_assignment_guard();
create function app_private.tuktuk_company_native_commission_guard()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 if exists(select 1 from public.jobs j where j.project_id=new.project_id and j.id=new.job_id and j.company_dispatch_approval_id is not null) then raise exception 'COMPANY_SECOND_COMMISSION_FORBIDDEN' using errcode='42501';end if;
 return new;
end $$;
create trigger company_native_commission_guard before insert or update on public.commission_reservations for each row execute function app_private.tuktuk_company_native_commission_guard();
create function app_private.tuktuk_company_native_wallet_guard()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.source_type in ('job_commission','job_commission_reversal') and exists(select 1 from public.jobs j where j.project_id=new.project_id and j.id::text=new.source_id and j.company_dispatch_approval_id is not null) then raise exception 'COMPANY_SECOND_COMMISSION_FORBIDDEN' using errcode='42501';end if;
 return new;
end $$;
create trigger company_native_wallet_guard before insert or update on public.wallet_transactions for each row execute function app_private.tuktuk_company_native_wallet_guard();
revoke all on function app_private.tuktuk_company_native_origin_guard(),app_private.tuktuk_company_native_assignment_guard(),app_private.tuktuk_company_native_commission_guard(),app_private.tuktuk_company_native_wallet_guard() from public,anon,authenticated,service_role;
commit;
