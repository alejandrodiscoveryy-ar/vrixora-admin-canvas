-- General is no longer operational. Keep historical observations and identity protections.
-- No membership, user data, labels or permissions change.
begin;
create or replace function app_private.tuktuk_group_directory_v1(pid uuid)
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
    from app_private.tuktuk_group_observation_v1 o where o.project_id=pid and o.group_code in ('billetera','verificados','conductor','avisos')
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
        or (o.observed->'avisos'->>'member')::boolean=false
        or (coalesce(o.offer_count,0)=1 and exists(select 1 from jsonb_each(o.observed) g where
          g.key in ('billetera','verificados','conductor') and g.key<>c.expected and (g.value->>'member')::boolean=true))
        then 'pendiente'
      when coalesce(o.total,0)<4 then 'sin_cotejar'
      when o.offer_count=1 and (o.observed->c.expected->>'member')::boolean
        and (o.observed->'avisos'->>'member')::boolean
        then 'sincronizado'
      else 'pendiente' end,
    case when c.sync_state in ('conflicto','sin_numero') or c.stale_group_identity then null else o.oldest end
  from contacts c left join observations o on c.subject_key=o.subject_key and c.phone=o.phone
  order by c.display_name,c.subject_key,c.phone
$$;
revoke all on function app_private.tuktuk_group_directory_v1(uuid) from public,anon,authenticated,service_role;

commit;
