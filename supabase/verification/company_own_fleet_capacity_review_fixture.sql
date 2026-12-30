\set ON_ERROR_STOP on
\ir company_own_fleet_route_evidence_fixture.sql
\ir ../../docs/security/tuktuk-company-own-fleet-capacity-review-candidate.sql
do $$declare f record;r text;begin
 for f in select p.oid from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname in ('app_private','public') and p.proname in ('tuktuk_own_fleet_load_input_v1','tuktuk_own_fleet_measures_merge_v1','tuktuk_own_fleet_review_load_v1','tuktuk_fleet_load_input_v1','tuktuk_fleet_review_load_v1') loop
  foreach r in array array['anon','authenticated','service_role'] loop if has_function_privilege(r,f.oid,'EXECUTE') then raise exception 'candidate ACL';end if;end loop;
 end loop;
 if not (select relrowsecurity from pg_class where oid='app_private.tuktuk_own_fleet_load_reviews_v1'::regclass) then raise exception 'RLS';end if;
end $$;
grant execute on function public.tuktuk_fleet_load_input_v1(uuid,uuid,uuid),public.tuktuk_fleet_review_load_v1(uuid,uuid,uuid,uuid,text,jsonb,jsonb,boolean),app_private.tuktuk_own_fleet_load_input_v1(uuid,uuid,uuid),app_private.tuktuk_own_fleet_review_load_v1(uuid,uuid,uuid,uuid,text,jsonb,jsonb,boolean) to authenticated;
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000202',false);
select public.tuktuk_fleet_save_draft_v1(current_setting('fixture.p')::uuid,current_setting('fixture.a')::uuid,current_setting('fixture.batch')::uuid,current_setting('fixture.draft2')::uuid,'00000000-0000-0000-0000-000000000A01','Recogida ficticia','2026-12-30 09:00','[{"category":"triciclo","vehicle_id":"00000000-0000-0000-0000-000000000501","parcel_keys":["three","one","two"]}]') as draft3 \gset
select set_config('fixture.draft3',:'draft3',false);
select public.tuktuk_fleet_review_locations_v1(current_setting('fixture.p')::uuid,current_setting('fixture.a')::uuid,current_setting('fixture.draft3')::uuid,'00000000-0000-0000-0000-000000000A02',current_setting('fixture.points')::jsonb) as review3 \gset
select set_config('fixture.review3',:'review3',false);
do $$begin
 if public.tuktuk_fleet_load_input_v1(current_setting('fixture.p')::uuid,current_setting('fixture.a')::uuid,current_setting('fixture.draft3')::uuid)->>'state'<>'network_pending' then raise exception 'capacity without network';end if;
end $$;
reset role;
set role service_role;
do $$declare p uuid:=current_setting('fixture.p')::uuid;a uuid:=current_setting('fixture.a')::uuid;actor uuid:='00000000-0000-0000-0000-000000000202';r uuid:=current_setting('fixture.review3')::uuid;i jsonb;routes jsonb:='[{"ordinal":1,"legs":[{"parcel_key":"three","distance_m":100,"duration_seconds":60},{"parcel_key":"one","distance_m":200,"duration_seconds":80},{"parcel_key":"two","distance_m":300,"duration_seconds":100}]}]';begin
 i:=public.service_tuktuk_fleet_evidence_input_v1(p,a,actor,r);
 perform public.service_tuktuk_fleet_record_network_v1(p,a,actor,r,i->>'review_digest','6d69c4a1b23f974cd94600b1373745eccaebee418659d8a7d6016394964ba40d','44d6a9eca010ea655c257243ed04360050f688bb51f384abadff8a578c8eab4d',routes);
end $$;
reset role;
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000202',false);
select set_config('fixture.measure_parcels','{"one":{"weight_g":2000,"length_mm":300,"width_mm":200,"height_mm":100},"two":{"weight_g":1000,"length_mm":100,"width_mm":200,"height_mm":100},"three":{"weight_g":1000,"length_mm":200,"width_mm":100,"height_mm":100}}',false),
 set_config('fixture.measure_vehicles','{"00000000-0000-0000-0000-000000000501":{"weight_g":5000,"length_mm":200,"width_mm":300,"height_mm":500}}',false);
do $$declare p uuid:=current_setting('fixture.p')::uuid;a uuid:=current_setting('fixture.a')::uuid;d uuid:=current_setting('fixture.draft3')::uuid;i jsonb;ps jsonb:=current_setting('fixture.measure_parcels')::jsonb;vs jsonb:=current_setting('fixture.measure_vehicles')::jsonb;key uuid:='00000000-0000-0000-0000-000000000A03';r uuid;vid text:='00000000-0000-0000-0000-000000000501';begin
 i:=public.tuktuk_fleet_load_input_v1(p,a,d);
 if i->>'state'<>'measurements_pending' or i::text ~ 'recipient_name|phone|address|50000000' or i->'routes'->0->'vehicle'->>'weight_g' is not null then raise exception 'minimal input or missing load';end if;
 begin perform public.tuktuk_fleet_review_load_v1(p,a,d,key,i->>'source_digest',ps,vs,false);raise exception 'packing unchecked';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_fleet_review_load_v1(p,a,d,key,i->>'source_digest',ps-'one',vs,true);raise exception 'missing parcel';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_fleet_review_load_v1(p,a,d,key,i->>'source_digest',jsonb_set(ps,'{three,weight_g}','999'),vs,true);raise exception 'changed known measure';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_fleet_review_load_v1(p,a,d,key,i->>'source_digest',ps,jsonb_set(vs,array[vid,'weight_g'],'3999'),true);raise exception 'overweight';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_fleet_review_load_v1(p,a,d,key,i->>'source_digest',ps,jsonb_set(vs,array[vid,'length_mm'],'50'),true);raise exception 'oversize';exception when invalid_parameter_value then null;end;
 r:=public.tuktuk_fleet_review_load_v1(p,a,d,key,i->>'source_digest',ps,vs,true);
 if public.tuktuk_fleet_review_load_v1(p,a,d,key,i->>'source_digest',ps,vs,true)<>r then raise exception 'idempotency';end if;
 i:=public.tuktuk_fleet_load_input_v1(p,a,d);
 if i->>'state'<>'load_reviewed_only' or i->>'load_review_id'<>r::text or i->'recorded_parcels'<>ps or i->'recorded_vehicles'<>vs then raise exception 'readback';end if;
 begin perform public.tuktuk_fleet_review_load_v1(p,a,d,key,i->>'source_digest',jsonb_set(ps,'{one,weight_g}','1500'),vs,true);raise exception 'changed retry';exception when invalid_parameter_value then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000204',false);
do $$begin
 begin perform public.tuktuk_fleet_load_input_v1(current_setting('fixture.p')::uuid,current_setting('fixture.a')::uuid,current_setting('fixture.draft3')::uuid);raise exception 'driver load';exception when insufficient_privilege then null;end;
end $$;
reset role;
update app_private.tuktuk_own_fleet_vehicles_v1 set status='retired' where id='00000000-0000-0000-0000-000000000501';
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000202',false);
do $$begin
 if public.tuktuk_fleet_load_input_v1(current_setting('fixture.p')::uuid,current_setting('fixture.a')::uuid,current_setting('fixture.draft3')::uuid)->>'state'<>'vehicle_pending' then raise exception 'retired vehicle left evidence valid';end if;
end $$;
reset role;
do $$begin
 if (select count(*) from app_private.tuktuk_own_fleet_load_reviews_v1)<>1 or exists(select 1 from public.tuktuk_company_memberships) or exists(select 1 from app_private.tuktuk_company_intakes_v3) then raise exception 'side effect';end if;
 begin update app_private.tuktuk_own_fleet_load_reviews_v1 set packing_attested=false;raise exception 'load mutable';exception when object_not_in_prerequisite_state then null;end;
end $$;
\echo PASS own-fleet measured load and manual packing review tied network/draft and current active roster, no execution.
