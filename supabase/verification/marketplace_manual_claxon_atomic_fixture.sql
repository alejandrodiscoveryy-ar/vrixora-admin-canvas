\set ON_ERROR_STOP on
-- Disposable PostgreSQL only. Existing financial fixture plus exact live
-- legacy transition and pickup/GPS migration; stub the network kick only.
\ir marketplace_settlement_fixture.sql
\ir ../migrations/20261008220000_marketplace_unified_finish.sql
-- Earlier atomic acceptance established this exact installed ACL; preserve it.
revoke all on function public.advance_my_marketplace_job(uuid,text,uuid) from public,anon,service_role;
grant execute on function public.advance_my_marketplace_job(uuid,text,uuid) to authenticated;
alter table public.projects add column owner_id uuid;
update public.projects set slug='other-project' where slug='tuktuk-control';
insert into public.projects(id,slug,owner_id) values
 ('dfb41cea-a812-46f2-b511-7a60bd3d78af','tuktuk-control','00000000-0000-4000-8000-000000000004');
alter table public.jobs add unique(project_id,id);
alter table public.job_assignments add unique(project_id,job_id);
alter table public.service_requests add column scheduled_for timestamptz,add column details jsonb not null default '{}';
create table public.project_members(project_id uuid,user_id uuid,role text);
create table public.project_role_permissions(role_code text,permission_code text);
create table public.push_device_tokens(project_id uuid,user_id uuid,app_scope text,platform text,enabled boolean);
insert into public.push_device_tokens values('dfb41cea-a812-46f2-b511-7a60bd3d78af','00000000-0000-4000-8000-000000000004','admin','web',true);
create table public.notification_outbox(project_id uuid,user_id uuid,kind text,notification_date date,dedupe_key text,title text,body text,data jsonb,unique(project_id,user_id,kind,dedupe_key));
create table public.marketplace_driver_locations(project_id uuid,driver_user_id uuid,vehicle_id text,captured_at timestamptz,latitude numeric,longitude numeric,accuracy_m numeric);
create table app_private.fixture_push_kicks(id bigint generated always as identity);
create function app_private.kick_admin_operational_push() returns void language plpgsql as $$begin insert into app_private.fixture_push_kicks default values;end$$;
\ir ../migrations/20261104224000_tuktuk_gps_pickup_admin_notice.sql
-- Apply the exact GPS alias-only repair from the already applied
-- 20261105123029; the separate pending-alert/clock-skew RPCs are outside scope.
do $$declare f text; old_anchor text:=$old$    select j.id, r.details
    from public.jobs j
    join public.service_requests r
      on r.project_id=j.project_id and r.id=j.service_request_id
    where j.project_id=new.project_id
      and j.assigned_driver_user_id=new.driver_user_id
      and j.assigned_vehicle_id=new.vehicle_id
      and j.status='en_route'
      and j.test_deleted_at is null
    order by j.created_at desc
    limit 2$old$; new_anchor text:=$new$    select source_job.id, r.details
    from public.jobs source_job
    join public.service_requests r
      on r.project_id=source_job.project_id and r.id=source_job.service_request_id
    where source_job.project_id=new.project_id
      and source_job.assigned_driver_user_id=new.driver_user_id
      and source_job.assigned_vehicle_id=new.vehicle_id
      and source_job.status='en_route'
      and source_job.test_deleted_at is null
    order by source_job.created_at desc
    limit 2$new$;begin
 f:=pg_get_functiondef('app_private.marketplace_autopickup_from_driver_location()'::regprocedure);
 if length(f)-length(replace(f,old_anchor,''))<>length(old_anchor) then raise exception 'GPS fixture baseline mismatch';end if;
 execute replace(f,old_anchor,new_anchor);
end $$;
-- Capture ACL and exact functions that must not change.
create temporary table claxon_before(name text,digest text);
insert into claxon_before select 'gps',md5(pg_get_functiondef('app_private.marketplace_autopickup_from_driver_location()'::regprocedure));
insert into claxon_before select 'notice',md5(pg_get_functiondef('app_private.admin_marketplace_pickup_event()'::regprocedure));
insert into claxon_before select 'finish',md5(pg_get_functiondef('app_private.finish_marketplace_job_core(uuid,text,uuid,uuid,text,uuid)'::regprocedure));
insert into claxon_before select 'acl',coalesce(proacl::text,'') from pg_proc where oid='public.advance_my_marketplace_job(uuid,text,uuid)'::regprocedure;
\ir ../../docs/security/tuktuk-marketplace-manual-claxon-atomic-candidate.sql
do $$begin
 if (select digest from claxon_before where name='gps')<>md5(pg_get_functiondef('app_private.marketplace_autopickup_from_driver_location()'::regprocedure))
 or (select digest from claxon_before where name='notice')<>md5(pg_get_functiondef('app_private.admin_marketplace_pickup_event()'::regprocedure))
 or (select digest from claxon_before where name='finish')<>md5(pg_get_functiondef('app_private.finish_marketplace_job_core(uuid,text,uuid,uuid,text,uuid)'::regprocedure))
 or (select digest from claxon_before where name='acl')<>(select coalesce(proacl::text,'') from pg_proc where oid='public.advance_my_marketplace_job(uuid,text,uuid)'::regprocedure)
 or not has_function_privilege('authenticated','public.advance_my_marketplace_job(uuid,text,uuid)','execute')
 or has_function_privilege('anon','public.advance_my_marketplace_job(uuid,text,uuid)','execute') then raise exception 'Existing ACL/function changed';end if;
end $$;
create function public.claxon_fixture_job(n integer,st text,assigned uuid default '00000000-0000-4000-8000-000000000002',future boolean default false,deleted boolean default false)
returns uuid language plpgsql as $$declare j uuid:=md5('claxon-fixture-job:'||n)::uuid;r uuid:=md5('claxon-fixture-request:'||n)::uuid;p uuid:='dfb41cea-a812-46f2-b511-7a60bd3d78af';begin
 insert into public.service_requests(project_id,id,customer_id,scheduled_for,details) values(p,r,'00000000-0000-4000-8000-000000000003',case when future then now()+interval '1 hour' end,'{"route_origin":{"lat":23.1,"lon":-82.4}}');
 insert into public.jobs(project_id,id,service_request_id,status,assigned_driver_user_id,assigned_vehicle_id,final_price,commission_rate_snapshot,test_deleted_at) values(p,j,r,st,assigned,'veh-1',100,0.15,case when deleted then now() end);
 insert into public.job_assignments(project_id,job_id,driver_user_id,vehicle_id,billing_mode,commission_amount_snapshot) values(p,j,assigned,'veh-1','trial_free',0);
 return j;
end $$;
create function public.claxon_fixture_assert(j uuid,wanted_status text,arrivals integer,starts integer,notices integer)
returns void language plpgsql as $$begin
 if (select status from public.jobs where id=j)<>wanted_status
 or (select count(*) from public.job_events where job_id=j and action='mark_pickup')<>arrivals
 or (select count(*) from public.job_events where job_id=j and action='start_service')<>starts
 or (select count(*) from public.notification_outbox where dedupe_key='admin-op:pickup:'||j::text)<>notices
 then raise exception 'claxon readback failed for %',j;end if;
end $$;
select set_config('app.test_actor','00000000-0000-4000-8000-000000000002',false);
-- En route, supplied key remains the old arrival event; atomic start uses a
-- deterministic distinct key. Force a separate request-level retry and a fresh stale click.
select set_config('claxon.manual',public.claxon_fixture_job(1,'en_route')::text,false);
set role authenticated;
do $$begin
 if (public.advance_my_marketplace_job(current_setting('claxon.manual')::uuid,'mark_pickup','00000000-0000-0000-0000-000000000501')).status<>'in_progress' then raise exception 'Manual claxon did not start';end if;
end $$;
reset role;
select public.claxon_fixture_assert(current_setting('claxon.manual')::uuid,'in_progress',1,1,1);
set role authenticated;
do $$begin
 if (public.advance_my_marketplace_job(current_setting('claxon.manual')::uuid,'mark_pickup','00000000-0000-0000-0000-000000000501')).status<>'in_progress' or
    (public.advance_my_marketplace_job(current_setting('claxon.manual')::uuid,'mark_pickup','00000000-0000-0000-0000-000000000502')).status<>'in_progress' then raise exception 'Retry or stale readback';end if;
end $$;
reset role;
select public.claxon_fixture_assert(current_setting('claxon.manual')::uuid,'in_progress',1,1,1);
do $$declare j uuid:=current_setting('claxon.manual')::uuid;begin
 if not exists(select 1 from public.job_events where job_id=j and action='mark_pickup' and operation_idempotency_key='00000000-0000-0000-0000-000000000501')
 or not exists(select 1 from public.job_events where job_id=j and action='start_service' and operation_idempotency_key=md5('marketplace:manual-claxon:v1:00000000-0000-0000-0000-000000000501:start_service')::uuid and metadata->>'manual_claxon_confirmation'='true')
 then raise exception 'Event/key incompatibility';end if;
end $$;
-- Wrong actor and wrong job/reused key denied even during in-progress readback.
do $$declare j uuid:=public.claxon_fixture_job(2,'en_route');begin
 begin perform public.advance_my_marketplace_job(j,'mark_pickup','00000000-0000-0000-0000-000000000501');raise exception 'Wrong job key accepted';exception when invalid_parameter_value then null;end;
 perform public.claxon_fixture_assert(j,'en_route',0,0,0);
 perform set_config('app.test_actor','00000000-0000-4000-8000-000000000004',true);
 begin perform public.advance_my_marketplace_job(current_setting('claxon.manual')::uuid,'mark_pickup',gen_random_uuid());raise exception 'Foreign job read';exception when insufficient_privilege then null;end;
 perform set_config('app.test_actor','00000000-0000-4000-8000-000000000002',true);
end $$;
-- Atomic rollback if final derived key collides, including pickup alert and status rollback.
do $$declare j uuid:=md5('claxon-fixture-job:2')::uuid;k uuid:='00000000-0000-0000-0000-000000000503';begin
 insert into public.job_events(project_id,job_id,from_status,to_status,action,actor_kind,actor_user_id,operation_idempotency_key) values('dfb41cea-a812-46f2-b511-7a60bd3d78af',current_setting('claxon.manual')::uuid,'accepted','en_route','start_en_route','driver','00000000-0000-4000-8000-000000000002',md5('marketplace:manual-claxon:v1:'||k::text||':start_service')::uuid);
 begin perform public.advance_my_marketplace_job(j,'mark_pickup',k);raise exception 'Derived collision accepted';exception when invalid_parameter_value then null;end;
 perform public.claxon_fixture_assert(j,'en_route',0,0,0);
 -- Keep this job out of the GPS fixture's same-driver lookup.
 update public.jobs set status='incident' where id=j;
end $$;
-- Explicit accepted path retains ordinary start_en_route event and scheduled guard.
do $$declare j uuid:=public.claxon_fixture_job(3,'accepted');future uuid:=public.claxon_fixture_job(4,'accepted','00000000-0000-4000-8000-000000000002',true);begin
 if (public.advance_my_marketplace_job(j,'mark_pickup','00000000-0000-0000-0000-000000000504')).status<>'in_progress' then raise exception 'Accepted claxon';end if;
 perform public.claxon_fixture_assert(j,'in_progress',1,1,1);
 if (select count(*) from public.job_events where job_id=j and action='start_en_route')<>1 then raise exception 'Departure event missing';end if;
 begin perform public.advance_my_marketplace_job(future,'mark_pickup',gen_random_uuid());raise exception 'Future reservation started';exception when invalid_parameter_value then null;end;
 perform public.claxon_fixture_assert(future,'accepted',0,0,0);
end $$;
-- Deleted/non-assigned/terminal unavailable jobs denied without mutation.
do $$declare deleted uuid:=public.claxon_fixture_job(5,'en_route','00000000-0000-4000-8000-000000000002',false,true);absent uuid:=public.claxon_fixture_job(6,'en_route');terminal uuid:=public.claxon_fixture_job(7,'settled');begin
 begin perform public.advance_my_marketplace_job(deleted,'mark_pickup',gen_random_uuid());raise exception 'Deleted job changed';exception when invalid_parameter_value then null;end;
 update public.job_assignments set cancelled_at=now() where job_id=absent;
 begin perform public.advance_my_marketplace_job(absent,'mark_pickup',gen_random_uuid());raise exception 'Cancelled assignment changed';exception when insufficient_privilege then null;end;
 begin perform public.advance_my_marketplace_job(gen_random_uuid(),'mark_pickup',gen_random_uuid());raise exception 'Missing job accepted';exception when no_data_found then null;end;
 begin perform public.advance_my_marketplace_job(terminal,'mark_pickup',gen_random_uuid());raise exception 'Terminal job accepted';exception when insufficient_privilege or invalid_parameter_value then null;end;
 begin perform public.advance_my_marketplace_job(current_setting('claxon.manual')::uuid,'mark_pickup',null);raise exception 'Null key accepted';exception when invalid_parameter_value then null;end;
 update public.jobs set status='incident' where id in(deleted,absent);
end $$;
-- Real exact GPS trigger: two readings announce arrival only, no start.
select set_config('claxon.gps',public.claxon_fixture_job(8,'en_route')::text,false);
insert into public.marketplace_driver_locations values('dfb41cea-a812-46f2-b511-7a60bd3d78af','00000000-0000-4000-8000-000000000002','veh-1',now()-interval '30 seconds',23.1,-82.4,10);
update public.marketplace_driver_locations set captured_at=now()-interval '14 seconds';
select public.claxon_fixture_assert(current_setting('claxon.gps')::uuid,'en_route',0,0,0);
update public.marketplace_driver_locations set captured_at=now()-interval '1 second';
select public.claxon_fixture_assert(current_setting('claxon.gps')::uuid,'pickup',1,0,1);
do $$declare j uuid:=current_setting('claxon.gps')::uuid;k uuid:='00000000-0000-0000-0000-000000000505';begin
 if not exists(select 1 from public.job_events where job_id=j and actor_kind='system' and metadata->>'arrival_source'='gps') then raise exception 'GPS source lost';end if;
 if (public.advance_my_marketplace_job(j,'mark_pickup',k)).status<>'in_progress' then raise exception 'Manual after GPS did not start';end if;
 if (public.advance_my_marketplace_job(j,'mark_pickup',k)).status<>'in_progress' then raise exception 'Manual after GPS replay';end if;
 perform public.claxon_fixture_assert(j,'in_progress',1,1,1);
 if not exists(select 1 from public.job_events where job_id=j and action='start_service' and operation_idempotency_key=k and metadata->>'manual_claxon_confirmation'='true') then raise exception 'Manual after GPS idempotency marker';end if;
end $$;
-- Replay of a pre-migration manual mark_pickup key while still pickup promotes
-- only when the new explicit request is received, never as a migration seed.
do $$declare j uuid:=public.claxon_fixture_job(9,'en_route');k uuid:='00000000-0000-0000-0000-000000000506';begin
 update public.jobs set status='pickup',state_version=state_version+1 where id=j;
 insert into public.job_events(project_id,job_id,from_status,to_status,action,actor_kind,actor_user_id,operation_idempotency_key) values('dfb41cea-a812-46f2-b511-7a60bd3d78af',j,'en_route','pickup','mark_pickup','driver','00000000-0000-4000-8000-000000000002',k);
 perform public.claxon_fixture_assert(j,'pickup',1,0,1);
 if (public.advance_my_marketplace_job(j,'mark_pickup',k)).status<>'in_progress' then raise exception 'Legacy manual retry';end if;
 perform public.claxon_fixture_assert(j,'in_progress',1,1,1);
end $$;
-- Old APK direct start_service and complete_service remain exactly as before.
do $$declare j uuid:=public.claxon_fixture_job(10,'pickup');k uuid:='00000000-0000-0000-0000-000000000507';begin
 if (public.advance_my_marketplace_job(j,'start_service',k)).status<>'in_progress' then raise exception 'Legacy start';end if;
 begin perform public.advance_my_marketplace_job(j,'mark_pickup',k);raise exception 'Legacy service key incorrectly accepted as claxon';exception when invalid_parameter_value then null;end;
 if (public.advance_my_marketplace_job(j,'complete_service',gen_random_uuid())).status<>'in_progress' then raise exception 'Legacy finish not preflight';end if;
 perform public.claxon_fixture_assert(j,'in_progress',0,1,0);
 if exists(select 1 from public.wallet_transactions) or exists(select 1 from public.marketplace_driver_customer_ratings) or exists(select 1 from public.marketplace_customer_ratings) then raise exception 'Wallet/rating mutation';end if;
 if (select balance from public.wallets limit 1)<>1000 then raise exception 'Wallet balance changed';end if;
end $$;
-- Provide a fresh job for cross-session parallel retry.
select set_config('claxon.concurrent',public.claxon_fixture_job(11,'en_route')::text,false);
\echo PASS manual claxon atomic, exactly one pickup/alert, true GPS remains arrival-only, retries/collisions scope, legacy preflight and wallet/rating unchanged.
