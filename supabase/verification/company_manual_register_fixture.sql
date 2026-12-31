\set ON_ERROR_STOP on
\ir company_access_only_base_fixture.sql
reset role;
create table public.profiles(id uuid primary key,display_name text);
create table public.driver_profiles(project_id uuid,user_id uuid,status text,primary key(project_id,user_id));
insert into public.profiles values('00000000-0000-0000-0000-000000000202','Conductor ficticio');
insert into public.driver_profiles values('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000202','active');
\ir ../../docs/security/tuktuk-company-manual-register-candidate.sql
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
do $$declare p uuid:='00000000-0000-0000-0000-000000000100';c uuid;k uuid:=gen_random_uuid();d uuid;v integer;data jsonb;begin
 c:=public.tuktuk_company_manual_create_v1(p,'Empresa de registro directo',200,50,300000);
 if c<>public.tuktuk_company_manual_create_v1(p,'Empresa de registro directo',200,50,300000) then raise exception 'duplicate company';end if;
 begin perform public.tuktuk_company_manual_create_v1(p,'Empresa de registro directo',201,50,300000);raise exception 'changed rate overwritten';exception when invalid_parameter_value then null;end;
 d:=public.tuktuk_company_manual_add_day_v1(p,c,k,timezone('America/Havana',now())::date,'00000000-0000-0000-0000-000000000202',15);
 if d<>public.tuktuk_company_manual_add_day_v1(p,c,k,timezone('America/Havana',now())::date,'00000000-0000-0000-0000-000000000202',15) then raise exception 'duplicate day';end if;
 data:=public.tuktuk_company_manual_days_v1(p,c);
 if data->0->'delivered'<>'null' or data->0->'driver_paid_usd_cents'<>'null' then raise exception 'unknown misstated';end if;
 k:=gen_random_uuid();v:=public.tuktuk_company_manual_record_v1(p,c,d,k,0,11,4,true,550,2200,300000,'Comprobante ficticio');
 if v<>1 or public.tuktuk_company_manual_record_v1(p,c,d,k,0,11,4,true,550,2200,300000,'Comprobante ficticio')<>1 then raise exception 'duplicate revision';end if;
 begin perform public.tuktuk_company_manual_record_v1(p,c,d,gen_random_uuid(),1,15,0,true,550,2200,300000,'rewrite');raise exception 'closed day changed';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_company_manual_record_v1(p,c,d,gen_random_uuid(),1,11,4,true,600,2200,300000,'overpay');raise exception 'overpayment';exception when invalid_parameter_value then null;end;
 perform set_config('manual.company',c::text,false);
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000202',false);
do $$begin
 begin perform public.tuktuk_company_manual_days_v1('00000000-0000-0000-0000-000000000100',current_setting('manual.company')::uuid);raise exception 'company/driver can read accounting';exception when insufficient_privilege then null;end;
 if has_table_privilege('authenticated','app_private.tuktuk_company_manual_journal_revisions_v1','SELECT') or has_function_privilege('anon','public.tuktuk_company_manual_list_v1(uuid)','EXECUTE') then raise exception 'unexpected grants';end if;
end $$;
reset role;
do $$begin if (select count(*) from app_private.tuktuk_company_manual_journals_v1)<>1 or (select count(*) from app_private.tuktuk_company_manual_journal_revisions_v1)<>1 or exists(select 1 from public.tuktuk_company_memberships where company_id=current_setting('manual.company')::uuid) or exists(select 1 from app_private.tuktuk_company_invitations where company_id=current_setting('manual.company')::uuid) then raise exception 'side effect';end if;end $$;
\echo PASS manual registry, idempotent, separate amounts, no membership, no invitation, no automatic payment.
