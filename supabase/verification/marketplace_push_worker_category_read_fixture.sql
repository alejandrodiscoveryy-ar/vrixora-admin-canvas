\set ON_ERROR_STOP on
create role anon nologin;
create role authenticated nologin;
create role service_role nologin bypassrls;
grant usage on schema public to anon,authenticated,service_role;
create table public.service_requests (
  project_id uuid not null, id uuid not null, service_code text not null,
  vehicle_category_code text, private_contact text,
  primary key(project_id,id,service_code)
);
create table public.jobs (
  id uuid primary key, project_id uuid not null, service_request_id uuid not null,
  service_code text not null, status text, assigned_driver_user_id uuid,
  expires_at timestamptz, test_deleted_at timestamptz, is_test boolean,
  pricing_breakdown jsonb, pricing_vehicle_category_code text,
  foreign key(project_id, service_request_id, service_code)
    references public.service_requests(project_id,id,service_code)
);
alter table public.jobs enable row level security;
alter table public.service_requests enable row level security;
grant select (id,project_id,status,assigned_driver_user_id,expires_at,test_deleted_at,is_test,pricing_breakdown)
  on public.jobs to service_role;
insert into public.service_requests values
 ('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000002','passenger','comfort','not for worker');
insert into public.jobs values
 ('00000000-0000-4000-8000-000000000003','00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000002','passenger','published',null,now()+interval '1 hour',null,false,'{}','comfort');
set role service_role;
do $$
begin
  perform j.status,j.assigned_driver_user_id,j.expires_at,j.test_deleted_at,j.is_test,
    j.pricing_breakdown,j.pricing_vehicle_category_code,s.vehicle_category_code
  from public.jobs j join public.service_requests s
    on (j.project_id,j.service_request_id,j.service_code)=(s.project_id,s.id,s.service_code);
  raise exception 'Expected old worker to fail';
exception when insufficient_privilege then null;
end $$;
reset role;
\ir ../migrations/20261231114000_marketplace_push_worker_category_read.sql
set role service_role;
do $$
declare
  c record;
begin
  select j.status,j.assigned_driver_user_id,j.expires_at,j.test_deleted_at,j.is_test,
    j.pricing_breakdown,j.pricing_vehicle_category_code,s.vehicle_category_code
    into strict c
  from public.jobs j join public.service_requests s
    on (j.project_id,j.service_request_id,j.service_code)=(s.project_id,s.id,s.service_code)
  where j.project_id='00000000-0000-4000-8000-000000000001'
    and j.id='00000000-0000-4000-8000-000000000003';
  if c.status <> 'published' or c.pricing_vehicle_category_code <> 'comfort' or c.vehicle_category_code <> 'comfort'
    then raise exception 'Expected category and status guard to be readable'; end if;
  if has_column_privilege('service_role','public.service_requests','private_contact','SELECT')
    or has_table_privilege('service_role','public.jobs','INSERT,UPDATE,DELETE')
    or has_table_privilege('service_role','public.service_requests','INSERT,UPDATE,DELETE')
    then raise exception 'Unexpected privilege expansion'; end if;
end $$;
reset role;
