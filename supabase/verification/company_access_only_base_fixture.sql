\set ON_ERROR_STOP on
-- Disposable PostgreSQL only. Minimal shapes mirror audited production metadata.
create role anon nologin;
create role authenticated nologin;
create schema auth;
create schema app_private;
grant usage on schema auth,public,app_private to authenticated;
grant usage on schema auth,public to anon;
create table auth.users(id uuid primary key,email text,email_confirmed_at timestamptz,deleted_at timestamptz,banned_until timestamptz,is_anonymous boolean default false);
create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
create table public.projects(id uuid primary key,slug text not null);
create table public.project_members(project_id uuid references public.projects, user_id uuid references auth.users,role text,primary key(project_id,user_id));
create function app_private.has_project_permission(target_project_id uuid,target_permission text) returns boolean language sql stable security definer set search_path='' as $$select exists(select 1 from public.project_members where project_id=target_project_id and user_id=auth.uid() and role='owner' and target_permission='members.manage')$$;
create table public.project_exchange_settings(project_id uuid primary key references public.projects,base_currency text,charge_currency text,auto_currency text,auto_sync_enabled boolean,rate_mode text,rate_source text,last_auto_sync_status text,current_rate numeric,rate_updated_at timestamptz);
\ir ../../docs/security/tuktuk-company-access-candidate.sql
insert into public.projects values('00000000-0000-0000-0000-000000000100','tuktuk-control'),('00000000-0000-0000-0000-000000000101','other');
insert into auth.users(id,email,email_confirmed_at) values
 ('00000000-0000-0000-0000-000000000201','admin@example.test',now()),
 ('00000000-0000-0000-0000-000000000202','a@example.test',now()),
 ('00000000-0000-0000-0000-000000000203','b@example.test',now()),
 ('00000000-0000-0000-0000-000000000204','outsider@example.test',now()),
 ('00000000-0000-0000-0000-000000000205','unconfirmed@example.test',null);
insert into public.project_members values('00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000201','owner');
insert into public.project_exchange_settings values('00000000-0000-0000-0000-000000000100','USD','CUP','USD',true,'automatic','elTOQUE','ok',970,now());
-- Role switch, claims and checked failures in one disposable session.
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
select public.tuktuk_company_save_contract('00000000-0000-0000-0000-000000000100',null,'Empresa A',250,1500)->>'company_id' as ca \gset
select public.tuktuk_company_save_contract('00000000-0000-0000-0000-000000000100',null,'Empresa B',300,2000)->>'company_id' as cb \gset
select public.tuktuk_company_invite(:'ca',' A@EXAMPLE.TEST ',48) as ia \gset
select public.tuktuk_company_invite(:'cb','b@example.test',48) as ib \gset
select public.tuktuk_company_invite(:'ca','unconfirmed@example.test',48) as iu \gset
select public.tuktuk_company_invite(:'cb','outsider@example.test',48) as ir \gset
select public.tuktuk_company_invite(:'cb','outsider@example.test',48) as ie \gset
select public.tuktuk_company_revoke_invite(:'cb',:'ie') as revoked \gset
select public.tuktuk_company_invite(:'cb','outsider@example.test',48) as ix \gset
reset role;
update app_private.tuktuk_company_invitations set created_at=now()-interval '3 days',expires_at=now()-interval '1 day' where id=:'ix';
set role authenticated;
select set_config('test.ca',:'ca',false),set_config('test.cb',:'cb',false),set_config('test.ia',:'ia',false),set_config('test.ib',:'ib',false),set_config('test.iu',:'iu',false),set_config('test.ir',:'ie',false),set_config('test.ix',:'ix',false);
do $$declare q jsonb; begin
  if (select count(*) from public.tuktuk_company_accounts)<>2 then raise exception 'admin cannot view 2 companies'; end if;
  q:=public.tuktuk_company_price_preview(current_setting('test.ca')::uuid,5);
  if q->>'cup_cents'<>'1212500' or q->>'usd_cents'<>'1250' or q->>'commission_cup_cents'<>'181875' or q->>'driver_net_cup_cents'<>'1030625' then raise exception 'bad quote: %',q;end if;
  q:=public.tuktuk_company_price_preview(current_setting('test.cb')::uuid,5);
  if q->>'cup_cents'<>'1455000' or q->>'commission_cup_cents'<>'291000' then raise exception 'bad second company quote';end if;
  begin perform public.tuktuk_company_save_contract('00000000-0000-0000-0000-000000000101',null,'bad',250,1500);raise exception 'other project accepted';exception when insufficient_privilege then null;end;
end $$;
select public.tuktuk_company_save_contract('00000000-0000-0000-0000-000000000100',:'ca','Empresa A',280,1700);
do $$declare h jsonb; begin
 h:=public.tuktuk_company_contract_history(current_setting('test.ca')::uuid);
 if jsonb_array_length(h)<>2 or h->0->>'usd_cents'<>'280' or h->1->>'usd_cents'<>'250' or h->1->>'commission_bps'<>'1500' then raise exception 'immutable history failed';end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000204',false);
do $$begin
 if exists(select 1 from public.tuktuk_company_accounts) then raise exception 'outsider reads companies';end if;
 begin perform public.tuktuk_company_claim(current_setting('test.ia')::uuid);raise exception 'wrong verified email claimed';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_company_claim(current_setting('test.ir')::uuid);raise exception 'revoked invitation claimed';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_company_claim(current_setting('test.ix')::uuid);raise exception 'expired invitation claimed';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000205',false);
do $$begin
 begin perform public.tuktuk_company_claim(current_setting('test.iu')::uuid);raise exception 'unverified email claimed';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000202',false);
select public.tuktuk_company_claim(:'ia');
do $$declare q jsonb; begin
 if (select count(*) from public.tuktuk_company_accounts)<>1 or not exists(select 1 from public.tuktuk_company_accounts where id=current_setting('test.ca')::uuid) then raise exception 'tenant A isolation failed';end if;
 if (select count(*) from public.tuktuk_company_memberships)<>1 then raise exception 'membership isolation failed';end if;
 q:=public.tuktuk_company_price_preview(current_setting('test.ca')::uuid,5);
 if q->>'usd_cents'<>'1400' or q->>'contract_version'<>'2' or q ? 'commission_bps' or q ? 'commission_cup_cents' then raise exception 'company preview exposed internal terms';end if;
 begin perform public.tuktuk_company_price_preview(current_setting('test.cb')::uuid,1);raise exception 'cross tenant price';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_company_contract_history(current_setting('test.ca')::uuid);raise exception 'private history exposed';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_company_claim(current_setting('test.ia')::uuid);raise exception 'invitation replay';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_company_invite(current_setting('test.ca')::uuid,'outsider@example.test',48);raise exception 'tenant invited outsider';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_company_save_contract('00000000-0000-0000-0000-000000000100',current_setting('test.ca')::uuid,'bad',100,0);raise exception 'member edited contract';exception when insufficient_privilege then null;end;
 begin update public.tuktuk_company_accounts set name='bad';raise exception 'direct write';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000203',false);
select public.tuktuk_company_claim(:'ib');
do $$begin
 if (select count(*) from public.tuktuk_company_accounts)<>1 or not exists(select 1 from public.tuktuk_company_accounts where id=current_setting('test.cb')::uuid) then raise exception 'tenant B isolation failed';end if;
end $$;
reset role;
do $$begin
 if (select count(*) from public.project_members)<>1 then raise exception 'company became admin member';end if;
 if (select count(*) from app_private.tuktuk_company_contract_versions)<>3 then raise exception 'history overwritten';end if;
 if has_table_privilege('authenticated','app_private.tuktuk_company_contract_versions','SELECT') or has_table_privilege('authenticated','app_private.tuktuk_company_invitations','SELECT') or has_table_privilege('anon','public.tuktuk_company_accounts','SELECT') or has_function_privilege('anon','public.tuktuk_company_claim(uuid)','EXECUTE') then raise exception 'excessive grants';end if;
end $$;
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
select public.tuktuk_company_revoke_member(:'ca','00000000-0000-0000-0000-000000000202');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000202',false);
do $$begin
 if exists(select 1 from public.tuktuk_company_accounts) then raise exception 'revoked member still reads';end if;
 begin perform public.tuktuk_company_claim(current_setting('test.ia')::uuid);raise exception 'revoked user reclaimed consumed invitation';exception when insufficient_privilege then null;end;
end $$;
reset role;
set role anon;
select set_config('request.jwt.claim.sub','',false);
do $$begin begin perform public.tuktuk_company_claim(current_setting('test.ia')::uuid);raise exception 'anon rpc';exception when insufficient_privilege then null;end;end $$;
reset role;
update public.project_exchange_settings set rate_updated_at=now()-interval '2 days';
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000203',false);
do $$begin
 begin perform public.tuktuk_company_price_preview(current_setting('test.cb')::uuid,1);raise exception 'stale FX accepted';exception when invalid_parameter_value then null;end;
end $$;
reset role;
\echo Company tenant isolation, contract versions, verified email, revoked invitations, quotes and grants passed.

create role service_role nologin;
