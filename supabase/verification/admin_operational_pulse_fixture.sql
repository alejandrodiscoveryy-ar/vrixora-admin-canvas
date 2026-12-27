-- ISOLATED DATABASE ONLY. Synthetic schema and fixture, never run on production.
create schema app_private;
create role anon;
create role authenticated;
-- @HAVANA_HELPER@
create function app_private.has_project_permission(pid uuid, permission text) returns boolean
language sql stable as $$
select pid='00000000-0000-0000-0000-000000000001'::uuid
and permission = any(string_to_array(current_setting('fixture.permissions', true), ','))
$$;
create function app_private.require_project_permission(pid uuid, permission text) returns uuid
language plpgsql as $$
begin
  if not coalesce(app_private.has_project_permission(pid,permission),false)
  then raise exception 'DENIED' using errcode='42501'; end if;
  return '00000000-0000-0000-0000-000000000003';
end $$;
create table public.jobs(id uuid,project_id uuid,created_at timestamptz,status text,is_test boolean default false,test_deleted_at timestamptz,final_price numeric,currency text);
create table public.job_events(job_id uuid,project_id uuid,to_status text,created_at timestamptz);
create table public.customers(project_id uuid,created_at timestamptz);
create table public.commission_reservations(project_id uuid,job_id uuid,user_id uuid,ledger_transaction_id uuid,status text);
create table public.wallet_transactions(id uuid,project_id uuid,user_id uuid,debt_job_id uuid,amount_delta numeric,real_delta numeric,promotional_delta numeric,impulsa_delta numeric,debt_delta numeric,transaction_type text,source_type text,currency text,reversed_ledger_id uuid);
create table public.topups(id uuid,project_id uuid,amount numeric,currency text,status text);
create table public.marketplace_financial_documents(project_id uuid,topup_id uuid,document_type text);
create function public.fixture_id(n integer) returns uuid language sql immutable as $$
select ('00000000-0000-0000-0000-'||lpad(n::text,12,'0'))::uuid
$$;
-- All timestamps fall at midday Havana, relative to current calendar day.
create function public.fixture_day(n integer) returns timestamptz language sql stable as $$
select ((app_private.marketplace_havana_official_time(now(),'America/Havana')::date - n)::timestamp + interval '12 hour') at time zone 'America/Havana'
$$;
create function public.fixture_midnight(n integer) returns timestamptz language sql stable as $$
  with d as (select (app_private.marketplace_havana_official_time(now(),'America/Havana')::date - n)::timestamp as day)
  select case when app_private.marketplace_havana_official_time(day at time zone 'Etc/GMT+4','America/Havana')=day
    then day at time zone 'Etc/GMT+4' else day at time zone 'America/Havana' end
  from d
$$;
-- 11/12 reserved previously and completed today; 13 completed before month and
-- settled today (must not count again); 14 completed 4 days ago and settled
-- today; 15/16 cancelled repeated today; 17/18 excluded test/soft-deletion;
-- 19 belongs to another project; 20 only requested today.
insert into public.jobs values
 (fixture_id(11),fixture_id(1),fixture_day(8),'settled',false,null,500,'CUP'),
 (fixture_id(12),fixture_id(1),fixture_midnight(0)-interval '1 minute','settled',false,null,400,'CUP'),
 (fixture_id(13),fixture_id(1),fixture_day(40),'settled',false,null,100,'CUP'),
 (fixture_id(14),fixture_id(1),fixture_day(5),'settled',false,null,200,'CUP'),
 (fixture_id(15),fixture_id(1),fixture_day(7),'cancelled_by_customer',false,null,0,'CUP'),
 (fixture_id(16),fixture_id(1),fixture_day(0),'cancelled_by_driver',false,null,0,'CUP'),
 (fixture_id(17),fixture_id(1),fixture_day(0),'settled',true,null,900,'CUP'),
 (fixture_id(18),fixture_id(1),fixture_day(0),'settled',false,fixture_day(0),900,'CUP'),
 (fixture_id(19),fixture_id(2),fixture_day(0),'settled',false,null,900,'CUP'),
 (fixture_id(20),fixture_id(1),fixture_midnight(0),'published',false,null,500,'CUP');
insert into public.job_events values
 (fixture_id(11),fixture_id(1),'completed',fixture_day(0)),
 (fixture_id(11),fixture_id(1),'settled',fixture_day(0)+interval '1 minute'),
 (fixture_id(12),fixture_id(1),'settled',fixture_day(0)),
 (fixture_id(13),fixture_id(1),'completed',fixture_day(31)),
 (fixture_id(13),fixture_id(1),'settled',fixture_day(0)),
 (fixture_id(14),fixture_id(1),'completed',fixture_day(4)),
 (fixture_id(14),fixture_id(1),'settled',fixture_day(0)),
 (fixture_id(15),fixture_id(1),'cancelled_by_customer',fixture_day(0)),
 (fixture_id(15),fixture_id(1),'cancelled_by_customer',fixture_day(0)+interval '1 minute'),
 (fixture_id(16),fixture_id(1),'cancelled_by_driver',fixture_day(0)),
 (fixture_id(17),fixture_id(1),'settled',fixture_day(0)),
 (fixture_id(18),fixture_id(1),'settled',fixture_day(0)),
 (fixture_id(19),fixture_id(2),'settled',fixture_day(0));
insert into public.customers values
 (fixture_id(1),fixture_day(0)),(fixture_id(1),fixture_day(4)),(fixture_id(1),fixture_day(10)),
 (fixture_id(2),fixture_day(0));
insert into public.commission_reservations values
 (fixture_id(1),fixture_id(11),fixture_id(3),fixture_id(101),'consumed'),
 (fixture_id(1),fixture_id(12),fixture_id(4),fixture_id(102),'consumed'),
 (fixture_id(1),fixture_id(13),fixture_id(3),fixture_id(103),'consumed'),
 (fixture_id(1),fixture_id(17),fixture_id(3),fixture_id(104),'consumed'),
 (fixture_id(2),fixture_id(19),fixture_id(3),fixture_id(105),'consumed');
insert into public.wallet_transactions values
 (fixture_id(101),fixture_id(1),fixture_id(3),fixture_id(11),-100,-40,-10,0,50,'commission','job_commission','CUP',null),
 (fixture_id(102),fixture_id(1),fixture_id(4),null,-80,-80,0,-20,0,'commission','job_commission','CUP',null),
 (fixture_id(103),fixture_id(1),fixture_id(3),null,-30,-30,0,0,0,'commission','job_commission','CUP',null),
 (fixture_id(104),fixture_id(1),fixture_id(3),null,-900,-900,0,0,0,'commission','job_commission','CUP',null),
 (fixture_id(105),fixture_id(2),fixture_id(3),null,-900,-900,0,0,0,'commission','job_commission','CUP',null),
 (fixture_id(106),fixture_id(1),fixture_id(3),fixture_id(11),20,0,0,0,-20,'topup','topup','CUP',null),
 (fixture_id(107),fixture_id(1),fixture_id(3),fixture_id(11),-5,0,0,0,5,'topup_reversal','topup_reversal','CUP',fixture_id(106)),
 (fixture_id(108),fixture_id(1),fixture_id(3),fixture_id(11),10,0,0,0,-10,'impulsa_credit','impulsa_reward','CUP',null),
 (fixture_id(109),fixture_id(1),fixture_id(3),null,30,30,0,0,0,'reversal','job_commission_reversal','CUP',fixture_id(103)),
 (fixture_id(110),fixture_id(2),fixture_id(3),fixture_id(11),900,0,0,0,-900,'topup','topup','CUP',null);
insert into public.topups values
 (fixture_id(201),fixture_id(1),50,'CUP','requested'),
 (fixture_id(202),fixture_id(1),200,'CUP','confirmed'),
 (fixture_id(203),fixture_id(1),400,'CUP','reconciled'),
 (fixture_id(204),fixture_id(1),800,'USD','confirmed'),
 (fixture_id(205),fixture_id(2),900,'CUP','confirmed');
insert into public.marketplace_financial_documents values
 (fixture_id(1),fixture_id(203),'credit_note'),
 (fixture_id(2),fixture_id(202),'credit_note');
-- @MIGRATION@
-- Run the actual migration at this point in a fresh isolated PGlite/Postgres.
do $$ begin
  if app_private.marketplace_havana_official_time('2026-12-27 04:00:00+00','America/Havana') <> timestamp '2026-12-27 00:00:00' then raise exception 'Havana offset invalid'; end if;
end $$;
grant usage on schema public to authenticated;
set role authenticated;
set fixture.permissions='marketplace.view,analytics.view,customers.view,payments.view,payments.manage';
do $$
declare p jsonb;
begin
  p:=public.admin_get_operational_pulse_v1(fixture_id(1));
  if p->'periods'->'today' <> '{"requested":2,"completed":2,"cancelled":2,"new_clients":1}'::jsonb then raise exception 'Today mismatch %',p; end if;
  if p->'periods'->'week' <> '{"requested":4,"completed":3,"cancelled":2,"new_clients":2}'::jsonb then raise exception 'Week mismatch %',p; end if;
  if p->'periods'->'month' <> '{"requested":6,"completed":3,"cancelled":2,"new_clients":3}'::jsonb then raise exception 'Month mismatch %',p; end if;
  if p->'commissions' <> '{"generated":180,"collected":115,"pending_credit":25,"promotional":10,"recycled_impulsa":30,"gross_jobs":1200}'::jsonb then raise exception 'Commission mismatch %',p; end if;
  if p->'topups' <> '{"pending_count":1,"pending_amount":50,"confirmed_count":1,"confirmed_net":200}'::jsonb then raise exception 'Topup mismatch %',p; end if;
  begin perform public.admin_get_operational_pulse_v1(fixture_id(2)); raise exception 'Cross-project access'; exception when insufficient_privilege then null; end;
end $$;
set fixture.permissions='marketplace.view,payments.view';
do $$
declare p jsonb:=public.admin_get_operational_pulse_v1(fixture_id(1));
begin
 if p->'periods' <> 'null'::jsonb or p->'commissions' <> 'null'::jsonb or p->'topups'->'confirmed_net' <> 'null'::jsonb then raise exception 'Payment-only leaked %',p; end if;
 if (p->'topups'->>'pending_amount')::numeric <> 50 then raise exception 'Pending amount not visible'; end if;
end $$;
set fixture.permissions='marketplace.view,analytics.view';
do $$
declare p jsonb:=public.admin_get_operational_pulse_v1(fixture_id(1));
begin
 if p->'commissions' <> 'null'::jsonb or p->'topups' <> 'null'::jsonb or p->'periods'->'today'->'new_clients' <> 'null'::jsonb then raise exception 'Analytics-only leaked %',p; end if;
end $$;
set fixture.permissions='';
do $$ begin
  begin perform public.admin_get_operational_pulse_v1(fixture_id(1)); raise exception 'Missing permission access'; exception when insufficient_privilege then null; end;
end $$;
reset role;
set role anon;
do $$ begin
  begin perform public.admin_get_operational_pulse_v1(fixture_id(1)); raise exception 'Anon access'; exception when insufficient_privilege then null; end;
end $$;
reset role;
