\set ON_ERROR_STOP on
\ir ../../docs/security/tuktuk-company-direct-intake-contents-v4-candidate.sql
-- Previous exact fixture ended with the intake policy disabled.
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',false);
select set_config('intake.contents','[{"parcel_key":"A","order_ref":"ORD-42","supplier":"Proveedor Alfa","package_count":2,"observations":"Synthetic leave at door","products":[{"name":"Synthetic eggs","quantity":"2.250","unit":"kg"},{"name":"Synthetic bread","quantity":null,"unit":null}]}]',false);
do $$begin
 if has_function_privilege('authenticated','public.tuktuk_company_portal_intake_submit_v4(uuid,uuid,jsonb,jsonb,integer)','execute') or has_function_privilege('authenticated','public.admin_tuktuk_company_intake_contents_v4(uuid,uuid)','execute') or has_function_privilege('anon','public.tuktuk_company_portal_intake_contents_v4(uuid,uuid)','execute') or has_table_privilege('authenticated','app_private.tuktuk_company_intake_contents_v4','SELECT') then raise exception 'Release unexpectedly enabled';end if;
 begin perform app_private.tuktuk_company_portal_intake_submit_v4(current_setting('intake.company')::uuid,gen_random_uuid(),current_setting('intake.deliveries')::jsonb,current_setting('intake.contents')::jsonb,2);raise exception 'Disabled submit accepted';exception when insufficient_privilege then null;end;
end $$;
update app_private.tuktuk_company_intake_policy_v3 set enabled=true;
select app_private.tuktuk_company_portal_intake_submit_v4(current_setting('intake.company')::uuid,'00000000-0000-0000-0000-000000000304',current_setting('intake.deliveries')::jsonb,current_setting('intake.contents')::jsonb,2)->>'id' content_intake \gset
select set_config('intake.content_id',:'content_intake',false);
do $$declare q jsonb;k uuid:=gen_random_uuid();d jsonb:=current_setting('intake.deliveries')::jsonb;c jsonb:=current_setting('intake.contents')::jsonb;company uuid:=current_setting('intake.company')::uuid;begin
 q:=app_private.tuktuk_company_portal_intake_submit_v4(company,'00000000-0000-0000-0000-000000000304',d,c,2);
 if q->>'id' is distinct from current_setting('intake.content_id') then raise exception 'Replay changed id';end if;
 q:=app_private.tuktuk_company_portal_intake_contents_v4(company,current_setting('intake.content_id')::uuid);
 if q->>'company_id' is distinct from company::text or q->>'preferred_vehicles' is distinct from '2' or q->'contents' is distinct from c then raise exception 'Content mismatch %',q;end if;
 q:=app_private.tuktuk_company_portal_intake_contents_v4(company,current_setting('intake.new_id')::uuid);
 if q->'contents' is distinct from '[]'::jsonb or q->'preferred_vehicles' is distinct from 'null'::jsonb then raise exception 'Legacy content inferred';end if;
 begin perform app_private.tuktuk_company_portal_intake_submit_v4(company,'00000000-0000-0000-0000-000000000304',d,c,3);raise exception 'Changed preference replay accepted';exception when invalid_parameter_value then null;end;
 begin perform app_private.tuktuk_company_portal_intake_submit_v4(company,'00000000-0000-0000-0000-000000000303',d,c,2);raise exception 'Legacy retrofit accepted';exception when invalid_parameter_value then null;end;
 begin perform app_private.tuktuk_company_portal_intake_submit_v4(company,k,d,jsonb_set(c,'{0,parcel_key}','"wrong"'),2);raise exception 'Invalid key accepted';exception when invalid_parameter_value then null;end;
 if exists(select 1 from app_private.tuktuk_company_intakes_v3 where request_key=k) then raise exception 'Failed request persisted';end if;
 begin perform app_private.tuktuk_company_portal_intake_submit_v4(company,k,d,jsonb_set(c,'{0,products,0,quantity}','"0"'),2);raise exception 'Invalid product accepted';exception when invalid_parameter_value then null;end;
 begin perform app_private.tuktuk_company_portal_intake_submit_v4(company,k,d,jsonb_set(c,'{0,observations}','"=malicious"'),2);raise exception 'Invalid observation accepted';exception when invalid_parameter_value then null;end;
 begin perform app_private.tuktuk_company_portal_intake_submit_v4(company,'00000000-0000-0000-0000-000000000304',d,jsonb_set(c,'{0,observations}','"Changed"'),2);raise exception 'Observation replay accepted';exception when invalid_parameter_value then null;end;
 begin perform app_private.tuktuk_company_portal_intake_submit_v4(company,k,d,jsonb_set(c,'{0,supplier}','"=danger"'),2);raise exception 'Invalid supplier accepted';exception when invalid_parameter_value then null;end;
 begin perform app_private.tuktuk_company_portal_intake_submit_v4(company,'00000000-0000-0000-0000-000000000304',d,jsonb_set(c,'{0,supplier}','"Proveedor Beta"'),2);raise exception 'Supplier replay changed';exception when invalid_parameter_value then null;end;
 begin perform app_private.tuktuk_company_portal_intake_submit_v4(company,k,d,c,4);raise exception 'Invalid vehicles accepted';exception when invalid_parameter_value then null;end;
 begin perform app_private.tuktuk_company_portal_intake_submit_v4(company,k,d||jsonb_set(d,'{0,parcel_key}','"B"'),c||jsonb_set(c,'{0,parcel_key}','"B"'),1);raise exception 'Duplicate order ref accepted';exception when invalid_parameter_value then null;end;
 begin perform app_private.tuktuk_company_portal_intake_submit_v4(company,k,d||jsonb_set(d,'{0,parcel_key}','"B"'),jsonb_set(c,'{0,supplier}','null')||jsonb_set(jsonb_set(c,'{0,parcel_key}','"B"'),'{0,supplier}','null'),1);raise exception 'Duplicate unknown-supplier reference accepted';exception when invalid_parameter_value then null;end;
 if exists(select 1 from app_private.tuktuk_company_intakes_v3 where request_key=k) then raise exception 'Failed validation persisted';end if;
 q:=app_private.tuktuk_company_portal_intake_submit_v4(company,gen_random_uuid(),d||jsonb_set(d,'{0,parcel_key}','"B"')||jsonb_set(d,'{0,parcel_key}','"C"')||jsonb_set(d,'{0,parcel_key}','"D"'),
 c||jsonb_set(jsonb_set(c,'{0,parcel_key}','"B"'),'{0,supplier}','"Proveedor Beta"')||jsonb_set(jsonb_set(c,'{0,parcel_key}','"C"'),'{0,supplier}','null')||jsonb_set(jsonb_set(c,'{0,parcel_key}','"D"'),'{0,supplier}','"proveedor Alfa"'),2);
 q:=app_private.tuktuk_company_portal_intake_contents_v4(company,(q->>'id')::uuid);
 if jsonb_array_length(q->'contents')<>4 or q->'contents'->1->>'supplier' is distinct from 'Proveedor Beta' or q->'contents'->2->'supplier' is distinct from 'null'::jsonb or q->'contents'->3->>'supplier' is distinct from 'proveedor Alfa' then raise exception 'Supplier-scoped reference collision or case changed %',q;end if;
 q:=app_private.tuktuk_company_portal_intake_submit_v4(company,gen_random_uuid(),d||jsonb_set(d,'{0,parcel_key}','"B"'),jsonb_set(c,'{0,order_ref}','null')||jsonb_set(jsonb_set(c,'{0,parcel_key}','"B"'),'{0,order_ref}','null'),1);
 q:=app_private.tuktuk_company_portal_intake_contents_v4(company,(q->>'id')::uuid);
 if jsonb_array_length(q->'contents')<>2 then raise exception 'Unknown refs collapsed';end if;
 q:=app_private.tuktuk_company_portal_intake_submit_v4(company,k,d,'[{"parcel_key":"A","order_ref":null,"supplier":null,"package_count":null,"observations":null,"products":[]}]',null);
 if q->>'id' is null then raise exception 'Optional unknown data rejected';end if;
 q:=app_private.tuktuk_company_portal_intake_contents_v4(company,(q->>'id')::uuid);
 if q->'contents'->0->'package_count' is distinct from 'null'::jsonb or q->'preferred_vehicles' is distinct from 'null'::jsonb then raise exception 'Unknown data altered';end if;
 begin update app_private.tuktuk_company_intake_contents_v4 set package_count=3 where intake_id=current_setting('intake.content_id')::uuid;raise exception 'Mutation allowed';exception when object_not_in_prerequisite_state then null;end;
end $$;
-- Exercise the exact separate release candidate only in this disposable fixture.
\ir ../../docs/security/tuktuk-company-direct-intake-registration-release-v4-candidate.sql
do $$begin
 if not has_function_privilege('authenticated','public.tuktuk_company_portal_intake_list_v3(uuid,integer)','execute')
 or has_function_privilege('authenticated','public.tuktuk_company_portal_intake_submit_v3(uuid,uuid,jsonb)','execute')
 or has_function_privilege('authenticated','app_private.tuktuk_company_intake_contents_projection_v4(uuid,uuid,uuid)','execute')
 or has_table_privilege('authenticated','app_private.tuktuk_company_intake_contents_v4','SELECT,INSERT,UPDATE,DELETE')
 then raise exception 'Registration release boundaries';end if;
end $$;
set role authenticated;
do $$declare q jsonb;begin
 q:=public.tuktuk_company_portal_intake_list_v3(current_setting('intake.company')::uuid,25);
 if not exists(select 1 from jsonb_array_elements(q) z where z->>'id'=current_setting('intake.content_id')) then raise exception 'Released history cannot read back submitted intake';end if;
 q:=public.tuktuk_company_portal_intake_submit_v4(current_setting('intake.company')::uuid,'00000000-0000-0000-0000-000000000304',current_setting('intake.deliveries')::jsonb,current_setting('intake.contents')::jsonb,2);
 if q->>'id' is distinct from current_setting('intake.content_id') then raise exception 'Released idempotency failed';end if;
 q:=public.tuktuk_company_portal_intake_contents_v4(current_setting('intake.company')::uuid,current_setting('intake.content_id')::uuid);
 if q->'contents' is distinct from current_setting('intake.contents')::jsonb then raise exception 'Released tenant detail mismatch';end if;
end $$;
do $$begin
 begin perform public.admin_tuktuk_company_intake_contents_v4('00000000-0000-0000-0000-000000000100',current_setting('intake.content_id')::uuid);raise exception 'Tenant admin access';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000241',false);
do $$begin
 begin perform public.tuktuk_company_portal_intake_contents_v4(current_setting('intake.company')::uuid,current_setting('intake.content_id')::uuid);raise exception 'Cross tenant read';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_company_portal_intake_submit_v4(current_setting('intake.company')::uuid,gen_random_uuid(),current_setting('intake.deliveries')::jsonb,current_setting('intake.contents')::jsonb,1);raise exception 'Cross tenant write';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
do $$declare q jsonb;begin
 q:=public.admin_tuktuk_company_intake_contents_v4('00000000-0000-0000-0000-000000000100',current_setting('intake.content_id')::uuid);
 if q->'contents' is distinct from current_setting('intake.contents')::jsonb then raise exception 'Admin mismatch';end if;
 begin perform public.admin_tuktuk_company_intake_contents_v4('00000000-0000-0000-0000-000000000101',current_setting('intake.content_id')::uuid);raise exception 'Other project accepted';exception when insufficient_privilege then null;end;
end $$;
reset role;
update app_private.tuktuk_company_intake_policy_v3 set enabled=false;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',false);
do $$begin
 begin perform app_private.tuktuk_company_portal_intake_contents_v4(current_setting('intake.company')::uuid,current_setting('intake.content_id')::uuid);raise exception 'Revoked read accepted';exception when insufficient_privilege then null;end;
 if to_regclass('public.jobs') is not null then raise exception 'Native dispatch touched';end if;
end $$;
\echo PASS: direct content atomicity, idempotency, explicit bultos and vehicle preference, legacy unknown, immutable, tenant/admin isolation and revocation.
