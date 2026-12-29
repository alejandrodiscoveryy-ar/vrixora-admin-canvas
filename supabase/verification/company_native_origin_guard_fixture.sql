\set ON_ERROR_STOP on
-- Synthetic disposable native shapes with EXACT live CHECK preimages.
create role anon nologin;create role authenticated nologin;create role service_role nologin;
create schema app_private;
create table app_private.tuktuk_company_dispatch_approvals(id uuid primary key,company_id uuid,project_id uuid,order_id uuid,route_id uuid,quote_id uuid,proof_id uuid,plan_id uuid);
create table app_private.tuktuk_company_quote_route_lines(company_id uuid,project_id uuid,order_id uuid,quote_id uuid,route_id uuid,driver_net_cup_cents bigint);
create table app_private.tuktuk_company_verified_acceptances(company_id uuid,project_id uuid,order_id uuid,quote_id uuid,proof_id uuid,plan_id uuid);
create table public.jobs(id uuid primary key,project_id uuid not null,status text not null,final_price numeric not null,recommended_price numeric not null,currency text not null,commission_rate_snapshot numeric not null,is_test boolean not null default false,test_deleted_at timestamptz,service_code text not null,constraint jobs_commission_rate_snapshot_check check(commission_rate_snapshot>0 and commission_rate_snapshot<=1));
create table public.job_assignments(id uuid primary key,project_id uuid not null,job_id uuid not null references public.jobs(id),billing_mode text not null,commission_amount_snapshot numeric not null,trial_started_at_snapshot timestamptz,trial_ends_at_snapshot timestamptz,accepted_at timestamptz not null default now(),
constraint job_assignments_billing_mode_check check(
(billing_mode='wallet_commission' and commission_amount_snapshot>0 and trial_started_at_snapshot is null and trial_ends_at_snapshot is null)
or (billing_mode='trial_free' and commission_amount_snapshot=0 and trial_started_at_snapshot is not null and trial_ends_at_snapshot is not null and trial_ends_at_snapshot>trial_started_at_snapshot and accepted_at>=trial_started_at_snapshot and accepted_at<trial_ends_at_snapshot)
or (billing_mode='platform_free' and commission_amount_snapshot=0 and trial_started_at_snapshot is null and trial_ends_at_snapshot is null)));
create table public.commission_reservations(project_id uuid not null,job_id uuid not null,amount numeric);
create table public.wallet_transactions(project_id uuid not null,source_id text not null,source_type text not null,amount_delta numeric);
\ir ../../docs/security/tuktuk-company-native-origin-guard-candidate.sql
do $$declare p uuid:=gen_random_uuid();c uuid:=gen_random_uuid();o uuid:=gen_random_uuid();r uuid:=gen_random_uuid();q uuid:=gen_random_uuid();f uuid:=gen_random_uuid();pl uuid:=gen_random_uuid();a uuid:=gen_random_uuid();j uuid:=gen_random_uuid();legacy uuid:=gen_random_uuid();begin
 insert into app_private.tuktuk_company_dispatch_approvals values(a,c,p,o,r,q,f,pl);
 insert into app_private.tuktuk_company_quote_route_lines values(c,p,o,q,r,561225);
 insert into app_private.tuktuk_company_verified_acceptances values(c,p,o,q,f,pl);
 begin insert into public.jobs values(j,p,'requested',5612.25,5612.25,'CUP',0,false,null,'cargo',a);raise exception 'default enabled';exception when insufficient_privilege then null;end;
 insert into app_private.tuktuk_company_native_origin_policy values(p,true); -- synthetic test only
 begin insert into public.jobs values(j,p,'requested',5600,5600,'CUP',0,false,null,'cargo',a);raise exception 'wrong net';exception when invalid_parameter_value then null;end;
 begin insert into public.jobs values(j,p,'published',5612.25,5612.25,'CUP',0,false,null,'cargo',a);raise exception 'publication before audience isolation';exception when insufficient_privilege then null;end;
 insert into public.jobs values(j,p,'requested',5612.25,5612.25,'CUP',0,false,null,'cargo',a);
 begin update public.jobs set status='published' where id=j;raise exception 'publication before ready';exception when insufficient_privilege then null;end;
 begin update public.jobs set company_dispatch_approval_id=null where id=j;raise exception 'origin stripped';exception when insufficient_privilege then null;end;
 begin update public.jobs set final_price=1 where id=j;raise exception 'net modified';exception when invalid_parameter_value then null;end;
 begin insert into public.job_assignments(id,project_id,job_id,billing_mode,commission_amount_snapshot) values(gen_random_uuid(),p,j,'wallet_commission',1);raise exception 'legacy acceptance';exception when invalid_parameter_value then null;end;
 begin insert into public.job_assignments(id,project_id,job_id,billing_mode,commission_amount_snapshot) values(gen_random_uuid(),p,j,'company_net_paid',0);raise exception 'pre-ready acceptance';exception when insufficient_privilege then null;end;
 begin insert into public.commission_reservations values(p,j,1);raise exception 'second reservation';exception when insufficient_privilege then null;end;
 begin insert into public.wallet_transactions values(p,j::text,'job_commission',-1);raise exception 'second charge';exception when insufficient_privilege then null;end;
 begin insert into public.wallet_transactions values(p,j::text,'job_commission_reversal',1);raise exception 'phantom refund';exception when insufficient_privilege then null;end;
 insert into public.jobs values(legacy,p,'published',1000,1000,'CUP',.15,false,null,'passenger',null);
 insert into public.job_assignments(id,project_id,job_id,billing_mode,commission_amount_snapshot) values(gen_random_uuid(),p,legacy,'wallet_commission',150);
 insert into public.commission_reservations values(p,legacy,150);
 insert into public.wallet_transactions values(p,legacy::text,'job_commission',-150);
 begin insert into public.job_assignments(id,project_id,job_id,billing_mode,commission_amount_snapshot) values(gen_random_uuid(),p,legacy,'company_net_paid',0);raise exception 'ordinary spoof mode';exception when invalid_parameter_value then null;end;
 begin insert into public.jobs values(gen_random_uuid(),p,'requested',1,1,'CUP',0,false,null,'passenger',null);raise exception 'ordinary zero fee bypass';exception when check_violation then null;end;
 if has_table_privilege('authenticated','app_private.tuktuk_company_native_origin_policy','INSERT') or has_function_privilege('service_role','app_private.tuktuk_company_native_origin_guard()','execute') then raise exception 'guard public';end if;
 if (select count(*) from public.wallet_transactions)<>1 or (select count(*) from public.commission_reservations)<>1 or (select count(*) from public.job_assignments)<>1 then raise exception 'company created native charge or assignment';end if;
end $$;
\echo PASS: native origin discriminator binds exact accepted net, defaults disabled, blocks publication/assignment/second fee, preserves ordinary commission mode.
