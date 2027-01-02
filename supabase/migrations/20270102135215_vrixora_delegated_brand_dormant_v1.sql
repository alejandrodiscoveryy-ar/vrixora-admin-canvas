-- Guarded production installation, dormant only. No grant, release, upload or catalog write.
do $$begin
 if md5(pg_get_functiondef('public.admin_save_app_brand_asset_v1(uuid,text,text,text,bigint)'::regprocedure)) <> '990624a64ef9abe6e4b69a793391f2f7'
 or md5(pg_get_functiondef('public.vrixora_owner_set_delegated_action_v1(uuid,uuid,text,boolean,timestamptz)'::regprocedure)) <> 'ab5e4019e7add841484673747d0ee495'
 or md5(pg_get_functiondef('public.vrixora_delegated_console_status_v1(uuid)'::regprocedure)) <> '0d62256ef418fa7c048d7d4f45bf2ad2'
 or exists(select 1 from pg_proc p where p.oid in ('public.admin_save_app_brand_asset_v1(uuid,text,text,text,bigint)'::regprocedure,'public.vrixora_owner_set_delegated_action_v1(uuid,uuid,text,boolean,timestamptz)'::regprocedure,'public.vrixora_delegated_console_status_v1(uuid)'::regprocedure) and p.proacl::text is distinct from '{postgres=X/postgres,authenticated=X/postgres}')
 or (select md5(pg_get_constraintdef(oid)) from pg_constraint where conrelid='app_private.vrixora_delegated_operator_grants_v1'::regclass and conname='vrixora_delegated_operator_grants_v1_action_check') is distinct from '856cc7a1273f2c1e203920a100169579'
 or not coalesce((select relrowsecurity from pg_class where oid='storage.objects'::regclass),false)
 or not coalesce((select relrowsecurity from pg_class where oid='app_private.app_brand_assets_v1'::regclass),false)
 or not exists(select 1 from storage.buckets where id='project-branding' and public and file_size_limit=2097152)
 or exists(select 1 from app_private.vrixora_delegated_release_actions_v1 where action='brand-cliente-conductor')
 or exists(select 1 from app_private.vrixora_delegated_operator_grants_v1 where action='brand-cliente-conductor')
 or to_regclass('app_private.vrixora_brand_upload_ticket_v1') is not null
 or exists(select 1 from app_private.app_brand_assets_v1 where app_key='cliente' and asset_key='mascot')
 then raise exception 'DELEGATED_BRAND_INSTALL_PREFLIGHT_FAILED';end if;
end $$;
-- Candidate only. Install only after native body/ACL and constraint hash preflight, reviewed separately.
-- Does not release the action, grant a lease, change a brand asset, or modify existing owner permissions.
create table app_private.vrixora_brand_upload_ticket_v1(
 id uuid primary key default gen_random_uuid(),project_id uuid not null references public.projects(id),actor_id uuid not null references auth.users(id),
 app_key text not null,asset_key text not null,object_path text not null unique,expected_revision bigint not null check(expected_revision>=0),
 authorization_reference text not null check(length(btrim(authorization_reference)) between 5 and 240),created_at timestamptz not null default clock_timestamp(),expires_at timestamptz not null,consumed_at timestamptz
);
alter table app_private.vrixora_brand_upload_ticket_v1 enable row level security;
revoke all on app_private.vrixora_brand_upload_ticket_v1 from public,anon,authenticated;
create function app_private.vrixora_brand_scope_v1(a text,k text) returns boolean language sql immutable set search_path='' as $$
 select coalesce((a='cliente' and k in ('exterior','logo','startup')) or (a='conductor' and k in ('exterior','logo','startup','mascot')),false)
$$;
revoke all on function app_private.vrixora_brand_scope_v1(text,text) from public,anon,authenticated;
create function app_private.vrixora_brand_require_lease_v1(p uuid) returns void language plpgsql security definer set search_path='' as $$
declare a uuid:=auth.uid();
begin
 if a is null or not exists(select 1 from auth.users u where u.id=a and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=clock_timestamp())
 or exists(select 1 from public.project_members m where m.user_id=a)
 or exists(select 1 from public.projects x where x.owner_id=a)
 then raise exception 'BRAND_ACCESS_DENIED' using errcode='42501';end if;
 perform 1 from app_private.vrixora_delegated_release_actions_v1 r where r.action='brand-cliente-conductor' for share;
 if not found then raise exception 'BRAND_ACCESS_DENIED' using errcode='42501';end if;
 perform 1 from public.projects x join app_private.vrixora_delegated_console_policy_v1 c on c.project_id=x.id and c.approved_by=x.owner_id
 join app_private.vrixora_delegated_operator_grants_v1 g on g.project_id=x.id and g.approved_by=x.owner_id
 where x.id=p and x.slug='tuktuk-control' and x.status='active' and c.enabled and g.actor_id=a and g.action='brand-cliente-conductor' and g.revoked_at is null and g.expires_at>clock_timestamp()
 for share of c,g;
 if not found then raise exception 'BRAND_ACCESS_DENIED' using errcode='42501';end if;
end $$;
revoke all on function app_private.vrixora_brand_require_lease_v1(uuid) from public,anon,authenticated;
create function public.vrixora_prepare_brand_upload_v1(p_project uuid,p_app text,p_asset text,p_format text,p_expected bigint,p_authorization text)
returns text language plpgsql security definer set search_path='' as $$
declare path text;
begin
 perform app_private.vrixora_brand_require_lease_v1(p_project);
 if not app_private.vrixora_brand_scope_v1(p_app,p_asset) or p_format is null or p_format not in ('png','webp') or (p_asset='exterior' and p_format<>'png') or p_expected is null or p_expected<0 or p_authorization is null or length(btrim(p_authorization)) not between 5 and 240
 then raise exception 'INVALID_BRAND_SCOPE' using errcode='22023';end if;
 if coalesce((select b.revision from app_private.app_brand_assets_v1 b where b.project_id=p_project and b.app_key=p_app and b.asset_key=p_asset),0)<>p_expected then raise exception 'BRAND_REVISION_CHANGED' using errcode='40001';end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_project::text||':'||auth.uid()::text||':brand-ticket',0));
 if (select count(*) from app_private.vrixora_brand_upload_ticket_v1 x where x.project_id=p_project and x.actor_id=auth.uid() and x.created_at>clock_timestamp()-interval '24 hours')>=24
 or (select count(*) from app_private.vrixora_brand_upload_ticket_v1 x where x.project_id=p_project and x.actor_id=auth.uid() and x.expires_at>clock_timestamp() and x.consumed_at is null)>=8
 then raise exception 'BRAND_UPLOAD_LIMIT' using errcode='22023';end if;
 path:=p_project::text||'/'||case when p_asset='exterior' then 'favicon-' else 'logo-' end||gen_random_uuid()::text||'.'||p_format;
 insert into app_private.vrixora_brand_upload_ticket_v1(project_id,actor_id,app_key,asset_key,object_path,expected_revision,authorization_reference,expires_at)
 values(p_project,auth.uid(),p_app,p_asset,path,p_expected,btrim(p_authorization),clock_timestamp()+interval '15 minutes');
 return path;
end $$;
revoke all on function public.vrixora_prepare_brand_upload_v1(uuid,text,text,text,bigint,text) from public,anon;
grant execute on function public.vrixora_prepare_brand_upload_v1(uuid,text,text,text,bigint,text) to authenticated;
create function app_private.vrixora_brand_storage_insert_v1(p_name text,p_owner text) returns boolean language plpgsql security definer set search_path='' as $$
declare t app_private.vrixora_brand_upload_ticket_v1;
begin
 if auth.uid() is null or p_owner is distinct from auth.uid()::text then return false;end if;
 select x.* into t from app_private.vrixora_brand_upload_ticket_v1 x where x.actor_id=auth.uid() and x.expires_at>clock_timestamp() and x.consumed_at is null
 and (x.object_path=p_name or (x.asset_key='exterior' and p_name ~ ('^'||regexp_replace(x.object_path,'\.png$','')||'/(favicon-(16|32|48)|pwa-(192|512)|android-launcher-192|maskable-(192|512)|shortcut-(96|192)|windows-(44|150|310)|apple-touch-180|adaptive-(foreground|background|monochrome)-432|round-(192|512)|notification-(24|48|72|96))\.png$')));
 if not found or not app_private.vrixora_brand_scope_v1(t.app_key,t.asset_key) then return false;end if;
 perform app_private.vrixora_brand_require_lease_v1(t.project_id);
 return true;
exception when insufficient_privilege then return false;
end $$;
revoke all on function app_private.vrixora_brand_storage_insert_v1(text,text) from public,anon;
grant execute on function app_private.vrixora_brand_storage_insert_v1(text,text) to authenticated;
create policy vrixora_delegated_brand_insert_v1 on storage.objects for insert to authenticated with check(bucket_id='project-branding' and app_private.vrixora_brand_storage_insert_v1(name,owner_id));
-- Extend the existing action constraint without dropping unrelated allowlist values.
do $$declare old text;begin
 select pg_get_constraintdef(oid) into old from pg_constraint where conrelid='app_private.vrixora_delegated_operator_grants_v1'::regclass and conname='vrixora_delegated_operator_grants_v1_action_check';
 if old is null or old like '%brand-cliente-conductor%' then raise exception 'BRAND_GRANT_CONSTRAINT_DRIFT'; end if;
 execute 'alter table app_private.vrixora_delegated_operator_grants_v1 drop constraint vrixora_delegated_operator_grants_v1_action_check';
 execute 'alter table app_private.vrixora_delegated_operator_grants_v1 add constraint vrixora_delegated_operator_grants_v1_action_check check ('||substring(old from 8 for length(old)-8)||' or action=''brand-cliente-conductor'')';
end $$;
CREATE OR REPLACE FUNCTION public.vrixora_owner_set_delegated_action_v1(p_project uuid, p_actor uuid, p_action text, p_enabled boolean, p_expires_at timestamp with time zone)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare a uuid:=auth.uid();
begin
 if a is null or a=p_actor or not exists(select 1 from public.projects p where p.id=p_project and p.owner_id=a and p.slug='tuktuk-control')
 or not exists(select 1 from auth.users u where u.id=a and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=clock_timestamp())
 then raise exception 'DELEGATED_OWNER_REQUIRED' using errcode='42501';end if;
 if p_enabled is null or p_action is null or p_action not in ('company-profile','company-contract-history','company-journals','company-rename','company-contact','company-contract-terms','company-manual-terms','company-adjust-journal','company-record-journal','driver-summary','driver-wallet','driver-find','ride-list','ride-overview','ride-radar','ride-reference-ready','ride-reference','customer-lookup','customer-register','reservation-ready','reservation-drivers','reservation-list','reservation-create','reservation-proof-points','reservation-confirm','care-ready','care-manual-ready','care-list','care-prepare','care-prepare-manual','care-correct','care-mark-sent','care-confirm','care-publish','care-publish-manual','care-job-detail','care-proof-ticket','direct-ready','direct-drivers','direct-assign','support-cancel-customer','support-republish','support-finish','support-cancel-reservation','support-job-state','support-reservation-state','directory-customer-find','directory-customer-summary','directory-driver-contact-state','directory-driver-contact-update','directory-driver-verification','brand-cliente-conductor')
 then raise exception 'DELEGATED_ACTION_UNKNOWN' using errcode='22023';end if;
 if not p_enabled then
  update app_private.vrixora_delegated_operator_grants_v1 set revoked_at=clock_timestamp()
  where project_id=p_project and actor_id=p_actor and action=p_action and revoked_at is null;
  if found then insert into app_private.vrixora_delegated_operator_audit_v1(project_id,actor_id,action,event,target_id)
   values(p_project,a,p_action,'revoke',p_actor);end if;
  return false;
 end if;
 perform 1 from app_private.vrixora_delegated_release_actions_v1 where action=p_action for share;
 if not found then raise exception 'DELEGATED_ACTION_NOT_RELEASED' using errcode='42501';end if;
 if p_expires_at is null or p_expires_at<=clock_timestamp() or p_expires_at>clock_timestamp()+interval '30 days'
 or exists(select 1 from public.project_members m where m.user_id=p_actor)
 or exists(select 1 from public.projects p where p.owner_id=p_actor)
 or not exists(select 1 from auth.users u where u.id=p_actor and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=clock_timestamp())
 then raise exception 'DELEGATED_IDENTITY_OR_LEASE_INVALID' using errcode='42501';end if;
 insert into app_private.vrixora_delegated_operator_grants_v1(project_id,actor_id,action,expires_at,approved_by)
 values(p_project,p_actor,p_action,p_expires_at,a)
 on conflict(project_id,actor_id,action) do update set expires_at=excluded.expires_at,approved_by=a,approved_at=clock_timestamp(),revoked_at=null;
 insert into app_private.vrixora_delegated_operator_audit_v1(project_id,actor_id,action,event,target_id)
 values(p_project,a,p_action,'grant',p_actor);
 return true;
end $function$
;
CREATE OR REPLACE FUNCTION public.admin_save_app_brand_asset_v1(target_project_id uuid, target_app_key text, target_asset_key text, target_object_path text, expected_revision bigint)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  current_row app_private.app_brand_assets_v1;
  delegated boolean := false;
  ticket app_private.vrixora_brand_upload_ticket_v1;
  next_revision bigint;
  object_prefix text;
  asset_pattern text;
  required_variant text;
  required_variants constant text[] := array[
    'favicon-16','favicon-32','favicon-48','pwa-192','pwa-512',
    'android-launcher-192','maskable-192','maskable-512',
    'shortcut-96','shortcut-192','windows-44','windows-150','windows-310',
    'apple-touch-180','adaptive-foreground-432','adaptive-background-432',
    'adaptive-monochrome-432','round-192','round-512',
    'notification-24','notification-48','notification-72','notification-96'];
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED' using errcode='42501'; end if;
  if not coalesce(app_private.has_project_permission(target_project_id,'settings.manage'),false) then
    delegated := true;
    perform app_private.vrixora_brand_require_lease_v1(target_project_id);
    select t.* into ticket from app_private.vrixora_brand_upload_ticket_v1 t
      where t.project_id=target_project_id and t.actor_id=auth.uid()
        and t.app_key=target_app_key and t.asset_key=target_asset_key
        and t.object_path=target_object_path and t.expected_revision=admin_save_app_brand_asset_v1.expected_revision
        and t.expires_at>clock_timestamp() and t.consumed_at is null for update;
    if not found or not app_private.vrixora_brand_scope_v1(target_app_key,target_asset_key) then
      raise exception 'BRAND_TICKET_REQUIRED' using errcode='42501';
    end if;
  else
    perform app_private.require_project_permission(target_project_id,'settings.manage');
  end if;
  if target_app_key = 'vrixora' then
    perform app_private.require_project_owner(target_project_id);
  end if;
  if not exists(select 1 from public.projects p where p.id=target_project_id and p.slug='tuktuk-control' and p.status='active') then
    raise exception 'INVALID_BRAND_PROJECT' using errcode='22023';
  end if;
  if target_app_key is null or target_app_key not in ('vrixora','cliente','conductor')
     or target_asset_key is null or target_asset_key not in ('exterior','logo','startup','mascot')
     or (target_app_key = 'vrixora' and target_asset_key not in ('exterior','logo'))
     or expected_revision is null or expected_revision < 0 then
    raise exception 'INVALID_BRAND_SCOPE' using errcode='22023';
  end if;
  -- Existing storage policy covers these immutable asset names. Restrict publish
  -- to this project's actual uploaded image; no arbitrary external URLs.
  asset_pattern := '^' || target_project_id::text || '/' ||
    case when target_asset_key = 'exterior' then 'favicon-[0-9a-fA-F-]{36}\.png$'
         else 'logo-[0-9a-fA-F-]{36}\.(png|webp)$' end;
  if target_object_path is null or target_object_path !~ asset_pattern or not exists (
    select 1 from storage.objects o
    where o.bucket_id='project-branding' and o.name=target_object_path
      and (not delegated or o.owner_id=auth.uid()::text)
      and o.metadata->>'mimetype' in ('image/png','image/webp')
      and case when coalesce(o.metadata->>'size','') ~ '^[0-9]+$'
        then (o.metadata->>'size')::numeric between 1 and 2097152 else false end
  ) then raise exception 'INVALID_BRAND_ASSET' using errcode='22023'; end if;
  if target_asset_key = 'exterior' then
    object_prefix := regexp_replace(target_object_path,'\.png$','');
    foreach required_variant in array required_variants loop
      if not exists(select 1 from storage.objects o
         where o.bucket_id='project-branding' and o.name=object_prefix||'/'||required_variant||'.png'
           and o.metadata->>'mimetype'='image/png'
           and (not delegated or (o.owner_id=auth.uid()::text and case when coalesce(o.metadata->>'size','') ~ '^[0-9]+$' then (o.metadata->>'size')::numeric between 1 and 2097152 else false end))) then
        raise exception 'BRAND_VARIANTS_INCOMPLETE' using errcode='22023';
      end if;
    end loop;
  end if;
  -- Serialize per exact resource, including first insert. Do not touch any other app or asset.
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(
       target_project_id::text||':'||target_app_key||':'||target_asset_key,0));
  select b.* into current_row from app_private.app_brand_assets_v1 b
    where b.project_id=target_project_id and b.app_key=target_app_key and b.asset_key=target_asset_key;
  if coalesce(current_row.revision,0) <> expected_revision then
    raise exception 'BRAND_REVISION_CHANGED' using errcode='40001';
  end if;
  if current_row.object_path=target_object_path then return current_row.revision; end if;
  next_revision := expected_revision+1;
  insert into app_private.app_brand_assets_v1(project_id,app_key,asset_key,object_path,revision)
    values(target_project_id,target_app_key,target_asset_key,target_object_path,next_revision)
    on conflict(project_id,app_key,asset_key) do update set object_path=excluded.object_path,
      revision=excluded.revision, updated_at=now();
  insert into public.audit_events(project_id,actor_id,action,entity_type,entity_id,metadata)
    values(target_project_id,auth.uid(),'publish','app_brand_asset',
       target_app_key||':'||target_asset_key,
       jsonb_build_object('old_object_path',current_row.object_path,'new_object_path',target_object_path,
          'revision',next_revision));
  if delegated then
    update app_private.vrixora_brand_upload_ticket_v1 set consumed_at=clock_timestamp() where id=ticket.id;
    insert into app_private.vrixora_delegated_operator_audit_v1(project_id,actor_id,action,event,target_id,authorization_reference)
      values(target_project_id,auth.uid(),'brand-cliente-conductor','execute',ticket.id,ticket.authorization_reference);
  end if;
  return next_revision;
end;
$function$
;

-- Separately reviewed owner-approved correction, no deletes.
-- Stop if a legacy Client mascot exists; preserve all existing assets.
do $$begin
 if exists(select 1 from app_private.app_brand_assets_v1 where app_key='cliente' and asset_key='mascot') then raise exception 'CLIENT_MASCOT_EXISTS';end if;
end $$;
alter table app_private.app_brand_assets_v1 add constraint app_brand_assets_v1_cliente_no_mascot check(app_key<>'cliente' or asset_key<>'mascot');
