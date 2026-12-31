\set ON_ERROR_STOP on
-- Isolated synthetic fixture: exact adapter dependency names/shapes. Existing own-fleet
-- lifecycle/proof/occupancy fixtures separately verify creation; this tests privacy and projection.
create role anon nologin;
create role authenticated nologin;
create role service_role nologin;
create schema app_private;
create function public.fixture_id(n integer) returns uuid language sql immutable as $$select ('00000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid$$;
create function app_private.tuktuk_company_actor() returns uuid language sql stable as $$select nullif(current_setting('fixture.actor',true),'')::uuid$$;
create table public.tuktuk_company_accounts(id uuid primary key,project_id uuid,name text,active boolean);
create table public.profiles(id uuid primary key,display_name text);
create table public.jobs(id uuid,project_id uuid,status text);
create table public.driver_profiles(project_id uuid,user_id uuid,status text,activated_at timestamptz,suspended_at timestamptz);
create table public.driver_vehicle_assignments(project_id uuid,driver_user_id uuid,vehicle_id text,is_active boolean,accepting_jobs boolean);
create table public.vehicles(id text,project_id uuid,owner_user_id uuid,marketplace_status text,deleted_at timestamptz);
create table public.job_assignments(job_id uuid,project_id uuid,driver_user_id uuid,completed_at timestamptz);
create table app_private.tuktuk_logistics_orgs_v1(id uuid primary key,project_id uuid,transport_company_id uuid,active boolean);
create table app_private.tuktuk_own_fleet_entitlements_v1(org_id uuid,project_id uuid,enabled boolean);
create table app_private.tuktuk_own_fleet_execution_policy_v1(project_id uuid,enabled boolean);
create table app_private.tuktuk_company_intake_policy_v3(company_id uuid,enabled boolean);
create table app_private.tuktuk_own_fleet_staff_v1(org_id uuid,project_id uuid,user_id uuid,role text,status text);
create table app_private.tuktuk_own_fleet_vehicles_v1(id uuid primary key,org_id uuid,project_id uuid,vehicle_code text,status text);
create table app_private.tuktuk_own_fleet_draft_revisions_v1(id uuid primary key,batch_id uuid,org_id uuid,project_id uuid,depart_local timestamp);
create table app_private.tuktuk_own_fleet_draft_stops_v1(revision_id uuid,org_id uuid,project_id uuid,route_ordinal int,stop_ordinal int,parcel_key text);
create table app_private.tuktuk_own_fleet_location_reviews_v1(id uuid primary key,draft_id uuid,batch_id uuid,org_id uuid,project_id uuid,points jsonb);
create table app_private.tuktuk_own_fleet_network_proofs_v1(id uuid primary key,review_id uuid,draft_id uuid,batch_id uuid,org_id uuid,project_id uuid,routes jsonb);
create table app_private.tuktuk_own_fleet_active_occupancies_v1(id uuid primary key,project_id uuid,org_id uuid,draft_id uuid,preselection_id uuid,route_ordinal int,vehicle_id uuid,driver_id uuid,released_at timestamptz);
create table app_private.tuktuk_own_fleet_execution_days_v1(id uuid primary key,occupancy_id uuid,preselection_id uuid,project_id uuid,org_id uuid,batch_id uuid,draft_id uuid,proof_id uuid,route_ordinal int,driver_id uuid,vehicle_id uuid,started_at timestamptz,stop_count int,planned_distance_m int,planned_duration_s int);
create table app_private.tuktuk_own_fleet_day_closures_v1(execution_id uuid primary key,not_performed int,incidents int,closed_at timestamptz);
create table app_private.tuktuk_own_fleet_stop_outcomes_v1(id uuid primary key,execution_id uuid,stop_ordinal int,disposition text,reason text,note text,previous_event_id uuid,recorded_at timestamptz);
create table app_private.tuktuk_company_route_occupancies_v3(project_id uuid,driver_id uuid,released_at timestamptz);
create table app_private.tuktuk_company_manual_journals_v1(id uuid primary key,project_id uuid,company_id uuid,driver_user_id uuid,service_date date);
create table app_private.tuktuk_company_manual_journal_revisions_v1(journal_id uuid,version integer,closed boolean);
create table app_private.tuktuk_company_manual_tracking_v1(journal_id uuid primary key,driver_id uuid,vehicle_id text,shared_at timestamptz,revoked_at timestamptz,latitude numeric,longitude numeric,accuracy_m numeric,captured_at timestamptz,received_at timestamptz);
create function app_private.marketplace_driver_identity_verified_v1(p uuid,d uuid) returns boolean language sql stable as $$select p=public.fixture_id(100) and d=public.fixture_id(301)$$;
create function app_private.tuktuk_company_manual_tracking_scope_v1(p_journal uuid,p_driver uuid,p_vehicle text) returns boolean language sql stable as $$select false$$;
create function app_private.tuktuk_company_access_pilot_context(c uuid) returns jsonb language sql stable as $$select jsonb_build_object('project_id',public.fixture_id(100)) where c=public.fixture_id(200) and app_private.tuktuk_company_actor()=public.fixture_id(998)$$;
-- Exact existing wrapper dependencies, stub only the already tested direct/manual projections.
create function app_private.tuktuk_company_manager(p uuid) returns boolean language sql stable as $$select p=public.fixture_id(100) and app_private.tuktuk_company_actor()=public.fixture_id(999)$$;
create function app_private.tuktuk_company_tracking_merge_manual_v1(p uuid,c uuid,d date) returns jsonb language sql stable as $$select '{"routes":[{"id":"contracted fixture"}],"truncated":false}'::jsonb$$;
create function app_private.tuktuk_company_manual_tracking_projection_v1(p uuid,c uuid,d date) returns jsonb language sql stable as $$select '[]'::jsonb$$;
create function app_private.tuktuk_company_tracking_position_core_v1(p uuid,c uuid,e uuid,d date) returns jsonb language sql stable as $$select null::jsonb$$;
create function app_private.tuktuk_company_manual_tracking_position_v1(p uuid,c uuid,e uuid,d date) returns jsonb language sql stable as $$select null::jsonb$$;
create function app_private.tuktuk_own_fleet_admin_v1(p uuid) returns boolean language sql stable as $$select p=public.fixture_id(100) and app_private.tuktuk_company_actor()=public.fixture_id(999)$$;
create function app_private.tuktuk_own_fleet_planner_v1(p uuid,o uuid) returns boolean language sql stable as $$select exists(select 1 from app_private.tuktuk_own_fleet_staff_v1 where project_id=p and org_id=o and user_id=app_private.tuktuk_company_actor() and role in('manager','dispatcher') and status='active')$$;
create function app_private.tuktuk_own_fleet_active_driver_v1(p uuid,o uuid,d uuid) returns boolean language sql stable as $$select exists(select 1 from app_private.tuktuk_own_fleet_staff_v1 where project_id=p and org_id=o and user_id=d and role='driver' and status='active')$$;
create function app_private.tuktuk_own_fleet_driver_day_allowed_v1(p uuid,o uuid,d uuid) returns boolean language sql stable as $$select d=app_private.tuktuk_company_actor() and app_private.tuktuk_own_fleet_active_driver_v1(p,o,d) and exists(select 1 from app_private.tuktuk_own_fleet_entitlements_v1 where project_id=p and org_id=o and enabled)$$;
create function app_private.tuktuk_own_fleet_point_ok_v1(p jsonb) returns boolean language sql immutable as $$select coalesce(jsonb_typeof(p)='object' and jsonb_typeof(p->'lat')='number' and jsonb_typeof(p->'lon')='number' and (p->>'lat')::numeric between 22.87 and 23.23 and (p->>'lon')::numeric between -82.60 and -82.10 and p->>'source' in ('mapped_address','mapped_block','operator_point'),false)$$;
create function app_private.tuktuk_own_fleet_day_outcomes_core_v1(p_execution uuid) returns table(stop_ordinal int,parcel_key text,disposition text,reason text,note text,event_id uuid,recorded_at timestamptz) language sql stable as $$
 select st.stop_ordinal,st.parcel_key,coalesce(o.disposition,'pending'),o.reason,o.note,o.id,o.recorded_at
 from app_private.tuktuk_own_fleet_execution_days_v1 d join app_private.tuktuk_own_fleet_draft_stops_v1 st on st.revision_id=d.draft_id and st.route_ordinal=d.route_ordinal and st.org_id=d.org_id and st.project_id=d.project_id
 left join app_private.tuktuk_own_fleet_stop_outcomes_v1 o on o.execution_id=d.id and o.stop_ordinal=st.stop_ordinal and not exists(select 1 from app_private.tuktuk_own_fleet_stop_outcomes_v1 child where child.previous_event_id=o.id)
 where d.id=p_execution order by st.stop_ordinal
$$;
\ir ../../docs/security/tuktuk-company-own-fleet-tracking-v2-candidate.sql

do $$declare p uuid:=public.fixture_id(100);today date:=(now() at time zone 'America/Havana')::date; c uuid;o uuid;d uuid;t integer;i integer;
begin
 insert into public.tuktuk_company_accounts values(public.fixture_id(200),p,'Fixture A',true),(public.fixture_id(201),p,'Fixture B',true);
 for i in 1..3 loop
  t:=i*1000;c:=public.fixture_id(case when i=2 then 201 else 200 end);o:=public.fixture_id(case when i=2 then 401 else 400 end);d:=public.fixture_id(300+i);
  if i<3 then insert into app_private.tuktuk_logistics_orgs_v1 values(o,p,c,true);insert into app_private.tuktuk_own_fleet_entitlements_v1 values(o,p,true);end if;
  insert into public.profiles values(d,'Conductor propio fixture '||i);
  insert into app_private.tuktuk_own_fleet_staff_v1 values(o,p,d,'driver','active');
  insert into app_private.tuktuk_own_fleet_vehicles_v1 values(public.fixture_id(t+2),o,p,'Vehículo fixture '||i,'active');
  insert into app_private.tuktuk_own_fleet_draft_revisions_v1 values(public.fixture_id(t+3),public.fixture_id(t+4),o,p,case when i=3 then today-1 else today end);
  insert into app_private.tuktuk_own_fleet_draft_stops_v1 values(public.fixture_id(t+3),o,p,1,1,'P1'),(public.fixture_id(t+3),o,p,1,2,'P2');
  insert into app_private.tuktuk_own_fleet_location_reviews_v1 values(public.fixture_id(t+5),public.fixture_id(t+3),public.fixture_id(t+4),o,p,'{"pickup":{"lat":23.10,"lon":-82.4,"source":"operator_point"},"parcels":{"P1":{"lat":23.11,"lon":-82.39,"source":"mapped_address"},"P2":{"lat":23.12,"lon":-82.38,"source":"mapped_block"}}}');
  insert into app_private.tuktuk_own_fleet_network_proofs_v1 values(public.fixture_id(t+6),public.fixture_id(t+5),public.fixture_id(t+3),public.fixture_id(t+4),o,p,'[]');
  insert into app_private.tuktuk_own_fleet_active_occupancies_v1 values(public.fixture_id(t+7),p,o,public.fixture_id(t+3),public.fixture_id(t+8),1,public.fixture_id(t+2),d,null);
  insert into app_private.tuktuk_own_fleet_execution_days_v1 values(public.fixture_id(t+1),public.fixture_id(t+7),public.fixture_id(t+8),p,o,public.fixture_id(t+4),public.fixture_id(t+3),public.fixture_id(t+6),1,d,public.fixture_id(t+2),case when i=3 then now()-interval '1 day' else now()-interval '20 minutes' end,2,1300,300);
  insert into app_private.tuktuk_own_fleet_stop_outcomes_v1 values(public.fixture_id(t+9),public.fixture_id(t+1),1,'delivered',null,'PRIVATE_NOTE',null,now()-interval '10 minutes');
 end loop;
 insert into app_private.tuktuk_own_fleet_staff_v1 values(public.fixture_id(400),p,public.fixture_id(998),'manager','active');
end $$;
do $$declare p uuid:=public.fixture_id(100);day date:=(now() at time zone 'America/Havana')::date;x jsonb;own uuid:=public.fixture_id(1001);c uuid:=public.fixture_id(200);
begin
 if has_table_privilege('authenticated','app_private.tuktuk_own_fleet_tracking_latest_v2','SELECT') or has_function_privilege('authenticated','public.tuktuk_fleet_tracking_share_v2(uuid,boolean)','execute') or has_function_privilege('authenticated','app_private.tuktuk_own_fleet_tracking_projection_v2(uuid,uuid,date,boolean)','execute') then raise exception 'premature grant';end if;
 perform set_config('fixture.actor',public.fixture_id(998)::text,false);
 x:=app_private.tuktuk_company_portal_tracking_v1(c,day)->'routes';
 if jsonb_array_length(x)<>1 or x->0->>'id'<>own::text or x->0->'geometry'<>'[]'::jsonb or x->0->'gps'<>'null'::jsonb or x->0->'stops'->0->>'status'<>'delivered' or x::text like '%PRIVATE_NOTE%' then raise exception 'bad own projection %',x;end if;
 if app_private.tuktuk_own_fleet_tracking_projection_v2(p,public.fixture_id(201),day,true)<>'[]'::jsonb or app_private.tuktuk_own_fleet_tracking_projection_v2(p,null,day,true)<>'[]'::jsonb then raise exception 'tenant leak';end if;
 if app_private.tuktuk_own_fleet_tracking_projection_v2(p,null,day,false)<>'[]'::jsonb then raise exception 'admin leak';end if;
 perform set_config('fixture.actor',public.fixture_id(301)::text,false);
 insert into public.driver_profiles values(p,public.fixture_id(301),'active',now()-interval '1 day',null);
 insert into public.driver_vehicle_assignments values(p,public.fixture_id(301),'native fixture',true,false);
 insert into public.vehicles values('native fixture',p,public.fixture_id(301),'active',null);
 insert into app_private.tuktuk_company_manual_journals_v1 values(public.fixture_id(8001),p,c,public.fixture_id(301),day);
 begin perform app_private.driver_tuktuk_company_manual_tracking_share_v1(public.fixture_id(8001),'native fixture',true);raise exception 'manual after own occupancy accepted';exception when insufficient_privilege then null;end;
 begin perform app_private.tuktuk_own_fleet_tracking_publish_v2(own,23.1,-82.4,10,now());raise exception 'unconsented publish';exception when insufficient_privilege then null;end;
 begin perform app_private.tuktuk_own_fleet_tracking_share_v2(public.fixture_id(2001),true);raise exception 'wrong driver';exception when insufficient_privilege then null;end;
 if not app_private.tuktuk_own_fleet_tracking_share_v2(own,true) then raise exception 'share refused';end if;
 update app_private.tuktuk_own_fleet_tracking_latest_v2 set shared_at=now()-interval '1 minute' where execution_id=own;
 if not app_private.tuktuk_own_fleet_tracking_publish_v2(own,23.1,-82.4,10,now()-interval '5 seconds') then raise exception 'publish refused';end if;
 update app_private.tuktuk_own_fleet_tracking_latest_v2 set received_at=now() where execution_id=own;
 perform set_config('fixture.actor',public.fixture_id(999)::text,false);
 x:=app_private.admin_tuktuk_company_tracking_v1(p,null,day);
 if jsonb_array_length(x->'routes')<>3 or x->>'own_fleet_enabled'<>'true' or not exists(select 1 from jsonb_array_elements(x->'routes') r where r->>'id'=own::text and r->'gps'<>'null'::jsonb) then raise exception 'mixed view failed %',x;end if;
 if app_private.tuktuk_own_fleet_tracking_position_v2(p,public.fixture_id(201),own,day,false) is not null then raise exception 'position tenant mismatch';end if;
 perform set_config('fixture.actor',public.fixture_id(998)::text,false);
 if app_private.tuktuk_company_portal_tracking_position_v1(c,own,day) is null then raise exception 'own planner missing position';end if;
 update app_private.tuktuk_own_fleet_staff_v1 set status='revoked' where user_id=public.fixture_id(998);
 if app_private.tuktuk_company_portal_tracking_position_v1(c,own,day) is not null then raise exception 'revoked planner leak';end if;
 perform set_config('fixture.actor',public.fixture_id(999)::text,false);
 update app_private.tuktuk_own_fleet_active_occupancies_v1 set released_at=now() where id=public.fixture_id(1007);
 if app_private.tuktuk_own_fleet_tracking_position_v2(p,c,own,day,false) is not null or exists(select 1 from app_private.tuktuk_own_fleet_tracking_latest_v2 where execution_id=own and latitude is not null) then raise exception 'release leak';end if;
 perform set_config('fixture.actor',public.fixture_id(301)::text,false);
 if not app_private.driver_tuktuk_company_manual_tracking_share_v1(public.fixture_id(8001),'native fixture',true) then raise exception 'manual after own release refused';end if;
 begin insert into app_private.tuktuk_own_fleet_active_occupancies_v1 values(public.fixture_id(8100),p,public.fixture_id(400),public.fixture_id(8101),public.fixture_id(8102),1,public.fixture_id(1002),public.fixture_id(301),null);raise exception 'own after manual consent accepted';exception when insufficient_privilege then null;end;
 perform set_config('fixture.actor',public.fixture_id(999)::text,false);
 update app_private.tuktuk_own_fleet_entitlements_v1 set enabled=false where org_id=public.fixture_id(400);
 x:=app_private.tuktuk_own_fleet_tracking_projection_v2(p,c,day,false);if x<>'[]'::jsonb then raise exception 'entitlement leak';end if;
end $$;
\echo PASS own-fleet actual executions, explicit role/tenant, isolated consent, mixed projection, verified points.
