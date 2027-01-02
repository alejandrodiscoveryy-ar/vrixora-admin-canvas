-- Source-only migration candidate. No live data changes until approval.
-- Immutable project-branding objects are published via a per-resource pointer.
begin;
create table app_private.app_brand_assets_v1 (
  project_id uuid not null references public.projects(id) on delete restrict,
  app_key text not null check (app_key in ('vrixora','cliente','conductor')),
  asset_key text not null check (asset_key in ('exterior','logo','startup','mascot')),
  object_path text not null,
  revision bigint not null default 1 check (revision > 0),
  updated_at timestamptz not null default now(),
  primary key (project_id, app_key, asset_key),
  check (app_key <> 'vrixora' or asset_key in ('exterior','logo'))
);
alter table app_private.app_brand_assets_v1 enable row level security;
revoke all on app_private.app_brand_assets_v1 from public, anon, authenticated;

-- A separate public endpoint returns only public asset pointers for the requested surface.
-- No administrative metadata or cross-app assets are exposed.
create function public.get_public_app_brand_assets_v1(target_project_id uuid, target_app_key text)
returns table(asset_key text, object_path text, revision bigint)
language sql stable security definer set search_path = '' as $$
  select b.asset_key, b.object_path, b.revision
  from app_private.app_brand_assets_v1 b
  join public.projects p on p.id = b.project_id
  where p.id = target_project_id and p.slug = 'tuktuk-control' and p.status = 'active'
    and b.app_key = target_app_key
    and target_app_key in ('vrixora','cliente','conductor')
  order by b.asset_key;
$$;
revoke all on function public.get_public_app_brand_assets_v1(uuid,text) from public;
grant execute on function public.get_public_app_brand_assets_v1(uuid,text) to anon, authenticated;

create function public.admin_save_app_brand_asset_v1(
  target_project_id uuid, target_app_key text, target_asset_key text,
  target_object_path text, expected_revision bigint
) returns bigint
language plpgsql security definer set search_path = '' as $$
declare
  current_row app_private.app_brand_assets_v1;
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
  perform app_private.require_project_permission(target_project_id,'settings.manage');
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
      and o.metadata->>'mimetype' in ('image/png','image/webp')
      and case when coalesce(o.metadata->>'size','') ~ '^[0-9]+$'
        then (o.metadata->>'size')::numeric between 1 and 2097152 else false end
  ) then raise exception 'INVALID_BRAND_ASSET' using errcode='22023'; end if;
  if target_asset_key = 'exterior' then
    object_prefix := regexp_replace(target_object_path,'\.png$','');
    foreach required_variant in array required_variants loop
      if not exists(select 1 from storage.objects o
         where o.bucket_id='project-branding' and o.name=object_prefix||'/'||required_variant||'.png'
           and o.metadata->>'mimetype'='image/png') then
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
  return next_revision;
end;
$$;
revoke all on function public.admin_save_app_brand_asset_v1(uuid,text,text,text,bigint) from public, anon;
grant execute on function public.admin_save_app_brand_asset_v1(uuid,text,text,text,bigint) to authenticated;
commit;
