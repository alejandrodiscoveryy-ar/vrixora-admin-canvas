-- CANDIDATE ONLY, after tuktuk-company-access-candidate.sql. NEVER run in production without review.
-- New Empresa signup is Auth-only; never run shared profile initialization in its portal.
-- A private sticky marker stops accidental trial generation even after revocation.
begin;
create table app_private.tuktuk_company_only_identities (
 user_id uuid primary key references auth.users(id) on delete cascade,
 created_at timestamptz not null default now()
);
alter table app_private.tuktuk_company_only_identities enable row level security;
revoke all on app_private.tuktuk_company_only_identities from PUBLIC,anon,authenticated;
-- A confirmed, active, nonanonymous, globally unambiguous Auth identity; never trust profiles.email.
create function app_private.tuktuk_verified_email_identity(p_email text) returns uuid
language sql stable security definer set search_path='' as $$
 select case when count(*)=1 then (array_agg(u.id))[1] else null end
 from auth.users u where lower(btrim(u.email))=lower(btrim(p_email))
   and p_email is not null and btrim(p_email)<>''
   and u.email_confirmed_at is not null and u.deleted_at is null
   and not u.is_anonymous and coalesce(u.banned_until,'-infinity'::timestamptz)<=now()
$$;
revoke all on function app_private.tuktuk_verified_email_identity(text) from PUBLIC,anon,authenticated;
-- Suppression is restrictive only, never an authorization. Match server-maintained invitation
-- to auth email even before confirmation, so a shared callback cannot create trials first.
-- Suppress trial even for a revoked or expired company invitation: a late portal callback
-- must not mint app access. Normal existing profiles and licences are not changed.
-- An explicitly authorized admin may still grant independent eligible application access.
create index tuktuk_company_invitation_email_lookup on app_private.tuktuk_company_invitations(email_normalized);
create function app_private.tuktuk_company_suppress_trial(p_user uuid) returns boolean
language plpgsql security definer set search_path='' as $$
declare e text;
begin
 if exists(select 1 from app_private.tuktuk_company_only_identities where user_id=p_user) then return true; end if;
 select lower(btrim(email)) into e from auth.users where id=p_user and deleted_at is null;
 if e is null then return false; end if;
 if exists(select 1 from app_private.tuktuk_company_invitations i
  where i.email_normalized=e)
  or exists(select 1 from public.tuktuk_company_memberships where user_id=p_user) then
   insert into app_private.tuktuk_company_only_identities(user_id) values(p_user) on conflict do nothing;
   return true;
 end if;
 return false;
end $$;
revoke all on function app_private.tuktuk_company_suppress_trial(uuid) from PUBLIC,anon,authenticated;

create or replace function app_private.tuktuk_company_claim(p_invitation uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare a uuid:=app_private.tuktuk_company_actor(); e text; i app_private.tuktuk_company_invitations%rowtype; c public.tuktuk_company_accounts%rowtype;
begin
  if a is null then raise exception 'INVITATION_FORBIDDEN' using errcode='42501';end if;
  select lower(btrim(email)) into e from auth.users where id=a;
  if app_private.tuktuk_verified_email_identity(e) is distinct from a then raise exception 'INVITATION_FORBIDDEN' using errcode='42501'; end if;
  select company_id into i.company_id from app_private.tuktuk_company_invitations where id=p_invitation;
  select * into c from public.tuktuk_company_accounts where id=i.company_id and active for update;
  if not found then raise exception 'INVITATION_FORBIDDEN' using errcode='42501'; end if;
  select * into i from app_private.tuktuk_company_invitations where id=p_invitation and company_id=c.id for update;
  if not found or e is null or i.email_normalized is distinct from e or i.revoked_at is not null or i.consumed_at is not null or i.expires_at<=now() then raise exception 'INVITATION_FORBIDDEN' using errcode='42501';end if;
  -- No profile is created by company claim. Preserve existing app accounts and licenses.
  if not exists(select 1 from public.profiles where id=a) then
    insert into app_private.tuktuk_company_only_identities(user_id) values(a) on conflict do nothing;
  end if;
  insert into public.tuktuk_company_memberships(company_id,project_id,user_id) values(c.id,c.project_id,a)
  on conflict(company_id,user_id) do update set active=true;
  update app_private.tuktuk_company_invitations set consumed_at=now(),consumed_by=a where id=i.id;
  insert into app_private.tuktuk_company_access_audit(company_id,actor,event,target_user,invitation_id) values(c.id,a,'invite_claimed',a,i.id);
  return c.id;
end $$;

-- Keep the existing plan logic, grants, conflicts and prior licenses intact.
CREATE OR REPLACE FUNCTION app_private.provision_initial_licenses(target_profile_id uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare inserted_count integer;
begin
  if target_profile_id is null then return 0; end if;
  if app_private.tuktuk_company_suppress_trial(target_profile_id) then return 0; end if;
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
-- Existing privileged operations now resolve only canonical Auth emails.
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

  select p.id into target_user_id from public.profiles p
  where p.id=app_private.tuktuk_verified_email_identity(target_email);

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

  select p.id into target_user_id from public.profiles p
  where p.id=app_private.tuktuk_verified_email_identity(target_email);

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
  select p.id into target_user_id from public.profiles p
  where p.id=app_private.tuktuk_verified_email_identity(target_email);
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
commit;
