\set ON_ERROR_STOP on
\ir company_manual_register_fixture.sql
\ir ../../docs/security/tuktuk-company-access-pilot-candidate.sql
\ir ../../docs/security/tuktuk-company-contact-admin-candidate.sql
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
do $$declare p uuid:='00000000-0000-0000-0000-000000000100';x jsonb;begin
 x:=public.admin_tuktuk_company_print_market_contact_save(p,'contact@example.test','+5351234567');
 perform set_config('profile.print',x->>'company_id',false);
end $$;
reset role;
insert into auth.users(id,email,email_confirmed_at) values('00000000-0000-4000-8000-000000000999','profile-manager@example.test',now());
\ir ../../docs/security/tuktuk-company-profile-terms-v2-candidate.sql
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
do $$declare p uuid:='00000000-0000-0000-0000-000000000100';a uuid:='00000000-0000-0000-0000-000000000202';c uuid:=current_setting('manual.company')::uuid;pr uuid:=current_setting('profile.print')::uuid;x jsonb;h jsonb;d uuid;k uuid:=gen_random_uuid();begin
 x:=public.admin_tuktuk_company_profile_v2(p,pr);
 if x->'contact'->>'email'<>'contact@example.test' or x->'access'<>'null'::jsonb then raise exception 'profile mismatch';end if;
 x:=public.admin_tuktuk_company_profile_rename_v2(p,pr,1,'Empresa renombrada fixture');
 if x->>'company_id'<>pr::text or x->>'version'<>'2' then raise exception 'rename lost identity';end if;
 x:=public.admin_tuktuk_company_print_market_contact_get(p);
 if x->>'company_id'<>pr::text or x->>'email'<>'contact@example.test' then raise exception 'legacy lost contact after rename';end if;
 x:=public.admin_tuktuk_company_profile_contact_v2(p,pr,1,'updated@example.test','+5351234568');
 if x->>'company_id'<>pr::text or x->>'version'<>'2' then raise exception 'contact revision missing';end if;
 begin perform public.admin_tuktuk_company_profile_contact_v2(p,pr,1,'stale@example.test','+5351234569');raise exception 'stale contact accepted';exception when invalid_parameter_value then null;end;
 perform public.admin_tuktuk_company_prepare_access_v2(p,pr,'profile-manager@example.test');
 begin perform public.admin_tuktuk_company_prepare_access_v2(p,c,'profile-manager@example.test');raise exception 'manager allowed another company';exception when insufficient_privilege then null;end;
 x:=public.admin_tuktuk_company_profile_v2(p,pr);
 if x->'access'->>'manager_email'<>'profile-manager@example.test' or x->'access'->>'prepared'<>'true' or x->'access'->>'enabled'<>'false' or x->'contact'->>'email'<>'updated@example.test' then raise exception 'access preparation leaked or activated';end if;
 x:=public.admin_tuktuk_company_manual_terms_v2(p,c,1,k,240,60,300000,'Revisión futura fixture');
 if x->>'version'<>'2' then raise exception 'manual term revision missing';end if;
 if public.admin_tuktuk_company_manual_terms_v2(p,c,1,k,240,60,300000,'Revisión futura fixture')<>x then raise exception 'manual idempotence';end if;
 begin perform public.admin_tuktuk_company_manual_terms_v2(p,c,1,gen_random_uuid(),200,50,300000,'Stale terms fixture');raise exception 'stale terms accepted';exception when invalid_parameter_value then null;end;
 x:=public.admin_tuktuk_company_profile_v2(p,c);
 if x->'manual_terms'->>'version'<>'2' or x->'manual_terms'->>'driver_usd_cents'<>'240' or x->'manual_terms'->>'agency_usd_cents'<>'60' then raise exception 'manual current terms mismatch';end if;
 d:=public.tuktuk_company_manual_add_day_v1(p,c,gen_random_uuid(),timezone('America/Havana',now())::date-1,a,10);
 perform set_config('profile.new_day',d::text,false);
 h:=public.tuktuk_company_manual_days_v1(p,c);
 if not exists(select 1 from jsonb_array_elements(h) z where z->>'assigned'='15' and z->>'driver_usd_cents'='200' and z->>'agency_usd_cents'='50')
 or not exists(select 1 from jsonb_array_elements(h) z where z->>'id'=d::text and z->>'driver_usd_cents'='240' and z->>'agency_usd_cents'='60') then raise exception 'journal snapshot overwritten';end if;
 begin perform public.admin_tuktuk_company_contract_terms_v2(p,c,2,300,2000,300000);raise exception 'manual contract ordinary write';exception when invalid_parameter_value then null;end;
 x:=public.admin_tuktuk_company_contract_terms_v2(p,pr,2,250,2000,300000);
 if x->>'version'<>'3' then raise exception 'new ordinary contract revision missing';end if;
 h:=public.tuktuk_company_contract_history(pr);
 if jsonb_array_length(h)<>3 or h->0->>'commission_bps'<>'2000' or h->2->>'name'<>'Print Market' then raise exception 'contract history overwritten';end if;
 perform set_config('profile.manual',c::text,false);
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000202',false);
do $$begin
 begin perform public.admin_tuktuk_company_profile_v2('00000000-0000-0000-0000-000000000100',current_setting('profile.print')::uuid);raise exception 'outsider profile read';exception when insufficient_privilege then null;end;
 begin perform public.admin_tuktuk_company_prepare_access_v2('00000000-0000-0000-0000-000000000100',current_setting('profile.print')::uuid,'profile-manager@example.test');raise exception 'outsider prepared access';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_company_issue_print_market_invite(current_setting('profile.print')::uuid);raise exception 'outsider minted invite';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_company_set_access_pilot_enabled(current_setting('profile.print')::uuid,true);raise exception 'outsider enabled access';exception when insufficient_privilege then null;end;
 if has_table_privilege('authenticated','app_private.tuktuk_company_manual_term_versions_v2','SELECT') or has_function_privilege('anon','public.admin_tuktuk_company_profile_v2(uuid,uuid)','execute') then raise exception 'unexpected grant';end if;
end $$;
reset role;
do $$begin
 if (select terms_version from app_private.tuktuk_company_manual_journals_v1 where id=current_setting('profile.new_day')::uuid)<>2 or exists(select 1 from app_private.tuktuk_company_manual_journals_v1 where company_id=current_setting('profile.manual')::uuid and assigned=15 and terms_version is not null) then raise exception 'old journal got inferred version';end if;
 if exists(select 1 from app_private.tuktuk_company_access_pilots where company_id=current_setting('profile.print')::uuid and enabled) or exists(select 1 from app_private.tuktuk_company_invitations where company_id=current_setting('profile.print')::uuid) then raise exception 'access automatically activated or invited';end if;
end $$;
\echo PASS versioned profile, same ID, private access preparation, agreement snapshots
