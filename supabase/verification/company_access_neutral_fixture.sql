\set ON_ERROR_STOP on
-- Disposable cluster only; exact deployed tenant access baseline.
\ir company_applied_migrations_fixture.sql
\ir ../../docs/security/tuktuk-company-access-neutral-candidate.sql
do $$declare p record;r text;begin
 for p in select f.oid,f.proname,f.prosecdef from pg_proc f join pg_namespace n on n.oid=f.pronamespace where n.nspname in ('public','app_private') and f.proname in ('tuktuk_company_access_pilot_companies_v2','tuktuk_company_access_pilot_claim_v2') loop
  foreach r in array array['anon','authenticated','service_role'] loop
   if has_function_privilege(r,p.oid,'execute') then raise exception 'Unexpected grant: % %',p.proname,r;end if;
  end loop;
 end loop;
 if exists(select 1 from public.tuktuk_company_accounts) or exists(select 1 from public.tuktuk_company_memberships) or exists(select 1 from app_private.tuktuk_company_access_pilots) then raise exception 'Unexpected seed';end if;
end $$;
-- Temporary grants to exercise guarded candidate functions only in this disposable cluster.
grant execute on function app_private.tuktuk_company_access_pilot_companies_v2(),public.tuktuk_company_access_pilot_companies_v2(),app_private.tuktuk_company_access_pilot_claim_v2(uuid),public.tuktuk_company_access_pilot_claim_v2(uuid) to authenticated;
insert into public.projects values('00000000-0000-0000-0000-000000000100','tuktuk-control'),('00000000-0000-0000-0000-000000000101','other');
insert into auth.users(id,email,email_confirmed_at) values
 ('00000000-0000-0000-0000-000000000201','owner@example.test',now()),
 ('00000000-0000-0000-0000-000000000202','a@example.test',now()),
 ('00000000-0000-0000-0000-000000000203','b@example.test',now()),
 ('00000000-0000-0000-0000-000000000204','unconfirmed@example.test',null);
insert into public.project_members values('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000201','owner');
insert into public.tuktuk_company_accounts(id,project_id,name) values
 ('00000000-0000-0000-0000-000000000301','00000000-0000-0000-0000-000000000100','Empresa A'),
 ('00000000-0000-0000-0000-000000000302','00000000-0000-0000-0000-000000000100','Empresa B'),
 ('00000000-0000-0000-0000-000000000303','00000000-0000-0000-0000-000000000100','Empresa C deshabilitada'),
 ('00000000-0000-0000-0000-000000000304','00000000-0000-0000-0000-000000000100','Empresa D ajena'),
 ('00000000-0000-0000-0000-000000000305','00000000-0000-0000-0000-000000000101','Otro proyecto'),
 ('00000000-0000-0000-0000-000000000306','00000000-0000-0000-0000-000000000100','Empresa E revocada');
insert into app_private.tuktuk_company_access_pilots(company_id,project_id,manager_user_id,enabled) values
 ('00000000-0000-0000-0000-000000000301','00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000202',true),
 ('00000000-0000-0000-0000-000000000302','00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000202',true),
 ('00000000-0000-0000-0000-000000000303','00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000202',false),
 ('00000000-0000-0000-0000-000000000304','00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000203',true),
 ('00000000-0000-0000-0000-000000000305','00000000-0000-0000-0000-000000000101','00000000-0000-0000-0000-000000000202',true),
 ('00000000-0000-0000-0000-000000000306','00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000202',true);
insert into public.tuktuk_company_memberships(company_id,project_id,user_id,active) values
 ('00000000-0000-0000-0000-000000000301','00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000202',true),
 ('00000000-0000-0000-0000-000000000303','00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000202',true),
 ('00000000-0000-0000-0000-000000000304','00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000203',true),
 ('00000000-0000-0000-0000-000000000304','00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000202',true),
 ('00000000-0000-0000-0000-000000000305','00000000-0000-0000-0000-000000000101','00000000-0000-0000-0000-000000000202',true),
 ('00000000-0000-0000-0000-000000000306','00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000202',false);
insert into app_private.tuktuk_company_invitations(id,company_id,email_normalized,created_by,expires_at) values
 ('00000000-0000-0000-0000-000000000401','00000000-0000-0000-0000-000000000302','a@example.test','00000000-0000-0000-0000-000000000201',now()+interval '1 day'),
 ('00000000-0000-0000-0000-000000000402','00000000-0000-0000-0000-000000000303','a@example.test','00000000-0000-0000-0000-000000000201',now()+interval '1 day'),
 ('00000000-0000-0000-0000-000000000403','00000000-0000-0000-0000-000000000304','b@example.test','00000000-0000-0000-0000-000000000201',now()+interval '1 day'),
 ('00000000-0000-0000-0000-000000000404','00000000-0000-0000-0000-000000000306','b@example.test','00000000-0000-0000-0000-000000000201',now()+interval '1 day');
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000202',false);
do $$declare x jsonb; token uuid;begin
 x:=public.tuktuk_company_access_pilot_companies_v2();
 if jsonb_array_length(x)<>1 or x->0->>'name'<>'Empresa A' or (x->0)-array['id','project_id','name']::text[]<>'{}'::jsonb then raise exception 'Wrong discovery %',x;end if;
 foreach token in array array['00000000-0000-0000-0000-000000000402'::uuid,'00000000-0000-0000-0000-000000000403'::uuid,'00000000-0000-0000-0000-000000000404'::uuid] loop
  begin perform public.tuktuk_company_access_pilot_claim_v2(token);raise exception 'Invalid claim allowed';exception when insufficient_privilege then null;end;
 end loop;
 if public.tuktuk_company_access_pilot_claim_v2('00000000-0000-0000-0000-000000000401')<>'00000000-0000-0000-0000-000000000302'::uuid then raise exception 'Neutral claim wrong company';end if;
 x:=public.tuktuk_company_access_pilot_companies_v2();
 if jsonb_array_length(x)<>2 or x->1->>'name'<>'Empresa B' then raise exception 'Multi tenant claim missing';end if;
 begin perform public.tuktuk_company_access_pilot_claim_v2('00000000-0000-0000-0000-000000000401');raise exception 'Replay allowed';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000203',false);
do $$begin if public.tuktuk_company_access_pilot_companies_v2()->0->>'name'<>'Empresa D ajena' or jsonb_array_length(public.tuktuk_company_access_pilot_companies_v2())<>1 then raise exception 'Actor B leak';end if;end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
do $$begin if public.tuktuk_company_access_pilot_companies_v2()<>'[]'::jsonb then raise exception 'Owner bypass';end if;end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000204',false);
do $$begin if public.tuktuk_company_access_pilot_companies_v2()<>'[]'::jsonb then raise exception 'Unconfirmed leak';end if;end $$;
reset role;
update app_private.tuktuk_company_access_pilots set enabled=false where company_id='00000000-0000-0000-0000-000000000302';
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000202',false);
do $$begin if jsonb_array_length(public.tuktuk_company_access_pilot_companies_v2())<>1 then raise exception 'Disable did not revoke';end if;end $$;
reset role;
insert into public.project_members values('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000202','owner');
set role authenticated;
do $$begin if public.tuktuk_company_access_pilot_companies_v2()<>'[]'::jsonb then raise exception 'Dual role bypass';end if;end $$;
reset role;
do $$begin
 if (select count(*) from app_private.tuktuk_company_access_audit where invitation_id='00000000-0000-0000-0000-000000000401')<>1 or (select count(*) from app_private.tuktuk_company_invitations where consumed_at is not null)<>1 then raise exception 'Claim audit or consumption mismatch';end if;
end $$;
\echo PASS neutral access: exact membership, enabled binding, claim, actor/tenant, revocation, no anonymous/public grants.
