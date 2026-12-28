-- Etiquetas operativas: read-model, no mutation of roles, membership, billing or rides.
-- The private snapshot is tied to both a stable identity and normalized phone.
begin;
create table app_private.tuktuk_label_contact_v1 (
  project_id uuid not null references public.projects(id),
  subject_key text not null check(length(subject_key) between 3 and 80),
  phone text not null check(phone ~ '^[1-9][0-9]{9,14}$'),
  manual_labels text[] not null default '{}'
    check(manual_labels <@ array['Cliente','Foto','Incidencia','Salió']::text[]),
  whatsapp_labels text[] check(whatsapp_labels <@ array['Conductores','Cliente','Foto','Incidencia','Pagado','Verificado','Salió','Suspendido']::text[]),
  whatsapp_checked_at timestamptz,
  updated_at timestamptz not null default now(),
  primary key(project_id,subject_key,phone)
);
alter table app_private.tuktuk_label_contact_v1 enable row level security;
revoke all on table app_private.tuktuk_label_contact_v1 from public,anon,authenticated,service_role;
create table app_private.tuktuk_label_audit_v1 (
  id bigint generated always as identity primary key,
  project_id uuid not null references public.projects(id),
  subject_key text not null, phone text not null,
  source text not null check(source in ('admin','whatsapp_web')),
  actor_id uuid, reason text not null check(length(reason) between 5 and 300),
  before_state jsonb not null, after_state jsonb not null,
  created_at timestamptz not null default now()
);
alter table app_private.tuktuk_label_audit_v1 enable row level security;
revoke all on table app_private.tuktuk_label_audit_v1 from public,anon,authenticated,service_role;

create function app_private.tuktuk_label_phone_v1(raw text) returns text
language sql immutable security invoker set search_path='' as $$
  with n as (select regexp_replace(coalesce(raw,''),'[^0-9]','','g') d),
  p as (select case when d ~ '^00' then substring(d from 3)
    when d ~ '^[56][0-9]{7}$' then '53'||d else d end d from n)
  select case when d ~ '^[1-9][0-9]{9,14}$' then d end from p
$$;
revoke all on function app_private.tuktuk_label_phone_v1(text) from public,anon,authenticated,service_role;

create function app_private.tuktuk_label_directory_v1(pid uuid)
returns table(subject_key text, phone text, display_name text, driver boolean, customer boolean,
  labels text[], manual_labels text[], whatsapp_labels text[], checked_at timestamptz,
  revision timestamptz, sync_state text)
language sql stable security invoker set search_path='' as $$
  with drivers as materialized (
    select 'user:'||d.user_id::text as sk, app_private.tuktuk_label_phone_v1(p.phone) as tel,
      coalesce(nullif(p.display_name,''),'Conductor sin nombre') as nombre,
      (d.status='active' or (d.status='suspended' and d.activated_at is not null)) as registered,
      (d.status='suspended' or d.suspended_at is not null) as suspended,
      not exists(select 1 from public.media_assets m where m.id=d.photo_asset_id
        and m.project_id=d.project_id and m.owner_user_id=d.user_id and m.status='available'
        and m.asset_kind='driver_photo' and m.storage_bucket='marketplace-media') as missing_photo,
      exists(select 1 from public.jobs j where j.project_id=pid and j.assigned_driver_user_id=d.user_id
        and j.status='incident' and not coalesce(j.is_test,false) and j.test_deleted_at is null) as incident,
      (d.status='active' and d.suspended_at is null
        and app_private.marketplace_driver_identity_verified_v1(pid,d.user_id)
        and exists(select 1 from app_private.marketplace_driver_promo_profiles v
          where v.project_id=pid and v.driver_user_id=d.user_id and v.revoked_at is null)) as verified,
      (d.status='active' and d.suspended_at is null
        and coalesce((select sum(w.real_delta) from public.wallet_transactions w
          where w.project_id=pid and w.user_id=d.user_id and w.currency='CUP'),0)>0
        and exists(select 1 from public.topups t where t.project_id=pid and t.user_id=d.user_id
          and t.status='confirmed' and t.currency='CUP' and not exists(
            select 1 from public.marketplace_topup_reversals x where x.project_id=pid and x.topup_id=t.id))) as paid
    from public.driver_profiles d join public.profiles p on p.id=d.user_id
    where d.project_id=pid
  ), raw as (
    select sk,tel,nombre,registered as dr,false as cu,suspended,missing_photo,incident,verified,paid from drivers
    union all
    select case when c.profile_user_id is not null then 'user:'||c.profile_user_id::text else 'customer:'||c.id::text end,
      app_private.tuktuk_label_phone_v1(c.whatsapp_phone),coalesce(nullif(c.display_name,''),'Cliente sin nombre'),
      false,true,false,false,false,false,false from public.customers c where c.project_id=pid
  ), people as (
    select sk,tel,min(nombre) nombre,bool_or(dr) dr,bool_or(cu) cu,bool_or(suspended) suspended,
      bool_or(missing_photo) missing_photo,bool_or(incident) incident,bool_or(verified) verified,bool_or(paid) paid
    from raw group by sk,tel
  ), all_people as (
    select * from people
    union all
    select c.subject_key,c.phone,'Contacto WhatsApp',false,false,false,false,false,false,false
    from app_private.tuktuk_label_contact_v1 c
    where c.project_id=pid and c.subject_key='wa:'||c.phone
      and not exists(select 1 from people p where p.tel=c.phone)
  ), identities as (
    select a.*,count(*) over(partition by tel) phone_count,
      count(*) over(partition by sk) subject_count
    from all_people a
  ), tagged as (
    select i.*,coalesce(o.manual_labels,'{}') manual, o.whatsapp_labels observed,
      o.whatsapp_checked_at checked,o.updated_at rev,
      array(select distinct x from unnest(array_remove(array[
        case when i.dr then 'Conductores' end,
        case when i.cu or 'Cliente'=any(coalesce(o.manual_labels,'{}')) then 'Cliente' end,
        case when i.dr and (i.missing_photo or 'Foto'=any(coalesce(o.manual_labels,'{}'))) then 'Foto' end,
        case when i.incident or 'Incidencia'=any(coalesce(o.manual_labels,'{}')) then 'Incidencia' end,
        case when i.paid then 'Pagado' end,
        case when i.verified then 'Verificado' end,
        case when i.dr and 'Salió'=any(coalesce(o.manual_labels,'{}')) then 'Salió' end,
        case when i.suspended then 'Suspendido' end
      ]::text[],null)) x order by x) desired,
      exists(select 1 from app_private.tuktuk_label_contact_v1 old
        where old.project_id=pid and old.phone=i.tel and old.subject_key<>i.sk) as stale_identity
    from identities i left join app_private.tuktuk_label_contact_v1 o
      on o.project_id=pid and o.subject_key=i.sk and o.phone=i.tel
  )
  select sk,tel,nombre,dr,cu,desired,manual,observed,checked,rev,
    case when tel is null then 'sin_numero'
      when phone_count>1 or subject_count>1 or stale_identity then 'conflicto'
      when checked is null then 'sin_revisar'
      when desired is distinct from observed then 'pendiente'
      else 'sincronizado' end
  from tagged
  where exists(select 1 from public.projects p where p.id=pid and p.slug='tuktuk-control')
  order by nombre,sk,tel
$$;
revoke all on function app_private.tuktuk_label_directory_v1(uuid) from public,anon,authenticated,service_role;

-- Private owner-only management entry point; no account state is modified.
-- Direct management SQL may invoke this as database owner (agent workflow).
create function app_private.tuktuk_record_label_contact_v1(pid uuid, sk text, tel text,
  manual text[], observed text[], expected_revision timestamptz, why text, src text, actor uuid)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare current_row record; previous app_private.tuktuk_label_contact_v1%rowtype;
  next_manual text[]; next_observed text[]; result app_private.tuktuk_label_contact_v1%rowtype;
begin
  if not exists(select 1 from public.projects p where p.id=pid and p.slug='tuktuk-control')
    or tel is null or tel is distinct from app_private.tuktuk_label_phone_v1(tel)
    or char_length(btrim(coalesce(why,''))) not between 5 and 300
    or src not in ('admin','whatsapp_web') then raise exception 'INVALID_LABEL_REQUEST'; end if;
  if src='admin' and actor is null then raise exception 'ACTOR_REQUIRED'; end if;
  if src='admin' and observed is not null then raise exception 'WHATSAPP_OBSERVATION_ONLY'; end if;
  -- Serialize observations for this contact, including a first insert.
  perform pg_advisory_xact_lock(hashtextextended(pid::text||':'||tel,0));
  select * into current_row from app_private.tuktuk_label_directory_v1(pid) d where d.subject_key=sk and d.phone=tel;
  if not found then
    if sk is distinct from 'wa:'||tel or src<>'whatsapp_web' or manual is null
      or exists(select 1 from app_private.tuktuk_label_directory_v1(pid) d where d.phone=tel)
      or not manual <@ array['Cliente','Incidencia']::text[] then raise exception 'NO_EXACT_CONTACT'; end if;
  elsif current_row.sync_state='conflicto' then raise exception 'CONTACT_CONFLICT';
  end if;
  select * into previous from app_private.tuktuk_label_contact_v1 c where c.project_id=pid and c.subject_key=sk and c.phone=tel for update;
  if previous.updated_at is distinct from expected_revision then raise exception 'LABEL_REVISION_CHANGED'; end if;
  next_manual:=case when manual is null then coalesce(previous.manual_labels,'{}')
    else array(select distinct x from unnest(manual) x order by x) end;
  if not next_manual <@ array['Cliente','Foto','Incidencia','Salió']::text[]
    or (coalesce(current_row.driver,false)=false and next_manual && array['Foto','Salió']::text[])
    then raise exception 'INVALID_MANUAL_LABEL'; end if;
  next_observed:=case when observed is null then previous.whatsapp_labels
    else array(select distinct x from unnest(observed) x order by x) end;
  if next_observed is not null and not next_observed <@ array['Conductores','Cliente','Foto','Incidencia','Pagado','Verificado','Salió','Suspendido']::text[]
    then raise exception 'INVALID_OBSERVED_LABEL'; end if;
  if previous.updated_at is not null and previous.manual_labels=next_manual
    and previous.whatsapp_labels is not distinct from next_observed and observed is null
    then return to_jsonb(previous); end if;
  insert into app_private.tuktuk_label_contact_v1(project_id,subject_key,phone,manual_labels,whatsapp_labels,whatsapp_checked_at)
    values(pid,sk,tel,next_manual,next_observed,case when observed is not null then now() else previous.whatsapp_checked_at end)
    on conflict(project_id,subject_key,phone) do update set manual_labels=excluded.manual_labels,
      whatsapp_labels=excluded.whatsapp_labels,whatsapp_checked_at=excluded.whatsapp_checked_at,updated_at=now()
    returning * into result;
  if previous.manual_labels is distinct from result.manual_labels or previous.whatsapp_labels is distinct from result.whatsapp_labels then
    insert into app_private.tuktuk_label_audit_v1(project_id,subject_key,phone,source,actor_id,reason,before_state,after_state)
    values(pid,sk,tel,src,actor,btrim(why),jsonb_build_object('manual',previous.manual_labels,'observed',previous.whatsapp_labels),
      jsonb_build_object('manual',result.manual_labels,'observed',result.whatsapp_labels));
  end if;
  return to_jsonb(result);
end $$;
revoke all on function app_private.tuktuk_record_label_contact_v1(uuid,text,text,text[],text[],timestamptz,text,text,uuid) from public,anon,authenticated,service_role;

-- Use the existing restricted owner/administrator access contract (also guards direct RPC).
create function app_private.admin_get_tuktuk_label_directory_v1(pid uuid)
returns jsonb language sql stable security definer set search_path='' as $$
  select case when (select auth.uid()) is not null and app_private.admin_can_read_tuktuk_manual_v1(pid)
    then coalesce((select jsonb_agg(to_jsonb(d)) from app_private.tuktuk_label_directory_v1(pid) d),'[]'::jsonb)
    else null end
$$;
revoke all on function app_private.admin_get_tuktuk_label_directory_v1(uuid) from public,anon,authenticated;
grant execute on function app_private.admin_get_tuktuk_label_directory_v1(uuid) to authenticated;
create function public.admin_get_tuktuk_label_directory_v1(pid uuid)
returns jsonb language sql stable security invoker set search_path='' as $$
  select app_private.admin_get_tuktuk_label_directory_v1(pid)
$$;
revoke all on function public.admin_get_tuktuk_label_directory_v1(uuid) from public,anon,authenticated;
grant execute on function public.admin_get_tuktuk_label_directory_v1(uuid) to authenticated;

create function app_private.admin_set_tuktuk_label_contact_v1(pid uuid, sk text, tel text,
  manual text[], expected_revision timestamptz, why text)
returns jsonb language plpgsql security definer set search_path='' as $$
begin
  if (select auth.uid()) is null or not app_private.admin_can_read_tuktuk_manual_v1(pid) then
    raise exception 'ACCESS_DENIED' using errcode='42501';
  end if;
  return app_private.tuktuk_record_label_contact_v1(pid,sk,tel,manual,null,expected_revision,why,'admin',auth.uid());
end $$;
revoke all on function app_private.admin_set_tuktuk_label_contact_v1(uuid,text,text,text[],timestamptz,text) from public,anon,authenticated;
grant execute on function app_private.admin_set_tuktuk_label_contact_v1(uuid,text,text,text[],timestamptz,text) to authenticated;
create function public.admin_set_tuktuk_label_contact_v1(pid uuid, sk text, tel text,
  manual text[], expected_revision timestamptz, why text)
returns jsonb language sql security invoker set search_path='' as $$
  select app_private.admin_set_tuktuk_label_contact_v1(pid,sk,tel,manual,expected_revision,why)
$$;
revoke all on function public.admin_set_tuktuk_label_contact_v1(uuid,text,text,text[],timestamptz,text) from public,anon,authenticated;
grant execute on function public.admin_set_tuktuk_label_contact_v1(uuid,text,text,text[],timestamptz,text) to authenticated;
commit;
