\set ON_ERROR_STOP on
-- Existing exact candidate chain and synthetic open day only.
\ir company_own_fleet_execution_fixture.sql
create schema if not exists storage;
create table if not exists storage.buckets(id text primary key,public boolean not null);
create table if not exists storage.objects(id uuid primary key,bucket_id text not null references storage.buckets(id),name text not null,metadata jsonb,unique(bucket_id,name));
insert into storage.buckets(id,public) values('marketplace-media',false) on conflict(id) do nothing;
alter table storage.objects enable row level security;
grant usage on schema storage to authenticated,anon;
grant select,insert,update,delete on storage.objects to authenticated,anon;
create policy fixture_broad_client on storage.objects for all to authenticated,anon using(true) with check(true);
\ir ../../docs/security/tuktuk-company-own-fleet-receipt-media-candidate.sql
do $$declare r text;f record;begin
 for f in select c.oid,c.relrowsecurity from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='app_private' and c.relname in ('tuktuk_own_fleet_receipt_intents_v1','tuktuk_own_fleet_receipt_assets_v1') loop
 if not f.relrowsecurity then raise exception 'receipt RLS';end if;
 foreach r in array array['anon','authenticated','service_role'] loop if has_table_privilege(r,f.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE') then raise exception 'receipt table grant';end if;end loop;end loop;
 for f in select p.oid from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname in ('public','app_private') and (p.proname like 'service_tuktuk_fleet_media_%' or p.proname like 'tuktuk_own_fleet_media_%' or p.proname in ('tuktuk_own_fleet_receipt_actor_allowed_v1','tuktuk_own_fleet_storage_matches_v1','tuktuk_own_fleet_record_outcome_core_v2')) loop
 foreach r in array array['anon','authenticated','service_role'] loop if has_function_privilege(r,f.oid,'EXECUTE') then raise exception 'receipt function grant';end if;end loop;end loop;
end $$;
grant execute on function public.service_tuktuk_fleet_media_prepare_v1(uuid,uuid,integer,uuid),app_private.tuktuk_own_fleet_media_prepare_v1(uuid,uuid,integer,uuid),
 public.service_tuktuk_fleet_media_verify_v1(uuid,uuid,text,uuid,text,integer,text),app_private.tuktuk_own_fleet_media_verify_v1(uuid,uuid,text,uuid,text,integer,text),
 public.service_tuktuk_fleet_media_inspect_v1(uuid,uuid,integer,uuid,uuid),app_private.tuktuk_own_fleet_media_inspect_v1(uuid,uuid,integer,uuid,uuid),
 public.service_tuktuk_fleet_media_finalize_v1(uuid,uuid,integer,uuid,uuid,text,text,text,boolean),app_private.tuktuk_own_fleet_media_finalize_v1(uuid,uuid,integer,uuid,uuid,text,text,text,boolean) to service_role;
select set_config('fixture.media_key','00000000-0000-0000-0000-000000000920',false);
set role service_role;
do $$declare e uuid:=current_setting('fixture.exec_day')::uuid;k uuid:=current_setting('fixture.media_key')::uuid;driver uuid:='00000000-0000-0000-0000-000000000206';p jsonb;begin
 begin perform public.service_tuktuk_fleet_media_prepare_v1('00000000-0000-0000-0000-000000000204',e,13,k);raise exception 'wrong driver';exception when insufficient_privilege then null;end;
 begin perform public.service_tuktuk_fleet_media_prepare_v1('00000000-0000-0000-0000-000000000202',e,13,k);raise exception 'manager';exception when insufficient_privilege then null;end;
 begin perform public.service_tuktuk_fleet_media_prepare_v1(driver,e,14,k);raise exception 'out of order';exception when invalid_parameter_value then null;end;
 p:=public.service_tuktuk_fleet_media_prepare_v1(driver,e,13,k);
 if p is distinct from public.service_tuktuk_fleet_media_prepare_v1(driver,e,13,k) or p->>'signature_path'<>'own-fleet/'||e||'/13/'||k||'/signature.png' then raise exception 'intent replay path';end if;
 perform set_config('fixture.media_intent',p->>'intent_id',false);
 begin perform public.service_tuktuk_fleet_media_inspect_v1(driver,e,13,k,(p->>'intent_id')::uuid);raise exception 'missing pair';exception when invalid_parameter_value then null;end;
end $$;
reset role;
insert into storage.objects(id,bucket_id,name,metadata) values
 ('00000000-0000-0000-0000-000000000921','marketplace-media','own-fleet/'||current_setting('fixture.exec_day')||'/13/'||current_setting('fixture.media_key')||'/signature.png','{"mimetype":"image/png","size":123}'),
 ('00000000-0000-0000-0000-000000000922','marketplace-media','own-fleet/'||current_setting('fixture.exec_day')||'/13/'||current_setting('fixture.media_key')||'/photo.jpg','{"mimetype":"image/jpeg","size":456}'),
 ('00000000-0000-0000-0000-000000000923','marketplace-media','unrelated-fixture/photo.jpg','{"mimetype":"image/jpeg","size":456}');
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000206',false);
do $$begin
 if (select count(*) from storage.objects where name like 'own-fleet/%')<>0 then raise exception 'direct storage read';end if;
 if (select count(*) from storage.objects where name='unrelated-fixture/photo.jpg')<>1 then raise exception 'unrelated bucket policy altered';end if;
 begin insert into storage.objects(id,bucket_id,name) values(gen_random_uuid(),'marketplace-media','own-fleet/forged');raise exception 'direct storage write';exception when insufficient_privilege then null;end;
 begin perform public.service_tuktuk_fleet_media_prepare_v1('00000000-0000-0000-0000-000000000206',current_setting('fixture.exec_day')::uuid,13,gen_random_uuid());raise exception 'direct service RPC';exception when insufficient_privilege then null;end;
end $$;
reset role;
set role service_role;
do $$declare e uuid:=current_setting('fixture.exec_day')::uuid;k uuid:=current_setting('fixture.media_key')::uuid;i uuid:=current_setting('fixture.media_intent')::uuid;driver uuid:='00000000-0000-0000-0000-000000000206';sig uuid:='00000000-0000-0000-0000-000000000921';photo uuid:='00000000-0000-0000-0000-000000000922';s text:=repeat('1',64);p text:=repeat('2',64);res jsonb;begin
 begin perform public.service_tuktuk_fleet_media_verify_v1(driver,i,'signature',photo,'image/png',123,s);raise exception 'wrong object';exception when invalid_parameter_value then null;end;
 begin perform public.service_tuktuk_fleet_media_verify_v1(driver,i,'signature',sig,'image/png',124,s);raise exception 'wrong size';exception when invalid_parameter_value then null;end;
 begin perform public.service_tuktuk_fleet_media_verify_v1(driver,i,'signature',sig,'image/png',123,'bad');raise exception 'invalid hash';exception when invalid_parameter_value then null;end;
 perform public.service_tuktuk_fleet_media_verify_v1(driver,i,'signature',sig,'image/png',123,s);
 perform public.service_tuktuk_fleet_media_verify_v1(driver,i,'signature',sig,'image/png',123,s);
 begin perform public.service_tuktuk_fleet_media_verify_v1(driver,i,'signature',sig,'image/png',123,p);raise exception 'altered hash retry';exception when invalid_parameter_value then null;end;
 begin perform public.service_tuktuk_fleet_media_finalize_v1(driver,e,13,k,i,'Ficticio',s,p,true);raise exception 'half proof';exception when invalid_parameter_value then null;end;
 perform public.service_tuktuk_fleet_media_verify_v1(driver,i,'photo',photo,'image/jpeg',456,p);
 begin perform public.service_tuktuk_fleet_media_finalize_v1(driver,e,13,k,i,'Ficticio',p,p,true);raise exception 'changed digest';exception when invalid_parameter_value then null;end;
 begin perform public.service_tuktuk_fleet_media_finalize_v1(driver,e,13,k,i,'Ficticio',s,p,false);raise exception 'not confirmed';exception when invalid_parameter_value then null;end;
 res:=public.service_tuktuk_fleet_media_finalize_v1(driver,e,13,k,i,'Ficticio',s,p,true);
 if res is distinct from public.service_tuktuk_fleet_media_finalize_v1(driver,e,13,k,i,'Ficticio',s,p,true) then raise exception 'finalize idempotency';end if;
 begin perform public.service_tuktuk_fleet_media_finalize_v1(driver,e,13,k,i,'Otro nombre',s,p,true);raise exception 'changed name retry';exception when invalid_parameter_value then null;end;
end $$;
reset role;
do $$begin
 if (select count(*) from app_private.tuktuk_own_fleet_receipt_assets_v1)<>2 or (select count(*) from app_private.tuktuk_own_fleet_verified_receipts_v1)<>13 or (select count(*) from app_private.tuktuk_own_fleet_stop_outcomes_v1 where stop_ordinal=13 and disposition='delivered')<>1 then raise exception 'exact atomic delivery';end if;
end $$;
set role authenticated;
do $$declare e uuid:=current_setting('fixture.exec_day')::uuid;res jsonb;begin
 res:=public.tuktuk_fleet_driver_day_read_v1(e);
 if res->>'delivered'<>'12' or res->>'pending'<>'2' or res->>'not_performed'<>'1' then raise exception 'readback';end if;
 perform public.tuktuk_fleet_close_day_v1(e,gen_random_uuid(),'Fin de jornada fixture',true);
end $$;
reset role;
set role service_role;
do $$begin
 begin perform public.service_tuktuk_fleet_media_prepare_v1('00000000-0000-0000-0000-000000000206',current_setting('fixture.exec_day')::uuid,14,gen_random_uuid());raise exception 'post-close upload';exception when invalid_parameter_value then null;end;
end $$;
reset role;
\echo PASS two verified assets + atomic receipt and delivery; private prefix, exact scoped retry, closed day blocked.
