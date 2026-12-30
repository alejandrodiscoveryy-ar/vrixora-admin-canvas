\set ON_ERROR_STOP on
-- After all prior v2 selection fixture cases; no synthetic summary data used here.
\ir ../../docs/security/tuktuk-company-real-inbox-candidate.sql
reset role;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
do $$declare r jsonb;item jsonb;d jsonb;begin
 r:=app_private.tuktuk_company_admin_real_inbox('00000000-0000-0000-0000-000000000100',1,null,null);
 if r->>'candidate_only'<>'true' or jsonb_array_length(r->'requests')<>1 then raise exception 'expected one submitted request %',r;end if;
 item:=r->'requests'->0;
 if item->>'order_id'<>current_setting('vquote.order') or item->>'state'<>'selection_candidate' or item->>'approved_routes'<>'2' or item->>'selected_routes'<>'2' or item->>'revision_total_cup_cents'<>'1600600' then raise exception 'inbox mismatch %',item;end if;
 if item::text like '%phone%' or item::text like '%address%' or item::text like '%recipient%' or item::text like '%driver_id%' or item::text like '%commission%' then raise exception 'list exposed private route fields';end if;
 r:=app_private.tuktuk_company_admin_real_inbox('00000000-0000-0000-0000-000000000100',1,(item->>'submitted_at')::timestamptz,(item->>'order_id')::uuid);
 if jsonb_array_length(r->'requests')<>0 then raise exception 'keyset repeated request';end if;
 d:=app_private.tuktuk_company_admin_real_inbox_routes('00000000-0000-0000-0000-000000000100',current_setting('vquote.order')::uuid);
 if jsonb_array_length(d->'routes')<>2 or not exists(select 1 from jsonb_array_elements(d->'routes') x where x->>'selected_driver_id'='00000000-0000-0000-0000-000000000801' and x->>'selected_vehicle_id'='fixture-moto') or d::text like '%phone%' or d::text like '%address%' or d::text like '%geometry%' then raise exception 'route projection mismatch %',d;end if;
 begin perform app_private.tuktuk_company_admin_real_inbox('00000000-0000-0000-0000-000000000100',0,null,null);raise exception 'invalid capacity accepted';exception when invalid_parameter_value then null;end;
 begin perform app_private.tuktuk_company_admin_real_inbox('00000000-0000-0000-0000-000000000101',25,null,null);raise exception 'cross project allowed';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',false);
do $$begin
 begin perform app_private.tuktuk_company_admin_real_inbox('00000000-0000-0000-0000-000000000100',25,null,null);raise exception 'company read admin queue';exception when insufficient_privilege then null;end;
 begin perform app_private.tuktuk_company_admin_real_inbox_routes('00000000-0000-0000-0000-000000000100',current_setting('vquote.order')::uuid);raise exception 'company read admin routes';exception when insufficient_privilege then null;end;
 if has_function_privilege('authenticated','app_private.tuktuk_company_admin_real_inbox(uuid,integer,timestamptz,uuid)','execute') or has_function_privilege('authenticated','app_private.tuktuk_company_admin_real_inbox_routes(uuid,uuid)','execute') then raise exception 'premature grants';end if;
 if exists(select 1 from public.jobs) or exists(select 1 from public.job_assignments) or exists(select 1 from app_private.tuktuk_company_native_offers) or exists(select 1 from public.wallet_transactions) then raise exception 'read created operational effect';end if;
end $$;
\echo PASS: verified submission queue, admin isolation, state and selection projected, bounded cursor, no native writes.
