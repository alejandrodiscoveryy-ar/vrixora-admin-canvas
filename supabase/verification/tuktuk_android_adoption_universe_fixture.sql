\set ON_ERROR_STOP on
begin;
create role authenticated nologin;
create schema auth;
create schema app_private;
create function auth.uid() returns uuid language sql stable as $$
 select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
$$;
create function app_private.require_project_permission(pid uuid, permission text)
returns uuid language plpgsql stable as $$
begin
 if auth.uid() is distinct from '00000000-0000-0000-0000-000000000001'::uuid
    or pid is distinct from '10000000-0000-0000-0000-000000000001'::uuid
    or permission <> 'settings.view' then
   raise exception 'FORBIDDEN' using errcode = '42501';
 end if;
 return auth.uid();
end;
$$;
create table public.licenses(project_id uuid, user_id uuid, status text, revoked_at timestamptz, expires_at timestamptz);
create table public.driver_profiles(project_id uuid, user_id uuid, status text, primary key(project_id,user_id));
create table public.driver_android_installs(project_id uuid, user_id uuid, installed_version text not null, installed_build integer not null, last_reported_at timestamptz not null, primary key(project_id,user_id));
create table public.project_app_releases(project_id uuid, platform text, latest_build integer, latest_version text);
create table public.push_device_tokens(project_id uuid, user_id uuid, enabled boolean, platform text, app_scope text);
insert into public.project_app_releases values ('10000000-0000-0000-0000-000000000001','android',29,'1.1.4');
insert into public.licenses values
 ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000002','active',null,now()+interval '1 day'),
 ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','active',null,now()+interval '1 day'),
 ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','expired',null,now()-interval '1 day'),
 ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000004','active',null,now()-interval '1 day'),
 ('10000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000005','active',null,null);
insert into public.driver_profiles values
 ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000002','active'),
 ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000006','incomplete');
insert into public.driver_android_installs values
 ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000002','1.1.3',28,now()),
 ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000004','1.1.4',29,now()-interval '31 days');
insert into public.push_device_tokens values
 ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003',true,'android','client'),
 ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003',true,'android','client'),
 ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000006',true,'web','client'),
 ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000004',true,'android','admin');
\ir ../migrations/20261205180000_tuktuk_android_adoption_universe.sql
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
do $$
declare j jsonb;
begin
 j := public.admin_get_driver_android_adoption('10000000-0000-0000-0000-000000000001');
 if (j#>>'{universe,all,total}')::int is distinct from 4
 or (j#>>'{universe,all,licensed}')::int is distinct from 3
 or (j#>>'{universe,all,licensed_current}')::int is distinct from 2
 or (j#>>'{universe,all,current}')::int is distinct from 0
 or (j#>>'{universe,all,outdated}')::int is distinct from 1
 or (j#>>'{universe,all,unknown}')::int is distinct from 3
 or (j#>>'{universe,all,stale}')::int is distinct from 1
 or (j#>>'{universe,all,android_token}')::int is distinct from 1
 or (j#>>'{universe,all,web_token}')::int is distinct from 1
 or (j#>>'{universe,no_profile,total}')::int is distinct from 2
 or (j->>'active_drivers')::int is distinct from 1 then
   raise exception 'unexpected initial adoption: %', j;
 end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
select public.driver_report_android_install('10000000-0000-0000-0000-000000000001','1.1.4',29);
do $$ begin
 begin
  perform public.admin_get_driver_android_adoption('10000000-0000-0000-0000-000000000001');
  raise exception 'unauthorized adoption read succeeded';
 exception when insufficient_privilege then null;
 end;
 begin
  perform public.driver_report_android_install('10000000-0000-0000-0000-000000000002','1.1.4',29);
  raise exception 'cross-project report succeeded';
 exception when insufficient_privilege then null;
 end;
 begin
  perform public.driver_report_android_install('10000000-0000-0000-0000-000000000001','invalid',29);
  raise exception 'invalid version accepted';
 exception when invalid_parameter_value then null;
 end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
do $$ declare j jsonb; begin
 j := public.admin_get_driver_android_adoption('10000000-0000-0000-0000-000000000001');
 if (j#>>'{universe,all,current}')::int is distinct from 1
 or (j#>>'{universe,all,unknown}')::int is distinct from 2
 or (j#>>'{universe,no_profile,current}')::int is distinct from 1
 or (j#>>'{universe,all,unknown_android_token}')::int is distinct from 0 then
  raise exception 'unexpected adoption after licensed non-driver report: %', j;
 end if;
end $$;
rollback;
