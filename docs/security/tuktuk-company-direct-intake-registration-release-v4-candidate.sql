-- SOURCE ONLY, separate release after exact direct-intake-contents-v4 schema.
-- This makes request registration/readback callable only by authenticated actors.
-- Existing verified company access pilot, tenant membership and intake policy
-- gates remain mandatory. No account, policy, invitation or business row changes.
-- No quotation, materialization, selection, dispatch, GPS, wallet or driver release.
begin;
do $$declare t regclass;begin
 foreach t in array array[
  'app_private.tuktuk_company_intakes_v3','app_private.tuktuk_company_intake_parcels_v3',
  'app_private.tuktuk_company_intake_content_batches_v4','app_private.tuktuk_company_intake_contents_v4',
  'app_private.tuktuk_company_access_pilots','app_private.tuktuk_company_intake_policy_v3']::regclass[] loop
  if not exists(select 1 from pg_class where oid=t and relrowsecurity)
   or has_table_privilege('authenticated',t,'SELECT,INSERT,UPDATE,DELETE')
   or has_table_privilege('anon',t,'SELECT,INSERT,UPDATE,DELETE')
   or has_table_privilege('service_role',t,'SELECT,INSERT,UPDATE,DELETE')
  then raise exception 'UNSAFE_COMPANY_INTAKE_BOUNDARY';end if;
 end loop;
end $$;
grant execute on function
 app_private.tuktuk_company_portal_intake_list_v3(uuid,integer),
 public.tuktuk_company_portal_intake_list_v3(uuid,integer),
 app_private.tuktuk_company_portal_intake_submit_v4(uuid,uuid,jsonb,jsonb,integer),
 public.tuktuk_company_portal_intake_submit_v4(uuid,uuid,jsonb,jsonb,integer),
 app_private.tuktuk_company_portal_intake_contents_v4(uuid,uuid),
 public.tuktuk_company_portal_intake_contents_v4(uuid,uuid),
 app_private.tuktuk_company_admin_intake_contents_v4(uuid,uuid),
 public.admin_tuktuk_company_intake_contents_v4(uuid,uuid)
to authenticated;
-- No table grants, no ownership changes, no internal generic projection grants.
do $$declare f regprocedure;begin
 foreach f in array array[
  'app_private.tuktuk_company_portal_intake_list_v3(uuid,integer)','public.tuktuk_company_portal_intake_list_v3(uuid,integer)',
  'app_private.tuktuk_company_portal_intake_submit_v4(uuid,uuid,jsonb,jsonb,integer)','public.tuktuk_company_portal_intake_submit_v4(uuid,uuid,jsonb,jsonb,integer)',
  'app_private.tuktuk_company_portal_intake_contents_v4(uuid,uuid)','public.tuktuk_company_portal_intake_contents_v4(uuid,uuid)',
  'app_private.tuktuk_company_admin_intake_contents_v4(uuid,uuid)','public.admin_tuktuk_company_intake_contents_v4(uuid,uuid)']::regprocedure[] loop
  if not has_function_privilege('authenticated',f,'EXECUTE') or has_function_privilege('anon',f,'EXECUTE') or has_function_privilege('service_role',f,'EXECUTE')
   then raise exception 'UNSAFE_COMPANY_INTAKE_RPC';end if;
 end loop;
 if has_function_privilege('authenticated','app_private.tuktuk_company_intake_contents_projection_v4(uuid,uuid,uuid)','EXECUTE')
 or has_function_privilege('authenticated','public.tuktuk_company_portal_intake_submit_v3(uuid,uuid,jsonb)','EXECUTE')
 or has_function_privilege('authenticated','app_private.tuktuk_company_submit_intake_v3(uuid,uuid,jsonb)','EXECUTE')
 then raise exception 'UNSAFE_COMPANY_INTAKE_BYPASS';end if;
end $$;
commit;
