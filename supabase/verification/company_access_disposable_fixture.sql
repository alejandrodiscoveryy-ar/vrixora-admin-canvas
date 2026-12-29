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

\echo Starting isolated company onboarding and canonical identity regression tests
create role service_role nologin;
alter table public.projects add column status text not null default 'active',add column default_trial_plan text default 'trial',add column owner_id uuid default '00000000-0000-0000-0000-000000000201';
create table public.profiles(id uuid primary key references auth.users(id),email text,created_at timestamptz not null default now());
alter table public.profiles enable row level security;
grant select,insert,update on public.profiles to authenticated;
create policy own_profile on public.profiles for all to authenticated using(id=auth.uid()) with check(id=auth.uid());
create table public.license_plans(project_id uuid references public.projects,code text,license_type text,active boolean,duration_days integer,primary key(project_id,code));
insert into public.license_plans select id,'trial','trial',true,30 from public.projects;
create table public.licenses(id uuid primary key default gen_random_uuid(),project_id uuid references public.projects,user_id uuid references public.profiles,license_key text,license_type text,plan text,status text,activated_at timestamptz,created_by uuid,notes text,duration_days integer,max_devices integer,features jsonb,unique(project_id,user_id));
create table public.license_audit_log(project_id uuid,license_id uuid,action text,detail text,actor_id uuid,metadata jsonb);
create table public.project_roles(code text primary key);
insert into public.project_roles values('owner'),('employee');
create function app_private.generate_license_key() returns text language sql as $$select gen_random_uuid()::text$$;
create function app_private.require_project_permission(p uuid, permission text) returns uuid language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or not exists(select 1 from public.project_members where project_id=p and user_id=auth.uid() and role='owner') then raise exception 'FORBIDDEN' using errcode='42501'; end if;
 return auth.uid();
end $$;
create function app_private.is_project_owner(p uuid) returns boolean language sql stable security definer set search_path='' as $$select exists(select 1 from public.project_members where project_id=p and user_id=auth.uid() and role='owner')$$;
create function app_private.is_project_administrator(p uuid) returns boolean language sql stable as $$select false$$;
CREATE OR REPLACE FUNCTION app_private.on_profile_created_provision_license()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  perform app_private.provision_initial_licenses(new.id);
  return new;
end;
$function$;
CREATE OR REPLACE FUNCTION app_private.provision_initial_licenses(target_profile_id uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare inserted_count integer;
begin
  if target_profile_id is null then return 0; end if;
  insert into public.licenses (
    project_id, user_id, license_key, license_type, plan,
    status, activated_at, created_by, notes
  )
  select
    project.id, profile.id, app_private.generate_license_key(),
    plan.license_type, plan.code,
    case
      when plan.duration_days is null
        or profile.created_at + make_interval(days => plan.duration_days) > now()
        then 'active'
      else 'expired'
    end,
    profile.created_at, project.owner_id,
    'Licencia inicial generada automÃ¡ticamente al registrar el usuario'
  from public.profiles profile
  join public.projects project
    on project.status = 'active' and project.default_trial_plan is not null
  join public.license_plans plan
    on plan.project_id = project.id
   and plan.code = project.default_trial_plan
   and plan.active
  where profile.id = target_profile_id
  on conflict (project_id, user_id) do nothing;
  get diagnostics inserted_count = row_count;
  return inserted_count;
end;
$function$;
CREATE OR REPLACE FUNCTION public.admin_upsert_project_member(target_project_id uuid, target_email text, target_role text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  target_user_id uuid;
begin
  perform app_private.require_project_permission(target_project_id, 'members.manage');

  if target_role = 'owner'
     or not exists (
       select 1
       from public.project_roles role_definition
       where role_definition.code = target_role
     ) then
    raise exception 'INVALID_ASSIGNABLE_ROLE' using errcode = '22023';
  end if;

  select id into target_user_id
  from public.profiles
  where lower(email) = lower(btrim(target_email));

  if target_user_id is null then
    raise exception 'USER_NOT_FOUND' using errcode = 'P0002';
  end if;

  if exists (
    select 1
    from public.projects
    where id = target_project_id and owner_id = target_user_id
  ) then
    raise exception 'PROJECT_OWNER_ROLE_CANNOT_CHANGE' using errcode = '42501';
  end if;

  insert into public.project_members(project_id, user_id, role)
  values (target_project_id, target_user_id, target_role)
  on conflict (project_id, user_id) do update
  set role = excluded.role;
end;
$function$;
CREATE OR REPLACE FUNCTION public.admin_add_project_member_by_email(target_project_id uuid, target_email text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  target_user_id uuid;
begin
  if auth.uid() is null or not (app_private.is_project_owner(target_project_id) or app_private.is_project_administrator(target_project_id)) then
    raise exception 'Only the project owner can add members'
      using errcode = '42501';
  end if;

  select id into target_user_id
  from public.profiles
  where lower(email) = lower(btrim(target_email));

  if target_user_id is null then
    raise exception 'The user does not exist'
      using errcode = 'P0002';
  end if;

  if exists (
    select 1
    from public.projects
    where id = target_project_id and owner_id = target_user_id
  ) then
    raise exception 'The project owner is already assigned'
      using errcode = '22023';
  end if;

  insert into public.project_members (project_id, user_id, role)
  values (target_project_id, target_user_id, 'employee')
  on conflict (project_id, user_id)
  do update set role = 'employee';
end;
$function$;
CREATE OR REPLACE FUNCTION public.admin_create_license(target_project_id uuid, target_email text, target_license_type text, target_plan text, target_status text DEFAULT 'pending'::text, target_duration_days integer DEFAULT NULL::integer, target_activated_at timestamp with time zone DEFAULT now(), target_max_devices integer DEFAULT NULL::integer, target_features jsonb DEFAULT NULL::jsonb, target_notes text DEFAULT NULL::text, target_license_key text DEFAULT NULL::text)
 RETURNS licenses
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  actor uuid;
  target_user_id uuid;
  created_license public.licenses%rowtype;
begin
  actor := app_private.require_project_permission(target_project_id, 'licenses.manage');
  select id into target_user_id from public.profiles
  where lower(email) = lower(btrim(target_email));
  if target_user_id is null then raise exception 'USER_NOT_FOUND' using errcode = 'P0002'; end if;
  if exists (
    select 1 from public.licenses
    where project_id = target_project_id and user_id = target_user_id
  ) then
    raise exception 'LICENSE_ALREADY_EXISTS' using errcode = '23505';
  end if;
  insert into public.licenses (
    project_id, user_id, license_key, license_type, plan, status,
    duration_days, max_devices, features, notes, activated_at, created_by
  ) values (
    target_project_id, target_user_id,
    coalesce(nullif(btrim(target_license_key), ''), app_private.generate_license_key()),
    target_license_type, target_plan, target_status, target_duration_days,
    target_max_devices, target_features, nullif(btrim(target_notes), ''),
    target_activated_at, actor
  )
  returning * into created_license;
  insert into public.license_audit_log
    (project_id, license_id, action, detail, actor_id, metadata)
  values (
    target_project_id, created_license.id, 'license_created',
    'Licencia creada desde el panel administrativo', actor,
    jsonb_build_object('new', to_jsonb(created_license))
  );
  return created_license;
end;
$function$;
revoke all on function app_private.provision_initial_licenses(uuid),app_private.on_profile_created_provision_license() from PUBLIC,anon,authenticated;
revoke all on function public.admin_add_project_member_by_email(uuid,text) from PUBLIC,anon,authenticated;
grant execute on function public.admin_add_project_member_by_email(uuid,text) to service_role;
revoke all on function public.admin_upsert_project_member(uuid,text,text),public.admin_create_license(uuid,text,text,text,text,integer,timestamptz,integer,jsonb,text,text) from PUBLIC,anon;
grant execute on function public.admin_upsert_project_member(uuid,text,text),public.admin_create_license(uuid,text,text,text,text,integer,timestamptz,integer,jsonb,text,text) to authenticated,service_role;
create trigger provision_initial_license_after_profile_insert after insert on public.profiles for each row execute function app_private.on_profile_created_provision_license();
insert into auth.users(id,email,email_confirmed_at) values
 ('00000000-0000-0000-0000-000000000206','before-claim@example.test',null),
 ('00000000-0000-0000-0000-000000000207','claim-first@example.test',now()),
 ('00000000-0000-0000-0000-000000000208','dual@example.test',now()),
 ('00000000-0000-0000-0000-000000000209','normal@example.test',now()),
 ('00000000-0000-0000-0000-000000000210','spoof@example.test',now()),
 ('00000000-0000-0000-0000-000000000211','canonical@example.test',now()),
 ('00000000-0000-0000-0000-000000000212','ambiguous@example.test',now()),
 ('00000000-0000-0000-0000-000000000213','AMBIGUOUS@example.test',now()),
 ('00000000-0000-0000-0000-000000000214','banned@example.test',now()),
 ('00000000-0000-0000-0000-000000000215','unverified-admin@example.test',null);
update auth.users set banned_until=now()+interval '1 day' where id='00000000-0000-0000-0000-000000000214';
-- Historic app user had a normal trial before being invited. Save its exact state.
insert into public.profiles(id,email) values('00000000-0000-0000-0000-000000000208','dual@example.test');
create temporary table prior_dual_licenses as select * from public.licenses where user_id='00000000-0000-0000-0000-000000000208';
\ir ../../docs/security/tuktuk-company-onboarding-candidate.sql
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
select public.tuktuk_company_invite(:'ca','before-claim@example.test',48) as before_i \gset
select public.tuktuk_company_invite(:'ca','claim-first@example.test',48) as first_i \gset
select public.tuktuk_company_invite(:'ca','dual@example.test',48) as dual_i \gset
select public.tuktuk_company_invite(:'ca','ambiguous@example.test',48) as ambiguous_i \gset
select set_config('test.ambiguous_i',:'ambiguous_i',false);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000206',false);
-- Even a legacy callback before confirmed email cannot grant any trials.
insert into public.profiles(id,email) values(auth.uid(),'arbitrary@example.test');
reset role;
do $$begin
 if exists(select 1 from public.licenses where user_id='00000000-0000-0000-0000-000000000206') then raise exception 'trial before confirmation'; end if;
 if not exists(select 1 from app_private.tuktuk_company_only_identities where user_id='00000000-0000-0000-0000-000000000206') then raise exception 'sticky guard missing';end if;
end $$;
update auth.users set email_confirmed_at=now() where id='00000000-0000-0000-0000-000000000206';
set role authenticated;
select public.tuktuk_company_claim(:'before_i');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000207',false);
select public.tuktuk_company_claim(:'first_i');
reset role;
do $$begin
 if exists(select 1 from public.profiles where id='00000000-0000-0000-0000-000000000207') then raise exception 'claim created shared profile'; end if;
end $$;
set role authenticated;
insert into public.profiles(id,email) values(auth.uid(),'claim-first@example.test');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000208',false);
select public.tuktuk_company_claim(:'dual_i');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000209',false);
insert into public.profiles(id,email) values(auth.uid(),'normal@example.test');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000210',false);
insert into public.profiles(id,email) values(auth.uid(),'canonical@example.test');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000211',false);
insert into public.profiles(id,email) values(auth.uid(),'different@example.test');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000212',false);
do $$begin
 begin perform public.tuktuk_company_claim(current_setting('test.ambiguous_i')::uuid);raise exception 'ambiguous claim'; exception when insufficient_privilege then null;end;
 begin delete from app_private.tuktuk_company_only_identities where user_id=auth.uid();raise exception 'user altered marker';exception when insufficient_privilege then null;end;
 begin perform app_private.provision_initial_licenses(auth.uid());raise exception 'direct provisioning';exception when insufficient_privilege then null;end;
end $$;
reset role;
insert into public.profiles(id,email) select id,email from auth.users where id in ('00000000-0000-0000-0000-000000000212','00000000-0000-0000-0000-000000000213','00000000-0000-0000-0000-000000000214','00000000-0000-0000-0000-000000000215');
do $$begin
 if exists(select 1 from public.licenses where user_id in ('00000000-0000-0000-0000-000000000206','00000000-0000-0000-0000-000000000207')) then raise exception 'company-only trial minted';end if;
 if (select count(*) from public.licenses where user_id='00000000-0000-0000-0000-000000000209')<>2 then raise exception 'normal onboarding regressed';end if;
 if exists(select * from prior_dual_licenses except select * from public.licenses) or (select count(*) from public.licenses where user_id='00000000-0000-0000-0000-000000000208')<>2 then raise exception 'prior dual licenses changed';end if;
 if has_function_privilege('authenticated','app_private.tuktuk_company_suppress_trial(uuid)','EXECUTE') or has_function_privilege('authenticated','app_private.tuktuk_verified_email_identity(text)','EXECUTE') then raise exception 'private helper exposed'; end if;
end $$;
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
select public.admin_upsert_project_member('00000000-0000-0000-0000-000000000100',' CANONICAL@example.test ','employee');
do $$begin
 begin perform public.admin_upsert_project_member('00000000-0000-0000-0000-000000000100','ambiguous@example.test','employee');raise exception 'ambiguous assignment';exception when no_data_found then null;end;
 begin perform public.admin_upsert_project_member('00000000-0000-0000-0000-000000000100','banned@example.test','employee');raise exception 'banned assignment';exception when no_data_found then null;end;
 begin perform public.admin_upsert_project_member('00000000-0000-0000-0000-000000000100','unverified-admin@example.test','employee');raise exception 'unconfirmed assignment';exception when no_data_found then null;end;
end $$;
select public.tuktuk_company_revoke_member(:'ca','00000000-0000-0000-0000-000000000207');
reset role;
do $$begin
 if not exists(select 1 from public.project_members where user_id='00000000-0000-0000-0000-000000000211' and role='employee') or exists(select 1 from public.project_members where user_id='00000000-0000-0000-0000-000000000210') then raise exception 'profile spoof redirected admin assignment';end if;
 if app_private.provision_initial_licenses('00000000-0000-0000-0000-000000000207')<>0 then raise exception 'revocation allowed trial';end if;
end $$;

-- License authoring uses the same canonical identity, independently of membership authoring.
insert into public.projects(id,slug,default_trial_plan) values('00000000-0000-0000-0000-000000000102','manual-only',null);
insert into public.project_members values('00000000-0000-0000-0000-000000000102','00000000-0000-0000-0000-000000000201','owner');
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
select (public.admin_create_license('00000000-0000-0000-0000-000000000102','canonical@example.test','trial','trial')).user_id;
reset role;
do $$begin
 if not exists(select 1 from public.licenses where project_id='00000000-0000-0000-0000-000000000102' and user_id='00000000-0000-0000-0000-000000000211') or exists(select 1 from public.licenses where project_id='00000000-0000-0000-0000-000000000102' and user_id='00000000-0000-0000-0000-000000000210') then raise exception 'profile spoof redirected license';end if;
end $$;
\echo Isolated onboarding and canonical identity regressions passed.

-- Delayed callback must not mint an unrelated trial after expiration or revoked invitation.
insert into auth.users(id,email,email_confirmed_at) values
 ('00000000-0000-0000-0000-000000000216','late-expired@example.test',now()),
 ('00000000-0000-0000-0000-000000000217','late-revoked@example.test',now());
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
select public.tuktuk_company_invite(:'ca','late-expired@example.test',48) as late_expired \gset
select public.tuktuk_company_invite(:'ca','late-revoked@example.test',48) as late_revoked \gset
select public.tuktuk_company_revoke_invite(:'ca',:'late_revoked');
reset role;
update app_private.tuktuk_company_invitations set created_at=now()-interval '3 days',expires_at=now()-interval '1 day' where id=:'late_expired';
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000216',false);
insert into public.profiles(id,email) values(auth.uid(),'late-expired@example.test');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000217',false);
insert into public.profiles(id,email) values(auth.uid(),'late-revoked@example.test');
reset role;
do $$begin
 if exists(select 1 from public.licenses where user_id in ('00000000-0000-0000-0000-000000000216','00000000-0000-0000-0000-000000000217')) then raise exception 'late callback minted trial';end if;
end $$;
\echo Revoked and expired invitation callback tests passed.
