\set ON_ERROR_STOP on
\ir company_own_fleet_tracking_fixture.sql
reset role;
\ir company_tracking_history_fixture_support.sql
create function app_private.tuktuk_company_tracking_core_v1(uuid,uuid,date) returns jsonb language sql stable as $$select '{"routes":[],"truncated":false}'::jsonb$$;
\ir ../../docs/security/tuktuk-company-tracking-history-v1-candidate.sql
do $$declare p uuid:=public.fixture_id(100);c uuid:=public.fixture_id(200);day date:=(now() at time zone 'America/Havana')::date;x jsonb;
begin
 perform set_config('fixture.actor',public.fixture_id(999)::text,false);
 update app_private.tuktuk_own_fleet_entitlements_v1 set enabled=true;
 x:=app_private.admin_tuktuk_company_tracking_history_v1(p,c,day-1);
 if jsonb_array_length(x->'routes')=0 or exists(select 1 from jsonb_array_elements(x->'routes') z where z->>'mode'<>'own' or z->>'company_id'<>c::text or z->'gps'<>'null'::jsonb or jsonb_array_length(z->'stops')<>2) then raise exception 'own historical projection %',x;end if;
end $$;
\echo PASS own fleet historical planned/order points without GPS.
