\set ON_ERROR_STOP on
-- Exact earlier candidate chain. No production DDL or data.
\ir company_own_fleet_occupancy_fixture.sql
\ir ../../docs/security/tuktuk-company-own-fleet-day-execution-candidate.sql
\if :{?own_fleet_driver_reads}
\ir ../../docs/security/tuktuk-company-own-fleet-order-contents-v2-candidate.sql
\ir ../../docs/security/tuktuk-company-own-fleet-driver-read-candidate.sql
do $$declare f record;r text;begin
 for f in select p.oid from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname in ('public','app_private') and p.proname in ('tuktuk_own_fleet_driver_ready_v1','tuktuk_fleet_driver_ready_v1','tuktuk_own_fleet_freeze_started_batch_v1','tuktuk_own_fleet_execution_revision_guard_v1','tuktuk_own_fleet_driver_list_days_v1','tuktuk_own_fleet_driver_open_day_v1','tuktuk_own_fleet_driver_itinerary_v1','tuktuk_own_fleet_driver_stop_card_v1','tuktuk_fleet_driver_list_days_v1','tuktuk_fleet_driver_itinerary_v1','tuktuk_fleet_driver_stop_card_v1') loop
 foreach r in array array['anon','authenticated','service_role'] loop if has_function_privilege(r,f.oid,'EXECUTE') then raise exception 'driver read candidate ACL';end if;end loop;end loop;
end $$;
grant execute on function public.tuktuk_fleet_driver_ready_v1(),app_private.tuktuk_own_fleet_driver_ready_v1(),app_private.tuktuk_own_fleet_submit_order_batch_v2(uuid,uuid,uuid,jsonb,jsonb),public.tuktuk_fleet_driver_list_days_v1(integer),app_private.tuktuk_own_fleet_driver_list_days_v1(integer),public.tuktuk_fleet_driver_itinerary_v1(uuid),app_private.tuktuk_own_fleet_driver_itinerary_v1(uuid),public.tuktuk_fleet_driver_stop_card_v1(uuid,integer),app_private.tuktuk_own_fleet_driver_stop_card_v1(uuid,integer) to authenticated;
select set_config('fixture.driver_reads','yes',false);
\endif
do $$declare r text;f record;begin
 for f in select c.oid,c.relrowsecurity from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='app_private' and c.relname in ('tuktuk_own_fleet_execution_days_v1','tuktuk_own_fleet_verified_receipts_v1','tuktuk_own_fleet_stop_outcomes_v1','tuktuk_own_fleet_day_closures_v1') loop
 if not f.relrowsecurity then raise exception 'execution RLS';end if;
 foreach r in array array['anon','authenticated','service_role'] loop if has_table_privilege(r,f.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE') then raise exception 'execution table grant';end if;end loop;end loop;
 for f in select p.oid from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname in ('public','app_private') and p.proname in ('tuktuk_own_fleet_driver_day_allowed_v1','tuktuk_own_fleet_start_day_v1','tuktuk_own_fleet_day_outcomes_core_v1','tuktuk_own_fleet_record_outcome_v1','tuktuk_own_fleet_close_day_v1','tuktuk_own_fleet_day_summary_core_v1','tuktuk_own_fleet_driver_day_read_v1','tuktuk_own_fleet_planner_day_read_v1','tuktuk_fleet_start_day_v1','tuktuk_fleet_record_outcome_v1','tuktuk_fleet_close_day_v1','tuktuk_fleet_driver_day_read_v1','tuktuk_fleet_planner_day_read_v1') loop
 foreach r in array array['anon','authenticated','service_role'] loop if has_function_privilege(r,f.oid,'EXECUTE') then raise exception 'execution function grant';end if;end loop;end loop;
end $$;
-- Fixture-only grants for the intended driver/manager API. Receipt rows below
-- are synthetic verification fixtures, not a deployed receipt ingress.
grant execute on function public.tuktuk_fleet_start_day_v1(uuid,integer,uuid,boolean),app_private.tuktuk_own_fleet_start_day_v1(uuid,integer,uuid,boolean),public.tuktuk_fleet_record_outcome_v1(uuid,integer,uuid,text,text,text,uuid,uuid,boolean),app_private.tuktuk_own_fleet_record_outcome_v1(uuid,integer,uuid,text,text,text,uuid,uuid,boolean),public.tuktuk_fleet_close_day_v1(uuid,uuid,text,boolean),app_private.tuktuk_own_fleet_close_day_v1(uuid,uuid,text,boolean),public.tuktuk_fleet_driver_day_read_v1(uuid),app_private.tuktuk_own_fleet_driver_day_read_v1(uuid),public.tuktuk_fleet_planner_day_read_v1(uuid,uuid,uuid),app_private.tuktuk_own_fleet_planner_day_read_v1(uuid,uuid,uuid),public.tuktuk_fleet_review_locations_v1(uuid,uuid,uuid,uuid,jsonb),app_private.tuktuk_own_fleet_review_locations_v1(uuid,uuid,uuid,uuid,jsonb),public.tuktuk_fleet_review_load_v1(uuid,uuid,uuid,uuid,text,jsonb,jsonb,boolean),app_private.tuktuk_own_fleet_review_load_v1(uuid,uuid,uuid,uuid,text,jsonb,jsonb,boolean) to authenticated;
grant execute on function public.service_tuktuk_fleet_evidence_input_v1(uuid,uuid,uuid,uuid),app_private.tuktuk_own_fleet_evidence_input_v1(uuid,uuid,uuid,uuid),public.service_tuktuk_fleet_record_network_v1(uuid,uuid,uuid,uuid,text,text,text,jsonb),app_private.tuktuk_own_fleet_record_network_v1(uuid,uuid,uuid,uuid,text,text,text,jsonb) to service_role;
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000202',false);
do $$declare p uuid:=current_setting('fixture.p')::uuid;a uuid:=current_setting('fixture.a')::uuid;v uuid:='00000000-0000-0000-0000-000000000503';bid uuid;d uuid;r uuid;payload jsonb;contents jsonb;route jsonb;points jsonb;pt jsonb:='{"lat":23.1,"lon":-82.4,"source":"operator_point"}';
begin
 select jsonb_agg(jsonb_build_object('parcel_key','J'||i,'recipient_name','Persona ficticia '||i,'address','Esquina pública '||i,'reference','Ficticia','phone','50000000') order by i) into payload from generate_series(1,15)i;
 if current_setting('fixture.driver_reads',true)='yes' then
 select jsonb_agg(case when q.i=13 then q.v||'{"alternate_phone":"50000001"}'::jsonb else q.v end order by q.i) into payload from jsonb_array_elements(payload) with ordinality q(v,i);
 select jsonb_agg(jsonb_build_object('parcel_key','J'||i,'order_ref','REF-'||i,'package_count',case when i=13 then null else 1 end,'products',case when i=13 then '[{"name":"Producto A","quantity":"2","unit":"unidad"},{"name":"Producto B","quantity":"1","unit":"unidad"}]'::jsonb else '[]'::jsonb end) order by i) into contents from generate_series(1,15)i;
 bid:=app_private.tuktuk_own_fleet_submit_order_batch_v2(p,a,gen_random_uuid(),payload,contents);
 else bid:=app_private.tuktuk_own_fleet_submit_batch_v1(p,a,gen_random_uuid(),payload);end if;
 select jsonb_build_array(jsonb_build_object('category','triciclo','vehicle_id',v,'parcel_keys',jsonb_agg('J'||i order by i))) into route from generate_series(1,15)i;
 d:=app_private.tuktuk_own_fleet_save_draft_v1(p,a,bid,null,gen_random_uuid(),'Origen ficticio',timezone('America/Havana',clock_timestamp())::date+time '08:00',route);
 perform public.tuktuk_fleet_prepare_journey_segments_v1(p,a,d,gen_random_uuid(),'[{"route_ordinal":1,"segment_counts":[4,4,4,3]}]');
 select jsonb_build_object('pickup',pt,'service_minutes',5,'parcels',jsonb_object_agg('J'||i,pt)) into points from generate_series(1,15)i;
 r:=public.tuktuk_fleet_review_locations_v1(p,a,d,gen_random_uuid(),points);
 perform set_config('fixture.exec_draft',d::text,false);perform set_config('fixture.exec_review',r::text,false);
end $$;
reset role;
set role service_role;
do $$declare p uuid:=current_setting('fixture.p')::uuid;a uuid:=current_setting('fixture.a')::uuid;actor uuid:='00000000-0000-0000-0000-000000000202';r uuid:=current_setting('fixture.exec_review')::uuid;inp jsonb;legs jsonb;proof uuid;idx text:='6d69c4a1b23f974cd94600b1373745eccaebee418659d8a7d6016394964ba40d';g text:='44d6a9eca010ea655c257243ed04360050f688bb51f384abadff8a578c8eab4d';begin
 inp:=public.service_tuktuk_fleet_evidence_input_v1(p,a,actor,r);
 select jsonb_agg(jsonb_build_object('parcel_key','J'||i,'distance_m',1000,'duration_seconds',120) order by i) into legs from generate_series(1,15)i;
 proof:=public.service_tuktuk_fleet_record_network_v1(p,a,actor,r,inp->>'review_digest',idx,g,jsonb_build_array(jsonb_build_object('ordinal',1,'legs',legs)));
 perform set_config('fixture.exec_proof',proof::text,false);
end $$;
reset role;
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000202',false);
do $$declare p uuid:=current_setting('fixture.p')::uuid;a uuid:=current_setting('fixture.a')::uuid;d uuid:=current_setting('fixture.exec_draft')::uuid;v text:='00000000-0000-0000-0000-000000000503';inp jsonb;pars jsonb;vehs jsonb;pr uuid;
begin
 inp:=public.tuktuk_fleet_load_input_v1(p,a,d);
 select jsonb_object_agg('J'||i,jsonb_build_object('weight_g',5000,'length_mm',200,'width_mm',200,'height_mm',200)) into pars from generate_series(1,15)i;
 vehs:=jsonb_build_object(v,jsonb_build_object('weight_g',120000,'length_mm',1500,'width_mm',1000,'height_mm',1000));
 perform public.tuktuk_fleet_review_load_v1(p,a,d,gen_random_uuid(),inp->>'source_digest',pars,vehs,true);
 inp:=public.tuktuk_fleet_preselection_input_v1(p,a,d);
 if inp->>'state'<>'preselection_ready' then raise exception 'fixture preselection readiness';end if;
 pr:=public.tuktuk_fleet_prepare_preselection_v1(p,a,d,gen_random_uuid(),inp->>'source_digest','[{"route_ordinal":1,"driver_id":"00000000-0000-0000-0000-000000000206"}]',true);
 perform set_config('fixture.exec_preselection',pr::text,false);
 begin perform public.tuktuk_fleet_start_day_v1(pr,1,gen_random_uuid(),true);raise exception 'manager driver start';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000204',false);
do $$begin
 begin perform public.tuktuk_fleet_start_day_v1(current_setting('fixture.exec_preselection')::uuid,1,gen_random_uuid(),true);raise exception 'unassigned driver started';exception when insufficient_privilege then null;end;
end $$;
reset role;
\if :{?own_fleet_driver_reads}
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000206',false);
do $$declare x jsonb;begin
 if public.tuktuk_fleet_driver_ready_v1() is distinct from true then raise exception 'assigned own driver not ready';end if;
 x:=public.tuktuk_fleet_driver_list_days_v1(20);
 if not exists(select 1 from jsonb_array_elements(x) j where j->>'preselection_id'=current_setting('fixture.exec_preselection') and j->>'state'='assigned' and j->>'stop_count'='15' and j->>'block_count'='4' and j->>'can_request_start'='true') or x::text like '%recipient_name%' or x::text like '%Persona ficticia%' or x::text like '%50000000%' then raise exception 'assigned day projection';end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000204',false);
do $$begin
 if exists(select 1 from jsonb_array_elements(public.tuktuk_fleet_driver_list_days_v1(20)) j where j->>'preselection_id'=current_setting('fixture.exec_preselection')) then raise exception 'unassigned day disclosed';end if;
end $$;
reset role;
\endif
-- Separate rollback-only scenario: one recipient absent, one subsequent
-- confirmed synthetic receipt, no double-count, no effects in the final day.
begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000206',true);
select set_config('fixture.absence_day',public.tuktuk_fleet_start_day_v1(current_setting('fixture.exec_preselection')::uuid,1,gen_random_uuid(),true)::text,true);
do $$declare e uuid:=current_setting('fixture.absence_day')::uuid;k uuid:=gen_random_uuid();id uuid;begin
 id:=public.tuktuk_fleet_record_outcome_v1(e,1,k,'incident','client_absent',null,null,null,true);
 if public.tuktuk_fleet_record_outcome_v1(e,1,k,'incident','client_absent',null,null,null,true)<>id then raise exception 'incident retry';end if;
 begin perform public.tuktuk_fleet_record_outcome_v1(e,3,gen_random_uuid(),'incident','client_absent',null,null,null,true);raise exception 'unordered stop';exception when invalid_parameter_value then null;end;
end $$;
reset role;
insert into app_private.tuktuk_own_fleet_verified_receipts_v1(execution_id,stop_ordinal,parcel_key,driver_id,request_key,receiver_name,signature_object,photo_object,signature_sha256,photo_sha256,verified_at)
select e,2,'J2','00000000-0000-0000-0000-000000000206',k,'Ficticio','own-fleet/'||e||'/2/'||k||'/signature.png','own-fleet/'||e||'/2/'||k||'/photo.jpg',sha256('synthetic-signature'::bytea),sha256('synthetic-photo'::bytea),clock_timestamp()
from (select current_setting('fixture.absence_day')::uuid e,gen_random_uuid() k) q;
select set_config('fixture.absence_receipt',(select id::text from app_private.tuktuk_own_fleet_verified_receipts_v1 where execution_id=current_setting('fixture.absence_day')::uuid),true);
set local role authenticated;
do $$declare e uuid:=current_setting('fixture.absence_day')::uuid;readback jsonb;begin
 perform public.tuktuk_fleet_record_outcome_v1(e,2,gen_random_uuid(),'delivered',null,null,current_setting('fixture.absence_receipt')::uuid,null,true);
 readback:=public.tuktuk_fleet_driver_day_read_v1(e);
 if readback->>'delivered'<>'1' or readback->>'incidents'<>'1' or readback->>'pending'<>'13' then raise exception 'absent counted as delivered or did not advance';end if;
end $$;
rollback;
-- Actual durable synthetic acceptance day: one vehicle, four blocks, fifteen
-- ordered stops. Twelve test receipts, then explicit correction of stop 12.
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000206',false);
select set_config('fixture.exec_day',public.tuktuk_fleet_start_day_v1(current_setting('fixture.exec_preselection')::uuid,1,'00000000-0000-0000-0000-000000000915',true)::text,false);
do $$declare e uuid:=current_setting('fixture.exec_day')::uuid;readback jsonb;begin
 if public.tuktuk_fleet_start_day_v1(current_setting('fixture.exec_preselection')::uuid,1,'00000000-0000-0000-0000-000000000915',true)<>e then raise exception 'start retry';end if;
 begin perform public.tuktuk_fleet_record_outcome_v1(e,1,gen_random_uuid(),'delivered',null,null,null,null,true);raise exception 'delivery without receipt';exception when invalid_parameter_value then null;end;
 readback:=public.tuktuk_fleet_driver_day_read_v1(e);
 if readback->>'pending'<>'15' or jsonb_array_length(readback->'segments')<>4 or readback->'segments'->3->'parcel_keys'<>'["J13","J14","J15"]'::jsonb or readback->>'planned_distance_m'<>'15000' or readback->'actual_distance_m' is distinct from 'null'::jsonb then raise exception 'one vehicle/four blocks/estimates';end if;
end $$;
reset role;
insert into app_private.tuktuk_own_fleet_verified_receipts_v1(execution_id,stop_ordinal,parcel_key,driver_id,request_key,receiver_name,signature_object,photo_object,signature_sha256,photo_sha256,verified_at)
select e,i,'J'||i,'00000000-0000-0000-0000-000000000206',k,'Ficticio '||i,'own-fleet/'||e||'/'||i||'/'||k||'/signature.png','own-fleet/'||e||'/'||i||'/'||k||'/photo.jpg',sha256(convert_to('synthetic-signature-'||i,'UTF8')),sha256(convert_to('synthetic-photo-'||i,'UTF8')),clock_timestamp()
from (select current_setting('fixture.exec_day')::uuid e,i,gen_random_uuid() k from generate_series(1,12)i) q;
-- Driver can use a known exact receipt id but cannot list private proof metadata.
select set_config('fixture.exec_receipts',(select jsonb_object_agg(stop_ordinal,id)::text from app_private.tuktuk_own_fleet_verified_receipts_v1 where execution_id=current_setting('fixture.exec_day')::uuid),false);
set role authenticated;
do $$declare e uuid:=current_setting('fixture.exec_day')::uuid;receipts jsonb:=current_setting('fixture.exec_receipts')::jsonb;i integer;id uuid;k uuid;readback jsonb;begin
 begin perform public.tuktuk_fleet_record_outcome_v1(e,1,gen_random_uuid(),'delivered',null,null,(receipts->>'2')::uuid,null,true);raise exception 'wrong stop receipt accepted';exception when invalid_parameter_value then null;end;
 for i in 1..12 loop
 k:=gen_random_uuid();id:=public.tuktuk_fleet_record_outcome_v1(e,i,k,'delivered',null,null,(receipts->>i::text)::uuid,null,true);
 if public.tuktuk_fleet_record_outcome_v1(e,i,k,'delivered',null,null,(receipts->>i::text)::uuid,null,true)<>id then raise exception 'delivery retry';end if;
 end loop;
 perform public.tuktuk_fleet_record_outcome_v1(e,12,gen_random_uuid(),'not_performed','not_performed','Corrección de la entrega ficticia 12',null,id,true);
 begin perform public.tuktuk_fleet_record_outcome_v1(e,12,gen_random_uuid(),'incident','client_absent','Repetición inválida',null,id,true);raise exception 'correction fork';exception when invalid_parameter_value then null;end;
 readback:=public.tuktuk_fleet_driver_day_read_v1(e);
 if readback->>'delivered'<>'11' or readback->>'not_performed'<>'1' or readback->>'pending'<>'3' or readback->>'incidents'<>'0' then raise exception 'seed 11/1/3';end if;
 begin perform public.tuktuk_fleet_close_day_v1(e,gen_random_uuid(),null,true);raise exception 'incomplete close without reason';exception when invalid_parameter_value then null;end;
end $$;
reset role;
\echo PASS durable day setup; 11 performed, one corrected, three pending; closed in concurrent reconnect test.
