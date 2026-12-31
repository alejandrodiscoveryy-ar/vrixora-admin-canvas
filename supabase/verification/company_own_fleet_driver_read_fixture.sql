\set ON_ERROR_STOP on
\set own_fleet_driver_reads 1
\ir company_own_fleet_execution_fixture.sql
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000206',false);
do $$declare e uuid:=current_setting('fixture.exec_day')::uuid;x jsonb;y jsonb;z jsonb;begin
 x:=public.tuktuk_fleet_driver_list_days_v1(20);
 if not exists(select 1 from jsonb_array_elements(x) j where j->>'execution_id'=e::text and j->>'state'='started') then raise exception 'open day absent';end if;
 y:=public.tuktuk_fleet_driver_itinerary_v1(e);
 if y->>'route_source'<>'reviewed_road_estimate' or y->'actual_distance_m' is distinct from 'null'::jsonb or jsonb_array_length(y->'stops')<>15 or jsonb_array_length(y->'blocks')<>4 or y->'stops'->11->>'status'<>'not_performed' or y->'stops'->12->>'status'<>'pending' or y->'stops'->12->>'distance_m'<>'1000' or y->'stops'->12->'point'->>'lat'<>'23.1' or y::text like '%50000000%' or y::text like '%recipient_name%' then raise exception 'working itinerary or privacy';end if;
 z:=public.tuktuk_fleet_driver_stop_card_v1(e,13);
 if z->>'recipient_name'<>'Persona ficticia 13' or z->>'phone'<>'50000000' or z->>'alternate_phone'<>'50000001' or z->>'address'<>'Esquina pública 13' or z->>'order_ref'<>'REF-13' or z->'package_count' is distinct from 'null'::jsonb or jsonb_array_length(z->'products')<>2 or z->'products'->0->>'quantity'<>'2' or z->>'contents_recorded'<>'true' then raise exception 'exact private products and contact';end if;
 begin perform public.tuktuk_fleet_driver_stop_card_v1(e,16);raise exception 'unassigned ordinal';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000204',false);
do $$declare e uuid:=current_setting('fixture.exec_day')::uuid;begin
 begin perform public.tuktuk_fleet_driver_itinerary_v1(e);raise exception 'foreign itinerary';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_fleet_driver_stop_card_v1(e,13);raise exception 'foreign contact';exception when insufficient_privilege then null;end;
end $$;
reset role;
select set_config('fixture.exec_batch',(select batch_id::text from app_private.tuktuk_own_fleet_execution_days_v1 where id=current_setting('fixture.exec_day')::uuid),false);
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000202',false);
do $$declare p uuid:=current_setting('fixture.p')::uuid;o uuid:=current_setting('fixture.a')::uuid;b uuid:=current_setting('fixture.exec_batch')::uuid;d uuid:=current_setting('fixture.exec_draft')::uuid;routes jsonb;begin
 select jsonb_build_array(jsonb_build_object('category','triciclo','vehicle_id','00000000-0000-0000-0000-000000000503','parcel_keys',jsonb_agg('J'||i order by i))) into routes from generate_series(1,15)i;
 begin perform app_private.tuktuk_own_fleet_save_draft_v1(p,o,b,d,gen_random_uuid(),'Otro origen',timezone('America/Havana',now())::date+time '08:00',routes);raise exception 'started batch superseded';exception when invalid_parameter_value then if sqlerrm not like '%BATCH_EXECUTED_REPROGRAM_REQUIRED%' then raise;end if;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000206',false);
do $$declare e uuid:=current_setting('fixture.exec_day')::uuid;x jsonb;begin
 perform public.tuktuk_fleet_close_day_v1(e,gen_random_uuid(),'Fin de jornada',true);
 x:=public.tuktuk_fleet_driver_list_days_v1(20);
 if not exists(select 1 from jsonb_array_elements(x) j where j->>'execution_id'=e::text and j->>'state'='closed_incomplete' and j->>'delivered'='11' and j->>'not_performed'='4') or x::text like '%50000000%' or x::text like '%Persona ficticia%' then raise exception 'closed summary';end if;
 begin perform public.tuktuk_fleet_driver_itinerary_v1(e);raise exception 'closed GPS details retained';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_fleet_driver_stop_card_v1(e,13);raise exception 'closed contact retained';exception when insufficient_privilege then null;end;
end $$;
reset role;
do $$begin
 if (select count(*) from app_private.tuktuk_own_fleet_draft_revisions_v1 where batch_id=current_setting('fixture.exec_batch')::uuid)<>1 then raise exception 'unexpected superseded draft';end if;
end $$;
\echo PASS assigned day before start, scoped itinerary and exact 2-product contact while open; 11/4 closed history redacted, batch freeze preserved.
