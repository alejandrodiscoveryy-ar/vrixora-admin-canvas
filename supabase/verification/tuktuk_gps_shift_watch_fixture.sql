-- Only on disposable PostgreSQL. The transaction never touches real data or network.
\set ON_ERROR_STOP 1
begin;
do $$ begin
  if current_database() <> 'gps_migration_check' then raise exception 'disposable database required'; end if;
end $$;
create role anon;
create role authenticated;
create role service_role;
create schema app_private;
create schema cron;
create function cron.schedule(text,text,text) returns bigint language sql as $$ select 1::bigint $$;
create table public.projects(id uuid primary key,slug text);
create table public.driver_vehicle_assignments(
  project_id uuid,driver_user_id uuid,vehicle_id text,working_since timestamptz,
  updated_at timestamptz,is_active boolean default true,accepting_jobs boolean default true,
  is_available boolean default true, primary key(project_id,driver_user_id,vehicle_id));
create table app_private.marketplace_driver_presence_v2(
  project_id uuid,driver_user_id uuid,vehicle_id text,last_contact_at timestamptz);
create table public.marketplace_driver_locations(
  project_id uuid,driver_user_id uuid,vehicle_id text,captured_at timestamptz,received_at timestamptz);
create table app_private.marketplace_driver_last_confirmed_gps_v1(like public.marketplace_driver_locations);
create table public.jobs(id uuid,project_id uuid,assigned_driver_user_id uuid,status text,test_deleted_at timestamptz);
create table public.job_assignments(
  project_id uuid,job_id uuid,driver_user_id uuid,completed_at timestamptz,cancelled_at timestamptz);
create table public.marketplace_incident_resolutions(id uuid,project_id uuid,job_id uuid);
create table public.push_device_tokens(
  project_id uuid,user_id uuid,enabled boolean,app_scope text,platform text,job_alert_channel_version integer);
create table public.notification_outbox(
  id bigint generated always as identity primary key,project_id uuid,user_id uuid,kind text,
  notification_date date,dedupe_key text,title text,body text,data jsonb,
  created_at timestamptz default now(),delivery_status text default 'pending',
  unique(project_id,user_id,kind,dedupe_key));
create table app_private.marketplace_presence_policy_v2(singleton boolean,auto_expire_enabled boolean);
insert into app_private.marketplace_presence_policy_v2 values(true,true);
create table public.driver_profiles(project_id uuid,user_id uuid,status text,activated_at timestamptz,suspended_at timestamptz);
create table public.vehicles(project_id uuid,id text,marketplace_status text,deleted_at timestamptz);
create function app_private.require_project_permission(uuid,text) returns void language plpgsql as $$
begin if $2 <> 'marketplace.view' then raise exception 'wrong permission'; end if; end $$;
create function app_private.marketplace_onboarding_requirements_complete(uuid,text) returns boolean language sql as $$ select true $$;
create function app_private.has_active_marketplace_work_trial(uuid) returns boolean language sql as $$ select true $$;
create function app_private.has_confirmed_marketplace_initial_deposit(uuid) returns boolean language sql as $$ select true $$;
create function app_private.wallet_transition_active(uuid) returns boolean language sql as $$ select true $$;
create function app_private.wallet_debt(uuid,uuid) returns numeric language sql as $$ select 0::numeric $$;

\ir ../migrations/20261216214345_tuktuk_gps_shift_recovery.sql

insert into public.projects values(md5('tuk')::uuid,'tuktuk-control'),(md5('other')::uuid,'other');
insert into public.driver_vehicle_assignments(project_id,driver_user_id,vehicle_id,working_since,updated_at)
select md5(case when v='other' then 'other' else 'tuk' end)::uuid,md5(v)::uuid,v,
  now()-age_m*interval '1 minute',now()-age_m*interval '1 minute'
from (values ('fresh',90),('contact',60),('new',9),('warn',10),('amber',15),('idle',30),('nearly',29),
  ('accepted',70),('en_route',70),('pickup',70),('in_progress',70),('completed',70),('incident',70),
  ('assigned',70),('other',70),('inactive',70),('disabled',70),('recentedit',60)) t(v,age_m);
update public.driver_vehicle_assignments set is_active=false where vehicle_id='inactive';
update public.driver_vehicle_assignments set accepting_jobs=false where vehicle_id='disabled';
update public.driver_vehicle_assignments set updated_at=now() where vehicle_id='recentedit';
insert into public.jobs
select gen_random_uuid(),project_id,driver_user_id,vehicle_id,null from public.driver_vehicle_assignments
  where vehicle_id in ('accepted','en_route','pickup','in_progress','completed','incident');
insert into public.jobs values(md5('assignment')::uuid,md5('tuk')::uuid,null,'published',null);
insert into public.job_assignments values(md5('tuk')::uuid,md5('assignment')::uuid,md5('assigned')::uuid,null,null);
insert into public.push_device_tokens
select project_id,driver_user_id,true,case when vehicle_id='recentedit' then 'admin' else 'client' end,
  case when vehicle_id='warn' then 'web' else 'android' end,2 from public.driver_vehicle_assignments;
insert into public.marketplace_driver_locations
select project_id,driver_user_id,vehicle_id,now()-interval '1 minute',now()
from public.driver_vehicle_assignments where vehicle_id='fresh';
insert into app_private.marketplace_driver_presence_v2
select project_id,driver_user_id,vehicle_id,now()
from public.driver_vehicle_assignments where vehicle_id='contact';

do $test$
declare pid uuid:=md5('tuk')::uuid; diagnostic jsonb; msg bigint;
begin
  assert not has_function_privilege('authenticated','public.tuktuk_gps_reminder_current_v1(uuid,bigint)','execute');
  assert not has_function_privilege('anon','app_private.tuktuk_gps_shift_watch_v1()','execute');
  assert has_function_privilege('service_role','public.tuktuk_gps_reminder_current_v1(uuid,bigint)','execute');
  assert app_private.tuktuk_gps_shift_watch_v1()=0;
  update app_private.tuktuk_gps_watch_config_v1 set enabled=true,activated_at=now();
  assert app_private.tuktuk_gps_shift_watch_v1()=0;
  assert not exists(select 1 from public.notification_outbox);
  update app_private.tuktuk_gps_watch_config_v1 set activated_at=now()-interval '2 hours';
  update app_private.marketplace_presence_policy_v2 set auto_expire_enabled=false;
  assert app_private.tuktuk_gps_shift_watch_v1()=0;
  assert not exists(select 1 from public.notification_outbox);
  update app_private.marketplace_presence_policy_v2 set auto_expire_enabled=true;
  diagnostic:=public.admin_get_marketplace_radar_readiness(pid);
  assert (diagnostic->>'working')::int=15 and (diagnostic->>'gps_recent')::int=1, diagnostic::text;
  assert (diagnostic->>'gps_unconfirmed')::int=12 and (diagnostic->>'gps_no_contact')::int=11, diagnostic::text;
  assert app_private.tuktuk_gps_shift_watch_v1()=1, 'only 30 min of double silence can close';
  assert app_private.tuktuk_gps_shift_watch_v1()=0, 'idempotent rest';
  assert (select count(*)=1 and bool_and(vehicle_id='idle') from public.driver_vehicle_assignments where not is_available);
  assert (select count(*)=4 and bool_and(user_id in (md5('warn')::uuid,md5('nearly')::uuid,
    md5('amber')::uuid,md5('contact')::uuid)) from public.notification_outbox), 'one reminder per eligible shift';
  diagnostic:=public.admin_get_marketplace_radar_readiness(pid);
  assert (diagnostic->>'gps_rests_today')::int=1, diagnostic::text;
  assert (diagnostic->>'gps_recent')::int=1, 'no manufactured GPS';
  update public.notification_outbox set delivery_status='processing' where user_id=md5('warn')::uuid returning id into msg;
  assert public.tuktuk_gps_reminder_current_v1(pid,msg);
  assert not public.tuktuk_gps_reminder_current_v1(md5('other')::uuid,msg);
  insert into public.marketplace_driver_locations values(pid,md5('warn')::uuid,'warn',now(),now());
  assert not public.tuktuk_gps_reminder_current_v1(pid,msg), 'cancel reminder after GPS recovered';
  update public.notification_outbox set delivery_status='processing' where user_id=md5('amber')::uuid returning id into msg;
  assert public.tuktuk_gps_reminder_current_v1(pid,msg);
  insert into public.jobs values(gen_random_uuid(),pid,md5('amber')::uuid,'accepted',null);
  assert not public.tuktuk_gps_reminder_current_v1(pid,msg), 'new job protects driver';
  update public.notification_outbox set delivery_status='processing' where user_id=md5('nearly')::uuid returning id into msg;
  update public.driver_vehicle_assignments set working_since=now(),updated_at=now() where vehicle_id='nearly';
  assert not public.tuktuk_gps_reminder_current_v1(pid,msg), 'new shift invalidates old push';
  assert app_private.tuktuk_gps_shift_watch_v1()=0;
  assert (select count(*)=4 from public.notification_outbox);
end;
$test$;
rollback;
