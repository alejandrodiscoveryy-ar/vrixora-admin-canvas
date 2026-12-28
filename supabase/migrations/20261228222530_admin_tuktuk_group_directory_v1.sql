-- Individual observations by stable group code. Never changes WhatsApp membership,
-- labels, wallet, Impulsa rights, profiles, rides, or account permissions.
begin;
create table app_private.tuktuk_group_observation_v1 (
  project_id uuid not null references public.projects(id),
  subject_key text not null check(length(subject_key) between 3 and 80),
  phone text not null check(phone ~ '^[1-9][0-9]{9,14}$'),
  group_code text not null check(group_code in ('billetera','verificados','conductor','general','avisos')),
  is_member boolean not null,
  checked_at timestamptz not null default now(),
  primary key(project_id,subject_key,phone,group_code)
);
create index tuktuk_group_observation_phone_v1 on app_private.tuktuk_group_observation_v1(project_id,phone,subject_key);
alter table app_private.tuktuk_group_observation_v1 enable row level security;
revoke all on table app_private.tuktuk_group_observation_v1 from public,anon,authenticated,service_role;

-- Immutable code (not group display name). Presence in Billetera takes priority;
-- all labels remain independent of membership or prior observations.
create function app_private.tuktuk_expected_offer_group_v1(labels text[], driver boolean)
returns text language sql immutable security invoker set search_path='' as $$
  select case when not coalesce(driver,false) or 'Suspendido'=any(coalesce(labels,'{}')) then null
    when 'Pagado'=any(labels) then 'billetera'
    when 'Verificado'=any(labels) then 'verificados'
    else 'conductor' end
$$;
revoke all on function app_private.tuktuk_expected_offer_group_v1(text[],boolean) from public,anon,authenticated,service_role;

create function app_private.tuktuk_group_directory_v1(pid uuid)
returns table(subject_key text, phone text, display_name text, driver boolean, customer boolean,
  labels text[], manual_labels text[], whatsapp_labels text[], checked_at timestamptz,
  revision timestamptz, sync_state text, expected_group text, group_observations jsonb,
  group_sync_state text, groups_checked_at timestamptz)
language sql stable security invoker set search_path='' as $$
  with contacts as materialized (
    select d.*, app_private.tuktuk_expected_offer_group_v1(d.labels,d.driver) expected,
      exists(select 1 from app_private.tuktuk_group_observation_v1 old
        where old.project_id=pid and old.phone=d.phone and old.subject_key<>d.subject_key) stale_group_identity
    from app_private.tuktuk_label_directory_v1(pid) d
  ), observations as (
    select o.subject_key,o.phone,
      jsonb_object_agg(o.group_code,jsonb_build_object('member',o.is_member,'checked_at',o.checked_at)) observed,
      count(*) total, count(*) filter(where o.group_code in ('billetera','verificados','conductor') and o.is_member) offer_count,
      min(o.checked_at) oldest
    from app_private.tuktuk_group_observation_v1 o where o.project_id=pid
    group by o.subject_key,o.phone
  )
  select c.subject_key,c.phone,c.display_name,c.driver,c.customer,c.labels,c.manual_labels,c.whatsapp_labels,
    c.checked_at,c.revision,c.sync_state,c.expected,
    case when c.sync_state in ('conflicto','sin_numero') or c.stale_group_identity then '{}'::jsonb else coalesce(o.observed,'{}') end,
    case when (c.sync_state in ('conflicto','sin_numero') or c.stale_group_identity) and c.driver then 'bloqueado'
      when c.expected is null then 'no_aplica'
      when coalesce(o.offer_count,0)>1 then 'duplicado'
      when 'Foto'=any(c.labels) then 'foto_pendiente'
      when (o.observed->c.expected->>'member')::boolean=false
        or (o.observed->'general'->>'member')::boolean=false
        or (o.observed->'avisos'->>'member')::boolean=false
        or (coalesce(o.offer_count,0)=1 and exists(select 1 from jsonb_each(o.observed) g where
          g.key in ('billetera','verificados','conductor') and g.key<>c.expected and (g.value->>'member')::boolean=true))
        then 'pendiente'
      when coalesce(o.total,0)<5 then 'sin_cotejar'
      when o.offer_count=1 and (o.observed->c.expected->>'member')::boolean
        and (o.observed->'general'->>'member')::boolean and (o.observed->'avisos'->>'member')::boolean
        then 'sincronizado'
      else 'pendiente' end,
    case when c.sync_state in ('conflicto','sin_numero') or c.stale_group_identity then null else o.oldest end
  from contacts c left join observations o on c.subject_key=o.subject_key and c.phone=o.phone
  order by c.display_name,c.subject_key,c.phone
$$;
revoke all on function app_private.tuktuk_group_directory_v1(uuid) from public,anon,authenticated,service_role;

-- Authorized database management only. A missing observation is never an absence.
-- Compare-and-set each group; use same contact lock as labels. Record exact verified
-- present/absent evidence, not a proposed transfer. Historical audit is additive.
create function app_private.tuktuk_record_group_membership_v1(pid uuid, sk text, tel text,
  grp text, member boolean, expected_revision timestamptz, why text)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare current_row record; previous app_private.tuktuk_group_observation_v1%rowtype;
  result app_private.tuktuk_group_observation_v1%rowtype;
begin
  if not exists(select 1 from public.projects p where p.id=pid and p.slug='tuktuk-control')
    or tel is null or tel is distinct from app_private.tuktuk_label_phone_v1(tel)
    or grp is null or grp not in ('billetera','verificados','conductor','general','avisos')
    or member is null or char_length(btrim(coalesce(why,''))) not between 5 and 300
    then raise exception 'INVALID_GROUP_OBSERVATION'; end if;
  perform pg_advisory_xact_lock(hashtextextended(pid::text||':'||tel,0));
  select * into current_row from app_private.tuktuk_label_directory_v1(pid) d
    where d.subject_key=sk and d.phone=tel;
  if not found or not current_row.driver then raise exception 'NO_EXACT_DRIVER'; end if;
  if current_row.sync_state in ('conflicto','sin_numero') or exists(
    select 1 from app_private.tuktuk_group_observation_v1 old
      where old.project_id=pid and old.phone=tel and old.subject_key<>sk
    ) then raise exception 'CONTACT_CONFLICT'; end if;
  select * into previous from app_private.tuktuk_group_observation_v1 o
    where o.project_id=pid and o.subject_key=sk and o.phone=tel and o.group_code=grp for update;
  if previous.checked_at is distinct from expected_revision then raise exception 'GROUP_REVISION_CHANGED'; end if;
  insert into app_private.tuktuk_group_observation_v1(project_id,subject_key,phone,group_code,is_member)
    values(pid,sk,tel,grp,member)
    on conflict(project_id,subject_key,phone,group_code) do update set is_member=excluded.is_member,checked_at=now()
    returning * into result;
  if previous.is_member is distinct from result.is_member then
    insert into app_private.tuktuk_label_audit_v1(project_id,subject_key,phone,source,actor_id,reason,before_state,after_state)
      values(pid,sk,tel,'whatsapp_web',null,btrim(why),
        jsonb_build_object('group_code',grp,'member',previous.is_member,'checked_at',previous.checked_at),
        jsonb_build_object('group_code',grp,'member',result.is_member,'checked_at',result.checked_at));
  end if;
  return to_jsonb(result);
end $$;
revoke all on function app_private.tuktuk_record_group_membership_v1(uuid,text,text,text,boolean,timestamptz,text)
  from public,anon,authenticated,service_role;

-- Preserve the existing authenticated-only RPC signature and access contract.
-- New fields are additive; old clients ignore them. No second request/polling.
create or replace function app_private.admin_get_tuktuk_label_directory_v1(pid uuid)
returns jsonb language sql stable security definer set search_path='' as $$
  select case when (select auth.uid()) is not null and app_private.admin_can_read_tuktuk_manual_v1(pid)
    then coalesce((select jsonb_agg(to_jsonb(d)) from app_private.tuktuk_group_directory_v1(pid) d),'[]'::jsonb)
    else null end
$$;
revoke all on function app_private.admin_get_tuktuk_label_directory_v1(uuid) from public,anon,authenticated,service_role;
grant execute on function app_private.admin_get_tuktuk_label_directory_v1(uuid) to authenticated;
commit;
