\set ON_ERROR_STOP on
-- Disposable PostgreSQL 17 only, exact existing migrations with source-only candidates.
\ir company_applied_migrations_fixture.sql
\ir ../migrations/20261230000556_tuktuk_company_intake_admin_only_v3.sql
alter table public.projects add column owner_id uuid not null references auth.users(id);
create or replace function app_private.has_project_permission(target_project_id uuid,target_permission text)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.project_members where project_id=target_project_id and user_id=auth.uid() and role='owner' and target_permission in ('members.manage','marketplace.manage'))
$$;
\ir ../../docs/security/tuktuk-company-own-fleet-foundation-candidate.sql
\ir ../../docs/security/tuktuk-company-own-fleet-intake-draft-candidate.sql
insert into auth.users(id,email,email_confirmed_at) values
 ('00000000-0000-0000-0000-000000000201','owner@example.test',now()),
 ('00000000-0000-0000-0000-000000000202','manager-a@example.test',now()),
 ('00000000-0000-0000-0000-000000000203','dispatcher-a@example.test',now()),
 ('00000000-0000-0000-0000-000000000204','driver-a@example.test',now()),
 ('00000000-0000-0000-0000-000000000205','manager-b@example.test',now());
insert into public.projects(id,slug,owner_id) values('00000000-0000-0000-0000-000000000100','tuktuk-control','00000000-0000-0000-0000-000000000201');
insert into public.project_members values('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000201','owner');
-- Synthetic existing legacy contract, used to assert no mutation.
insert into public.tuktuk_company_accounts(id,project_id,name) values('00000000-0000-0000-0000-000000000300','00000000-0000-0000-0000-000000000100','Transporte ficticio');
insert into app_private.tuktuk_company_contract_versions(company_id,version,company_name,usd_cents_per_delivery,commission_bps,helper_cup_cents,created_by)
 values('00000000-0000-0000-0000-000000000300',1,'Transporte ficticio',250,1500,300000,'00000000-0000-0000-0000-000000000201');
-- Manual activation exists only inside this fixture and never in candidate source.
insert into app_private.tuktuk_logistics_orgs_v1(id,project_id,own_name,request_key,created_by) values
 ('00000000-0000-0000-0000-000000000301','00000000-0000-0000-0000-000000000100','Flota ficticia A','00000000-0000-0000-0000-000000000401','00000000-0000-0000-0000-000000000201'),
 ('00000000-0000-0000-0000-000000000302','00000000-0000-0000-0000-000000000100','Flota ficticia B','00000000-0000-0000-0000-000000000402','00000000-0000-0000-0000-000000000201');
insert into app_private.tuktuk_own_fleet_entitlements_v1(org_id,project_id,enabled,enabled_at,enabled_by)
 select id,project_id,true,now(),'00000000-0000-0000-0000-000000000201' from app_private.tuktuk_logistics_orgs_v1;
insert into app_private.tuktuk_own_fleet_staff_v1(org_id,project_id,user_id,role,status,prepared_by,activated_at) values
 ('00000000-0000-0000-0000-000000000301','00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000202','manager','active','00000000-0000-0000-0000-000000000201',now()),
 ('00000000-0000-0000-0000-000000000301','00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000203','dispatcher','active','00000000-0000-0000-0000-000000000201',now()),
 ('00000000-0000-0000-0000-000000000301','00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000204','driver','active','00000000-0000-0000-0000-000000000201',now()),
 ('00000000-0000-0000-0000-000000000302','00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000205','manager','active','00000000-0000-0000-0000-000000000201',now());
insert into app_private.tuktuk_own_fleet_vehicles_v1(id,org_id,project_id,vehicle_code,category,status,prepared_by) values
 ('00000000-0000-0000-0000-000000000501','00000000-0000-0000-0000-000000000301','00000000-0000-0000-0000-000000000100','A1','triciclo','active','00000000-0000-0000-0000-000000000201'),
 ('00000000-0000-0000-0000-000000000502','00000000-0000-0000-0000-000000000302','00000000-0000-0000-0000-000000000100','B1','triciclo','active','00000000-0000-0000-0000-000000000201'),
 ('00000000-0000-0000-0000-000000000503','00000000-0000-0000-0000-000000000301','00000000-0000-0000-0000-000000000100','A2','triciclo','prepared','00000000-0000-0000-0000-000000000201');
do $$declare t text;role_name text;f record;begin
 foreach t in array array['tuktuk_own_fleet_batches_v1','tuktuk_own_fleet_parcels_v1','tuktuk_own_fleet_draft_revisions_v1','tuktuk_own_fleet_draft_routes_v1','tuktuk_own_fleet_draft_stops_v1'] loop
  if not (select relrowsecurity from pg_class where oid=('app_private.'||t)::regclass) then raise exception 'missing RLS';end if;
  foreach role_name in array array['anon','authenticated','service_role'] loop
   if has_table_privilege(role_name,'app_private.'||t,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') then raise exception 'table ACL';end if;
  end loop;
 end loop;
 for f in select p.oid,n.nspname from pg_proc p join pg_namespace n on n.oid=p.pronamespace where p.proname in ('tuktuk_own_fleet_planner_v1','tuktuk_own_fleet_submit_batch_v1','tuktuk_own_fleet_save_draft_v1','tuktuk_own_fleet_list_batches_v1','tuktuk_own_fleet_batch_details_v1','tuktuk_own_fleet_latest_draft_v1') loop
  if f.nspname<>'app_private' then raise exception 'unexpected wrapper';end if;
  foreach role_name in array array['anon','authenticated','service_role'] loop if has_function_privilege(role_name,f.oid,'EXECUTE') then raise exception 'function ACL';end if;end loop;
 end loop;
 if exists(select 1 from app_private.tuktuk_own_fleet_batches_v1) then raise exception 'seeded real batch';end if;
end $$;
-- Temporary fixture-only EXECUTE privileges; production candidate stays closed.
grant execute on function app_private.tuktuk_own_fleet_planner_v1(uuid,uuid),
 app_private.tuktuk_own_fleet_submit_batch_v1(uuid,uuid,uuid,jsonb),
 app_private.tuktuk_own_fleet_save_draft_v1(uuid,uuid,uuid,uuid,uuid,text,timestamp without time zone,jsonb),
 app_private.tuktuk_own_fleet_list_batches_v1(uuid,uuid,integer),app_private.tuktuk_own_fleet_batch_details_v1(uuid,uuid,uuid),
 app_private.tuktuk_own_fleet_latest_draft_v1(uuid,uuid,uuid) to authenticated;
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000202',false),
 set_config('fixture.p','00000000-0000-0000-0000-000000000100',false),set_config('fixture.a','00000000-0000-0000-0000-000000000301',false),
 set_config('fixture.b','00000000-0000-0000-0000-000000000302',false);
select set_config('fixture.deliveries','[{"parcel_key":"one","recipient_name":"Ficticia A","address":"Calle A","phone":"+53 50000000","reference":"Esquina","weight_g":null,"length_mm":null},{"parcel_key":"two","recipient_name":"Ficticia A","address":"Calle A","phone":"50000000","reference":"Otro paquete"},{"parcel_key":"three","recipient_name":"Ficticia B","address":"Calle B","phone":"50000001","reference":"Portal","weight_g":1000,"length_mm":200,"width_mm":100,"height_mm":100,"window_from":"09:00","window_until":"10:00"}]',false);
select app_private.tuktuk_own_fleet_submit_batch_v1(current_setting('fixture.p')::uuid,current_setting('fixture.a')::uuid,'00000000-0000-0000-0000-000000000601',current_setting('fixture.deliveries')::jsonb) as batch_a \gset
select set_config('fixture.batch',:'batch_a',false);
do $$declare p uuid:=current_setting('fixture.p')::uuid; a uuid:=current_setting('fixture.a')::uuid; b uuid:=current_setting('fixture.b')::uuid; bid uuid:=current_setting('fixture.batch')::uuid; payload jsonb:=current_setting('fixture.deliveries')::jsonb; detail jsonb;begin
 if app_private.tuktuk_own_fleet_submit_batch_v1(p,a,'00000000-0000-0000-0000-000000000601',payload)<>bid then raise exception 'batch retry';end if;
 begin perform app_private.tuktuk_own_fleet_submit_batch_v1(p,a,'00000000-0000-0000-0000-000000000601',payload-2);raise exception 'changed request accepted';exception when invalid_parameter_value then null;end;
 begin perform app_private.tuktuk_own_fleet_submit_batch_v1(p,b,gen_random_uuid(),payload);raise exception 'cross tenant submit';exception when insufficient_privilege then null;end;
 begin perform app_private.tuktuk_own_fleet_submit_batch_v1(p,a,gen_random_uuid(),jsonb_build_array((payload->0)-'phone'));raise exception 'missing phone accepted';exception when invalid_parameter_value then null;end;
 begin perform app_private.tuktuk_own_fleet_submit_batch_v1(p,a,gen_random_uuid(),jsonb_build_array((payload->0)||'{"weight_g":0}'::jsonb));raise exception 'invalid measure';exception when invalid_parameter_value then null;end;
 begin perform app_private.tuktuk_own_fleet_submit_batch_v1(p,a,gen_random_uuid(),jsonb_build_array((payload->0)||'{"window_from":"09:00","window_until":"09:00"}'::jsonb));raise exception 'zero window';exception when invalid_parameter_value then null;end;
 begin perform app_private.tuktuk_own_fleet_submit_batch_v1(p,a,gen_random_uuid(),jsonb_build_array((payload->0)||'{"commission":10}'::jsonb));raise exception 'unexpected field accepted';exception when invalid_parameter_value then null;end;
 begin perform app_private.tuktuk_own_fleet_submit_batch_v1(p,a,gen_random_uuid(),jsonb_build_array(payload->0,payload->0));raise exception 'duplicate parcel key accepted';exception when unique_violation then null;end;
 detail:=app_private.tuktuk_own_fleet_batch_details_v1(p,a,bid);
 if jsonb_array_length(detail)<>3 or detail->0->>'phone'<>'+5350000000' or detail->0->>'weight_g' is not null then raise exception 'detail or unknown load';end if;
 if jsonb_array_length(app_private.tuktuk_own_fleet_list_batches_v1(p,a))<>1 then raise exception 'partial or duplicated batch';end if;
end $$;
select set_config('fixture.routes','[{"category":"triciclo","vehicle_id":"00000000-0000-0000-0000-000000000501","parcel_keys":["one","two"]},{"category":"moto","vehicle_id":null,"parcel_keys":["three"]}]',false);
select app_private.tuktuk_own_fleet_save_draft_v1(current_setting('fixture.p')::uuid,current_setting('fixture.a')::uuid,:'batch_a',null,'00000000-0000-0000-0000-000000000701','Recogida ficticia','2026-12-30 09:00',current_setting('fixture.routes')::jsonb) as draft1 \gset
select set_config('fixture.draft1',:'draft1',false);
do $$declare p uuid:=current_setting('fixture.p')::uuid;a uuid:=current_setting('fixture.a')::uuid;bid uuid:=current_setting('fixture.batch')::uuid;d uuid:=current_setting('fixture.draft1')::uuid;routes jsonb:=current_setting('fixture.routes')::jsonb; r jsonb;begin
 if app_private.tuktuk_own_fleet_save_draft_v1(p,a,bid,null,'00000000-0000-0000-0000-000000000701','Recogida ficticia','2026-12-30 09:00',routes)<>d then raise exception 'draft retry';end if;
 begin perform app_private.tuktuk_own_fleet_save_draft_v1(p,a,bid,null,'00000000-0000-0000-0000-000000000701','Otra','2026-12-30 09:00',routes);raise exception 'changed retry';exception when invalid_parameter_value then null;end;
 begin perform app_private.tuktuk_own_fleet_save_draft_v1(p,a,bid,null,gen_random_uuid(),'Recogida',null,routes);raise exception 'stale expected';exception when serialization_failure then null;end;
 begin perform app_private.tuktuk_own_fleet_save_draft_v1(p,a,bid,d,gen_random_uuid(),'Recogida','infinity',routes);raise exception 'infinite date';exception when invalid_parameter_value then null;end;
 begin perform app_private.tuktuk_own_fleet_save_draft_v1(p,a,bid,d,gen_random_uuid(),'Recogida',null,'[{"category":"moto","parcel_keys":["one","three"]}]');raise exception 'omitted parcel';exception when invalid_parameter_value then null;end;
 begin perform app_private.tuktuk_own_fleet_save_draft_v1(p,a,bid,d,gen_random_uuid(),'Recogida',null,'[{"category":"moto","parcel_keys":["one","two","two","three"]}]');raise exception 'duplicated parcel';exception when unique_violation then null;end;
 begin perform app_private.tuktuk_own_fleet_save_draft_v1(p,a,bid,d,gen_random_uuid(),'Recogida',null,'[{"category":"moto","parcel_keys":["one","two","foreign"]}]');raise exception 'foreign parcel';exception when invalid_parameter_value then null;end;
 begin perform app_private.tuktuk_own_fleet_save_draft_v1(p,a,bid,d,gen_random_uuid(),'Recogida',null,'[{"category":"triciclo","vehicle_id":"00000000-0000-0000-0000-000000000502","parcel_keys":["one","two","three"]}]');raise exception 'foreign vehicle';exception when invalid_parameter_value then null;end;
 begin perform app_private.tuktuk_own_fleet_save_draft_v1(p,a,bid,d,gen_random_uuid(),'Recogida',null,'[{"category":"triciclo","vehicle_id":"00000000-0000-0000-0000-000000000503","parcel_keys":["one","two","three"]}]');raise exception 'prepared vehicle';exception when invalid_parameter_value then null;end;
 begin perform app_private.tuktuk_own_fleet_save_draft_v1(p,a,bid,d,gen_random_uuid(),'Recogida',null,'[{"category":"triciclo","vehicle_id":"00000000-0000-0000-0000-000000000501","parcel_keys":["one"]},{"category":"triciclo","vehicle_id":"00000000-0000-0000-0000-000000000501","parcel_keys":["two","three"]}]');raise exception 'same vehicle twice';exception when unique_violation then null;end;
 r:=app_private.tuktuk_own_fleet_latest_draft_v1(p,a,bid);
 if r->>'id'<>d::text or r->>'state'<>'draft_unverified' or r->'routes'->0->'parcel_keys'<>'["one","two"]'::jsonb then raise exception 'draft readback or rollback';end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000203',false);
select app_private.tuktuk_own_fleet_save_draft_v1(current_setting('fixture.p')::uuid,current_setting('fixture.a')::uuid,:'batch_a',:'draft1','00000000-0000-0000-0000-000000000702','Recogida nueva ficticia',null,
 '[{"category":"moto","parcel_keys":["three","one","two"]}]') as draft2 \gset
select set_config('fixture.draft2',:'draft2',false);
do $$declare r jsonb;begin r:=app_private.tuktuk_own_fleet_latest_draft_v1(current_setting('fixture.p')::uuid,current_setting('fixture.a')::uuid,current_setting('fixture.batch')::uuid);
 if r->>'id'<>current_setting('fixture.draft2') or r->>'revision'<>'2' or r->'routes'->0->'parcel_keys'<>'["three","one","two"]'::jsonb then raise exception 'new revision';end if;end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000204',false);
do $$declare p uuid:=current_setting('fixture.p')::uuid;a uuid:=current_setting('fixture.a')::uuid;bid uuid:=current_setting('fixture.batch')::uuid;begin
 begin perform app_private.tuktuk_own_fleet_list_batches_v1(p,a);raise exception 'driver unassigned list';exception when insufficient_privilege then null;end;
 begin perform app_private.tuktuk_own_fleet_batch_details_v1(p,a,bid);raise exception 'driver unassigned contacts';exception when insufficient_privilege then null;end;
 begin perform app_private.tuktuk_own_fleet_latest_draft_v1(p,a,bid);raise exception 'driver unassigned draft';exception when insufficient_privilege then null;end;
 begin perform app_private.tuktuk_own_fleet_submit_batch_v1(p,a,gen_random_uuid(),current_setting('fixture.deliveries')::jsonb);raise exception 'driver submit';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000205',false);
do $$declare p uuid:=current_setting('fixture.p')::uuid;a uuid:=current_setting('fixture.a')::uuid;b uuid:=current_setting('fixture.b')::uuid;bid uuid:=current_setting('fixture.batch')::uuid;begin
 if app_private.tuktuk_own_fleet_list_batches_v1(p,b)<>'[]'::jsonb then raise exception 'tenant B list';end if;
 begin perform app_private.tuktuk_own_fleet_batch_details_v1(p,b,bid);raise exception 'B A contacts';exception when insufficient_privilege then null;end;
 begin perform app_private.tuktuk_own_fleet_latest_draft_v1(p,a,bid);raise exception 'B A draft';exception when insufficient_privilege then null;end;
end $$;
reset role;
do $$begin
 if (select count(*) from app_private.tuktuk_own_fleet_batches_v1)<>1 or (select count(*) from app_private.tuktuk_own_fleet_parcels_v1)<>3 or
 (select count(*) from app_private.tuktuk_own_fleet_draft_revisions_v1)<>2 or (select count(*) from app_private.tuktuk_own_fleet_draft_stops_v1)<>6
 then raise exception 'unexpected partial batches or drafts';end if;
 if (select parcel_key from app_private.tuktuk_own_fleet_draft_stops_v1 where revision_id=current_setting('fixture.draft1')::uuid and route_ordinal=1 and stop_ordinal=1)<>'one' or
 (select parent_id from app_private.tuktuk_own_fleet_draft_revisions_v1 where id=current_setting('fixture.draft2')::uuid)<>current_setting('fixture.draft1')::uuid then raise exception 'prior revision changed';end if;
 begin update app_private.tuktuk_own_fleet_parcels_v1 set address='Overwrite';raise exception 'parcel mutable';exception when object_not_in_prerequisite_state then null;end;
 begin delete from app_private.tuktuk_own_fleet_draft_stops_v1;raise exception 'draft mutable';exception when object_not_in_prerequisite_state then null;end;
 if exists(select 1 from app_private.tuktuk_company_intakes_v3) or exists(select 1 from public.tuktuk_company_memberships) or
 (select count(*) from app_private.tuktuk_company_contract_versions)<>1 or (select usd_cents_per_delivery from app_private.tuktuk_company_contract_versions)<>250
 then raise exception 'legacy transport changed';end if;
end $$;
update app_private.tuktuk_own_fleet_entitlements_v1 set enabled=false,enabled_at=null,enabled_by=null where org_id=current_setting('fixture.a')::uuid;
grant select on app_private.tuktuk_own_fleet_parcels_v1 to authenticated;
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000202',false);
do $$begin
 if exists(select 1 from app_private.tuktuk_own_fleet_parcels_v1) then raise exception 'RLS accidentally exposed';end if;
 begin perform app_private.tuktuk_own_fleet_list_batches_v1(current_setting('fixture.p')::uuid,current_setting('fixture.a')::uuid);raise exception 'disabled tenant can read';exception when insufficient_privilege then null;end;
end $$;
reset role;
revoke select on app_private.tuktuk_own_fleet_parcels_v1 from authenticated;
revoke execute on function app_private.tuktuk_own_fleet_planner_v1(uuid,uuid),
 app_private.tuktuk_own_fleet_submit_batch_v1(uuid,uuid,uuid,jsonb),
 app_private.tuktuk_own_fleet_save_draft_v1(uuid,uuid,uuid,uuid,uuid,text,timestamp without time zone,jsonb),
 app_private.tuktuk_own_fleet_list_batches_v1(uuid,uuid,integer),app_private.tuktuk_own_fleet_batch_details_v1(uuid,uuid,uuid),
 app_private.tuktuk_own_fleet_latest_draft_v1(uuid,uuid,uuid) from authenticated;
\echo PASS: own fleet intake independent, strict contacts, atomic idempotency, revision isolation, exact parcel coverage, tenant roles and vehicle guards, no legacy operations.
