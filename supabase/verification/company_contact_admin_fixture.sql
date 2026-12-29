\set ON_ERROR_STOP on
reset role;
\ir ../../docs/security/tuktuk-company-access-pilot-candidate.sql
\ir ../../docs/security/tuktuk-company-contact-admin-candidate.sql
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
do $$declare x jsonb;y jsonb;begin
 if public.admin_tuktuk_company_print_market_contact_get('00000000-0000-0000-0000-000000000100') is not null then raise exception 'nonexistent contact';end if;
 begin perform public.admin_tuktuk_company_print_market_contact_save('00000000-0000-0000-0000-000000000100','bad','bad');raise exception 'bad contact accepted';exception when invalid_parameter_value then null;end;
 if public.admin_tuktuk_company_print_market_contact_get('00000000-0000-0000-0000-000000000100') is not null then raise exception 'partial write';end if;
 x:=public.admin_tuktuk_company_print_market_contact_save('00000000-0000-0000-0000-000000000100',' contact@example.test ','+5351234567');
 y:=public.admin_tuktuk_company_print_market_contact_get('00000000-0000-0000-0000-000000000100');
 if x<>y or y->>'email'<>'contact@example.test' or y->>'whatsapp'<>'+5351234567' or y->>'version'<>'1' then raise exception 'contact not persisted';end if;
 if x<>public.admin_tuktuk_company_print_market_contact_save('00000000-0000-0000-0000-000000000100','contact@example.test','+5351234567') then raise exception 'duplicate contact version';end if;
 perform set_config('contact.company',x->>'company_id',false);
 y:=public.admin_tuktuk_company_print_market_contact_save('00000000-0000-0000-0000-000000000100','contact@example.test','+5351234568');
 if y->>'version'<>'2' or y->>'company_id'<>x->>'company_id' then raise exception 'contact edit not versioned';end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000203',false);
do $$begin
 begin perform public.admin_tuktuk_company_print_market_contact_get('00000000-0000-0000-0000-000000000100');raise exception 'external read';exception when insufficient_privilege then null;end;
 begin perform public.admin_tuktuk_company_print_market_contact_save('00000000-0000-0000-0000-000000000100','other@example.test','+5351234569');raise exception 'external write';exception when insufficient_privilege then null;end;
end $$;
reset role;
do $$begin
 if (select count(*) from public.tuktuk_company_accounts where lower(name)='print market')<>1
 or (select count(*) from app_private.tuktuk_company_contract_versions where company_id=current_setting('contact.company')::uuid and usd_cents_per_delivery=250 and commission_bps=1500 and helper_cup_cents=300000)<>1
 or exists(select 1 from app_private.tuktuk_company_access_pilots where company_id=current_setting('contact.company')::uuid)
 or exists(select 1 from public.tuktuk_company_memberships where company_id=current_setting('contact.company')::uuid)
 or exists(select 1 from app_private.tuktuk_company_invitations where company_id=current_setting('contact.company')::uuid)
 or has_table_privilege('authenticated','app_private.tuktuk_company_contact_versions','select')
 or has_function_privilege('anon','public.admin_tuktuk_company_print_market_contact_get(uuid)','execute') then raise exception 'access/contract separation failed';end if;
end $$;
\echo PASS: contact only, verified admin, idempotent private version, existing terms unchanged, no access/invitation/membership.
