-- SOURCE ONLY, independent driver release AFTER the exact itinerary v4 schema.
-- Authorizes only the existing exact driver/route/offer/occupancy verifier.
-- No new assignment, dispatch, active vehicle, GPS, wallet or job permissions.
begin;
do $$declare t regclass;begin
 foreach t in array array[
 'app_private.tuktuk_company_intake_content_batches_v4','app_private.tuktuk_company_intake_contents_v4',
 'app_private.tuktuk_company_intake_v4_materializations','app_private.tuktuk_company_execution_links',
 'app_private.tuktuk_company_private_offer_events_v2','app_private.tuktuk_company_direct_events_v3',
 'app_private.tuktuk_company_route_occupancies_v3']::regclass[] loop
  if not exists(select 1 from pg_class where oid=t and relrowsecurity)
   or has_table_privilege('authenticated',t,'SELECT,INSERT,UPDATE,DELETE') or has_table_privilege('anon',t,'SELECT,INSERT,UPDATE,DELETE')
   or has_table_privilege('service_role',t,'SELECT,INSERT,UPDATE,DELETE')
   then raise exception 'UNSAFE_COMPANY_DRIVER_BOUNDARY';end if;
 end loop;
end $$;
grant execute on function app_private.tuktuk_company_direct_itinerary_with_contents_v4(uuid),public.driver_get_tuktuk_company_itinerary_v4(uuid) to authenticated;
do $$declare f regprocedure;begin
 foreach f in array array['app_private.tuktuk_company_direct_itinerary_with_contents_v4(uuid)','public.driver_get_tuktuk_company_itinerary_v4(uuid)']::regprocedure[] loop
  if not has_function_privilege('authenticated',f,'EXECUTE') or has_function_privilege('anon',f,'EXECUTE') or has_function_privilege('service_role',f,'EXECUTE') then raise exception 'UNSAFE_COMPANY_DRIVER_RPC';end if;
 end loop;
 if has_function_privilege('authenticated','app_private.tuktuk_company_require_execution(uuid,uuid,boolean)','EXECUTE')
 or has_function_privilege('authenticated','app_private.tuktuk_company_intake_contents_projection_v4(uuid,uuid,uuid)','EXECUTE')
 then raise exception 'UNSAFE_COMPANY_DRIVER_BYPASS';end if;
end $$;
commit;
