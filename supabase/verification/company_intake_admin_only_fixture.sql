\set ON_ERROR_STOP on
\ir ../migrations/20261230000556_tuktuk_company_intake_admin_only_v3.sql
insert into public.projects values('00000000-0000-0000-0000-000000000100','tuktuk-control'),('00000000-0000-0000-0000-000000000101','other');
insert into auth.users(id,email,email_confirmed_at) values('00000000-0000-0000-0000-000000000201','admin@example.test',now()),('00000000-0000-0000-0000-000000000240','company@example.test',now()),('00000000-0000-0000-0000-000000000241','other@example.test',now());
insert into public.project_members values('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000201','owner');
create or replace function app_private.has_project_permission(target_project_id uuid,target_permission text) returns boolean language sql stable security definer set search_path='' as $$select exists(select 1 from public.project_members where project_id=target_project_id and user_id=auth.uid() and role='owner' and target_permission in ('members.manage','marketplace.manage'))$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
select app_private.tuktuk_company_save_contract('00000000-0000-0000-0000-000000000100',null,'Empresa ficticia',250,1500,300000)->>'company_id' company \gset
insert into public.tuktuk_company_memberships(company_id,project_id,user_id,role,active) values(:'company','00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000240','empresa',true);
select set_config('intake.company',:'company',false),set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',false);
select set_config('intake.deliveries','[{"parcel_key":"A","recipient_name":"Persona de prueba","address":"Calle ficticia","phone":"+5350000000","alternate_phone":"50000001","reference":"Esquina","length_mm":300}]',false);
do $$begin
 if has_function_privilege('authenticated','app_private.tuktuk_company_submit_intake_v3(uuid,uuid,jsonb)','execute') then raise exception 'company submit exposed';end if;
 begin perform app_private.tuktuk_company_submit_intake_v3(current_setting('intake.company')::uuid,gen_random_uuid(),current_setting('intake.deliveries')::jsonb);raise exception 'disabled intake';exception when insufficient_privilege then null;end;
end $$;
-- Synthetic disposable only. Production is deliberately never seeded.
insert into app_private.tuktuk_company_intake_policy_v3 values(:'company',true);
select app_private.tuktuk_company_submit_intake_v3(:'company','00000000-0000-0000-0000-000000000301',current_setting('intake.deliveries')::jsonb) intake \gset
select set_config('intake.id',:'intake',false);
set role authenticated;
do $$begin
 begin perform public.admin_tuktuk_company_intake_list_v3('00000000-0000-0000-0000-000000000100',25);raise exception 'company read admin queue';exception when insufficient_privilege then null;end;
 begin perform public.admin_tuktuk_company_intake_details_v3('00000000-0000-0000-0000-000000000100',current_setting('intake.id')::uuid);raise exception 'company read admin detail';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
do $$declare q jsonb;begin
 q:=public.admin_tuktuk_company_intake_list_v3('00000000-0000-0000-0000-000000000100',25);
 if q->0->>'state'<>'pending_load_review' or q->0->>'unmeasured'<>'1' or q::text like '%phone%' then raise exception 'queue mismatch %',q;end if;
 q:=public.admin_tuktuk_company_intake_details_v3('00000000-0000-0000-0000-000000000100',current_setting('intake.id')::uuid);
 if q->0->>'recipient_name'<>'Persona de prueba' or q->0->>'alternate_phone'<>'50000001' or q->0->'weight_g'<>'null'::jsonb or q->0->>'length_mm'<>'300' then raise exception 'detail mismatch %',q;end if;
 begin perform public.admin_tuktuk_company_review_intake_load_v3('00000000-0000-0000-0000-000000000100',current_setting('intake.id')::uuid,gen_random_uuid(),'[{"parcel_key":"A","weight_g":2500}]');raise exception 'partial review accepted';exception when invalid_parameter_value then null;end;
end $$;
select public.admin_tuktuk_company_review_intake_load_v3('00000000-0000-0000-0000-000000000100',current_setting('intake.id')::uuid,'00000000-0000-0000-0000-000000000302','[{"parcel_key":"A","weight_g":2500,"width_mm":200,"height_mm":150}]');
do $$declare q jsonb;begin
 q:=public.admin_tuktuk_company_intake_list_v3('00000000-0000-0000-0000-000000000100',25);
 if q->0->>'state'<>'measurements_reviewed' or q->0->>'unmeasured'<>'0' then raise exception 'review not reflected %',q;end if;
 q:=public.admin_tuktuk_company_intake_details_v3('00000000-0000-0000-0000-000000000100',current_setting('intake.id')::uuid);
 if q->0->'reviewed_load'->>'weight_g'<>'2500' or q->0->'reviewed_load'->>'length_manual'<>'false' or q->0->'reviewed_load'->>'height_manual'<>'true' then raise exception 'manual provenance mismatch %',q;end if;
end $$;
reset role;
do $$begin
 if exists(select 1 from app_private.tuktuk_company_access_pilots where enabled) or exists(select 1 from app_private.tuktuk_company_invitations) or to_regclass('public.jobs') is not null or has_table_privilege('authenticated','app_private.tuktuk_company_intake_parcels_v3','SELECT') or has_function_privilege('anon','public.admin_tuktuk_company_intake_list_v3(uuid,integer)','execute') then raise exception 'access leaked';end if;
end $$;
\echo PASS: empty-by-default admin intake, manual load review with exact contacts, zero grants to company submission or external activation.
