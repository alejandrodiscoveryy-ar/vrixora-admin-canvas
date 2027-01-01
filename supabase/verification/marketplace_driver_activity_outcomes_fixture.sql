-- Execute in a disposable, empty PostgreSQL database only.
create schema app_private;
create role anon;
create role authenticated;
create table public.driver_profiles(project_id uuid, user_id uuid);
create table public.jobs(id uuid, project_id uuid, assigned_driver_user_id uuid, status text, is_test boolean default false, test_deleted_at timestamptz, created_at timestamptz default now(), service_code text, final_price numeric, currency text, service_request_id uuid);
create table public.service_requests(id uuid, project_id uuid, origin_text text, destination_text text);
create table public.marketplace_driver_customer_ratings(id uuid, project_id uuid, job_id uuid, driver_user_id uuid, stars integer, created_at timestamptz default now());
create function app_private.require_project_permission(p uuid, permission text) returns void language plpgsql as $$
begin if p <> '00000000-0000-0000-0000-000000000001' then raise insufficient_privilege; end if; end $$;
create function app_private.has_project_permission(p uuid, permission text) returns boolean language sql as $$ select false $$;
\ir ../migrations/20270101143236_marketplace_driver_activity_outcomes_v1.sql
insert into driver_profiles values
('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000010'),
('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000011');
insert into service_requests values('00000000-0000-0000-0000-000000000099','00000000-0000-0000-0000-000000000001','private origin','private destination');
insert into jobs(id,project_id,assigned_driver_user_id,status,is_test,test_deleted_at,service_request_id)
select ('00000000-0000-0000-0000-'||lpad(n::text,12,'0'))::uuid,
 '00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000010',s,t,d,
 '00000000-0000-0000-0000-000000000099' from (values
 (101,'settled',false,null::timestamptz),(102,'completed',false,null),(103,'accepted',false,null),(104,'in_progress',false,null),
 (105,'settled',true,null),(106,'settled',true,null),(107,'settled',true,null),(108,'settled',true,now()),
 (109,'cancelled_by_driver',false,null),(110,'cancelled_by_customer',false,null),(111,'cancelled',false,null),(112,'incident',false,null)
 ) f(n,s,t,d);
insert into jobs(id,project_id,assigned_driver_user_id,status,is_test) values
 ('00000000-0000-0000-0000-000000000120','00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000010','settled',false);
do $$
declare p uuid:='00000000-0000-0000-0000-000000000001'; d uuid:='00000000-0000-0000-0000-000000000010'; a jsonb; b jsonb; s jsonb;
begin
 a:=public.admin_get_marketplace_driver_record(p,d,1);
 s:=a->'summary';
 assert (s->>'services')::int=8 and (s->>'completed')::int=2 and (s->>'active')::int=2;
 assert (s->>'cancelled')::int=3 and (s->>'cancelled_by_driver')::int=1 and (s->>'cancelled_by_customer')::int=1 and (s->>'cancelled_other')::int=1;
 assert (s->>'test_services')::int=3 and (s->>'incidents')::int=1;
 assert jsonb_array_length(a->'items')=1 and a->'next_cursor' is not null;
 assert a->'items'->0->>'origin_text' is null;
 b:=public.admin_get_marketplace_driver_record(p,d,1,(a->'next_cursor'->>'at')::timestamptz,(a->'next_cursor'->>'id')::uuid);
 assert b->'summary'=s and b->'items'->0->>'job_id' <> a->'items'->0->>'job_id';
 b:=public.admin_get_marketplace_driver_record(p,'00000000-0000-0000-0000-000000000011',10);
 assert (b->'summary'->>'services')::int=0 and (b->'summary'->>'cancelled_by_driver')::int=0;
 begin perform public.admin_get_marketplace_driver_record('00000000-0000-0000-0000-000000000002',d); raise exception 'permission not enforced'; exception when insufficient_privilege then null; end;
 assert not has_function_privilege('anon','public.admin_get_marketplace_driver_record(uuid,uuid,integer,timestamptz,uuid)','execute');
end $$;
