\set ON_ERROR_STOP on
\ir company_own_fleet_intake_draft_fixture.sql
\ir ../../docs/security/tuktuk-company-own-fleet-order-contents-v2-candidate.sql
do $$declare f record;r text;begin
 for f in select p.oid from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname in ('app_private','public') and p.proname in ('tuktuk_own_fleet_submit_order_batch_v2','tuktuk_own_fleet_order_contents_read_v2','tuktuk_fleet_submit_order_batch_v2','tuktuk_fleet_order_contents_read_v2') loop
  foreach r in array array['anon','authenticated','service_role'] loop if has_function_privilege(r,f.oid,'EXECUTE') then raise exception 'candidate ACL';end if;end loop;
 end loop;
 if not (select bool_and(relrowsecurity) from pg_class where oid in ('app_private.tuktuk_own_fleet_order_contents_v2'::regclass,'app_private.tuktuk_own_fleet_order_content_batches_v2'::regclass)) then raise exception 'RLS';end if;
end $$;
grant execute on function public.tuktuk_fleet_submit_order_batch_v2(uuid,uuid,uuid,jsonb,jsonb),public.tuktuk_fleet_order_contents_read_v2(uuid,uuid,uuid),app_private.tuktuk_own_fleet_submit_order_batch_v2(uuid,uuid,uuid,jsonb,jsonb),app_private.tuktuk_own_fleet_order_contents_read_v2(uuid,uuid,uuid) to authenticated;
-- Restore test tenant after earlier fixture exercised disabled entitlement.
update app_private.tuktuk_own_fleet_entitlements_v1 set enabled=true,enabled_at=now(),enabled_by='00000000-0000-0000-0000-000000000201' where org_id=current_setting('fixture.a')::uuid;
grant execute on function app_private.tuktuk_own_fleet_list_batches_v1(uuid,uuid,integer),app_private.tuktuk_own_fleet_batch_details_v1(uuid,uuid,uuid) to authenticated;
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000202',false);
select set_config('fixture.contents','[{"parcel_key":"one","order_ref":"F1","package_count":2,"products":[{"name":"Producto A","quantity":"2.5","unit":"kg"},{"name":"Producto B","quantity":"1","unit":"unidad"}]},{"parcel_key":"two","order_ref":"F2","package_count":null,"products":[{"name":"Producto C","quantity":null,"unit":null}]},{"parcel_key":"three","order_ref":null,"package_count":1,"products":[]}]',false);
do $$declare p uuid:=current_setting('fixture.p')::uuid;a uuid:=current_setting('fixture.a')::uuid;b uuid:=current_setting('fixture.b')::uuid;k uuid:='00000000-0000-0000-0000-000000000A01';d jsonb:=current_setting('fixture.deliveries')::jsonb;c jsonb:=current_setting('fixture.contents')::jsonb;bid uuid;initial integer;detail jsonb;begin
 initial:=jsonb_array_length(app_private.tuktuk_own_fleet_list_batches_v1(p,a));
 begin perform public.tuktuk_fleet_submit_order_batch_v2(p,a,gen_random_uuid(),d,c-2);raise exception 'missing order accepted';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_fleet_submit_order_batch_v2(p,a,gen_random_uuid(),d,jsonb_set(c,'{1,parcel_key}','"one"'));raise exception 'duplicate delivery accepted';exception when unique_violation then null;end;
 begin perform public.tuktuk_fleet_submit_order_batch_v2(p,a,gen_random_uuid(),d,jsonb_set(c,'{1,order_ref}','"F1"'));raise exception 'duplicate order accepted';exception when unique_violation then null;end;
 begin perform public.tuktuk_fleet_submit_order_batch_v2(p,a,gen_random_uuid(),d,jsonb_set(c,'{0,products,0,quantity}','"0"'));raise exception 'invalid quantity accepted';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_fleet_submit_order_batch_v2(p,a,gen_random_uuid(),d,jsonb_set(c,'{1,parcel_key}','"foreign"'));raise exception 'foreign parcel accepted';exception when foreign_key_violation then null;end;
 begin perform public.tuktuk_fleet_submit_order_batch_v2(p,a,'00000000-0000-0000-0000-000000000601',d,c);raise exception 'legacy batch replaced';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_fleet_submit_order_batch_v2(p,b,k,d,c);raise exception 'foreign tenant';exception when insufficient_privilege then null;end;
 if jsonb_array_length(app_private.tuktuk_own_fleet_list_batches_v1(p,a))<>initial then raise exception 'partial batch';end if;
 bid:=public.tuktuk_fleet_submit_order_batch_v2(p,a,k,d,c);
 if public.tuktuk_fleet_submit_order_batch_v2(p,a,k,d,c)<>bid then raise exception 'retry';end if;
 begin perform public.tuktuk_fleet_submit_order_batch_v2(p,a,k,d,jsonb_set(c,'{0,package_count}','3'));raise exception 'changed contents accepted';exception when invalid_parameter_value then null;end;
 detail:=public.tuktuk_fleet_order_contents_read_v2(p,a,bid);
 if jsonb_array_length(detail)<>3 or detail->0->>'package_count'<>'2' or jsonb_array_length(detail->0->'products')<>2 or detail->2->>'package_count' is not null then raise exception 'order readback';end if;
 if jsonb_array_length(app_private.tuktuk_own_fleet_batch_details_v1(p,a,bid))<>3 then raise exception 'product lines grew stops';end if;
 perform set_config('fixture.order_batch_v2',bid::text,false);
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000204',false);
do $$begin
 begin perform public.tuktuk_fleet_order_contents_read_v2(current_setting('fixture.p')::uuid,current_setting('fixture.a')::uuid,current_setting('fixture.order_batch_v2')::uuid);raise exception 'unassigned driver reads content';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000205',false);
do $$begin
 begin perform public.tuktuk_fleet_order_contents_read_v2(current_setting('fixture.p')::uuid,current_setting('fixture.a')::uuid,current_setting('fixture.order_batch_v2')::uuid);raise exception 'other company reads content';exception when insufficient_privilege then null;end;
end $$;
reset role;
do $$begin
 if (select count(*) from app_private.tuktuk_own_fleet_order_content_batches_v2)<>1 or (select count(*) from app_private.tuktuk_own_fleet_order_contents_v2)<>3 then raise exception 'side effect';end if;
 begin update app_private.tuktuk_own_fleet_order_contents_v2 set package_count=10;raise exception 'mutable content';exception when object_not_in_prerequisite_state then null;end;
end $$;
\echo PASS own fleet contents preserved with exact three delivery orders and atomic rollback, authorization and immutability.
