\set ON_ERROR_STOP on
\ir company_tracking_history_fixture.sql
reset role;
\ir company_tracking_stop_detail_fixture_support.sql
update app_private.tuktuk_company_geocode_batches g set plan_id=f.plan_id from app_private.tuktuk_company_route_proofs f where f.batch_id=g.id;
update app_private.tuktuk_company_route_proof_routes r set order_id=f.order_id,plan_id=f.plan_id,batch_id=f.batch_id from app_private.tuktuk_company_route_proofs f where f.id=r.proof_id;
update app_private.tuktuk_company_route_proof_stops s set order_id=f.order_id,plan_id=f.plan_id from app_private.tuktuk_company_route_proofs f where f.id=s.proof_id;
update app_private.tuktuk_company_geocode_parcels g set plan_id=f.plan_id from app_private.tuktuk_company_route_proofs f where f.batch_id=g.batch_id;
insert into public.tuktuk_company_parcels(id,company_id,project_id,order_id,recipient_name,address,phone,alternate_phone,reference)
 select parcel_id,company_id,project_id,order_id,'Destinatario '||parcel_id::text,'Dirección ficticia','+5300000000','PRIVATE_ALTERNATE','PRIVATE_REFERENCE' from app_private.tuktuk_company_route_proof_stops;
\ir ../../docs/security/tuktuk-company-tracking-stop-detail-v1-candidate.sql
do $$declare p uuid:=public.fixture_id(100);c uuid:=public.fixture_id(200);e uuid:=public.fixture_id(1001);day date:=(now() at time zone 'America/Havana')::date;x jsonb;
begin
 perform set_config('fixture.actor',public.fixture_id(999)::text,false);
 x:=public.admin_tuktuk_company_tracking_stop_detail_v1(p,c,e,1,day);
 if x is null or x->>'company_id'<>c::text or x->>'execution_id'<>e::text or x->>'ordinal'<>'1' or x->>'recipient'<>'Destinatario '||public.fixture_id(1011)::text or x->>'address'<>'Dirección ficticia' or x->>'phone'<>'+5300000000' or x->>'status'<>'delivered' or x ? 'alternate_phone' or x ? 'reference' or (select count(*) from jsonb_object_keys(x))<>7 then raise exception 'invalid direct stop %',x;end if;
 if public.admin_tuktuk_company_tracking_stop_detail_v1(p,public.fixture_id(201),e,1,day) is not null or public.admin_tuktuk_company_tracking_stop_detail_v1(p,c,public.fixture_id(3001),1,day) is not null then raise exception 'tenant leak';end if;
 if public.admin_tuktuk_company_tracking_stop_detail_v1(p,c,e,2,day) is not null or public.admin_tuktuk_company_tracking_stop_detail_v1(p,c,e,1,day-1) is not null or public.admin_tuktuk_company_tracking_stop_detail_v1(p,c,public.fixture_id(90001),1,date '2026-12-30') is not null then raise exception 'unprojected stop exposed';end if;
 update public.tuktuk_company_route_plans set depart_at=depart_at-interval '1 day' where id=public.fixture_id(1004);
 x:=public.admin_tuktuk_company_tracking_stop_detail_v1(p,c,e,1,day-1);
 if x is null or x->>'status'<>'delivered' or public.admin_tuktuk_company_tracking_stop_detail_v1(p,c,e,1,day) is not null then raise exception 'historical detail date';end if;
 update app_private.tuktuk_company_geocode_parcels set plan_id=public.fixture_id(99999) where parcel_id=public.fixture_id(1011);
 if public.admin_tuktuk_company_tracking_stop_detail_v1(p,c,e,1,day-1) is not null then raise exception 'mismatched geocode proof accepted';end if;
 begin perform public.admin_tuktuk_company_tracking_stop_detail_v1(p,null,e,1,day);raise exception 'global detail allowed';exception when insufficient_privilege then null;end;
 begin perform public.admin_tuktuk_company_tracking_stop_detail_v1(p,c,e,1,day+1);raise exception 'future detail allowed';exception when insufficient_privilege then null;end;
 begin perform public.admin_tuktuk_company_tracking_stop_detail_v1(p,c,e,0,day);raise exception 'invalid ordinal allowed';exception when insufficient_privilege then null;end;
 begin perform public.admin_tuktuk_company_tracking_stop_detail_v1(public.fixture_id(101),c,e,1,day);raise exception 'wrong project allowed';exception when insufficient_privilege then null;end;
 perform set_config('fixture.actor',public.fixture_id(998)::text,false);
 begin perform public.admin_tuktuk_company_tracking_stop_detail_v1(p,c,e,1,day);raise exception 'nonadmin allowed';exception when insufficient_privilege then null;end;
 perform set_config('fixture.actor','',false);
 begin perform public.admin_tuktuk_company_tracking_stop_detail_v1(p,c,e,1,day);raise exception 'missing actor allowed';exception when insufficient_privilege then null;end;
 if has_function_privilege('anon','public.admin_tuktuk_company_tracking_stop_detail_v1(uuid,uuid,uuid,integer,date)','EXECUTE') or has_function_privilege('service_role','public.admin_tuktuk_company_tracking_stop_detail_v1(uuid,uuid,uuid,integer,date)','EXECUTE') or has_function_privilege('anon','app_private.admin_tuktuk_company_tracking_stop_detail_v1(uuid,uuid,uuid,integer,date)','EXECUTE') or not has_function_privilege('authenticated','public.admin_tuktuk_company_tracking_stop_detail_v1(uuid,uuid,uuid,integer,date)','EXECUTE') then raise exception 'detail grant leak';end if;
end $$;
\echo PASS private direct stop details, exact chain/date/tenant, manual reference excluded.
