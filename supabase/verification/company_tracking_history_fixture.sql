\set ON_ERROR_STOP on
\ir company_own_fleet_install_lots_fixture.sql
reset role;
\ir company_tracking_history_fixture_support.sql
\ir ../../docs/security/tuktuk-company-tracking-history-v1-candidate.sql
do $$declare p uuid:=public.fixture_id(100);c uuid:=public.fixture_id(200);j uuid:=public.fixture_id(90001);other uuid:=public.fixture_id(90002);day date:=(now() at time zone 'America/Havana')::date;x jsonb;row jsonb;
begin
 insert into app_private.tuktuk_company_manual_journals_v1(id,project_id,company_id,driver_user_id,service_date,created_at,assigned) values(j,p,c,public.fixture_id(999),date '2026-12-30',now(),15),(other,p,public.fixture_id(201),public.fixture_id(999),date '2026-12-30',now(),15);
 insert into app_private.tuktuk_company_manual_journal_revisions_v1(journal_id,version,closed,delivered,not_performed) values(j,1,true,11,4),(other,1,true,15,0);
 insert into app_private.tuktuk_company_owner_preview_stops_v1 select p,public.fixture_id(999),n,now()+interval '1 day' from generate_series(1,15)n;
 perform set_config('fixture.actor',public.fixture_id(999)::text,false);
 x:=app_private.admin_tuktuk_company_tracking_history_v1(p,c,date '2026-12-30');
 select z into row from jsonb_array_elements(x->'routes') z where z->>'id'=j::text;
 if row->>'delivered'<>'11' or row->>'not_performed'<>'4' or row->>'assigned'<>'15' or row->>'state'<>'completed' or row->'gps'<>'null'::jsonb or row->'geometry'<>'[]'::jsonb or x->>'owner_reference_available'<>'true' then raise exception 'history manual %',x;end if;
 if exists(select 1 from jsonb_array_elements(x->'routes') z where z->>'company_id'<>c::text) then raise exception 'tenant leak %',x;end if;
 x:=app_private.admin_tuktuk_company_tracking_history_v1(p,public.fixture_id(201),date '2026-12-30');
 if x->>'owner_reference_available'<>'false' then raise exception 'unrelated reference';end if;
 x:=app_private.admin_tuktuk_company_tracking_history_v1(p,c,day);
 if exists(select 1 from jsonb_array_elements(x->'routes') z where z->'gps'<>'null'::jsonb) then raise exception 'live GPS leaked to history';end if;
 begin perform app_private.admin_tuktuk_company_tracking_history_v1(p,null,day);raise exception 'global history allowed';exception when insufficient_privilege then null;end;
 begin perform app_private.admin_tuktuk_company_tracking_history_v1(p,c,day+1);raise exception 'future allowed';exception when insufficient_privilege then null;end;
 perform set_config('fixture.actor',public.fixture_id(998)::text,false);
 begin perform app_private.admin_tuktuk_company_tracking_history_v1(p,c,day);raise exception 'nonadmin access';exception when insufficient_privilege then null;end;
 if has_function_privilege('anon','public.admin_tuktuk_company_tracking_history_v1(uuid,uuid,date)','EXECUTE') or has_function_privilege('service_role','public.admin_tuktuk_company_tracking_history_v1(uuid,uuid,date)','EXECUTE') or has_function_privilege('authenticated','app_private.tuktuk_own_fleet_history_projection_v1(uuid,uuid,date)','EXECUTE') then raise exception 'history grant leak';end if;
end $$;
\echo PASS history exact installed own chain, manual outcomes, owner-only reference, no GPS or cross-company exposure.
