-- On-demand details for the existing adoption population; no new telemetry or polling.
create or replace function public.admin_get_android_adoption_details(
  target_project_id uuid, target_segment text, target_filter text
) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare v_build integer; v_rows jsonb;
begin
  perform app_private.require_project_permission(target_project_id, 'settings.manage');
  if target_segment is null or target_segment not in ('all','active','incomplete','suspended','no_profile')
     or target_filter is null or target_filter not in ('all','current','outdated','unknown','unknown_android','android','web','licensed','licensed_current') then
    raise exception 'INVALID_ADOPTION_FILTER' using errcode = '22023';
  end if;
  select latest_build into v_build from public.project_app_releases
    where project_id=target_project_id and platform='android';
  with accounts as (
    select user_id from public.licenses where project_id=target_project_id and user_id is not null
    union select user_id from public.driver_profiles where project_id=target_project_id
  ), classified as (
    select a.user_id, coalesce(nullif(btrim(p.display_name),''),'Usuario '||left(a.user_id::text,8)) as display_name,
      coalesce(d.status::text,'no_profile') as segment,
      exists(select 1 from public.licenses l where l.project_id=target_project_id and l.user_id=a.user_id) as licensed,
      exists(select 1 from public.licenses l where l.project_id=target_project_id and l.user_id=a.user_id
        and l.status='active' and l.revoked_at is null and (l.expires_at is null or l.expires_at>now())) as licensed_current,
      i.installed_version, i.installed_build, i.last_reported_at,
      t.android_seen_at, t.web_seen_at,
      coalesce(t.android_token,false) as android_token, coalesce(t.web_token,false) as web_token,
      case when i.last_reported_at is null or i.last_reported_at < now()-interval '30 days'
        or coalesce(v_build,0)<=0 then 'unknown'
        when i.installed_build>=v_build then 'current' else 'outdated' end as adoption
    from accounts a
    left join public.profiles p on p.id=a.user_id
    left join public.driver_profiles d on d.project_id=target_project_id and d.user_id=a.user_id
    left join public.driver_android_installs i on i.project_id=target_project_id and i.user_id=a.user_id
    left join lateral (
      select bool_or(t.enabled and t.platform='android') as android_token,
        bool_or(t.enabled and t.platform='web') as web_token,
        max(t.last_seen_at) filter(where t.enabled and t.platform='android') as android_seen_at,
        max(t.last_seen_at) filter(where t.enabled and t.platform='web') as web_seen_at
      from public.push_device_tokens t where t.project_id=target_project_id and t.user_id=a.user_id and t.app_scope='client'
    ) t on true
  ), filtered as (
    select * from classified
    where (target_segment='all' or segment=target_segment)
      and (target_filter='all' or adoption=target_filter
        or (target_filter='unknown_android' and adoption='unknown' and android_token)
        or (target_filter='android' and android_token)
        or (target_filter='web' and web_token)
        or (target_filter='licensed' and licensed)
        or (target_filter='licensed_current' and licensed_current))
    order by display_name,user_id limit 501
  )
  select coalesce(jsonb_agg(to_jsonb(f) order by display_name,user_id),'[]'::jsonb) into v_rows from filtered f;
  return jsonb_build_object('rows',v_rows,'truncated',jsonb_array_length(v_rows)>500);
end;
$$;
revoke all on function public.admin_get_android_adoption_details(uuid,text,text) from public,anon;
grant execute on function public.admin_get_android_adoption_details(uuid,text,text) to authenticated;
