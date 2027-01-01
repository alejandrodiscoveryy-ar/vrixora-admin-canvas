-- Stage 0 only: no domain writes, no native function/trigger patches, no
-- operational gateway, no account, invitation, role, grant or policy creation.
-- Review and authorize separately; this is NOT a registered migration.
begin;
set local lock_timeout='3s';
set local statement_timeout='15s';
do $bootstrap_preflight$
begin
 if to_regclass('auth.users') is null or to_regclass('auth.identities') is null
 or to_regclass('public.projects') is null or to_regclass('public.project_members') is null
 or to_regclass('public.profiles') is null
 or exists(select 1 from pg_trigger where tgrelid=to_regclass('auth.users') and not tgisinternal)
 or exists(select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='app_private' and c.relname like 'vrixora_delegated_%')
 or to_regprocedure('public.vrixora_delegated_operator_call_v1(uuid,text,uuid,jsonb,text)') is not null
 then raise exception 'DELEGATED_BOOTSTRAP_PRECONDITION_FAILED';end if;
end $bootstrap_preflight$;
create function public.vrixora_delegated_actor_setup_v1(p_project uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare a uuid:=auth.uid(); eligible boolean;
begin
 if a is null or not exists(select 1 from auth.users u where u.id=a and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=clock_timestamp())
 then raise exception 'DELEGATED_AUTH_REQUIRED' using errcode='42501';end if;
 eligible:=exists(select 1 from public.projects p where p.id=p_project and p.slug='tuktuk-control')
 and exists(select 1 from auth.identities i where i.user_id=a and i.provider='google')
 and not exists(select 1 from public.project_members m where m.user_id=a)
 and not exists(select 1 from public.projects p where p.owner_id=a);
 return jsonb_build_object('actor_id',a,'eligible',eligible,'setup_only',true);
end $$;
create function public.vrixora_owner_check_delegated_actor_setup_v1(p_project uuid,p_actor uuid default null)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare a uuid:=auth.uid(); eligible boolean;
begin
 if a is null or not exists(select 1 from public.projects p where p.id=p_project and p.slug='tuktuk-control' and p.owner_id=a)
 or not exists(select 1 from auth.users u where u.id=a and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=clock_timestamp())
 then raise exception 'DELEGATED_OWNER_REQUIRED' using errcode='42501';end if;
 eligible:=p_actor is not null and p_actor<>a
 and exists(select 1 from auth.users u where u.id=p_actor and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=clock_timestamp())
 and exists(select 1 from auth.identities i where i.user_id=p_actor and i.provider='google')
 and not exists(select 1 from public.project_members m where m.user_id=p_actor)
 and not exists(select 1 from public.projects p where p.owner_id=p_actor);
 -- The owner gets no email, name, phone, OAuth identifiers, JWT or domain data.
 return jsonb_build_object('owner_verified',true,'actor_id',p_actor,'eligible',eligible,'setup_only',true);
end $$;
revoke all on function public.vrixora_delegated_actor_setup_v1(uuid),public.vrixora_owner_check_delegated_actor_setup_v1(uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function public.vrixora_delegated_actor_setup_v1(uuid),public.vrixora_owner_check_delegated_actor_setup_v1(uuid,uuid) to authenticated;
commit;
