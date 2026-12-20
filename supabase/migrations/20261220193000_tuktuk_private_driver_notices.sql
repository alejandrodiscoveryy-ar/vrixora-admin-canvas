-- Targeted TukTuk Conductor notices. No delivery on migration.
begin;
-- No rows = off. Configuration is migrated/provisioned separately by an authorized operator.
create table app_private.driver_notice_release (
  project_id uuid primary key references public.projects(id),
  mode text not null check (mode in ('pilot','rollout')),
  pilot_user_id uuid,
  check ((mode='pilot' and pilot_user_id is not null) or (mode='rollout' and pilot_user_id is null))
);
alter table app_private.driver_notice_release enable row level security;
revoke all on app_private.driver_notice_release from public, anon, authenticated, service_role;

create table app_private.driver_notice_previews (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.projects(id),
  actor_id uuid not null,
  release_mode text not null,
  target_mode text not null,
  target_value text not null,
  title text not null,
  body text not null,
  recipient_ids uuid[] not null,
  created_at timestamptz not null default now(),
  sent_at timestamptz
);
alter table app_private.driver_notice_previews enable row level security;
revoke all on app_private.driver_notice_previews from public, anon, authenticated, service_role;
create index driver_notice_preview_age_idx on app_private.driver_notice_previews(created_at);

create function app_private.driver_notice_candidates(pid uuid, mode text, value text)
returns table(user_id uuid, name text) language sql stable set search_path='' as $$
  select d.user_id, coalesce(nullif(btrim(pr.display_name),''),'Conductor')
  from public.driver_profiles d
  join public.profiles pr on pr.id=d.user_id
  where d.project_id=pid and d.suspended_at is null and d.status <> 'suspended'
    and exists(select 1 from public.projects p where p.id=pid and p.slug='tuktuk-control')
    and exists(select 1 from app_private.driver_notice_release r where r.project_id=pid and
      (r.mode='rollout' or (r.mode='pilot' and $2='individual' and r.pilot_user_id=d.user_id
        and app_private.marketplace_driver_identity_verified_v1(pid,d.user_id))))
    and case mode
      when 'individual' then d.user_id::text=value
      when 'category' then case value
        when 'verified' then app_private.marketplace_driver_identity_verified_v1(pid,d.user_id)
        when 'unverified' then not app_private.marketplace_driver_identity_verified_v1(pid,d.user_id)
        else false end
      when 'modality' then exists(
        select 1 from public.driver_vehicle_assignments a
        join public.vehicles v on v.project_id=a.project_id and v.id=a.vehicle_id
        join public.vehicle_categories c on c.project_id=v.project_id and c.code=v.category_code
        where a.project_id=pid and a.driver_user_id=d.user_id and a.is_active
          and c.active and c.code=value
      )
      else false end;
$$;
revoke all on function app_private.driver_notice_candidates(uuid,text,text) from public,anon,authenticated,service_role;

create function public.admin_driver_notice_options(target_project_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
  perform app_private.require_project_permission(target_project_id,'settings.manage');
  if not exists(select 1 from public.projects where id=target_project_id and slug='tuktuk-control') then
    raise exception 'DRIVER_NOTICE_PROJECT_UNAVAILABLE' using errcode='42501';
  end if;
  return jsonb_build_object(
    'releaseMode', coalesce((select r.mode from app_private.driver_notice_release r where r.project_id=target_project_id),'off'),
    'drivers', (select coalesce(jsonb_agg(jsonb_build_object('id',d.user_id,'name',coalesce(nullif(btrim(pr.display_name),''),'Conductor')) order by pr.display_name,d.user_id),'[]')
      from public.driver_profiles d join public.profiles pr on pr.id=d.user_id
      where d.project_id=target_project_id and d.suspended_at is null and d.status<>'suspended'
      and exists(select 1 from app_private.driver_notice_release r where r.project_id=target_project_id and
        (r.mode='rollout' or (r.mode='pilot' and r.pilot_user_id=d.user_id and app_private.marketplace_driver_identity_verified_v1(target_project_id,d.user_id))))),
    'modalities', (select coalesce(jsonb_agg(jsonb_build_object('id',code,'name',name) order by sort_order,name,code),'[]')
      from public.vehicle_categories where project_id=target_project_id and active and exists(select 1 from app_private.driver_notice_release r where r.project_id=target_project_id and r.mode='rollout')));
end;
$$;

create function public.admin_preview_driver_notice(target_project_id uuid, target_mode text, target_value text, notice_title text, notice_body text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid; ids uuid[]; people jsonb; preview_id uuid; release_mode text;
begin
  actor:=app_private.require_project_permission(target_project_id,'settings.manage');
  if actor is null or not exists(select 1 from public.projects where id=target_project_id and slug='tuktuk-control') then
    raise exception 'DRIVER_NOTICE_PROJECT_UNAVAILABLE' using errcode='42501';
  end if;
  if target_mode is null or target_mode not in ('individual','category','modality')
    or length(coalesce(target_value,'')) not between 1 and 64
    or length(btrim(coalesce(notice_title,''))) not between 1 and 80
    or length(btrim(coalesce(notice_body,''))) not between 1 and 500 then
    raise exception 'DRIVER_NOTICE_INVALID' using errcode='22023';
  end if;
  select r.mode into release_mode from app_private.driver_notice_release r where r.project_id=target_project_id;
  if release_mode is null or (release_mode='pilot' and target_mode<>'individual') then
    raise exception 'DRIVER_NOTICE_SCOPE_DISABLED' using errcode='42501';
  end if;
  -- Retain completed rows briefly for safe retries; audit and outbox retain send evidence.
  delete from app_private.driver_notice_previews where created_at < now()-interval '1 day';
  select array_agg(user_id order by user_id), jsonb_agg(jsonb_build_object('id',user_id,'name',name) order by name,user_id)
    into ids,people from (select * from app_private.driver_notice_candidates(target_project_id,target_mode,target_value) order by user_id limit 1001) c;
  if cardinality(coalesce(ids,'{}')) not between 1 and 1000 then
    raise exception 'DRIVER_NOTICE_NO_RECIPIENTS_OR_LIMIT' using errcode='22023';
  end if;
  insert into app_private.driver_notice_previews(project_id,actor_id,release_mode,target_mode,target_value,title,body,recipient_ids)
   values(target_project_id,actor,release_mode,target_mode,target_value,btrim(notice_title),btrim(notice_body),ids)
   returning id into preview_id;
  return jsonb_build_object('id',preview_id,'recipients',people,'title',btrim(notice_title),'body',btrim(notice_body));
end;
$$;

create function public.admin_send_driver_notice(target_project_id uuid, target_preview_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid; draft app_private.driver_notice_previews%rowtype; queued integer;
begin
  actor:=app_private.require_project_permission(target_project_id,'settings.manage');
  if actor is null or not exists(select 1 from public.projects where id=target_project_id and slug='tuktuk-control') then
    raise exception 'DRIVER_NOTICE_PROJECT_UNAVAILABLE' using errcode='42501';
  end if;
  select * into draft from app_private.driver_notice_previews
    where id=target_preview_id and project_id=target_project_id and actor_id=actor for update;
  if not found then raise exception 'DRIVER_NOTICE_PREVIEW_NOT_FOUND' using errcode='22023'; end if;
  if draft.sent_at is not null then
    return jsonb_build_object('queued_users',cardinality(draft.recipient_ids),'already_queued',true);
  end if;
  if draft.created_at < now()-interval '10 minutes' then
    raise exception 'DRIVER_NOTICE_PREVIEW_EXPIRED' using errcode='22023';
  end if;
  -- Recheck and enqueue from one statement snapshot, not count-only and never supplied recipient IDs.
  with audience as (
    select array_agg(user_id order by user_id) as ids
    from (select user_id from app_private.driver_notice_candidates(target_project_id,draft.target_mode,draft.target_value) order by user_id limit 1001) c
  )
  insert into public.notification_outbox(project_id,user_id,kind,notification_date,dedupe_key,title,body,data)
  select target_project_id,recipient,'tuktuk_driver_private_notice',current_date,'driver-notice:'||draft.id,draft.title,draft.body,
    jsonb_build_object('event_type','driver_private_notice','target_audience','client','target_platform','android','announcement_id',draft.id,'release_mode',draft.release_mode)
  from audience cross join lateral unnest(audience.ids) as r(recipient) where audience.ids=draft.recipient_ids
    and exists(select 1 from app_private.driver_notice_release r where r.project_id=target_project_id and r.mode=draft.release_mode);
  get diagnostics queued=row_count;
  if queued<>cardinality(draft.recipient_ids) then
    raise exception 'DRIVER_NOTICE_AUDIENCE_CHANGED' using errcode='40001';
  end if;
  update app_private.driver_notice_previews set sent_at=now() where id=draft.id;
  insert into public.audit_events(project_id,actor_id,action,entity_type,entity_id,metadata)
   values(target_project_id,actor,'send','push_announcement',draft.id::text,
     jsonb_build_object('category','driver_private_notice','scope',draft.target_mode,'queued_users',queued));
  return jsonb_build_object('queued_users',queued,'already_queued',false);
end;
$$;

revoke all on function public.admin_driver_notice_options(uuid),
 public.admin_preview_driver_notice(uuid,text,text,text,text),public.admin_send_driver_notice(uuid,uuid) from public,anon;
grant execute on function public.admin_driver_notice_options(uuid),
 public.admin_preview_driver_notice(uuid,text,text,text,text),public.admin_send_driver_notice(uuid,uuid) to authenticated;
commit;
