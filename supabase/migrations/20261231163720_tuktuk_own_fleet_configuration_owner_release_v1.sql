-- SOURCE ONLY: a separate explicitly authorized owner configuration release.
-- All fourteen functions below already validate the authenticated project owner
-- plus marketplace.manage, exact project and entity scope. No data changes;
-- does not grant company membership, staff role, entitlement, policy, GPS, or operation.
begin;
grant execute on function
 public.tuktuk_fleet_config_read_v1(uuid,uuid),
 app_private.tuktuk_own_fleet_config_read_v1(uuid,uuid),
 public.tuktuk_fleet_config_change_v1(uuid,uuid,uuid,text,uuid,integer,text,text,text,uuid,boolean),
 app_private.tuktuk_own_fleet_config_change_v1(uuid,uuid,uuid,text,uuid,integer,text,text,text,uuid,boolean),
 public.tuktuk_fleet_prepare_org_v1(uuid,uuid,text,uuid),
 app_private.tuktuk_logistics_prepare_org_v1(uuid,uuid,text,uuid),
 public.tuktuk_fleet_prepare_staff_v1(uuid,uuid,text,text),
 app_private.tuktuk_own_fleet_prepare_staff_email_v1(uuid,uuid,text,text),
 public.tuktuk_fleet_prepare_vehicle_v1(uuid,uuid,text,text,bigint,integer,integer,integer),
 app_private.tuktuk_own_fleet_prepare_vehicle_v1(uuid,uuid,text,text,bigint,integer,integer,integer),
 public.tuktuk_fleet_physical_lookup_v1(uuid,uuid,uuid,text),
 app_private.tuktuk_own_fleet_physical_lookup_v1(uuid,uuid,uuid,text),
 public.tuktuk_fleet_prepare_physical_identity_v1(uuid,uuid,uuid,uuid,text,text,boolean),
 app_private.tuktuk_own_fleet_prepare_physical_identity_v1(uuid,uuid,uuid,uuid,text,text,boolean)
 to authenticated;
commit;
