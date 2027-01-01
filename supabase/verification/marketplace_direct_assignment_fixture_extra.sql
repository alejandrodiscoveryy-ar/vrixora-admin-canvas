-- Synthetic additions for the exact native acceptance core, local/CI only.
alter table public.service_requests add column scheduled_for timestamptz,add column vehicle_category_code text,
 add column passenger_count integer,add column cargo_weight_kg numeric,add column cargo_volume_m3 numeric,
 add column cargo_length_cm numeric,add column cargo_width_cm numeric,add column cargo_height_cm numeric,add column required_body_type text;
alter table public.jobs add column pricing_vehicle_category_code text,add column expires_at timestamptz,add column test_force_wallet_commission boolean default false;
alter table public.driver_vehicle_assignments add column accepting_jobs boolean default true;
alter table public.vehicles add column category_code text,add column passenger_capacity integer,add column brand text,add column model text,
 add column cargo_capacity_kg numeric,add column cargo_volume_m3 numeric,add column cargo_length_cm numeric,
 add column cargo_width_cm numeric,add column cargo_height_cm numeric,add column body_type text;
alter table public.job_assignments add column acceptance_idempotency_key uuid,add column trial_started_at_snapshot timestamptz,add column trial_ends_at_snapshot timestamptz,add unique(project_id,job_id);
create table public.profiles(id uuid primary key,display_name text);
create table public.marketplace_work_trials(project_id uuid,user_id uuid,started_at timestamptz,ends_at timestamptz);
create table public.project_marketplace_financial_settings(project_id uuid primary key,commission_enabled boolean,wallet_currency text);
create table public.vehicle_services(project_id uuid,vehicle_id text,service_code text,enabled boolean);
create table public.notification_outbox(project_id uuid,user_id uuid,kind text,notification_date date,dedupe_key text,title text,body text,data jsonb,delivery_status text default 'pending',last_error text,next_attempt_at timestamptz,unique(project_id,user_id,kind,dedupe_key));
create table app_private.marketplace_scheduled_assignments(id uuid primary key,status text,pickup_at timestamptz);
insert into app_private.marketplace_scheduled_assignments values ('00000000-0000-4000-8000-000000000070','accepted',now()+interval '1 hour');
create or replace function app_private.marketplace_job_transition_allowed(previous_state text,next_state text,target_actor_kind text)
 returns boolean language sql immutable as $$ select $1='published' and $2='accepted' and $3='driver' $$;
create function app_private.marketplace_test_job_targets_driver(uuid,uuid,uuid) returns boolean language sql as $$select false$$;
create function app_private.marketplace_comfort_job_is_comfort(pid uuid,jid uuid) returns boolean language sql stable as $$select coalesce((select pricing_vehicle_category_code='comfort' from public.jobs where project_id=pid and id=jid),false)$$;
create function app_private.marketplace_comfort_job_eligible(uuid,uuid,text,uuid) returns boolean language sql as $$select false$$;
create function app_private.marketplace_onboarding_requirements_complete(uuid,text) returns boolean language sql as $$select true$$;
create function app_private.has_active_marketplace_work_trial(uuid) returns boolean language sql as $$select false$$;
create function app_private.wallet_debt(uuid,uuid) returns numeric language sql as $$select 0::numeric$$;
create function app_private.wallet_job_charge_enabled(uuid,uuid,boolean) returns boolean language sql as $$select $3$$;
create function app_private.impulsa_effective_rate(uuid,uuid,uuid,numeric) returns numeric language sql as $$select $4$$;
create function app_private.marketplace_wallet_reserved_balance(pid uuid,uid uuid) returns numeric language sql stable as $$select coalesce(sum(amount),0) from public.commission_reservations where project_id=pid and user_id=uid and status='open'$$;
create function app_private.wallet_can_finance(pid uuid,uid uuid,jid uuid,charge numeric) returns boolean language sql stable as $$select coalesce(app_private.marketplace_wallet_total_balance(pid,uid),0)-app_private.marketplace_wallet_reserved_balance(pid,uid)>=charge$$;
-- The actual core separately checks vehicle compatibility, debt, availability
-- and locks the wallet. This isolated predicate models the prefiltered list.
create function app_private.marketplace_driver_can_receive_job(pid uuid,uid uuid,vid text,jid uuid) returns boolean language sql stable as $$
 select exists(select 1 from public.driver_vehicle_assignments a join public.vehicles v on v.project_id=a.project_id and v.id=a.vehicle_id
 join public.jobs j on j.project_id=a.project_id and j.id=jid
 join public.service_requests r on r.project_id=j.project_id and r.id=j.service_request_id
 where a.project_id=pid and a.driver_user_id=uid and a.vehicle_id=vid and a.is_active and a.is_available and a.accepting_jobs
 and j.status='published' and v.category_code=r.vehicle_category_code and v.passenger_capacity>=r.passenger_count)
$$;
insert into public.project_marketplace_financial_settings values ('00000000-0000-4000-8000-000000000001',true,'CUP');
update public.vehicles set category_code='tricycle',passenger_capacity=3,brand='Marca',model='Modelo';
update public.driver_vehicle_assignments set is_available=true;
insert into public.profiles values ('00000000-0000-4000-8000-000000000002','Conductor uno'),('00000000-0000-4000-8000-000000000006','Conductor dos'),('00000000-0000-4000-8000-000000000007','Conductor sin saldo');
insert into public.vehicles(project_id,id,category_code,passenger_capacity,brand,model) values
 ('00000000-0000-4000-8000-000000000001','veh-2','tricycle',4,'Marca','Deux'),
 ('00000000-0000-4000-8000-000000000001','veh-3','tricycle',4,'Marca','Tres'),
 ('00000000-0000-4000-8000-000000000001','veh-invalid','motorcycle',1,'Marca','Moto');
insert into public.driver_profiles(project_id,user_id,status,activated_at) values
 ('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000006','active',now()),
 ('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000007','active',now());
insert into public.driver_vehicle_assignments(project_id,driver_user_id,vehicle_id,is_available) values
 ('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000006','veh-2',true),
 ('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000007','veh-3',true),
 ('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000006','veh-invalid',true);
insert into public.wallets(project_id,user_id,balance) values
 ('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000006',1000),
 ('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000007',1);
insert into public.vehicle_services select project_id,id,'passenger',true from public.vehicles;
create function public.direct_fixture_job(num int,st text default 'published',future boolean default false,expired boolean default false,trial boolean default false)
 returns uuid language plpgsql as $$declare jid uuid:=md5('direct-job:'||num)::uuid; rid uuid:=md5('direct-request:'||num)::uuid; p uuid:='00000000-0000-4000-8000-000000000001';begin
 insert into public.service_requests(project_id,id,customer_id,vehicle_category_code,passenger_count,scheduled_for)
 values(p,rid,'00000000-0000-4000-8000-000000000003','tricycle',2,case when future then now()+interval '1 day' end);
 insert into public.jobs(project_id,id,service_request_id,service_code,status,is_test,pricing_vehicle_category_code,final_price,commission_rate_snapshot,expires_at)
 values(p,jid,rid,'passenger',st,trial,'tricycle',1000,.15,now()+case when expired then interval '-10 seconds' else interval '1 hour' end);
 return jid;
end$$;
