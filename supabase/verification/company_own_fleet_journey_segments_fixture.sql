\set ON_ERROR_STOP on
\ir company_own_fleet_intake_draft_fixture.sql
\ir ../../docs/security/tuktuk-company-own-fleet-journey-segments-v1-candidate.sql
do $$declare f record;r text;begin
 for f in select p.oid from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname in ('app_private','public') and p.proname in ('tuktuk_own_fleet_prepare_journey_segments_v1','tuktuk_own_fleet_journey_segments_read_v1','tuktuk_fleet_prepare_journey_segments_v1','tuktuk_fleet_journey_segments_read_v1') loop
  foreach r in array array['anon','authenticated','service_role'] loop if has_function_privilege(r,f.oid,'EXECUTE') then raise exception 'candidate ACL';end if;end loop;
 end loop;
 if not (select relrowsecurity from pg_class where oid='app_private.tuktuk_own_fleet_journey_segments_v1'::regclass) then raise exception 'RLS';end if;
end $$;
-- Synthetic prior fixture deliberately disabled tenant; restore only here.
update app_private.tuktuk_own_fleet_entitlements_v1 set enabled=true,enabled_at=now(),enabled_by='00000000-0000-0000-0000-000000000201' where org_id=current_setting('fixture.a')::uuid;
update app_private.tuktuk_own_fleet_vehicles_v1 set status='active' where id='00000000-0000-0000-0000-000000000503';
grant execute on function app_private.tuktuk_own_fleet_submit_batch_v1(uuid,uuid,uuid,jsonb),app_private.tuktuk_own_fleet_save_draft_v1(uuid,uuid,uuid,uuid,uuid,text,timestamp without time zone,jsonb),public.tuktuk_fleet_prepare_journey_segments_v1(uuid,uuid,uuid,uuid,jsonb),public.tuktuk_fleet_journey_segments_read_v1(uuid,uuid,uuid),app_private.tuktuk_own_fleet_prepare_journey_segments_v1(uuid,uuid,uuid,uuid,jsonb),app_private.tuktuk_own_fleet_journey_segments_read_v1(uuid,uuid,uuid) to authenticated;
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000202',false);
do $$declare p uuid:=current_setting('fixture.p')::uuid;a uuid:=current_setting('fixture.a')::uuid;v uuid:='00000000-0000-0000-0000-000000000501';v2 uuid:='00000000-0000-0000-0000-000000000503';bid uuid;d uuid;newd uuid;id uuid;k uuid:=gen_random_uuid();payload jsonb;route jsonb;details jsonb;plan jsonb;
begin
 select jsonb_agg(jsonb_build_object('parcel_key','F'||i,'recipient_name','Persona ficticia '||i,'address','Esquina pública '||i,'reference','Ficticia','phone','50000000') order by i) into payload from generate_series(1,15)i;
 bid:=app_private.tuktuk_own_fleet_submit_batch_v1(p,a,gen_random_uuid(),payload);
 select jsonb_build_array(jsonb_build_object('category','triciclo','vehicle_id',v,'parcel_keys',jsonb_agg('F'||i order by i))) into route from generate_series(1,15)i;
 d:=app_private.tuktuk_own_fleet_save_draft_v1(p,a,bid,null,gen_random_uuid(),'Origen ficticio','2026-12-30 08:00',route);
 plan:='[{"route_ordinal":1,"segment_counts":[4,4,4,3]}]';
 begin perform public.tuktuk_fleet_prepare_journey_segments_v1(p,a,d,gen_random_uuid(),'[{"route_ordinal":1,"segment_counts":[4,4,4]}]');raise exception 'incomplete accepted';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_fleet_prepare_journey_segments_v1(p,a,d,gen_random_uuid(),'[{"route_ordinal":1,"segment_counts":[4,4,4,4]}]');raise exception 'overflow accepted';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_fleet_prepare_journey_segments_v1(p,a,d,gen_random_uuid(),'[{"route_ordinal":1,"segment_counts":[0,15]}]');raise exception 'empty segment accepted';exception when invalid_parameter_value then null;end;
 id:=public.tuktuk_fleet_prepare_journey_segments_v1(p,a,d,k,plan);
 if public.tuktuk_fleet_prepare_journey_segments_v1(p,a,d,k,plan)<>id then raise exception 'idempotency';end if;
 begin perform public.tuktuk_fleet_prepare_journey_segments_v1(p,a,d,k,'[{"route_ordinal":1,"segment_counts":[5,5,5]}]');raise exception 'changed retry accepted';exception when invalid_parameter_value then null;end;
 details:=public.tuktuk_fleet_journey_segments_read_v1(p,a,d);
 if details->>'state'<>'segmented_draft_only' or details->>'id'<>id::text or jsonb_array_length(details->'journeys')<>1 or details->'journeys'->0->>'vehicle_id'<>v::text or jsonb_array_length(details->'journeys'->0->'segments')<>4
 or details->'journeys'->0->'segments'->1->'parcel_keys'<>'["F5","F6","F7","F8"]'::jsonb or details->'journeys'->0->'segments'->3->>'offset'<>'12' then raise exception 'sequential 4/4/4/3 grouping';end if;
 perform set_config('fixture.day1',d::text,false);
 newd:=app_private.tuktuk_own_fleet_save_draft_v1(p,a,bid,d,gen_random_uuid(),'Origen ficticio 2','2026-12-30 09:00',route);
 begin perform public.tuktuk_fleet_journey_segments_read_v1(p,a,d);raise exception 'stale draft exposed';exception when serialization_failure then null;end;
 if public.tuktuk_fleet_journey_segments_read_v1(p,a,newd) is not null then raise exception 'new draft improperly inherits';end if;
 -- forty deliveries, two immutable underlying vehicle paths and eight segments.
 select jsonb_agg(jsonb_build_object('parcel_key','G'||i,'recipient_name','Persona ficticia '||i,'address','Esquina pública '||i,'reference','Ficticia','phone','50000001') order by i) into payload from generate_series(1,40)i;
 bid:=app_private.tuktuk_own_fleet_submit_batch_v1(p,a,gen_random_uuid(),payload);
 select jsonb_build_array(jsonb_build_object('category','triciclo','vehicle_id',v,'parcel_keys',(select jsonb_agg('G'||i order by i) from generate_series(1,20)i)),jsonb_build_object('category','triciclo','vehicle_id',v2,'parcel_keys',(select jsonb_agg('G'||i order by i) from generate_series(21,40)i))) into route;
 d:=app_private.tuktuk_own_fleet_save_draft_v1(p,a,bid,null,gen_random_uuid(),'Origen ficticio','2026-12-31 08:00',route);
 id:=public.tuktuk_fleet_prepare_journey_segments_v1(p,a,d,gen_random_uuid(),'[{"route_ordinal":1,"segment_counts":[5,5,5,5]},{"route_ordinal":2,"segment_counts":[5,5,5,5]}]');
 details:=public.tuktuk_fleet_journey_segments_read_v1(p,a,d);
 if jsonb_array_length(details->'journeys')<>2 or jsonb_array_length(details->'journeys'->0->'segments')<>4 or jsonb_array_length(details->'journeys'->1->'segments')<>4 or details->'journeys'->1->'segments'->3->'parcel_keys'<>'["G36","G37","G38","G39","G40"]'::jsonb then raise exception '40 delivery grouping';end if;
 perform set_config('fixture.day2',d::text,false);
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000204',false);
do $$begin
 begin perform public.tuktuk_fleet_journey_segments_read_v1(current_setting('fixture.p')::uuid,current_setting('fixture.a')::uuid,current_setting('fixture.day2')::uuid);raise exception 'driver sees unassigned';exception when insufficient_privilege then null;end;
end $$;
reset role;
update app_private.tuktuk_own_fleet_vehicles_v1 set status='retired' where id='00000000-0000-0000-0000-000000000503';
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000202',false);
do $$begin if public.tuktuk_fleet_journey_segments_read_v1(current_setting('fixture.p')::uuid,current_setting('fixture.a')::uuid,current_setting('fixture.day2')::uuid) is not null then raise exception 'retired vehicle remains valid';end if;end $$;
reset role;
do $$begin
 if (select count(*) from app_private.tuktuk_own_fleet_journey_segments_v1)<>2 then raise exception 'unexpected snapshot';end if;
 begin delete from app_private.tuktuk_own_fleet_journey_segments_v1;raise exception 'snapshot mutable';exception when object_not_in_prerequisite_state then null;end;
 if exists(select 1 from public.tuktuk_company_memberships) or exists(select 1 from app_private.tuktuk_company_intakes_v3) then raise exception 'legacy side effect';end if;
end $$;
\echo PASS immutable journey grouping 15/4/1 and 40/8/2; no assignment, approval or legacy mutation.
