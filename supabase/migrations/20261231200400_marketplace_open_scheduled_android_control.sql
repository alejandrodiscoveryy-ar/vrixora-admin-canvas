-- Separate Android acquisition control. Existing Web and private reservations are unchanged.
-- No policy row is allowed to default to anything other than off.
create table app_private.marketplace_open_scheduled_android_policy(
 project_id uuid primary key references public.projects(id),
 mode text not null default 'off' check(mode in ('off','pilot','enabled')),
 revision integer not null default 0 check(revision>=0),
 updated_at timestamptz not null default now(),
 updated_by uuid
);
create table app_private.marketplace_open_scheduled_android_policy_audit(
 project_id uuid not null references public.projects(id),
 revision integer not null check(revision>0),
 actor_user_id uuid not null,
 previous_mode text not null check(previous_mode in ('off','pilot','enabled')),
 new_mode text not null check(new_mode in ('off','pilot','enabled')),
 reason text not null check(char_length(btrim(reason)) between 3 and 240),
 created_at timestamptz not null default clock_timestamp(),
 primary key(project_id,revision)
);
alter table app_private.marketplace_open_scheduled_android_policy enable row level security;
alter table app_private.marketplace_open_scheduled_android_policy_audit enable row level security;
revoke all on app_private.marketplace_open_scheduled_android_policy,app_private.marketplace_open_scheduled_android_policy_audit from public,anon,authenticated;
create function app_private.require_open_scheduled_android_owner(p_project uuid) returns uuid
language plpgsql stable set search_path='' as $$
declare actor uuid;
begin
 actor:=app_private.require_open_scheduled_admin_actor(p_project);
 if actor is null or not exists(select 1 from public.project_members m join public.projects p on p.id=m.project_id
   where m.project_id=p_project and m.user_id=actor and m.role='owner' and p.slug='tuktuk-control')
 then raise exception 'OPEN_SCHEDULED_ANDROID_OWNER_REQUIRED' using errcode='42501';end if;
 return actor;
end$$;
create function app_private.open_scheduled_android_driver_ready(p_project uuid,p_actor uuid) returns boolean
language sql stable set search_path='' as $$
 select p_actor is not null and app_private.open_scheduled_live(p_project)
 and app_private.marketplace_scheduled_pilot_driver_live(p_project,p_actor)
 and exists(select 1 from app_private.marketplace_open_scheduled_android_policy p
  where p.project_id=p_project and (p.mode='enabled' or
    (p.mode='pilot' and app_private.marketplace_scheduled_pilot_member(p_project,p_actor,'driver'))))
$$;
create function public.admin_get_open_scheduled_android_policy(p_project_id uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare p app_private.marketplace_open_scheduled_android_policy%rowtype;
begin
 perform app_private.require_open_scheduled_android_owner(p_project_id);
 select * into p from app_private.marketplace_open_scheduled_android_policy where project_id=p_project_id;
 return jsonb_build_object('mode',coalesce(p.mode,'off'),'revision',coalesce(p.revision,0));
exception when insufficient_privilege then return null;
end$$;
create function public.admin_set_open_scheduled_android_policy(p_project_id uuid,p_mode text,p_expected_revision integer,p_reason text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare actor uuid; p app_private.marketplace_open_scheduled_android_policy%rowtype; old_mode text;
begin
 actor:=app_private.require_open_scheduled_android_owner(p_project_id);
 if p_mode is null or p_mode not in ('off','pilot','enabled') or p_expected_revision is null or
   p_reason is null or char_length(btrim(p_reason)) not between 3 and 240
 then raise exception 'OPEN_SCHEDULED_ANDROID_POLICY_INVALID' using errcode='22023';end if;
 insert into app_private.marketplace_open_scheduled_android_policy(project_id) values(p_project_id) on conflict do nothing;
 select * into strict p from app_private.marketplace_open_scheduled_android_policy where project_id=p_project_id for update;
 if p.revision<>p_expected_revision then raise exception 'OPEN_SCHEDULED_ANDROID_POLICY_STALE' using errcode='40001';end if;
 if p.mode=p_mode then return jsonb_build_object('mode',p.mode,'revision',p.revision);end if;
 if p_mode='enabled' and p.mode<>'pilot' then raise exception 'OPEN_SCHEDULED_ANDROID_PILOT_REQUIRED' using errcode='22023';end if;
 if p_mode<>'off' and not app_private.open_scheduled_live(p_project_id) then raise exception 'OPEN_SCHEDULED_DISABLED' using errcode='42501';end if;
 old_mode:=p.mode;
 update app_private.marketplace_open_scheduled_android_policy set mode=p_mode,revision=revision+1,updated_by=actor,updated_at=clock_timestamp()
   where project_id=p_project_id returning * into p;
 insert into app_private.marketplace_open_scheduled_android_policy_audit(project_id,revision,actor_user_id,previous_mode,new_mode,reason)
 values(p_project_id,p.revision,actor,old_mode,p.mode,btrim(p_reason));
 return jsonb_build_object('mode',p.mode,'revision',p.revision);
end$$;
create function public.driver_marketplace_open_scheduled_android_ready() returns boolean
language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.projects p where p.slug='tuktuk-control' and app_private.open_scheduled_android_driver_ready(p.id,auth.uid()))
$$;
create function public.driver_list_marketplace_open_scheduled_android_offers() returns jsonb
language sql stable security definer set search_path='' as $$
 select case when public.driver_marketplace_open_scheduled_android_ready() then public.driver_list_marketplace_open_scheduled_offers()
 else '[]'::jsonb end
$$;
create function public.driver_claim_marketplace_open_scheduled_android_offer(p_offer_id uuid,p_vehicle_id text,p_idempotency_key uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare target_project uuid;
begin
 select id into target_project from public.projects where slug='tuktuk-control';
 -- Serialize new native claims with the owner toggle; existing bookings retain
 -- their canonical job, assignment and commission regardless of acquisition mode.
 perform 1 from app_private.marketplace_open_scheduled_android_policy where project_id=target_project for share;
 if not found or not app_private.open_scheduled_android_driver_ready(target_project,auth.uid()) then
  raise exception 'OPEN_SCHEDULED_ANDROID_DISABLED' using errcode='42501';end if;
 if not exists(select 1 from app_private.marketplace_open_scheduled_offers where id=p_offer_id and project_id=target_project)
 then raise exception 'OPEN_SCHEDULED_NOT_AVAILABLE' using errcode='42501';end if;
 return public.driver_claim_marketplace_open_scheduled_offer(p_offer_id,p_vehicle_id,p_idempotency_key);
end$$;
revoke all on function app_private.require_open_scheduled_android_owner(uuid),app_private.open_scheduled_android_driver_ready(uuid,uuid) from public,anon,authenticated;
revoke all on function public.admin_get_open_scheduled_android_policy(uuid),public.admin_set_open_scheduled_android_policy(uuid,text,integer,text),
 public.driver_marketplace_open_scheduled_android_ready(),public.driver_list_marketplace_open_scheduled_android_offers(),
 public.driver_claim_marketplace_open_scheduled_android_offer(uuid,text,uuid) from public,anon,authenticated;
grant execute on function public.admin_get_open_scheduled_android_policy(uuid),public.admin_set_open_scheduled_android_policy(uuid,text,integer,text),
 public.driver_marketplace_open_scheduled_android_ready(),public.driver_list_marketplace_open_scheduled_android_offers(),
 public.driver_claim_marketplace_open_scheduled_android_offer(uuid,text,uuid) to authenticated;
