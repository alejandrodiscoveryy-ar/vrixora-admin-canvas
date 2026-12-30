\set ON_ERROR_STOP on
\ir company_own_fleet_journey_segments_fixture.sql
\ir ../../docs/security/tuktuk-company-own-fleet-route-evidence-candidate.sql
\ir ../../docs/security/tuktuk-company-own-fleet-capacity-review-candidate.sql
\ir ../../docs/security/tuktuk-company-own-fleet-segment-network-v2-candidate.sql
do $$declare f record;r text;begin
 for f in select p.oid from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname in ('app_private','public') and p.proname in ('tuktuk_own_fleet_review_locations_v2','tuktuk_own_fleet_segment_input_v2','tuktuk_own_fleet_segment_record_v2','tuktuk_own_fleet_segment_finalize_v2','tuktuk_fleet_review_locations_v2','service_tuktuk_fleet_segment_input_v2','service_tuktuk_fleet_segment_record_v2','service_tuktuk_fleet_segment_finalize_v2','tuktuk_fleet_review_load_v2','tuktuk_own_fleet_review_load_v2') loop
  foreach r in array array['anon','authenticated','service_role'] loop if has_function_privilege(r,f.oid,'EXECUTE') then raise exception 'candidate ACL';end if;end loop;
 end loop;
 if not(select relrowsecurity from pg_class where oid='app_private.tuktuk_own_fleet_segment_network_v2'::regclass) then raise exception 'RLS';end if;
end $$;
-- Restore synthetic vehicle retired by previous test; never enable actual fleet.
update app_private.tuktuk_own_fleet_vehicles_v1 set status='active' where id='00000000-0000-0000-0000-000000000503';
select set_config('fixture.segment_journey',(select id::text from app_private.tuktuk_own_fleet_journey_segments_v1 where draft_id=current_setting('fixture.day2')::uuid),false);
grant execute on function public.tuktuk_fleet_review_locations_v2(uuid,uuid,uuid,uuid,jsonb),app_private.tuktuk_own_fleet_review_locations_v2(uuid,uuid,uuid,uuid,jsonb) to authenticated;
grant usage on schema app_private to service_role;
grant execute on function public.service_tuktuk_fleet_segment_input_v2(uuid,uuid,uuid,uuid,uuid,integer,integer),public.service_tuktuk_fleet_segment_record_v2(uuid,uuid,uuid,uuid,uuid,integer,integer,text,text,text,jsonb),public.service_tuktuk_fleet_segment_finalize_v2(uuid,uuid,uuid,uuid,uuid),app_private.tuktuk_own_fleet_segment_input_v2(uuid,uuid,uuid,uuid,uuid,integer,integer),app_private.tuktuk_own_fleet_segment_record_v2(uuid,uuid,uuid,uuid,uuid,integer,integer,text,text,text,jsonb),app_private.tuktuk_own_fleet_segment_finalize_v2(uuid,uuid,uuid,uuid,uuid) to service_role;
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000202',false);
do $$declare p uuid:=current_setting('fixture.p')::uuid;a uuid:=current_setting('fixture.a')::uuid;d uuid:=current_setting('fixture.day2')::uuid;pt jsonb:='{"lat":23.1,"lon":-82.4,"source":"operator_point"}';review jsonb;id uuid;begin
 select jsonb_build_object('pickup',pt,'service_minutes',5,'parcels',jsonb_object_agg('G'||i,pt)) into review from generate_series(1,40)i;
 id:=public.tuktuk_fleet_review_locations_v2(p,a,d,gen_random_uuid(),review);
 perform set_config('fixture.segment_review',id::text,false);
 begin perform public.tuktuk_fleet_review_locations_v2(p,a,d,gen_random_uuid(),jsonb_set(review,'{parcels}',(review->'parcels')-'G40'));raise exception 'partial review';exception when invalid_parameter_value then null;end;
 begin perform public.service_tuktuk_fleet_segment_input_v2(p,a,'00000000-0000-0000-0000-000000000202',id,current_setting('fixture.segment_journey')::uuid,1,1);raise exception 'authenticated service access';exception when insufficient_privilege then null;end;
end $$;
reset role;
set role service_role;
do $$declare p uuid:=current_setting('fixture.p')::uuid;a uuid:=current_setting('fixture.a')::uuid;actor uuid:='00000000-0000-0000-0000-000000000202';review uuid:=current_setting('fixture.segment_review')::uuid;j uuid:=current_setting('fixture.segment_journey')::uuid;inp jsonb;legs jsonb;proof uuid;idx text:='6d69c4a1b23f974cd94600b1373745eccaebee418659d8a7d6016394964ba40d';g text:='44d6a9eca010ea655c257243ed04360050f688bb51f384abadff8a578c8eab4d';r integer;s integer;
begin
 begin perform public.service_tuktuk_fleet_segment_finalize_v2(p,a,actor,review,j);raise exception 'partial proof finalized';exception when invalid_parameter_value then null;end;
 inp:=public.service_tuktuk_fleet_segment_input_v2(p,a,actor,review,j,1,2);
 if inp->'origin'->>'address'<>'Esquina pública 5' or inp->'stops'->0->>'parcel_key'<>'G6' or jsonb_array_length(inp->'stops')<>5 then raise exception 'bridge into next segment';end if;
 for r in 1..2 loop
  for s in 1..4 loop
   inp:=public.service_tuktuk_fleet_segment_input_v2(p,a,actor,review,j,r,s);
   select jsonb_agg(jsonb_build_object('parcel_key',x.value->>'parcel_key','distance_m',1000,'duration_seconds',120) order by x.ordinality) into legs from jsonb_array_elements(inp->'stops') with ordinality x(value,ordinality);
   if r=1 and s=1 then
    begin perform public.service_tuktuk_fleet_segment_record_v2(p,a,actor,review,j,r,s,'bad',idx,g,legs);raise exception 'bad digest';exception when invalid_parameter_value then null;end;
    begin perform public.service_tuktuk_fleet_segment_record_v2(p,a,actor,review,j,r,s,inp->>'source_digest',idx,g,jsonb_set(legs,'{0,parcel_key}','"foreign"'));raise exception 'bad stop';exception when invalid_parameter_value then null;end;
   end if;
   if not public.service_tuktuk_fleet_segment_record_v2(p,a,actor,review,j,r,s,inp->>'source_digest',idx,g,legs) then raise exception 'segment record';end if;
   if not public.service_tuktuk_fleet_segment_record_v2(p,a,actor,review,j,r,s,inp->>'source_digest',idx,g,legs) then raise exception 'segment retry';end if;
  end loop;
 end loop;
 proof:=public.service_tuktuk_fleet_segment_finalize_v2(p,a,actor,review,j);
 if public.service_tuktuk_fleet_segment_finalize_v2(p,a,actor,review,j)<>proof then raise exception 'finalize retry';end if;
 perform set_config('fixture.segment_proof',proof::text,false);
end $$;
reset role;
do $$declare routes jsonb;begin
 select x.routes into routes from app_private.tuktuk_own_fleet_network_proofs_v1 x where id=current_setting('fixture.segment_proof')::uuid;
 if (select count(*) from app_private.tuktuk_own_fleet_segment_network_v2)<>8 or jsonb_array_length(routes)<>2 or jsonb_array_length(routes->0->'legs')<>20 or jsonb_array_length(routes->1->'legs')<>20 or routes->1->'legs'->19->>'parcel_key'<>'G40' then raise exception 'aggregate proof lost stops';end if;
 if exists(select 1 from public.tuktuk_company_memberships) or exists(select 1 from app_private.tuktuk_company_intakes_v3) then raise exception 'legacy side effect';end if;
end $$;
\echo PASS bounded segment network metrics, continuous bridge and complete aggregate; no actual route deployment.

grant execute on function public.tuktuk_fleet_review_load_v2(uuid,uuid,uuid,uuid,text,jsonb,jsonb,boolean),app_private.tuktuk_own_fleet_review_load_v2(uuid,uuid,uuid,uuid,text,jsonb,jsonb,boolean),public.tuktuk_fleet_load_input_v1(uuid,uuid,uuid),app_private.tuktuk_own_fleet_load_input_v1(uuid,uuid,uuid) to authenticated;
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000202',false);
do $$declare p uuid:=current_setting('fixture.p')::uuid;a uuid:=current_setting('fixture.a')::uuid;d uuid:=current_setting('fixture.day2')::uuid;inp jsonb;pars jsonb;vehs jsonb;bad jsonb;id uuid;
begin
 inp:=public.tuktuk_fleet_load_input_v1(p,a,d);
 if inp->>'state'<>'measurements_pending' or jsonb_array_length(inp->'routes')<>2 then raise exception '40 load input';end if;
 select jsonb_object_agg('G'||i,jsonb_build_object('weight_g',5000,'length_mm',200,'width_mm',200,'height_mm',200)) into pars from generate_series(1,40)i;
 vehs:=jsonb_build_object('00000000-0000-0000-0000-000000000501',jsonb_build_object('weight_g',120000,'length_mm',1500,'width_mm',1000,'height_mm',1000),'00000000-0000-0000-0000-000000000503',jsonb_build_object('weight_g',120000,'length_mm',1500,'width_mm',1000,'height_mm',1000));
 bad:=jsonb_set(vehs,'{00000000-0000-0000-0000-000000000501,weight_g}','30000');
 begin perform public.tuktuk_fleet_review_load_v2(p,a,d,gen_random_uuid(),inp->>'source_digest',pars,bad,true);raise exception 'segment-only capacity incorrectly accepted';exception when invalid_parameter_value then null;end;
 id:=public.tuktuk_fleet_review_load_v2(p,a,d,gen_random_uuid(),inp->>'source_digest',pars,vehs,true);
 if public.tuktuk_fleet_load_input_v1(p,a,d)->>'load_review_id'<>id::text or public.tuktuk_fleet_load_input_v1(p,a,d)->>'state'<>'load_reviewed_only' then raise exception '40 measured load readback';end if;
end $$;
reset role;
\echo PASS whole-day measured load across 40 orders, no fabricated reload.
