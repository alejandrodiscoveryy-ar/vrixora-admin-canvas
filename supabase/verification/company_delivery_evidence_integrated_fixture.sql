\set ON_ERROR_STOP on
-- After access → orders → route proof → verified quote fixtures, in SAME fresh disposable database.
-- This test uses actual candidate verified_acceptances (no stub) + synthetic native fleet/Storage metadata.
reset role;
create table public.jobs(id uuid primary key,project_id uuid not null,status text not null,final_price numeric not null,currency text not null,is_test boolean not null,test_deleted_at timestamptz,unique(project_id,id));
create table public.driver_profiles(project_id uuid not null,user_id uuid not null,status text not null,suspended_at timestamptz,activated_at timestamptz,primary key(project_id,user_id));
create table app_private.marketplace_impulsa_applications(project_id uuid not null,driver_user_id uuid not null,status text not null,primary key(project_id,driver_user_id));
create table public.job_assignments(id uuid primary key,project_id uuid not null,job_id uuid not null,driver_user_id uuid not null,vehicle_id text not null,accepted_at timestamptz not null,completed_at timestamptz,billing_mode text not null,commission_amount_snapshot numeric not null,unique(project_id,id),unique(project_id,job_id));
create schema storage;
create table storage.objects(id uuid primary key,bucket_id text not null,name text not null,metadata jsonb not null,unique(bucket_id,name));
\ir ../../docs/security/tuktuk-company-delivery-evidence-candidate.sql
-- Re-authorize the fixture's original company actor after verification fixture's explicit revocation test.
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
select public.tuktuk_company_invite(current_setting('vquote.ca')::uuid,'verified-a@example.test',48) as restore_invite \gset
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',false);
select public.tuktuk_company_claim(:'restore_invite');
reset role;
set role service_role;
do $$begin
 if not public.service_tuktuk_company_require_accepted_route_quote('00000000-0000-0000-0000-000000000240',current_setting('vquote.ca')::uuid,current_setting('vquote.order')::uuid,current_setting('vquote.plan')::uuid,current_setting('vquote.proof3')::uuid,current_setting('vquote.qid3')::uuid) then raise exception 'verified dispatch gate failed';end if;
end $$;
reset role;
insert into auth.users(id,email,email_confirmed_at) values('00000000-0000-0000-0000-000000000701','verified-delivery-driver@example.test',now());
insert into public.driver_profiles values('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000701','active',null,now());
insert into app_private.marketplace_impulsa_applications values('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000701','approved');
insert into public.jobs
 select '00000000-0000-0000-0000-000000000710','00000000-0000-0000-0000-000000000100','in_progress',driver_net_cup_cents::numeric/100,'CUP',false,null
 from app_private.tuktuk_company_quote_route_lines where quote_id=current_setting('vquote.qid3')::uuid and route_id=current_setting('vquote.r1')::uuid;
insert into public.job_assignments values('00000000-0000-0000-0000-000000000720','00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000710','00000000-0000-0000-0000-000000000701','fixture-tricycle',now(),null,'company_net_paid',0);
insert into app_private.tuktuk_company_execution_links(company_id,project_id,order_id,route_id,quote_id,proof_id,native_job_id,native_assignment_id)
 values(current_setting('vquote.ca')::uuid,'00000000-0000-0000-0000-000000000100',current_setting('vquote.order')::uuid,current_setting('vquote.r1')::uuid,current_setting('vquote.qid3')::uuid,current_setting('vquote.proof3')::uuid,'00000000-0000-0000-0000-000000000710','00000000-0000-0000-0000-000000000720')
 returning id as ex_id \gset
set role service_role;
select public.service_tuktuk_company_prepare_delivery('00000000-0000-0000-0000-000000000701',:'ex_id',current_setting('vquote.p1')::uuid,'00000000-0000-0000-0000-000000000731') as ex_intent \gset
select (:'ex_intent'::jsonb->>'intent_id') as ex_intent_id,(:'ex_intent'::jsonb->>'signature_path') as ex_sigpath,(:'ex_intent'::jsonb->>'photo_path') as ex_photopath \gset
reset role;
insert into storage.objects values ('00000000-0000-0000-0000-000000000741','marketplace-media',:'ex_sigpath','{"mimetype":"image/png","size":256}'),
 ('00000000-0000-0000-0000-000000000742','marketplace-media',:'ex_photopath','{"mimetype":"image/jpeg","size":512}');
set role service_role;
select public.service_tuktuk_company_verify_delivery_asset('00000000-0000-0000-0000-000000000701',:'ex_intent_id','signature','00000000-0000-0000-0000-000000000741','image/png',256,repeat('d',64));
select public.service_tuktuk_company_verify_delivery_asset('00000000-0000-0000-0000-000000000701',:'ex_intent_id','photo','00000000-0000-0000-0000-000000000742','image/jpeg',512,repeat('e',64));
reset role;
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000701',false);
select public.tuktuk_company_confirm_delivery(:'ex_id',current_setting('vquote.p1')::uuid,:'ex_intent_id','Receptor integrado de prueba','00000000-0000-0000-0000-000000000750') as receipt_json \gset
select (:'receipt_json'::jsonb->>'receipt_id') as receipt_id \gset
select set_config('evint.receipt',:'receipt_id',false);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000242',false);
do $$declare r jsonb;begin
 r:=public.tuktuk_company_list_delivery_receipts(current_setting('vquote.ca')::uuid,current_setting('vquote.order')::uuid);
 if jsonb_array_length(r)<>1 or r->0->>'receipt_id'<>current_setting('evint.receipt') or r->0->>'recipient_name'<>'Receptor integrado de prueba' then raise exception 'verified acceptance to receipt chain failed';end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000241',false);
do $$begin
 begin perform public.tuktuk_company_list_delivery_receipts(current_setting('vquote.ca')::uuid,current_setting('vquote.order')::uuid);raise exception 'other company read proof';exception when insufficient_privilege then null;end;
end $$;
reset role;
\echo Verified route → accepted quote → simulated native linking → private delivery receipt chain passed.
