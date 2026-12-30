\set ON_ERROR_STOP on
\ir company_own_fleet_adapters_fixture.sql
\ir ../../docs/security/tuktuk-company-own-fleet-route-evidence-candidate.sql
do $$declare f record;r text;begin
 for f in select p.oid from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname in ('app_private','public') and p.proname in ('tuktuk_own_fleet_point_ok_v1','tuktuk_own_fleet_review_locations_v1','tuktuk_own_fleet_service_actor_v1','tuktuk_own_fleet_evidence_input_v1','tuktuk_own_fleet_record_network_v1','tuktuk_own_fleet_evidence_status_v1','tuktuk_fleet_review_locations_v1','tuktuk_fleet_evidence_status_v1','service_tuktuk_fleet_evidence_input_v1','service_tuktuk_fleet_record_network_v1') loop
  foreach r in array array['anon','authenticated','service_role'] loop if has_function_privilege(r,f.oid,'EXECUTE') then raise exception 'candidate ACL';end if;end loop;
 end loop;
 if not (select bool_and(relrowsecurity) from pg_class where oid in ('app_private.tuktuk_own_fleet_location_reviews_v1'::regclass,'app_private.tuktuk_own_fleet_network_proofs_v1'::regclass)) then raise exception 'RLS';end if;
end $$;
grant execute on function public.tuktuk_fleet_review_locations_v1(uuid,uuid,uuid,uuid,jsonb),public.tuktuk_fleet_evidence_status_v1(uuid,uuid,uuid),app_private.tuktuk_own_fleet_review_locations_v1(uuid,uuid,uuid,uuid,jsonb),app_private.tuktuk_own_fleet_evidence_status_v1(uuid,uuid,uuid) to authenticated;
grant usage on schema app_private to service_role;
grant execute on function public.service_tuktuk_fleet_evidence_input_v1(uuid,uuid,uuid,uuid),public.service_tuktuk_fleet_record_network_v1(uuid,uuid,uuid,uuid,text,text,text,jsonb),app_private.tuktuk_own_fleet_evidence_input_v1(uuid,uuid,uuid,uuid),app_private.tuktuk_own_fleet_record_network_v1(uuid,uuid,uuid,uuid,text,text,text,jsonb) to service_role;
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000202',false);
select set_config('fixture.points','{"pickup":{"lat":23.1,"lon":-82.4,"source":"operator_point"},"service_minutes":5,"parcels":{"one":{"lat":23.11,"lon":-82.41,"source":"operator_point"},"two":{"lat":23.12,"lon":-82.42,"source":"mapped_address"},"three":{"lat":23.13,"lon":-82.43,"source":"mapped_block"}}}',false);
select public.tuktuk_fleet_review_locations_v1(current_setting('fixture.p')::uuid,current_setting('fixture.a')::uuid,current_setting('fixture.draft2')::uuid,'00000000-0000-0000-0000-000000000901',current_setting('fixture.points')::jsonb) as review_id \gset
select set_config('fixture.review',:'review_id',false);
do $$declare p uuid:=current_setting('fixture.p')::uuid;a uuid:=current_setting('fixture.a')::uuid;d uuid:=current_setting('fixture.draft2')::uuid;pts jsonb:=current_setting('fixture.points')::jsonb;begin
 if public.tuktuk_fleet_evidence_status_v1(p,a,d)->>'state'<>'network_pending' then raise exception 'review status';end if;
 if public.tuktuk_fleet_review_locations_v1(p,a,d,'00000000-0000-0000-0000-000000000901',pts)<>current_setting('fixture.review')::uuid then raise exception 'review retry';end if;
 begin perform public.tuktuk_fleet_review_locations_v1(p,a,d,gen_random_uuid(),jsonb_set(pts,'{parcels}',(pts->'parcels')-'one'));raise exception 'missing parcel';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_fleet_review_locations_v1(p,a,d,gen_random_uuid(),jsonb_set(pts,'{pickup,lat}','90'));raise exception 'outside bounds';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_fleet_review_locations_v1(p,a,current_setting('fixture.draft1')::uuid,gen_random_uuid(),pts);raise exception 'stale draft';exception when serialization_failure then null;end;
 begin perform public.service_tuktuk_fleet_evidence_input_v1(p,a,'00000000-0000-0000-0000-000000000202',current_setting('fixture.review')::uuid);raise exception 'authenticated service input';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000204',false);
do $$begin
 begin perform public.tuktuk_fleet_evidence_status_v1(current_setting('fixture.p')::uuid,current_setting('fixture.a')::uuid,current_setting('fixture.draft2')::uuid);raise exception 'driver evidence';exception when insufficient_privilege then null;end;
end $$;
reset role;
set role service_role;
do $$declare p uuid:=current_setting('fixture.p')::uuid;a uuid:=current_setting('fixture.a')::uuid;actor uuid:='00000000-0000-0000-0000-000000000202';r uuid:=current_setting('fixture.review')::uuid;i jsonb;proof uuid;routes jsonb:='[{"ordinal":1,"legs":[{"parcel_key":"three","distance_m":100,"duration_seconds":60},{"parcel_key":"one","distance_m":200,"duration_seconds":80},{"parcel_key":"two","distance_m":300,"duration_seconds":100}]}]';idx text:='6d69c4a1b23f974cd94600b1373745eccaebee418659d8a7d6016394964ba40d';g text:='44d6a9eca010ea655c257243ed04360050f688bb51f384abadff8a578c8eab4d';begin
 i:=public.service_tuktuk_fleet_evidence_input_v1(p,a,actor,r);
 if i->'routes'->0->'stops'->0->>'parcel_key'<>'three' or i::text ~ 'recipient_name|phone|50000000' then raise exception 'input scope';end if;
 begin perform public.service_tuktuk_fleet_evidence_input_v1(p,a,'00000000-0000-0000-0000-000000000204',r);raise exception 'driver service input';exception when insufficient_privilege then null;end;
 begin perform public.service_tuktuk_fleet_record_network_v1(p,a,actor,r,'bad',idx,g,routes);raise exception 'digest';exception when invalid_parameter_value then null;end;
 begin perform public.service_tuktuk_fleet_record_network_v1(p,a,actor,r,i->>'review_digest',idx,g,jsonb_set(routes,'{0,legs,0,parcel_key}','"one"'));raise exception 'route key';exception when invalid_parameter_value then null;end;
 proof:=public.service_tuktuk_fleet_record_network_v1(p,a,actor,r,i->>'review_digest',idx,g,routes);
 if public.service_tuktuk_fleet_record_network_v1(p,a,actor,r,i->>'review_digest',idx,g,routes)<>proof then raise exception 'proof retry';end if;
 if public.service_tuktuk_fleet_evidence_input_v1(p,a,actor,r)->>'existing_proof'<>proof::text then raise exception 'proof readback';end if;
end $$;
reset role;
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000202',false);
do $$declare p uuid:=current_setting('fixture.p')::uuid;a uuid:=current_setting('fixture.a')::uuid;d uuid:=current_setting('fixture.draft2')::uuid;begin
 if public.tuktuk_fleet_evidence_status_v1(p,a,d)->>'state'<>'network_checked_only' then raise exception 'checked status';end if;
 perform public.tuktuk_fleet_review_locations_v1(p,a,d,gen_random_uuid(),current_setting('fixture.points')::jsonb);
 if public.tuktuk_fleet_evidence_status_v1(p,a,d)->>'state'<>'network_pending' then raise exception 'superseded proof considered current';end if;
end $$;
reset role;
set role service_role;
do $$begin
 begin perform public.service_tuktuk_fleet_evidence_input_v1(current_setting('fixture.p')::uuid,current_setting('fixture.a')::uuid,'00000000-0000-0000-0000-000000000202',current_setting('fixture.review')::uuid);raise exception 'superseded location';exception when serialization_failure then null;end;
end $$;
reset role;
do $$begin
 if (select count(*) from app_private.tuktuk_own_fleet_network_proofs_v1)<>1 or (select count(*) from app_private.tuktuk_own_fleet_location_reviews_v1)<>2 or exists(select 1 from app_private.tuktuk_company_intakes_v3) or exists(select 1 from public.tuktuk_company_memberships) then raise exception 'side effect';end if;
 begin update app_private.tuktuk_own_fleet_network_proofs_v1 set routes='[]';raise exception 'mutable proof';exception when object_not_in_prerequisite_state then null;end;
end $$;
\echo PASS own fleet immutable location and network proof, service-role only, exact route and scope, no capacity approval.
