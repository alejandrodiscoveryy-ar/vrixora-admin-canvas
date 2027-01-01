\set ON_ERROR_STOP on
\ir company_tracking_history_own_fixture.sql
reset role;
\ir company_tracking_stop_detail_fixture_support.sql
insert into app_private.tuktuk_own_fleet_parcels_v1(batch_id,org_id,project_id,parcel_key,recipient_name,address,phone,alternate_phone,reference)
 select distinct d.batch_id,d.org_id,d.project_id,k.parcel_key,'Destinatario '||k.parcel_key,'Dirección ficticia',case when k.parcel_key='P2' then null else '+5300000001' end,'PRIVATE_ALTERNATE','PRIVATE_REFERENCE'
 from app_private.tuktuk_own_fleet_execution_days_v1 d cross join (values('P1'),('P2')) k(parcel_key);
\ir ../../docs/security/tuktuk-company-tracking-stop-detail-v1-candidate.sql
do $$declare p uuid:=public.fixture_id(100);c uuid:=public.fixture_id(200);e uuid:=public.fixture_id(3001);day date:=(now() at time zone 'America/Havana')::date-1;x jsonb;
begin
 perform set_config('fixture.actor',public.fixture_id(999)::text,false);
 x:=public.admin_tuktuk_company_tracking_stop_detail_v1(p,c,e,1,day);
 if x is null or x->>'company_id'<>c::text or x->>'execution_id'<>e::text or x->>'ordinal'<>'1' or x->>'recipient'<>'Destinatario P1' or x->>'address'<>'Dirección ficticia' or x->>'phone'<>'+5300000001' or x->>'status'<>'delivered' or (select count(*) from jsonb_object_keys(x))<>7 then raise exception 'invalid own stop %',x;end if;
 x:=public.admin_tuktuk_company_tracking_stop_detail_v1(p,c,e,2,day);
 if x is null or x->'phone'<>'null'::jsonb or x->>'status'<>'pending' then raise exception 'null phone/status altered %',x;end if;
 if public.admin_tuktuk_company_tracking_stop_detail_v1(p,public.fixture_id(201),e,1,day) is not null or public.admin_tuktuk_company_tracking_stop_detail_v1(p,c,e,1,day+1) is not null or public.admin_tuktuk_company_tracking_stop_detail_v1(p,c,e,3,day) is not null then raise exception 'unprojected own stop';end if;
 update app_private.tuktuk_own_fleet_location_reviews_v1 set points=points#-'{parcels,P2}' where id=public.fixture_id(3005);
 if public.admin_tuktuk_company_tracking_stop_detail_v1(p,c,e,1,day) is not null then raise exception 'incomplete route map accepted';end if;
 perform set_config('fixture.actor',public.fixture_id(998)::text,false);
 begin perform public.admin_tuktuk_company_tracking_stop_detail_v1(p,c,e,1,day);raise exception 'own nonadmin allowed';exception when insufficient_privilege then null;end;
end $$;
\echo PASS private own historical details, exact plan/outcome chain, tenant, nullable phone.
