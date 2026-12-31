\set ON_ERROR_STOP on
\ir company_own_fleet_segment_network_fixture.sql
-- Synthetic native vehicle shape, catalogue checked against production only.
create table public.vehicles(project_id uuid not null references public.projects(id),id text not null,owner_user_id uuid not null references auth.users(id),registration text,updated_at timestamptz not null default clock_timestamp(),deleted_at timestamptz,primary key(project_id,id));
insert into public.vehicles(project_id,id,owner_user_id,registration) values
 (current_setting('fixture.p')::uuid,'native-A1','00000000-0000-0000-0000-000000000204','P-12345'),
 (current_setting('fixture.p')::uuid,'native-duplicate','00000000-0000-0000-0000-000000000204','p 12345');
insert into auth.users(id,email,email_confirmed_at) values('00000000-0000-0000-0000-000000000206','driver-b@example.test',now());
insert into app_private.tuktuk_own_fleet_staff_v1(org_id,project_id,user_id,role,status,prepared_by,activated_at)
 values(current_setting('fixture.a')::uuid,current_setting('fixture.p')::uuid,'00000000-0000-0000-0000-000000000206','driver','active','00000000-0000-0000-0000-000000000201',now());
\ir ../../docs/security/tuktuk-company-own-fleet-preselection-candidate.sql
do $$declare t text;r text;f record;begin
 foreach t in array array['tuktuk_own_fleet_physical_identity_v1','tuktuk_own_fleet_preselections_v1'] loop
  if not(select relrowsecurity from pg_class where oid=('app_private.'||t)::regclass) then raise exception 'RLS missing';end if;
  foreach r in array array['anon','authenticated','service_role'] loop
   if has_table_privilege(r,'app_private.'||t,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') then raise exception 'table grant';end if;
  end loop;
 end loop;
 for f in select p.oid from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname in ('public','app_private') and p.proname in
 ('tuktuk_own_fleet_registration_key_v1','tuktuk_own_fleet_prepare_physical_identity_v1','tuktuk_own_fleet_physical_ready_v1','tuktuk_own_fleet_active_driver_v1','tuktuk_own_fleet_preselection_segments_ready_v1','tuktuk_own_fleet_preselection_input_v1','tuktuk_own_fleet_prepare_preselection_v1','tuktuk_fleet_prepare_physical_identity_v1','tuktuk_fleet_preselection_input_v1','tuktuk_fleet_prepare_preselection_v1','tuktuk_fleet_physical_lookup_v1','tuktuk_own_fleet_physical_lookup_v1') loop
  foreach r in array array['anon','authenticated','service_role'] loop if has_function_privilege(r,f.oid,'EXECUTE') then raise exception 'function grant';end if;end loop;
 end loop;
end $$;
grant execute on function public.tuktuk_fleet_prepare_physical_identity_v1(uuid,uuid,uuid,uuid,text,text,boolean),app_private.tuktuk_own_fleet_prepare_physical_identity_v1(uuid,uuid,uuid,uuid,text,text,boolean),public.tuktuk_fleet_preselection_input_v1(uuid,uuid,uuid),app_private.tuktuk_own_fleet_preselection_input_v1(uuid,uuid,uuid),public.tuktuk_fleet_prepare_preselection_v1(uuid,uuid,uuid,uuid,text,jsonb,boolean),app_private.tuktuk_own_fleet_prepare_preselection_v1(uuid,uuid,uuid,uuid,text,jsonb,boolean),public.tuktuk_fleet_physical_lookup_v1(uuid,uuid,uuid,text),app_private.tuktuk_own_fleet_physical_lookup_v1(uuid,uuid,uuid,text) to authenticated;
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000202',false);
do $$declare p uuid:=current_setting('fixture.p')::uuid;a uuid:=current_setting('fixture.a')::uuid;d uuid:=current_setting('fixture.day2')::uuid;begin
 begin perform public.tuktuk_fleet_physical_lookup_v1(p,a,'00000000-0000-0000-0000-000000000501','P12345');raise exception 'manager lookup';exception when insufficient_privilege then null;end;
 if public.tuktuk_fleet_preselection_input_v1(p,a,d)->>'state'<>'physical_identity_pending' then raise exception 'physical readiness skipped';end if;
 begin perform public.tuktuk_fleet_prepare_physical_identity_v1(p,a,'00000000-0000-0000-0000-000000000501',gen_random_uuid(),'P12345','native-A1',true);raise exception 'manager physical registration';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
do $$declare p uuid:=current_setting('fixture.p')::uuid;a uuid:=current_setting('fixture.a')::uuid;v uuid:='00000000-0000-0000-0000-000000000501';begin
 if public.tuktuk_fleet_physical_lookup_v1(p,a,v,'P12345')->>'state'<>'ambiguous' then raise exception 'lookup ambiguity';end if;
 begin perform public.tuktuk_fleet_prepare_physical_identity_v1(p,a,v,gen_random_uuid(),'P12345','native-A1',true);raise exception 'ambiguous native registration';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_fleet_prepare_physical_identity_v1(p,a,v,gen_random_uuid(),'???',null,true);raise exception 'unknown registration guessed';exception when invalid_parameter_value then null;end;
end $$;
reset role;
delete from public.vehicles where id='native-duplicate';
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
do $$declare p uuid:=current_setting('fixture.p')::uuid;a uuid:=current_setting('fixture.a')::uuid;b uuid:=current_setting('fixture.b')::uuid;
 v uuid:='00000000-0000-0000-0000-000000000501';v2 uuid:='00000000-0000-0000-0000-000000000503';key_id uuid:=gen_random_uuid();id uuid;begin
 if public.tuktuk_fleet_physical_lookup_v1(p,a,v,'p-12345')->>'native_vehicle_id'<>'native-A1' then raise exception 'lookup exact native';end if;
 if public.tuktuk_fleet_physical_lookup_v1(p,a,v2,'C67890')->>'state'<>'independent_candidate' then raise exception 'lookup independent';end if;
 begin perform public.tuktuk_fleet_prepare_physical_identity_v1(p,a,v,gen_random_uuid(),'P12345',null,true);raise exception 'native exact match silently ignored';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_fleet_prepare_physical_identity_v1(p,a,v,gen_random_uuid(),'P12345','native-A1',false);raise exception 'unattested physical link';exception when invalid_parameter_value then null;end;
 id:=public.tuktuk_fleet_prepare_physical_identity_v1(p,a,v,key_id,'P-12345','native-A1',true);
 if public.tuktuk_fleet_physical_lookup_v1(p,a,v,'P12345')->>'identity_id'<>id::text or public.tuktuk_fleet_physical_lookup_v1(p,a,v,'P12345')->>'state'<>'recorded_current' then raise exception 'lookup readback';end if;
 if public.tuktuk_fleet_physical_lookup_v1(p,b,'00000000-0000-0000-0000-000000000502','P12345')->>'state'<>'conflict' then raise exception 'lookup duplicate';end if;
 if public.tuktuk_fleet_prepare_physical_identity_v1(p,a,v,key_id,'p 12345','native-A1',true)<>id then raise exception 'idempotency normalization';end if;
 begin perform public.tuktuk_fleet_prepare_physical_identity_v1(p,b,'00000000-0000-0000-0000-000000000502',gen_random_uuid(),'P12345','native-A1',true);raise exception 'global physical duplicate';exception when unique_violation then null;end;
 perform public.tuktuk_fleet_prepare_physical_identity_v1(p,a,v2,gen_random_uuid(),'C67890',null,true);
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000202',false);
do $$declare p uuid:=current_setting('fixture.p')::uuid;a uuid:=current_setting('fixture.a')::uuid;d uuid:=current_setting('fixture.day2')::uuid;
 inp jsonb;chosen jsonb:='[{"route_ordinal":1,"driver_id":"00000000-0000-0000-0000-000000000204"},{"route_ordinal":2,"driver_id":"00000000-0000-0000-0000-000000000206"}]';id uuid;k uuid:=gen_random_uuid();begin
 inp:=public.tuktuk_fleet_preselection_input_v1(p,a,d);
 if inp->>'state'<>'preselection_ready' or jsonb_array_length(inp->'routes')<>2 or jsonb_array_length(inp->'drivers')<>2 then raise exception 'readiness %',inp;end if;
 begin perform public.tuktuk_fleet_prepare_preselection_v1(p,a,d,gen_random_uuid(),'wrong',chosen,true);raise exception 'stale digest';exception when serialization_failure then null;end;
 begin perform public.tuktuk_fleet_prepare_preselection_v1(p,a,d,gen_random_uuid(),inp->>'source_digest',jsonb_set(chosen,'{1,driver_id}',chosen->0->'driver_id'),true);raise exception 'same driver two vehicle days';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_fleet_prepare_preselection_v1(p,a,d,gen_random_uuid(),inp->>'source_digest',jsonb_set(chosen,'{1,driver_id}','"00000000-0000-0000-0000-000000000205"'),true);raise exception 'wrong tenant driver';exception when invalid_parameter_value then null;end;
 id:=public.tuktuk_fleet_prepare_preselection_v1(p,a,d,k,inp->>'source_digest',chosen,true);
 if public.tuktuk_fleet_prepare_preselection_v1(p,a,d,k,inp->>'source_digest',chosen,true)<>id then raise exception 'selection retry';end if;
 inp:=public.tuktuk_fleet_preselection_input_v1(p,a,d);
 if inp->>'state'<>'preselected_only' or inp->>'preselection_id'<>id::text or inp->'selection'->1->>'driver_id'<>'00000000-0000-0000-0000-000000000206' then raise exception 'selection readback';end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000204',false);
do $$begin
 begin perform public.tuktuk_fleet_preselection_input_v1(current_setting('fixture.p')::uuid,current_setting('fixture.a')::uuid,current_setting('fixture.day2')::uuid);raise exception 'unassigned driver sees roster';exception when insufficient_privilege then null;end;
end $$;
reset role;
\if :{?own_fleet_occupancy_test}
\ir company_own_fleet_occupancy_checks.sql
\else
insert into public.project_members values(current_setting('fixture.p')::uuid,'00000000-0000-0000-0000-000000000206','admin');
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000202',false);
do $$begin if public.tuktuk_fleet_preselection_input_v1(current_setting('fixture.p')::uuid,current_setting('fixture.a')::uuid,current_setting('fixture.day2')::uuid)->>'state'<>'drivers_pending' then raise exception 'privileged identity still accepted';end if;end $$;
reset role;
delete from public.project_members where user_id='00000000-0000-0000-0000-000000000206';
select set_config('fixture.native_updated',(select updated_at::text from public.vehicles where id='native-A1'),false);
update public.vehicles set registration='P12346',updated_at=clock_timestamp() where id='native-A1';
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000202',false);
do $$declare inp jsonb:=public.tuktuk_fleet_preselection_input_v1(current_setting('fixture.p')::uuid,current_setting('fixture.a')::uuid,current_setting('fixture.day2')::uuid);begin if inp->>'state'<>'physical_identity_pending' or inp->>'preselection_id' is not null then raise exception 'native edit left ready';end if;end $$;
reset role;
-- Restore exact synthetic metadata only to test independent stale journey protection.
update public.vehicles set registration='P-12345',updated_at=current_setting('fixture.native_updated')::timestamptz where id='native-A1';
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000202',false);
select public.tuktuk_fleet_prepare_journey_segments_v1(current_setting('fixture.p')::uuid,current_setting('fixture.a')::uuid,current_setting('fixture.day2')::uuid,gen_random_uuid(),'[{"route_ordinal":1,"segment_counts":[4,4,4,4,4]},{"route_ordinal":2,"segment_counts":[4,4,4,4,4]}]');
do $$declare inp jsonb:=public.tuktuk_fleet_preselection_input_v1(current_setting('fixture.p')::uuid,current_setting('fixture.a')::uuid,current_setting('fixture.day2')::uuid);begin if inp->>'state'<>'segment_evidence_pending' or inp->>'preselection_id' is not null then raise exception 'latest journey not bound';end if;end $$;
reset role;
do $$begin
 if (select count(*) from app_private.tuktuk_own_fleet_physical_identity_v1)<>2 or (select count(*) from app_private.tuktuk_own_fleet_preselections_v1)<>1 then raise exception 'unexpected records';end if;
 if exists(select 1 from public.tuktuk_company_memberships) or exists(select 1 from app_private.tuktuk_company_intakes_v3) then raise exception 'legacy side effect';end if;
 begin delete from app_private.tuktuk_own_fleet_preselections_v1;raise exception 'mutable selection';exception when object_not_in_prerequisite_state then null;end;
 begin update app_private.tuktuk_own_fleet_physical_identity_v1 set attested=true;raise exception 'mutable physical evidence';exception when object_not_in_prerequisite_state then null;end;
end $$;
\echo PASS physical registration exact and global, owner-only, fail-closed tenant/revision/staff, one candidate per vehicle day and no native assignment.

\endif
