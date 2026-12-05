\set ON_ERROR_STOP on
begin;
create role authenticated nologin;
create role anon nologin;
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
    or permission not in ('settings.view','settings.manage') then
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
-- Phase 2: details and recipient selection in disposable PostgreSQL only.
reset role;
alter table public.push_device_tokens add column last_seen_at timestamptz default now();
alter table public.project_app_releases add column enabled boolean default true,
 add column download_url text default 'https://play.google.com/store/apps/details?id=com.alejandrocruz.tuktukcontrol',
 add column release_notes text default 'Prueba aislada';
create table public.profiles(id uuid primary key, display_name text);
create table public.notification_outbox(project_id uuid,user_id uuid,kind text,notification_date date,
 dedupe_key text,title text,body text,data jsonb,delivery_status text default 'pending',sent_at timestamptz,
 unique(project_id,user_id,kind,dedupe_key));
create table public.audit_events(project_id uuid,actor_id uuid,action text,entity_type text,entity_id text,metadata jsonb);
create schema vault;
create table vault.decrypted_secrets(name text,decrypted_secret text);
create schema net;
create function net.http_post(url text,body jsonb,headers jsonb,timeout_milliseconds integer)
returns bigint language plpgsql as $$ begin raise exception 'EXTERNAL_NETWORK_FORBIDDEN_IN_TEST'; end $$;
insert into public.driver_profiles values
 ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000007','suspended');
insert into public.licenses values
 ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000008','active',null,now()+interval '1 day');
insert into public.profiles values ('00000000-0000-0000-0000-000000000008','Usuario sin agencia');
insert into public.push_device_tokens(project_id,user_id,enabled,platform,app_scope) values
 ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000002',true,'android','client'),
 ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000007',true,'android','client'),
 ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000008',true,'android','client'),
 ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000009',true,'android','client');
insert into public.notification_outbox(project_id,user_id,kind,dedupe_key,delivery_status) values
 ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000002','app_update','driver_android_release:29','sent'),
 ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000004','app_update','driver_android_release:29','failed');
\ir ../migrations/20261205183000_tuktuk_android_adoption_details.sql
\ir ../migrations/20261205183100_tuktuk_android_notification_audience_v2.sql
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
do $$ declare j jsonb; begin
 j := public.admin_get_android_adoption_details('10000000-0000-0000-0000-000000000001','no_profile','unknown_android');
 if jsonb_array_length(j->'rows') <> 1
 or j#>>'{rows,0,display_name}' <> 'Usuario sin agencia'
 or (j#>>'{rows,0,android_token}')::boolean is distinct from true
 or j#>>'{rows,0,adoption}' <> 'unknown'
 then raise exception 'incorrect detail: %',j; end if;
 j := public.admin_get_android_update_delivery_v2('10000000-0000-0000-0000-000000000001');
 if (j->>'eligible_drivers')::int is distinct from 3
 or (j->>'sent_drivers')::int is distinct from 1
 or (j->>'failed_drivers')::int is distinct from 1
 or (j->>'eligible_android_users')::int is distinct from 2
 or (j->>'remaining_users')::int is distinct from 1
 then raise exception 'incorrect notification audience: %',j; end if;
 begin
  perform public.admin_send_android_app_update_v2('10000000-0000-0000-0000-000000000001','1.1.3',28);
  raise exception 'mismatched release accepted';
 exception when invalid_parameter_value then null;
 end;
 j := public.admin_send_android_app_update_v2('10000000-0000-0000-0000-000000000001','1.1.4',29);
 if (j->>'queued_users')::int is distinct from 1 then raise exception 'incorrect send selection: %',j; end if;
 j := public.admin_send_android_app_update_v2('10000000-0000-0000-0000-000000000001','1.1.4',29);
 if (j->>'queued_users')::int is distinct from 0 then raise exception 'duplicate queued: %',j; end if;
 j := public.admin_get_android_update_delivery_v2('10000000-0000-0000-0000-000000000001');
 if (j->>'pending_drivers')::int is distinct from 1 or (j->>'remaining_users')::int is distinct from 0
 then raise exception 'incorrect post-send counters: %',j; end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000008',true);
do $$ begin
 begin
  perform public.admin_get_android_adoption_details('10000000-0000-0000-0000-000000000001','all','all');
  raise exception 'unauthorized user details succeeded';
 exception when insufficient_privilege then null;
 end;
 begin
  perform public.admin_send_android_app_update_v2('10000000-0000-0000-0000-000000000001','1.1.4',29);
  raise exception 'unauthorized notification succeeded';
 exception when insufficient_privilege then null;
 end;
end $$;
reset role;
do $$ begin
 if (select count(*) from public.notification_outbox where delivery_status='pending'
     and user_id='00000000-0000-0000-0000-000000000008'
     and data->>'target_platform'='android' and data->>'target_audience'='client') <> 1
 or (select count(*) from public.notification_outbox) <> 3 then
  raise exception 'unexpected notification recipients';
 end if;
 if has_function_privilege('anon','public.admin_get_android_adoption_details(uuid,text,text)','execute')
 or has_function_privilege('anon','public.admin_send_android_app_update_v2(uuid,text,integer)','execute')
 then raise exception 'anonymous RPC execution allowed'; end if;
end $$;
rollback;
