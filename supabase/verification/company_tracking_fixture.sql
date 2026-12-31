-- Isolated synthetic schema mirroring the tracking function's production dependencies.
-- No data or auth identifiers from any real user.
create role anon nologin;
create role authenticated nologin;
create role service_role nologin;
create schema app_private;
create table public.tuktuk_company_accounts(id uuid primary key,project_id uuid,name text,active boolean);
create table public.tuktuk_company_routes(id uuid primary key,company_id uuid,project_id uuid,order_id uuid,ordinal integer);
create table public.tuktuk_company_route_plans(id uuid primary key,company_id uuid,project_id uuid,order_id uuid,depart_at timestamptz);
create table public.profiles(id uuid primary key,display_name text);
create table public.driver_profiles(project_id uuid,user_id uuid,status text,activated_at timestamptz,suspended_at timestamptz);
create table public.driver_vehicle_assignments(project_id uuid,driver_user_id uuid,vehicle_id text,is_active boolean);
create table public.vehicles(id text,project_id uuid,owner_user_id uuid,deleted_at timestamptz,marketplace_status text);
create table public.marketplace_driver_locations(project_id uuid,driver_user_id uuid,vehicle_id text,latitude numeric,longitude numeric,accuracy_m numeric,captured_at timestamptz,received_at timestamptz);
create table app_private.tuktuk_company_execution_links(id uuid primary key,company_id uuid,project_id uuid,order_id uuid,route_id uuid,quote_id uuid,proof_id uuid,private_offer_id uuid,native_job_id uuid,native_assignment_id uuid,private_net_cup_cents bigint);
create table app_private.tuktuk_company_private_offers_v2(id uuid primary key,company_id uuid,project_id uuid,route_id uuid,revision_id uuid,approval_id uuid,driver_id uuid,vehicle_id text,snapshot_digest bytea);
create table app_private.tuktuk_company_dispatch_selections_v2(revision_id uuid,approval_id uuid,route_id uuid,driver_id uuid,vehicle_id text,company_id uuid,project_id uuid,snapshot_digest bytea,net_cup_cents bigint);
create table app_private.tuktuk_company_quote_revisions_v2(id uuid,order_id uuid,proof_id uuid,v1_quote_id uuid,company_id uuid,project_id uuid);
create table app_private.tuktuk_company_quote_revision_acceptances_v2(revision_id uuid,snapshot_digest bytea,company_id uuid);
create table app_private.tuktuk_company_route_proofs(id uuid,company_id uuid,project_id uuid,order_id uuid,batch_id uuid,plan_id uuid);
create table app_private.tuktuk_company_route_proof_routes(proof_id uuid,route_id uuid,company_id uuid,project_id uuid,geometry jsonb,distance_m integer,driving_seconds integer);
create table app_private.tuktuk_company_direct_events_v3(execution_id uuid,event text,actor uuid,happened_at timestamptz);
create table app_private.tuktuk_company_route_occupancies_v3(offer_id uuid,project_id uuid,driver_id uuid,vehicle_id text,acquired_at timestamptz,released_at timestamptz);
create table app_private.tuktuk_company_order_cancellations_v7(order_id uuid,project_id uuid,company_id uuid,cancelled_at timestamptz);
create table app_private.tuktuk_company_route_proof_stops(proof_id uuid,route_id uuid,company_id uuid,project_id uuid,parcel_id uuid,batch_id uuid,ordinal integer);
create table app_private.tuktuk_company_geocode_parcels(batch_id uuid,parcel_id uuid,company_id uuid,project_id uuid,order_id uuid,lat numeric,lon numeric);
create table app_private.tuktuk_company_delivery_receipts(id uuid,execution_id uuid,parcel_id uuid);
create table app_private.tuktuk_company_geocode_batches(id uuid,company_id uuid,project_id uuid,order_id uuid,pickup_lat numeric,pickup_lon numeric);
create table app_private.tuktuk_company_direct_execution_policy_v3(project_id uuid,enabled boolean);
create table app_private.tuktuk_company_intake_policy_v3(company_id uuid,enabled boolean);
create function public.fixture_id(n integer) returns uuid language sql immutable as $$select ('00000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid$$;
create function app_private.tuktuk_company_actor() returns uuid language sql stable as $$select nullif(current_setting('fixture.actor',true),'')::uuid$$;
create function app_private.tuktuk_company_manager(p uuid) returns boolean language sql stable as $$select p=public.fixture_id(100) and app_private.tuktuk_company_actor()=public.fixture_id(999)$$;
create function app_private.tuktuk_company_access_pilot_context(p uuid) returns jsonb language sql stable as $$select jsonb_build_object('project_id',public.fixture_id(100)) where p=public.fixture_id(200) and app_private.tuktuk_company_actor()=public.fixture_id(998)$$;
create function app_private.marketplace_driver_identity_verified_v1(p uuid,d uuid) returns boolean language sql stable as $$select p=public.fixture_id(100) and d in (public.fixture_id(301),public.fixture_id(302),public.fixture_id(303))$$;
create function app_private.tuktuk_company_require_execution(e uuid,a uuid,active boolean) returns app_private.tuktuk_company_execution_links language plpgsql as $$
declare x app_private.tuktuk_company_execution_links%rowtype;
begin select t.* into x from app_private.tuktuk_company_execution_links t join app_private.tuktuk_company_private_offers_v2 o on o.id=t.private_offer_id and o.driver_id=a
join app_private.tuktuk_company_route_occupancies_v3 occ on occ.offer_id=o.id and occ.released_at is null
where t.id=e;
if not found then raise exception 'forbidden' using errcode='42501';end if;return x;end $$;
\ir ../../docs/security/tuktuk-company-tracking-v1-candidate.sql
do $$declare p uuid:=public.fixture_id(100); c uuid; d uuid; n integer; t integer; v text; id uuid;
begin
 insert into public.tuktuk_company_accounts values(public.fixture_id(200),p,'Fixture A',true),(public.fixture_id(201),p,'Fixture B',true);
 insert into app_private.tuktuk_company_direct_execution_policy_v3 values(p,true);
 insert into app_private.tuktuk_company_intake_policy_v3 values(public.fixture_id(200),true),(public.fixture_id(201),true);
 for n in 1..3 loop
 c:=public.fixture_id(case when n<3 then 200 else 201 end); d:=public.fixture_id(300+n);t:=n*1000;id:=public.fixture_id(t+1);v:='fixture-'||n;
 insert into public.profiles values(d,'Conductor fixture '||n);
 insert into public.driver_profiles values(p,d,'active',now()-interval '1 day',null);
 insert into public.driver_vehicle_assignments values(p,d,v,true);
 insert into public.vehicles values(v,p,d,null,'active');
 insert into public.marketplace_driver_locations values(p,d,v,23.1,-82.4,20,now()-interval '5 seconds',now()-interval '4 seconds');
 insert into public.tuktuk_company_routes values(public.fixture_id(t+2),c,p,public.fixture_id(t+3),n);
 insert into public.tuktuk_company_route_plans values(public.fixture_id(t+4),c,p,public.fixture_id(t+3),now());
 insert into app_private.tuktuk_company_execution_links values(id,c,p,public.fixture_id(t+3),public.fixture_id(t+2),public.fixture_id(t+5),public.fixture_id(t+6),public.fixture_id(t+7),null,null,2000);
 insert into app_private.tuktuk_company_private_offers_v2 values(public.fixture_id(t+7),c,p,public.fixture_id(t+2),public.fixture_id(t+8),public.fixture_id(t+9),d,v,decode('aa','hex'));
 insert into app_private.tuktuk_company_dispatch_selections_v2 values(public.fixture_id(t+8),public.fixture_id(t+9),public.fixture_id(t+2),d,v,c,p,decode('aa','hex'),2000);
 insert into app_private.tuktuk_company_quote_revisions_v2 values(public.fixture_id(t+8),public.fixture_id(t+3),public.fixture_id(t+6),public.fixture_id(t+5),c,p);
 insert into app_private.tuktuk_company_quote_revision_acceptances_v2 values(public.fixture_id(t+8),decode('aa','hex'),c);
 insert into app_private.tuktuk_company_route_proofs values(public.fixture_id(t+6),c,p,public.fixture_id(t+3),public.fixture_id(t+10),public.fixture_id(t+4));
 insert into app_private.tuktuk_company_route_proof_routes values(public.fixture_id(t+6),public.fixture_id(t+2),c,p,'[{"lat":23.10,"lon":-82.40},{"lat":23.11,"lon":-82.39}]',1200,300);
 insert into app_private.tuktuk_company_route_proof_stops values(public.fixture_id(t+6),public.fixture_id(t+2),c,p,public.fixture_id(t+11),public.fixture_id(t+10),1);
 insert into app_private.tuktuk_company_geocode_parcels values(public.fixture_id(t+10),public.fixture_id(t+11),c,p,public.fixture_id(t+3),23.11,-82.39);
 insert into app_private.tuktuk_company_geocode_batches values(public.fixture_id(t+10),c,p,public.fixture_id(t+3),23.10,-82.4);
 insert into app_private.tuktuk_company_direct_events_v3 values(id,'started',d,now()-interval '20 minutes');
 insert into app_private.tuktuk_company_route_occupancies_v3 values(public.fixture_id(t+7),p,d,v,now()-interval '20 minutes',null);
 end loop;
 insert into app_private.tuktuk_company_tracking_consent_v1 values(public.fixture_id(1001),public.fixture_id(301),now()-interval '1 minute',null);
 insert into app_private.tuktuk_company_delivery_receipts values(public.fixture_id(1012),public.fixture_id(1001),public.fixture_id(1011));
end $$;
do $$declare x jsonb;day date:=(now() at time zone 'America/Havana')::date;
begin
 if has_function_privilege('authenticated','app_private.tuktuk_company_tracking_core_v1(uuid,uuid,date)','execute') or has_table_privilege('authenticated','app_private.tuktuk_company_tracking_latest_v1','SELECT') or not has_function_privilege('authenticated','public.admin_tuktuk_company_tracking_v1(uuid,uuid,date)','execute') or has_function_privilege('anon','public.tuktuk_company_tracking_publish_v1(uuid,numeric,numeric,numeric,timestamptz)','execute') then raise exception 'unexpected grant';end if;
 perform set_config('fixture.actor',public.fixture_id(998)::text,false);
 x:=app_private.tuktuk_company_portal_tracking_v1(public.fixture_id(200),day);
 if x->'routes'->0->'gps'<>'null'::jsonb then raise exception 'public GPS leak';end if;
 perform set_config('fixture.actor',public.fixture_id(301)::text,false);
 if not app_private.tuktuk_company_tracking_publish_v1(public.fixture_id(1001),23.1,-82.4,12,now()-interval '5 seconds') then raise exception 'publish refused';end if;
 -- In this one transaction, stable now() precedes clock_timestamp(); subsequent real requests use a new transaction.
 update app_private.tuktuk_company_tracking_latest_v1 set received_at=now() where execution_id=public.fixture_id(1001);
 begin perform app_private.tuktuk_company_tracking_publish_v1(public.fixture_id(2001),23.1,-82.4,12,now()-interval '5 seconds');raise exception 'wrong driver publish';exception when insufficient_privilege then null;end;
 perform set_config('fixture.actor',public.fixture_id(302)::text,false);
 begin perform app_private.tuktuk_company_tracking_publish_v1(public.fixture_id(2001),23.1,-82.4,12,now()-interval '5 seconds');raise exception 'unconsented publish';exception when insufficient_privilege then null;end;
 perform set_config('fixture.actor',public.fixture_id(998)::text,false);
 x:=app_private.tuktuk_company_portal_tracking_v1(public.fixture_id(200),day);
 if jsonb_array_length(x->'routes')<>2 or x->'routes'->0->'gps'='null'::jsonb or x->'routes'->1->'gps'<>'null'::jsonb or x->'routes'->0->'stops'->0->>'status'<>'delivered' then raise exception 'unexpected projection %',x;end if;
 if app_private.tuktuk_company_portal_tracking_position_v1(public.fixture_id(200),public.fixture_id(1001),day)->>'execution_id'<>public.fixture_id(1001)::text then raise exception 'focused position missing';end if;
 if app_private.tuktuk_company_portal_tracking_position_v1(public.fixture_id(200),public.fixture_id(2001),day) is not null then raise exception 'focused unshared GPS leak';end if;
 if app_private.tuktuk_company_portal_tracking_position_v1(public.fixture_id(200),public.fixture_id(3001),day) is not null then raise exception 'focused tenant leak';end if;
 begin perform app_private.admin_tuktuk_company_tracking_position_v1(public.fixture_id(100),null,public.fixture_id(1001),day);raise exception 'focused admin leak';exception when insufficient_privilege then null;end;
 begin perform app_private.tuktuk_company_portal_tracking_v1(public.fixture_id(201),day);raise exception 'tenant leak';exception when insufficient_privilege then null;end;
 begin perform app_private.admin_tuktuk_company_tracking_v1(public.fixture_id(100),null,day);raise exception 'admin leak';exception when insufficient_privilege then null;end;
 perform set_config('fixture.actor',public.fixture_id(999)::text,false);
 x:=app_private.admin_tuktuk_company_tracking_v1(public.fixture_id(100),null,day);
 if jsonb_array_length(x->'routes')<>3 then raise exception 'global count';end if;
 update app_private.tuktuk_company_route_occupancies_v3 set released_at=now() where offer_id=public.fixture_id(1007);
 if exists(select 1 from app_private.tuktuk_company_tracking_latest_v1 where execution_id=public.fixture_id(1001)) then raise exception 'released GPS retained';end if;
 x:=app_private.admin_tuktuk_company_tracking_v1(public.fixture_id(100),null,day);
 if x->'routes'->0->'gps'<>'null'::jsonb or x->'routes'->0->>'state'<>'interrupted' then raise exception 'released GPS leak';end if;
 if app_private.admin_tuktuk_company_tracking_position_v1(public.fixture_id(100),null,public.fixture_id(1001),day) is not null then raise exception 'focused released GPS leak';end if;
 perform set_config('fixture.actor',public.fixture_id(301)::text,false);
 perform app_private.tuktuk_company_tracking_share_v1(public.fixture_id(1001),false);
 if not exists(select 1 from app_private.tuktuk_company_tracking_consent_v1 where execution_id=public.fixture_id(1001) and revoked_at is not null) then raise exception 'revocation failed';end if;
end $$;
