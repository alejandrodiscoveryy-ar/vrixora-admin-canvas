\set ON_ERROR_STOP on
\ir company_manual_register_fixture.sql
\ir ../../docs/security/tuktuk-company-manual-cancel-v1-candidate.sql
reset role;
create role service_role nologin;
create or replace function app_private.has_project_permission(target_project_id uuid,target_permission text) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.project_members m where m.project_id=target_project_id and m.user_id=auth.uid() and m.role='owner' and target_permission in ('members.manage','marketplace.view','analytics.view','payments.view'))
$$;
\ir ../../docs/security/tuktuk-company-commission-summary-v1-candidate.sql
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
do $$declare p uuid:='00000000-0000-0000-0000-000000000100';a uuid:='00000000-0000-0000-0000-000000000202';c uuid:=current_setting('manual.company')::uuid;d uuid;z uuid;cd uuid;v integer;x jsonb;
begin
 d:=public.tuktuk_company_manual_add_day_v1(p,c,gen_random_uuid(),timezone('America/Havana',now())::date-1,a,8);
 perform public.tuktuk_company_manual_record_v1(p,c,d,gen_random_uuid(),0,8,0,true,null,null,300000,'Confirmadas fixture; cobro no registrado');
 z:=public.tuktuk_company_manual_create_v1(p,'Cancelación fixture',200,50,300000);
 cd:=public.tuktuk_company_manual_add_day_v1(p,z,gen_random_uuid(),timezone('America/Havana',now())::date,a,10);
 perform public.tuktuk_company_manual_cancel_v1(p,z,cd,gen_random_uuid(),0,'Cancelado fixture');
 x:=public.admin_get_company_commission_summary_v1(p);
 if x->>'currency'<>'USD' or x->>'generated_usd_cents'<>'950' or x->>'collected_usd_cents'<>'550' or x->>'pending_confirmation_usd_cents'<>'400' or x->>'unrecorded_collection_journals'<>'1' or x->>'recorded_collection_journals'<>'1' or x->>'journal_count'<>'2' or x->>'delivered_confirmed'<>'19' or x->'valuation_fx'->>'rate'<>'970' or x->'valuation_fx'->>'source'<>'elTOQUE' then raise exception 'incorrect generated/collected summary %',x;end if;
 v:=public.tuktuk_company_manual_record_v1(p,c,d,gen_random_uuid(),1,8,0,true,150,null,300000,'Cobro parcial fixture');
 x:=public.admin_get_company_commission_summary_v1(p);
 if v<>2 or x->>'generated_usd_cents'<>'950' or x->>'collected_usd_cents'<>'700' or x->>'pending_confirmation_usd_cents'<>'250' then raise exception 'partial payment fixture %',x;end if;
 v:=public.tuktuk_company_manual_record_v1(p,c,d,gen_random_uuid(),2,8,0,true,400,null,300000,'Cobro completado fixture');
 x:=public.admin_get_company_commission_summary_v1(p);
 if v<>3 or x->>'generated_usd_cents'<>'950' or x->>'collected_usd_cents'<>'950' or x->>'pending_confirmation_usd_cents'<>'0' then raise exception 'revision included twice %',x;end if;
 begin perform public.admin_get_company_commission_summary_v1('00000000-0000-0000-0000-000000000101');raise exception 'cross-project';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000202',false);
do $$begin
 begin perform public.admin_get_company_commission_summary_v1('00000000-0000-0000-0000-000000000100');raise exception 'driver access';exception when insufficient_privilege then null;end;
 if has_function_privilege('anon','public.admin_get_company_commission_summary_v1(uuid)','EXECUTE') or has_function_privilege('service_role','public.admin_get_company_commission_summary_v1(uuid)','EXECUTE') or has_table_privilege('authenticated','app_private.tuktuk_company_manual_journal_revisions_v1','SELECT') then raise exception 'unexpected read privilege';end if;
end $$;
reset role;
update public.project_exchange_settings set rate_updated_at=now()-interval '2 days' where project_id='00000000-0000-0000-0000-000000000100';
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
do $begin if (public.admin_get_company_commission_summary_v1('00000000-0000-0000-0000-000000000100')->'valuation_fx')<>'null'::jsonb then raise exception 'stale fx allowed';end if;end $;
reset role;
\echo PASS direct agency commission accrual/actual receipt/revisions/project permissions; no wallet or payment posting.
