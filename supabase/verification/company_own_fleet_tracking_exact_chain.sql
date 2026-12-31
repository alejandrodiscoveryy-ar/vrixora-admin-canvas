\set ON_ERROR_STOP on
\set own_fleet_driver_reads 1
-- Exact own fleet chain, real functions, distinct disposable database. Only existing
-- production marketplace/manual/direct projection siblings are fixture shapes here.
\ir company_own_fleet_execution_fixture.sql
reset role;
create table public.profiles(id uuid primary key,display_name text);
create table public.jobs(id uuid primary key,project_id uuid,status text);
alter table public.job_assignments add column job_id uuid;
alter table public.vehicles add column marketplace_status text;
create table public.driver_profiles(project_id uuid,user_id uuid,status text,activated_at timestamptz,suspended_at timestamptz);
create table public.driver_vehicle_assignments(project_id uuid,driver_user_id uuid,vehicle_id text,is_active boolean,accepting_jobs boolean);
create table app_private.tuktuk_company_manual_journals_v1(id uuid primary key,project_id uuid,company_id uuid,driver_user_id uuid,service_date date);
create table app_private.tuktuk_company_manual_journal_revisions_v1(journal_id uuid,version int,closed boolean);
create table app_private.tuktuk_company_manual_tracking_v1(journal_id uuid primary key,driver_id uuid,vehicle_id text,shared_at timestamptz,revoked_at timestamptz,latitude numeric,longitude numeric,accuracy_m numeric,captured_at timestamptz,received_at timestamptz);
create function app_private.marketplace_driver_identity_verified_v1(uuid,uuid) returns boolean language sql stable as $$select false$$;
create function app_private.tuktuk_company_manual_tracking_scope_v1(p_journal uuid,p_driver uuid,p_vehicle text) returns boolean language sql stable as $$select false$$;
create function app_private.tuktuk_company_tracking_merge_manual_v1(uuid,uuid,date) returns jsonb language sql stable as $$select '{"routes":[{"id":"contracted fixture"}],"truncated":false}'::jsonb$$;
create function app_private.tuktuk_company_manual_tracking_projection_v1(uuid,uuid,date) returns jsonb language sql stable as $$select '[]'::jsonb$$;
create function app_private.tuktuk_company_tracking_position_core_v1(uuid,uuid,uuid,date) returns jsonb language sql stable as $$select null::jsonb$$;
create function app_private.tuktuk_company_manual_tracking_position_v1(uuid,uuid,uuid,date) returns jsonb language sql stable as $$select null::jsonb$$;
-- Fixture-only explicit linkage to existing synthetic company, and actual access context.
update app_private.tuktuk_logistics_orgs_v1 set transport_company_id='00000000-0000-0000-0000-000000000300',own_name=null where id=current_setting('fixture.a')::uuid;
insert into public.tuktuk_company_memberships(company_id,project_id,user_id) values('00000000-0000-0000-0000-000000000300',current_setting('fixture.p')::uuid,'00000000-0000-0000-0000-000000000202');
insert into app_private.tuktuk_company_access_pilots(company_id,project_id,manager_user_id,enabled) values('00000000-0000-0000-0000-000000000300',current_setting('fixture.p')::uuid,'00000000-0000-0000-0000-000000000202',true);
\ir ../../docs/security/tuktuk-company-own-fleet-tracking-v2-candidate.sql
-- Confirm real own chain candidate had no grants, then explicit fixture-only role grants.
do $$begin if has_function_privilege('authenticated','public.tuktuk_fleet_tracking_share_v2(uuid,boolean)','execute') or has_table_privilege('authenticated','app_private.tuktuk_own_fleet_tracking_latest_v2','SELECT') then raise exception 'unexpected tracking grants'; end if; end $$;
grant execute on function public.tuktuk_fleet_tracking_share_v2(uuid,boolean),app_private.tuktuk_own_fleet_tracking_share_v2(uuid,boolean),public.tuktuk_fleet_tracking_publish_v2(uuid,numeric,numeric,numeric,timestamptz),app_private.tuktuk_own_fleet_tracking_publish_v2(uuid,numeric,numeric,numeric,timestamptz),app_private.admin_tuktuk_company_tracking_v1(uuid,uuid,date),app_private.tuktuk_own_fleet_tracking_projection_v2(uuid,uuid,date,boolean),app_private.tuktuk_own_fleet_tracking_position_v2(uuid,uuid,uuid,date,boolean) to authenticated;
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000206',false);
select public.tuktuk_fleet_tracking_share_v2(current_setting('fixture.exec_day')::uuid,true);
select public.tuktuk_fleet_tracking_publish_v2(current_setting('fixture.exec_day')::uuid,23.1,-82.4,22,clock_timestamp());
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
do $$declare x jsonb; r jsonb; d date:=(now() at time zone 'America/Havana')::date;begin
 x:=app_private.admin_tuktuk_company_tracking_v1(current_setting('fixture.p')::uuid,'00000000-0000-0000-0000-000000000300',d);
 select j into r from jsonb_array_elements(x->'routes') j where j->>'mode'='own';
 if jsonb_array_length(x->'routes')<>2 or r is null or r->>'state'<>'in_service' or r->'gps'->>'lat'<>'23.1' or jsonb_array_length(r->'stops')<>15 or r->'stops'->11->>'status'<>'not_performed' or r->'stops'->12->>'status'<>'pending' or r->'geometry'<>'[]'::jsonb then raise exception 'real chain admin mixed projection: %',r;end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000202',false);
do $$declare x jsonb;begin x:=app_private.tuktuk_own_fleet_tracking_projection_v2(current_setting('fixture.p')::uuid,'00000000-0000-0000-0000-000000000300',(now() at time zone 'America/Havana')::date,true);if jsonb_array_length(x)<>1 or x->0->'gps' is null or x::text like '%50000000%' then raise exception 'tenant real chain';end if;end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000205',false);
do $$begin if app_private.tuktuk_own_fleet_tracking_projection_v2(current_setting('fixture.p')::uuid,'00000000-0000-0000-0000-000000000300',(now() at time zone 'America/Havana')::date,true)<>'[]'::jsonb then raise exception 'foreign tenant real chain';end if;end $$;
\if :{?own_config_active_guard}
reset role;
create table auth.identities(user_id uuid references auth.users(id),provider text);
\ir ../../docs/security/tuktuk-company-own-fleet-configuration-v1-candidate.sql
grant execute on function public.tuktuk_fleet_config_change_v1(uuid,uuid,uuid,text,uuid,integer,text,text,text,uuid,boolean),app_private.tuktuk_own_fleet_config_change_v1(uuid,uuid,uuid,text,uuid,integer,text,text,text,uuid,boolean) to authenticated;
select set_config('fixture.config_active_vehicle',(select vehicle_id::text from app_private.tuktuk_own_fleet_execution_days_v1 where id=current_setting('fixture.exec_day')::uuid),false);
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
do $$declare p uuid:=current_setting('fixture.p')::uuid;o uuid:=current_setting('fixture.a')::uuid;c uuid:='00000000-0000-0000-0000-000000000300';begin
 begin perform public.tuktuk_fleet_config_change_v1(p,c,o,'staff','00000000-0000-0000-0000-000000000206',0,'active','revoked','fixture custody',gen_random_uuid(),true);raise exception 'driver revoked during custody';exception when insufficient_privilege then if sqlerrm<>'OWN_FLEET_CONFIG_CLOSE_ACTIVE_DAY' then raise;end if;end;
 begin perform public.tuktuk_fleet_config_change_v1(p,c,o,'vehicle',current_setting('fixture.config_active_vehicle')::uuid,0,'active','retired','fixture custody',gen_random_uuid(),true);raise exception 'vehicle retired during custody';exception when insufficient_privilege then if sqlerrm<>'OWN_FLEET_CONFIG_CLOSE_ACTIVE_DAY' then raise;end if;end;
 begin perform public.tuktuk_fleet_config_change_v1(p,c,o,'entitlement',o,0,'enabled','disabled','fixture custody',gen_random_uuid(),true);raise exception 'entitlement disabled during custody';exception when insufficient_privilege then if sqlerrm<>'OWN_FLEET_CONFIG_CLOSE_ACTIVE_DAY' then raise;end if;end;
end $$;
reset role;
do $$begin if exists(select 1 from app_private.tuktuk_own_fleet_configuration_events_v1) then raise exception 'blocked transition wrote audit';end if;end $$;
set role authenticated;
\endif
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000206',false);
select public.tuktuk_fleet_close_day_v1(current_setting('fixture.exec_day')::uuid,gen_random_uuid(),'Fin de jornada ficticia',true);
reset role;
do $$begin if exists(select 1 from app_private.tuktuk_own_fleet_tracking_latest_v2 where execution_id=current_setting('fixture.exec_day')::uuid and (revoked_at is null or latitude is not null)) then raise exception 'close retained GPS';end if;end $$;
\echo PASS exact own fleet lifecycle, actual company context, tracking and close revocation.
