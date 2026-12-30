\set ON_ERROR_STOP on
-- Disposable PostgreSQL 17 only. Reconstruct exact applied access + contact migration.
\ir company_applied_migrations_fixture.sql
-- Extend only the disposable base shapes with the production owner_id and capability.
alter table public.projects add column owner_id uuid not null references auth.users(id);
create or replace function app_private.has_project_permission(target_project_id uuid,target_permission text)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.project_members where project_id=target_project_id and user_id=auth.uid()
  and role in ('owner','admin') and target_permission in ('members.manage','marketplace.manage'))
$$;
insert into auth.users(id,email,email_confirmed_at,deleted_at,banned_until,is_anonymous) values
 ('00000000-0000-0000-0000-000000000201','owner@example.test',now(),null,null,false),
 ('00000000-0000-0000-0000-000000000202','other-owner@example.test',now(),null,null,false),
 ('00000000-0000-0000-0000-000000000203','manager-a@example.test',now(),null,null,false),
 ('00000000-0000-0000-0000-000000000204','dispatcher-a@example.test',now(),null,null,false),
 ('00000000-0000-0000-0000-000000000205','driver-a@example.test',now(),null,null,false),
 ('00000000-0000-0000-0000-000000000206','manager-b@example.test',now(),null,null,false),
 ('00000000-0000-0000-0000-000000000207','unconfirmed@example.test',null,null,null,false),
 ('00000000-0000-0000-0000-000000000208','anonymous@example.test',now(),null,null,true),
 ('00000000-0000-0000-0000-000000000209','banned@example.test',now(),null,now()+interval '1 day',false),
 ('00000000-0000-0000-0000-000000000210','project-admin@example.test',now(),null,null,false),
 ('00000000-0000-0000-0000-000000000211','manager-linked@example.test',now(),null,null,false);
insert into public.projects(id,slug,owner_id) values
 ('00000000-0000-0000-0000-000000000100','tuktuk-control','00000000-0000-0000-0000-000000000201'),
 ('00000000-0000-0000-0000-000000000101','other','00000000-0000-0000-0000-000000000202');
insert into public.project_members values
 ('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000201','owner'),
 ('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000210','admin'),
 ('00000000-0000-0000-0000-000000000101','00000000-0000-0000-0000-000000000202','owner');
insert into public.tuktuk_company_accounts(id,project_id,name) values
 ('00000000-0000-0000-0000-000000000301','00000000-0000-0000-0000-000000000100','Transporte legado ficticio'),
 ('00000000-0000-0000-0000-000000000302','00000000-0000-0000-0000-000000000101','Transporte de otro proyecto');
insert into app_private.tuktuk_company_contract_versions(company_id,version,company_name,usd_cents_per_delivery,commission_bps,helper_cup_cents,created_by) values
 ('00000000-0000-0000-0000-000000000301',1,'Transporte legado ficticio',250,1500,300000,'00000000-0000-0000-0000-000000000201'),
 ('00000000-0000-0000-0000-000000000302',1,'Transporte de otro proyecto',500,500,0,'00000000-0000-0000-0000-000000000202');
select set_config('fixture.legacy_digest',(select md5(string_agg(to_jsonb(v)::text,'|' order by company_id,version)) from app_private.tuktuk_company_contract_versions v),false);
\ir ../../docs/security/tuktuk-company-own-fleet-foundation-candidate.sql
-- Fails closed for all ordinary roles even when a verified owner is present. No wrappers.
do $$declare t text; f record; role_name text; begin
 foreach t in array array['tuktuk_logistics_orgs_v1','tuktuk_own_fleet_entitlements_v1','tuktuk_own_fleet_staff_v1','tuktuk_own_fleet_vehicles_v1'] loop
  if not (select relrowsecurity from pg_class where oid=('app_private.'||t)::regclass) then raise exception 'missing RLS %',t;end if;
  foreach role_name in array array['anon','authenticated','service_role'] loop
   if has_table_privilege(role_name,'app_private.'||t,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') then raise exception 'table ACL % %',t,role_name;end if;
  end loop;
 end loop;
 for f in select p.oid, n.nspname from pg_proc p join pg_namespace n on n.oid=p.pronamespace where p.proname like 'tuktuk_own_fleet_%_v1' or p.proname='tuktuk_logistics_prepare_org_v1' loop
  if f.nspname<>'app_private' then raise exception 'public wrapper';end if;
  foreach role_name in array array['anon','authenticated','service_role'] loop
   if has_function_privilege(role_name,f.oid,'EXECUTE') then raise exception 'function ACL %',role_name;end if;
  end loop;
 end loop;
 if exists(select 1 from app_private.tuktuk_logistics_orgs_v1) or exists(select 1 from app_private.tuktuk_own_fleet_entitlements_v1) or exists(select 1 from app_private.tuktuk_own_fleet_staff_v1) or exists(select 1 from app_private.tuktuk_own_fleet_vehicles_v1) then raise exception 'unexpected seed';end if;
end $$;
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false),set_config('fixture.project','00000000-0000-0000-0000-000000000100',false),set_config('fixture.other','00000000-0000-0000-0000-000000000101',false);
do $$begin
 begin perform app_private.tuktuk_logistics_prepare_org_v1(current_setting('fixture.project')::uuid,null,'Ficticia',gen_random_uuid());raise exception 'unexpected execute';exception when insufficient_privilege then null;end;
end $$;
reset role;
-- TEMPORARY EXECUTE solely to exercise independent scope and authorization in this fixture.
grant execute on function app_private.tuktuk_own_fleet_admin_v1(uuid),app_private.tuktuk_logistics_prepare_org_v1(uuid,uuid,text,uuid),
 app_private.tuktuk_own_fleet_prepare_staff_v1(uuid,uuid,uuid,text),app_private.tuktuk_own_fleet_prepare_vehicle_v1(uuid,uuid,text,text,bigint,integer,integer,integer),
 app_private.tuktuk_own_fleet_context_v1(uuid,uuid),app_private.tuktuk_own_fleet_roster_v1(uuid,uuid,integer),app_private.tuktuk_own_fleet_admin_orgs_v1(uuid,integer) to authenticated;
set role authenticated;
select app_private.tuktuk_logistics_prepare_org_v1(current_setting('fixture.project')::uuid,null,'Flota ficticia A','00000000-0000-0000-0000-000000000401') as org_a \gset
select app_private.tuktuk_logistics_prepare_org_v1(current_setting('fixture.project')::uuid,null,'Flota ficticia B','00000000-0000-0000-0000-000000000402') as org_b \gset
select app_private.tuktuk_logistics_prepare_org_v1(current_setting('fixture.project')::uuid,'00000000-0000-0000-0000-000000000301',null,'00000000-0000-0000-0000-000000000403') as org_linked \gset
select set_config('fixture.a',:'org_a',false),set_config('fixture.b',:'org_b',false),set_config('fixture.linked',:'org_linked',false);
do $$declare p uuid:=current_setting('fixture.project')::uuid; a uuid:=current_setting('fixture.a')::uuid; begin
 if app_private.tuktuk_logistics_prepare_org_v1(p,null,'Flota ficticia A','00000000-0000-0000-0000-000000000401')<>a then raise exception 'idempotency';end if;
 begin perform app_private.tuktuk_logistics_prepare_org_v1(p,null,'Otro','00000000-0000-0000-0000-000000000401');raise exception 'changed request accepted';exception when invalid_parameter_value then null;end;
 begin perform app_private.tuktuk_logistics_prepare_org_v1(p,'00000000-0000-0000-0000-000000000301',null,gen_random_uuid());raise exception 'duplicate linked identity';exception when unique_violation then null;end;
 begin perform app_private.tuktuk_logistics_prepare_org_v1(p,'00000000-0000-0000-0000-000000000302',null,gen_random_uuid());raise exception 'cross project transport link';exception when insufficient_privilege then null;end;
 begin perform app_private.tuktuk_logistics_prepare_org_v1(p,'00000000-0000-0000-0000-000000000301','Fake name',gen_random_uuid());raise exception 'transport name override';exception when invalid_parameter_value then null;end;
 if jsonb_array_length(app_private.tuktuk_own_fleet_admin_orgs_v1(p))<>3 then raise exception 'owner summary'; end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000210',false);
do $$begin
 begin perform app_private.tuktuk_logistics_prepare_org_v1(current_setting('fixture.project')::uuid,null,'Not owner',gen_random_uuid());raise exception 'nonowner administration';exception when insufficient_privilege then null;end;
 begin perform app_private.tuktuk_own_fleet_admin_orgs_v1(current_setting('fixture.project')::uuid);raise exception 'nonowner list';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
select app_private.tuktuk_own_fleet_prepare_staff_v1(current_setting('fixture.project')::uuid,:'org_a','00000000-0000-0000-0000-000000000203','manager');
select app_private.tuktuk_own_fleet_prepare_staff_v1(current_setting('fixture.project')::uuid,:'org_a','00000000-0000-0000-0000-000000000204','dispatcher');
select app_private.tuktuk_own_fleet_prepare_staff_v1(current_setting('fixture.project')::uuid,:'org_a','00000000-0000-0000-0000-000000000205','driver');
select app_private.tuktuk_own_fleet_prepare_staff_v1(current_setting('fixture.project')::uuid,:'org_b','00000000-0000-0000-0000-000000000206','manager');
select app_private.tuktuk_own_fleet_prepare_staff_v1(current_setting('fixture.project')::uuid,:'org_linked','00000000-0000-0000-0000-000000000211','manager');
do $$declare p uuid:=current_setting('fixture.project')::uuid; a uuid:=current_setting('fixture.a')::uuid; uid uuid; begin
 foreach uid in array array['00000000-0000-0000-0000-000000000207','00000000-0000-0000-0000-000000000208','00000000-0000-0000-0000-000000000209','00000000-0000-0000-0000-000000000210','00000000-0000-0000-0000-000000000201']::uuid[] loop
  begin perform app_private.tuktuk_own_fleet_prepare_staff_v1(p,a,uid,'driver');raise exception 'bad identity accepted';exception when invalid_parameter_value then null;end;
 end loop;
 if app_private.tuktuk_own_fleet_prepare_staff_v1(p,a,'00000000-0000-0000-0000-000000000203','manager')<>'00000000-0000-0000-0000-000000000203'::uuid then raise exception 'staff retry';end if;
 begin perform app_private.tuktuk_own_fleet_prepare_staff_v1(p,a,'00000000-0000-0000-0000-000000000205','manager');raise exception 'staff escalation';exception when invalid_parameter_value then null;end;
 begin perform app_private.tuktuk_own_fleet_prepare_staff_v1(p,a,'00000000-0000-0000-0000-000000000206','owner');raise exception 'invalid role';exception when invalid_parameter_value then null;end;
end $$;
select app_private.tuktuk_own_fleet_prepare_vehicle_v1(current_setting('fixture.project')::uuid,:'org_a','V-A1','triciclo',null,null,null,null) as va1 \gset
select app_private.tuktuk_own_fleet_prepare_vehicle_v1(current_setting('fixture.project')::uuid,:'org_a','V-A2','furgoneta',250000,1200,900,900) as va2 \gset
select app_private.tuktuk_own_fleet_prepare_vehicle_v1(current_setting('fixture.project')::uuid,:'org_b','V-A1','camion',null,null,null,null) as vb1 \gset
select set_config('fixture.va1',:'va1',false),set_config('fixture.va2',:'va2',false),set_config('fixture.vb1',:'vb1',false);
do $$declare p uuid:=current_setting('fixture.project')::uuid; a uuid:=current_setting('fixture.a')::uuid; begin
 if app_private.tuktuk_own_fleet_prepare_vehicle_v1(p,a,'v-a1','triciclo',null,null,null,null)<>current_setting('fixture.va1')::uuid then raise exception 'vehicle retry';end if;
 begin perform app_private.tuktuk_own_fleet_prepare_vehicle_v1(p,a,'V-A1','triciclo',1000,null,null,null);raise exception 'capacity overwrite accepted';exception when invalid_parameter_value then null;end;
 begin perform app_private.tuktuk_own_fleet_prepare_vehicle_v1(p,a,'invalid','moto',-1,null,null,null);raise exception 'negative capacity';exception when invalid_parameter_value then null;end;
 begin perform app_private.tuktuk_own_fleet_prepare_vehicle_v1(current_setting('fixture.other')::uuid,a,'invalid','moto',null,null,null,null);raise exception 'cross project vehicle';exception when insufficient_privilege then null;end;
 if app_private.tuktuk_own_fleet_context_v1(p,a) is not null then raise exception 'owner implicitly got fleet access';end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000203',false);
do $$begin
 if app_private.tuktuk_own_fleet_context_v1(current_setting('fixture.project')::uuid,current_setting('fixture.a')::uuid) is not null then raise exception 'prepared access activated';end if;
 begin perform app_private.tuktuk_own_fleet_prepare_vehicle_v1(current_setting('fixture.project')::uuid,current_setting('fixture.a')::uuid,'bad','auto',null,null,null,null);raise exception 'staff could prepare fleet';exception when insufficient_privilege then null;end;
end $$;
reset role;
do $$begin
 if exists(select 1 from app_private.tuktuk_own_fleet_entitlements_v1 where enabled) or exists(select 1 from app_private.tuktuk_own_fleet_staff_v1 where status<>'prepared') or exists(select 1 from app_private.tuktuk_own_fleet_vehicles_v1 where status<>'prepared') then raise exception 'automatic activation';end if;
 if (select count(*) from public.tuktuk_company_accounts)<>2 or (select count(*) from app_private.tuktuk_company_contract_versions)<>2 or
 (select md5(string_agg(to_jsonb(v)::text,'|' order by company_id,version)) from app_private.tuktuk_company_contract_versions v)<>current_setting('fixture.legacy_digest')
 or exists(select 1 from public.tuktuk_company_memberships) or exists(select 1 from app_private.tuktuk_company_invitations) or (select count(*) from public.project_members)<>3 then raise exception 'legacy transport or project roles changed';end if;
 if (select max_weight_g from app_private.tuktuk_own_fleet_vehicles_v1 where id=current_setting('fixture.va1')::uuid) is not null then raise exception 'invented capacity';end if;
 -- Composite tenant foreign key must reject even a privileged wrong-project row.
 begin insert into app_private.tuktuk_own_fleet_staff_v1(org_id,project_id,user_id,role,prepared_by)
 values(current_setting('fixture.a')::uuid,current_setting('fixture.other')::uuid,'00000000-0000-0000-0000-000000000206','driver','00000000-0000-0000-0000-000000000201');
 raise exception 'cross tenant FK';exception when foreign_key_violation then null;end;
end $$;
-- Future authorization is simulated ONLY with direct fixture changes.
-- There is intentionally no activation function or production grant in the candidate.
update app_private.tuktuk_own_fleet_entitlements_v1 set enabled=true,enabled_at=now(),enabled_by='00000000-0000-0000-0000-000000000201';
update app_private.tuktuk_own_fleet_staff_v1 set status='active',activated_at=now();
update app_private.tuktuk_own_fleet_vehicles_v1 set status='active';
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000203',false);
do $$declare p uuid:=current_setting('fixture.project')::uuid; a uuid:=current_setting('fixture.a')::uuid; b uuid:=current_setting('fixture.b')::uuid; r jsonb; begin
 r:=app_private.tuktuk_own_fleet_context_v1(p,a);
 if r->>'role' is distinct from 'manager' or r->>'service' is distinct from 'own_fleet' or r->>'name' is distinct from 'Flota ficticia A' or r ? 'commission' or r ? 'wallet' then raise exception 'context projection';end if;
 if app_private.tuktuk_own_fleet_context_v1(p,b) is not null or app_private.tuktuk_own_fleet_context_v1(current_setting('fixture.other')::uuid,a) is not null then raise exception 'cross context';end if;
 r:=app_private.tuktuk_own_fleet_roster_v1(p,a);
 if jsonb_array_length(r)<>2 or r->0->>'id'<>current_setting('fixture.va1') or r->0->>'max_weight_g' is not null or r->1->>'id'<>current_setting('fixture.va2') then raise exception 'roster scope or capacity';end if;
 begin perform app_private.tuktuk_own_fleet_roster_v1(p,b);raise exception 'cross roster';exception when insufficient_privilege then null;end;
 begin perform app_private.tuktuk_own_fleet_roster_v1(p,a,0);raise exception 'unbounded roster';exception when invalid_parameter_value then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000204',false);
do $$begin if jsonb_array_length(app_private.tuktuk_own_fleet_roster_v1(current_setting('fixture.project')::uuid,current_setting('fixture.a')::uuid))<>2 then raise exception 'dispatcher list';end if;end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000205',false);
do $$declare p uuid:=current_setting('fixture.project')::uuid; a uuid:=current_setting('fixture.a')::uuid; begin
 if app_private.tuktuk_own_fleet_context_v1(p,a)->>'role' is distinct from 'driver' then raise exception 'own driver context';end if;
 begin perform app_private.tuktuk_own_fleet_roster_v1(p,a);raise exception 'driver whole fleet visible';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000206',false);
do $$begin if jsonb_array_length(app_private.tuktuk_own_fleet_roster_v1(current_setting('fixture.project')::uuid,current_setting('fixture.b')::uuid))<>1 then raise exception 'B tenant roster';end if;end $$;
reset role;
-- Revoke transport operations independently; the separately authorized software remains.
update public.tuktuk_company_accounts set active=false where id='00000000-0000-0000-0000-000000000301';
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000211',false);
do $$begin if app_private.tuktuk_own_fleet_context_v1(current_setting('fixture.project')::uuid,current_setting('fixture.linked')::uuid)->>'role' is distinct from 'manager' then raise exception 'transport activation incorrectly required';end if;end $$;
reset role;
update app_private.tuktuk_own_fleet_staff_v1 set status='revoked',revoked_at=now() where user_id='00000000-0000-0000-0000-000000000205';
update auth.users set banned_until=now()+interval '1 day' where id='00000000-0000-0000-0000-000000000203';
insert into public.project_members values('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000204','admin');
update app_private.tuktuk_own_fleet_entitlements_v1 set enabled=false,enabled_at=null,enabled_by=null where org_id=current_setting('fixture.b')::uuid;
update app_private.tuktuk_logistics_orgs_v1 set active=false where id=current_setting('fixture.linked')::uuid;
-- Even accidental SELECT grants must be denied by default RLS, no policies.
grant select on app_private.tuktuk_logistics_orgs_v1,app_private.tuktuk_own_fleet_staff_v1 to authenticated;
set role authenticated;
do $$declare u uuid; o uuid; p uuid:=current_setting('fixture.project')::uuid; begin
 foreach u in array array['00000000-0000-0000-0000-000000000203','00000000-0000-0000-0000-000000000204','00000000-0000-0000-0000-000000000205','00000000-0000-0000-0000-000000000206','00000000-0000-0000-0000-000000000211']::uuid[] loop
  perform set_config('request.jwt.claim.sub',u::text,false);
  o:=case when u='00000000-0000-0000-0000-000000000206'::uuid then current_setting('fixture.b')::uuid when u='00000000-0000-0000-0000-000000000211'::uuid then current_setting('fixture.linked')::uuid else current_setting('fixture.a')::uuid end;
  if app_private.tuktuk_own_fleet_context_v1(p,o) is not null then raise exception 'revocation failed';end if;
  if exists(select 1 from app_private.tuktuk_logistics_orgs_v1) or exists(select 1 from app_private.tuktuk_own_fleet_staff_v1) then raise exception 'RLS leaked';end if;
 end loop;
end $$;
reset role;
revoke select on app_private.tuktuk_logistics_orgs_v1,app_private.tuktuk_own_fleet_staff_v1 from authenticated;
revoke execute on function app_private.tuktuk_own_fleet_admin_v1(uuid),app_private.tuktuk_logistics_prepare_org_v1(uuid,uuid,text,uuid),
 app_private.tuktuk_own_fleet_prepare_staff_v1(uuid,uuid,uuid,text),app_private.tuktuk_own_fleet_prepare_vehicle_v1(uuid,uuid,text,text,bigint,integer,integer,integer),
 app_private.tuktuk_own_fleet_context_v1(uuid,uuid),app_private.tuktuk_own_fleet_roster_v1(uuid,uuid,integer),app_private.tuktuk_own_fleet_admin_orgs_v1(uuid,integer) from authenticated;
\echo PASS: independent organization, optional transport linkage, owner-only prep, scoped staff/vehicles, default-closed ACL/RLS, no legacy contract/role mutation, activation only in disposable fixture, immediate revocation and cross-tenant isolation.
