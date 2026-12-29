\set ON_ERROR_STOP on
-- Run after the access & orders fixture in the SAME disposable DB.
-- Native fleet/jobs and verified acceptance are synthetic stand-ins for the separately tested future dispatch/route-proof adapter.
-- No connection to Supabase Storage API or actual jobs. Only metadata shape and authorization are exercised.
reset role;
create table public.jobs(id uuid primary key,project_id uuid not null,status text not null,final_price numeric not null,currency text not null,is_test boolean not null,test_deleted_at timestamptz,unique(project_id,id));
create table public.vehicles(id text not null,project_id uuid not null,marketplace_status text not null,deleted_at timestamptz,primary key(project_id,id));
create table public.driver_profiles(project_id uuid not null,user_id uuid not null,status text not null,suspended_at timestamptz,activated_at timestamptz,primary key(project_id,user_id));
create table app_private.marketplace_impulsa_applications(project_id uuid not null,driver_user_id uuid not null,status text not null,primary key(project_id,driver_user_id));
create table public.job_assignments(id uuid primary key,project_id uuid not null,job_id uuid not null,driver_user_id uuid not null,vehicle_id text not null,accepted_at timestamptz not null,completed_at timestamptz,billing_mode text not null,commission_amount_snapshot numeric not null,unique(project_id,id),unique(project_id,job_id));
-- Isolate evidence tests from independently tested route-proof gate. Only trusted fixture creates this binding.
create table app_private.tuktuk_company_verified_acceptances(order_id uuid primary key,company_id uuid not null,project_id uuid not null,quote_id uuid not null unique,proof_id uuid not null unique);
create schema storage;
create table storage.objects(id uuid primary key,bucket_id text not null,name text not null,metadata jsonb not null,unique(bucket_id,name));
\ir ../../docs/security/tuktuk-company-delivery-evidence-candidate.sql
insert into auth.users(id,email,email_confirmed_at) values
 ('00000000-0000-0000-0000-000000000601','driver@example.test',now()),
 ('00000000-0000-0000-0000-000000000602','other-driver@example.test',now());
insert into public.driver_profiles values
 ('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000601','active',null,now()),
 ('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000602','active',null,now());
insert into app_private.marketplace_impulsa_applications values
 ('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000601','approved'),
 ('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000602','approved');
insert into public.vehicles values('fixture-vehicle','00000000-0000-0000-0000-000000000100','active',null);
insert into app_private.tuktuk_company_verified_acceptances(order_id,company_id,project_id,quote_id,proof_id)
 select order_id,company_id,project_id,quote_id,'00000000-0000-0000-0000-000000000603' from app_private.tuktuk_company_quote_acceptances where order_id=current_setting('orders.print_order')::uuid;
select route_id as ev_route, driver_net_cup_cents as ev_net from app_private.tuktuk_company_quote_route_lines where quote_id=current_setting('orders.print_quote')::uuid and ordinal=1 \gset
select route_id as ev_other_route,driver_net_cup_cents as ev_other_net from app_private.tuktuk_company_quote_route_lines where quote_id=current_setting('orders.print_quote')::uuid and ordinal=2 \gset
select parcel_id as ev_parcel from public.tuktuk_company_route_stops where route_id=:'ev_route' and ordinal=1 \gset
select parcel_id as ev_parcel2 from public.tuktuk_company_route_stops where route_id=:'ev_route' and ordinal=2 \gset
select parcel_id as ev_wrong_parcel from public.tuktuk_company_route_stops where route_id=:'ev_other_route' and ordinal=1 \gset
insert into public.jobs values
 ('00000000-0000-0000-0000-000000000610','00000000-0000-0000-0000-000000000100','in_progress',:'ev_net'::numeric/100,'CUP',false,null),
 ('00000000-0000-0000-0000-000000000611','00000000-0000-0000-0000-000000000100','in_progress',:'ev_other_net'::numeric/100,'CUP',false,null);
insert into public.job_assignments values
 ('00000000-0000-0000-0000-000000000620','00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000610','00000000-0000-0000-0000-000000000601','fixture-vehicle',now(),null,'company_net_paid',0),
 ('00000000-0000-0000-0000-000000000621','00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000611','00000000-0000-0000-0000-000000000601','fixture-vehicle',now(),null,'platform_free',0);
insert into app_private.tuktuk_company_execution_links(company_id,project_id,order_id,route_id,quote_id,proof_id,native_job_id,native_assignment_id)
 values(current_setting('orders.print')::uuid,'00000000-0000-0000-0000-000000000100',current_setting('orders.print_order')::uuid,:'ev_route',current_setting('orders.print_quote')::uuid,'00000000-0000-0000-0000-000000000603','00000000-0000-0000-0000-000000000610','00000000-0000-0000-0000-000000000620') returning id as ev_exec \gset
insert into app_private.tuktuk_company_execution_links(company_id,project_id,order_id,route_id,quote_id,proof_id,native_job_id,native_assignment_id)
 values(current_setting('orders.print')::uuid,'00000000-0000-0000-0000-000000000100',current_setting('orders.print_order')::uuid,:'ev_other_route',current_setting('orders.print_quote')::uuid,'00000000-0000-0000-0000-000000000603','00000000-0000-0000-0000-000000000611','00000000-0000-0000-0000-000000000621') returning id as ev_legacy_exec \gset
select set_config('ev.execution',:'ev_exec',false),set_config('ev.legacy',:'ev_legacy_exec',false),set_config('ev.parcel',:'ev_parcel',false),set_config('ev.parcel2',:'ev_parcel2',false),set_config('ev.other',:'ev_wrong_parcel',false);
set role service_role;
do $$begin
 begin perform public.service_tuktuk_company_prepare_delivery('00000000-0000-0000-0000-000000000602',current_setting('ev.execution')::uuid,current_setting('ev.parcel')::uuid,gen_random_uuid());raise exception 'unassigned driver received upload';exception when insufficient_privilege then null;end;
 begin perform public.service_tuktuk_company_prepare_delivery('00000000-0000-0000-0000-000000000601',current_setting('ev.execution')::uuid,current_setting('ev.other')::uuid,gen_random_uuid());raise exception 'wrong route parcel received upload';exception when insufficient_privilege then null;end;
 begin perform public.service_tuktuk_company_prepare_delivery('00000000-0000-0000-0000-000000000601',current_setting('ev.legacy')::uuid,current_setting('ev.other')::uuid,gen_random_uuid());raise exception 'legacy free job used as business dispatch';exception when insufficient_privilege then null;end;
end $$;
select public.service_tuktuk_company_prepare_delivery('00000000-0000-0000-0000-000000000601',:'ev_exec',:'ev_parcel','00000000-0000-0000-0000-000000000630') as prepared \gset
select set_config('ev.prepared',:'prepared',false);
select (:'prepared'::jsonb->>'intent_id') as ev_intent,(:'prepared'::jsonb->>'signature_path') as ev_sigpath,(:'prepared'::jsonb->>'photo_path') as ev_photopath \gset
select set_config('ev.intent',:'ev_intent',false);
do $$begin
 if public.service_tuktuk_company_prepare_delivery('00000000-0000-0000-0000-000000000601',current_setting('ev.execution')::uuid,current_setting('ev.parcel')::uuid,'00000000-0000-0000-0000-000000000630')<>current_setting('ev.prepared')::jsonb then raise exception 'prep retry mismatch';end if;
end $$;
reset role;
-- Existing private bucket metadata fixtures only. No real signed URLs or object bytes created.
insert into storage.objects values
 ('00000000-0000-0000-0000-000000000641','marketplace-media',:'ev_sigpath','{"mimetype":"image/png","size":256}'),
 ('00000000-0000-0000-0000-000000000642','marketplace-media',:'ev_photopath','{"mimetype":"image/jpeg","size":1024}'),
 ('00000000-0000-0000-0000-000000000643','marketplace-media','another/parcel/photo.jpg','{"mimetype":"image/jpeg","size":1024}');
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000601',false);
do $$begin
 begin perform public.service_tuktuk_company_verify_delivery_asset(auth.uid(),current_setting('ev.intent')::uuid,'signature','00000000-0000-0000-0000-000000000641','image/png',256,repeat('a',64));raise exception 'driver self-certified asset';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_company_confirm_delivery(current_setting('ev.execution')::uuid,current_setting('ev.parcel')::uuid,current_setting('ev.intent')::uuid,'Receptor de prueba',gen_random_uuid());raise exception 'delivery without evidence';exception when invalid_parameter_value then null;end;
end $$;
reset role;
set role service_role;
do $$begin
 begin perform public.service_tuktuk_company_verify_delivery_asset('00000000-0000-0000-0000-000000000601',current_setting('ev.intent')::uuid,'photo','00000000-0000-0000-0000-000000000643','image/jpeg',1024,repeat('b',64));raise exception 'wrong parcel photo verified';exception when invalid_parameter_value then null;end;
end $$;
select public.service_tuktuk_company_verify_delivery_asset('00000000-0000-0000-0000-000000000601',:'ev_intent','signature','00000000-0000-0000-0000-000000000641','image/png',256,repeat('a',64));
reset role;
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000601',false);
do $$begin
 begin perform public.tuktuk_company_confirm_delivery(current_setting('ev.execution')::uuid,current_setting('ev.parcel')::uuid,current_setting('ev.intent')::uuid,'Receptor de prueba',gen_random_uuid());raise exception 'delivery without photo';exception when invalid_parameter_value then null;end;
end $$;
reset role;
set role service_role;
select public.service_tuktuk_company_verify_delivery_asset('00000000-0000-0000-0000-000000000601',:'ev_intent','photo','00000000-0000-0000-0000-000000000642','image/jpeg',1024,repeat('b',64));
do $$begin
 begin perform public.service_tuktuk_company_verify_delivery_asset('00000000-0000-0000-0000-000000000601',current_setting('ev.intent')::uuid,'photo','00000000-0000-0000-0000-000000000642','image/jpeg',1024,repeat('c',64));raise exception 'verified asset replaced';exception when invalid_parameter_value then null;end;
end $$;
-- Additional attempt expires and cannot be finalized.
select public.service_tuktuk_company_prepare_delivery('00000000-0000-0000-0000-000000000601',:'ev_exec',:'ev_parcel2','00000000-0000-0000-0000-000000000631')->>'intent_id' as ev_expired \gset
reset role;
update app_private.tuktuk_company_delivery_intents set created_at=now()-interval '16 minutes',expires_at=now()-interval '1 minute' where id=:'ev_expired';
select set_config('ev.expired',:'ev_expired',false);
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000602',false);
do $$begin
 begin perform public.tuktuk_company_confirm_delivery(current_setting('ev.execution')::uuid,current_setting('ev.parcel')::uuid,current_setting('ev.intent')::uuid,'Receptor',gen_random_uuid());raise exception 'wrong driver confirmed';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000601',false);
do $$begin
 begin perform public.tuktuk_company_confirm_delivery(current_setting('ev.execution')::uuid,current_setting('ev.parcel')::uuid,current_setting('ev.intent')::uuid,'   ',gen_random_uuid());raise exception 'blank name confirmed';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_company_confirm_delivery(current_setting('ev.execution')::uuid,current_setting('ev.parcel2')::uuid,current_setting('ev.expired')::uuid,'Receptor',gen_random_uuid());raise exception 'expired intent confirmed';exception when insufficient_privilege then null;end;
end $$;
select public.tuktuk_company_confirm_delivery(:'ev_exec',:'ev_parcel',:'ev_intent','Receptor de prueba','00000000-0000-0000-0000-000000000650') as ev_receipt_json \gset
select set_config('ev.receipt_json',:'ev_receipt_json',false);
select (:'ev_receipt_json'::jsonb->>'receipt_id') as ev_receipt \gset
select set_config('ev.receipt',:'ev_receipt',false);
do $$begin
 if public.tuktuk_company_confirm_delivery(current_setting('ev.execution')::uuid,current_setting('ev.parcel')::uuid,current_setting('ev.intent')::uuid,'Receptor de prueba','00000000-0000-0000-0000-000000000650')<>current_setting('ev.receipt_json')::jsonb then raise exception 'receipt retry mismatch';end if;
 begin perform public.tuktuk_company_confirm_delivery(current_setting('ev.execution')::uuid,current_setting('ev.parcel')::uuid,current_setting('ev.intent')::uuid,'Otro','00000000-0000-0000-0000-000000000650');raise exception 'changed recipient retry accepted';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_company_confirm_delivery(current_setting('ev.execution')::uuid,current_setting('ev.parcel')::uuid,current_setting('ev.intent')::uuid,'Receptor',gen_random_uuid());raise exception 'duplicate parcel receipt';exception when invalid_parameter_value then null;end;
end $$;
reset role;
do $$begin
 if (select count(*) from app_private.tuktuk_company_delivery_receipts)<>1 then raise exception 'receipt count incorrect';end if;
 if has_table_privilege('authenticated','app_private.tuktuk_company_delivery_receipts','SELECT') or has_function_privilege('authenticated','public.service_tuktuk_company_receipt_asset(uuid,uuid,text)','EXECUTE') or has_function_privilege('anon','public.tuktuk_company_confirm_delivery(uuid,uuid,uuid,text,uuid)','EXECUTE') then raise exception 'insecure grants';end if;
end $$;
-- Re-invite Print Market user after revocation in orders fixture, verify scoped receipt and signing access.
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
select public.tuktuk_company_invite(current_setting('orders.print')::uuid,'print@example.test',48) as ev_reinvite \gset
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000218',false);
select public.tuktuk_company_claim(:'ev_reinvite');
do $$declare v jsonb;begin
 v:=public.tuktuk_company_list_delivery_receipts(current_setting('orders.print')::uuid,current_setting('orders.print_order')::uuid);
 if jsonb_array_length(v)<>1 or v->0->>'recipient_name'<>'Receptor de prueba' or v->0->>'signature'<>'true' or v->0->>'photo'<>'true' or v->0 ? 'path' or v->0 ? 'storage_path' then raise exception 'receipt summary invalid';end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000219',false);
do $$begin
 begin perform public.tuktuk_company_list_delivery_receipts(current_setting('orders.print')::uuid,current_setting('orders.print_order')::uuid);raise exception 'other tenant read receipt';exception when insufficient_privilege then null;end;
end $$;
reset role;
set role service_role;
select public.service_tuktuk_company_receipt_asset('00000000-0000-0000-0000-000000000218',:'ev_receipt','signature');
do $$begin
 begin perform public.service_tuktuk_company_receipt_asset('00000000-0000-0000-0000-000000000219',current_setting('ev.receipt')::uuid,'photo');raise exception 'other tenant signing path leaked';exception when insufficient_privilege then null;end;
end $$;
reset role;
\echo Private delivery receipt gate: assigned verified driver, native B2B net-only gate, recipient/signature/photo, immutable retry, and company-only access passed.
