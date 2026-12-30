\set ON_ERROR_STOP on
\ir company_own_fleet_intake_draft_fixture.sql
-- Exact real Auth identity columns needed by adapter (verified in source schema).
create table auth.identities(user_id uuid not null references auth.users(id),provider text not null);
insert into auth.identities values('00000000-0000-0000-0000-000000000202','google'),('00000000-0000-0000-0000-000000000203','google');
\ir ../../docs/security/tuktuk-company-own-fleet-adapters-candidate.sql
do $$declare f record;role_name text;n int:=0;begin
 for f in select p.oid,p.prosecdef,p.proconfig,n.nspname,p.proname from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.proname like 'tuktuk_fleet_%_v1' loop
  n:=n+1;
  if f.prosecdef or f.proconfig is null then raise exception 'RPC not invoker/pinned';end if;
  foreach role_name in array array['anon','authenticated','service_role'] loop if has_function_privilege(role_name,f.oid,'EXECUTE') then raise exception 'candidate RPC already executable';end if;end loop;
 end loop;
 if n<>14 then raise exception 'RPC count %',n;end if;
end $$;
-- Only fixture temporarily grants exact adapter functions and private delegates.
do $$declare f record;begin
 for f in select p.oid::regprocedure as signature from pg_proc p join pg_namespace n on n.oid=p.pronamespace where
 (n.nspname='public' and p.proname like 'tuktuk_fleet_%_v1') or
 (n.nspname='app_private' and p.proname=any(array['tuktuk_own_fleet_admin_orgs_v1','tuktuk_own_fleet_admin_detail_v1','tuktuk_logistics_prepare_org_v1','tuktuk_own_fleet_prepare_staff_email_v1','tuktuk_own_fleet_prepare_vehicle_v1','tuktuk_own_fleet_contexts_v1','tuktuk_own_fleet_context_v1','tuktuk_own_fleet_roster_v1','tuktuk_own_fleet_list_batches_v1','tuktuk_own_fleet_batch_details_v1','tuktuk_own_fleet_latest_draft_v1','tuktuk_own_fleet_submit_batch_v1','tuktuk_own_fleet_save_draft_v1','tuktuk_own_fleet_transport_choices_v1']))
 loop execute format('grant execute on function %s to authenticated',f.signature);end loop;end $$;
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
do $$declare p uuid:=current_setting('fixture.p')::uuid;c uuid;v uuid;begin
 if jsonb_array_length(public.tuktuk_fleet_admin_orgs_v1(p,100))<>2 or jsonb_array_length(public.tuktuk_fleet_transport_choices_v1(p))<>1 then raise exception 'owner list';end if;
 if public.tuktuk_fleet_contexts_v1(p)<>'[]'::jsonb then raise exception 'owner tenant context';end if;
 c:=public.tuktuk_fleet_prepare_org_v1(p,'00000000-0000-0000-0000-000000000300',null,'00000000-0000-0000-0000-000000000801');
 if public.tuktuk_fleet_transport_choices_v1(p)<>'[]'::jsonb or not exists(select 1 from jsonb_array_elements(public.tuktuk_fleet_admin_orgs_v1(p,100)) r where (r->>'org_id')::uuid=c and r->>'own_fleet_enabled'='false') then raise exception 'link preparation';end if;
 if public.tuktuk_fleet_prepare_staff_v1(p,c,' MANAGER-A@example.test ','manager')<>'00000000-0000-0000-0000-000000000202'::uuid then raise exception 'Google prep';end if;
 begin perform public.tuktuk_fleet_prepare_staff_v1(p,c,'driver-a@example.test','driver');raise exception 'non-Google prepared';exception when invalid_parameter_value then null;end;
 v:=public.tuktuk_fleet_prepare_vehicle_v1(p,c,'Ficticio','triciclo',null,null,null,null);
 if public.tuktuk_fleet_admin_detail_v1(p,c)->>'staff_prepared'<>'1' or public.tuktuk_fleet_admin_detail_v1(p,c)->'vehicles'->0->>'id'<>v::text or public.tuktuk_fleet_admin_detail_v1(p,c)->'vehicles'->0->>'status'<>'prepared' then raise exception 'prepared detail';end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000202',false);
do $$declare p uuid:=current_setting('fixture.p')::uuid;begin
 if public.tuktuk_fleet_contexts_v1(p)<>'[]'::jsonb then raise exception 'disabled or prepared tenant disclosed';end if;
 begin perform public.tuktuk_fleet_admin_orgs_v1(p,100);raise exception 'manager admin list';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_fleet_transport_choices_v1(p);raise exception 'manager transport choices';exception when insufficient_privilege then null;end;
end $$;
reset role;
update app_private.tuktuk_own_fleet_entitlements_v1 set enabled=true,enabled_at=now(),enabled_by='00000000-0000-0000-0000-000000000201' where org_id=current_setting('fixture.a')::uuid;
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000202',false);
do $$declare p uuid:=current_setting('fixture.p')::uuid;a uuid:=current_setting('fixture.a')::uuid;b uuid:=current_setting('fixture.b')::uuid;bid uuid:=current_setting('fixture.batch')::uuid;begin
 if jsonb_array_length(public.tuktuk_fleet_contexts_v1(p))<>1 or public.tuktuk_fleet_contexts_v1(p)->0->>'org_id'<>a::text or public.tuktuk_fleet_context_v1(p,b) is not null then raise exception 'tenant discovery';end if;
 if jsonb_array_length(public.tuktuk_fleet_list_batches_v1(p,a,50))<>1 or jsonb_array_length(public.tuktuk_fleet_batch_details_v1(p,a,bid))<>3 or public.tuktuk_fleet_latest_draft_v1(p,a,bid)->>'revision'<>'2' then raise exception 'readback';end if;
 if jsonb_array_length(public.tuktuk_fleet_roster_v1(p,a,200))<>1 then raise exception 'prepared vehicle exposed';end if;
 begin perform public.tuktuk_fleet_batch_details_v1(p,b,bid);raise exception 'cross tenant';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_fleet_admin_detail_v1(p,a);raise exception 'manager admin detail';exception when insufficient_privilege then null;end;
 if public.tuktuk_fleet_submit_batch_v1(p,a,'00000000-0000-0000-0000-000000000601',current_setting('fixture.deliveries')::jsonb)<>bid then raise exception 'submit wrapper replay';end if;
 begin perform public.tuktuk_fleet_save_draft_v1(p,a,bid,null,gen_random_uuid(),'pickup',null,current_setting('fixture.routes')::jsonb);raise exception 'stale wrapper';exception when serialization_failure then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000204',false);
do $$declare p uuid:=current_setting('fixture.p')::uuid;a uuid:=current_setting('fixture.a')::uuid;begin
 if public.tuktuk_fleet_contexts_v1(p)->0->>'role'<>'driver' then raise exception 'driver context';end if;
 begin perform public.tuktuk_fleet_roster_v1(p,a,100);raise exception 'driver roster';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_fleet_list_batches_v1(p,a,50);raise exception 'driver batches';exception when insufficient_privilege then null;end;
end $$;
reset role;
do $$begin
 if (select count(*) from app_private.tuktuk_own_fleet_batches_v1)<>1 or (select count(*) from app_private.tuktuk_own_fleet_draft_revisions_v1)<>2 or exists(select 1 from public.tuktuk_company_memberships) or exists(select 1 from app_private.tuktuk_company_intakes_v3) then raise exception 'wrapper side effect';end if;
end $$;
\echo PASS: independent narrow invoker RPCs closed by default, exact owner and Google prep, scoped discovery, read/write and driver isolation.
