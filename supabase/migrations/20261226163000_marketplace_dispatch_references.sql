-- Additive, dormant per-project dispatch references. Not acceptance tokens.
-- No policy rows, no existing-row updates, no function replacements.
create table app_private.marketplace_dispatch_reference_policy (
  project_id uuid primary key references public.projects(id) on delete cascade,
  enabled boolean not null default false
);
alter table app_private.marketplace_dispatch_reference_policy enable row level security;
revoke all on app_private.marketplace_dispatch_reference_policy from public, anon, authenticated;

create table app_private.marketplace_dispatch_references (
  project_id uuid not null references public.projects(id) on delete cascade,
  entity_kind text not null check (entity_kind in ('quote','open_offer','assignment','request')),
  entity_id uuid not null,
  reference text not null check (reference ~ '^TUK-[2-9A-HJ-NP-Z]{5}$'),
  created_at timestamptz not null default clock_timestamp(),
  primary key (project_id,entity_kind,entity_id),
  unique (reference)
);
alter table app_private.marketplace_dispatch_references enable row level security;
revoke all on app_private.marketplace_dispatch_references from public, anon, authenticated;

create function app_private.dispatch_references_live(p_project uuid)
returns boolean language sql stable set search_path to ''
as $$
  select exists(
    select 1 from app_private.marketplace_dispatch_reference_policy p
    where p.project_id=p_project and p.enabled
  )
$$;

create function public.admin_marketplace_dispatch_references_ready(target_project_id uuid)
returns boolean language plpgsql stable security definer set search_path to ''
as $$
begin
  perform app_private.require_marketplace_care_manual_admin(target_project_id);
  return app_private.dispatch_references_live(target_project_id);
exception when insufficient_privilege then return false;
end
$$;

-- A job/request resolves to the ancestor that already had a reference before
-- publication. The quote/job link, offer/job link, and commercial assignment
-- link are written in the same transaction as the canonical job. Deferred
-- inserts below resolve after all those links exist, avoiding orphan aliases.
create function app_private.resolve_marketplace_dispatch_reference(
  p_project uuid,p_kind text,p_id uuid
) returns table(canonical_kind text,canonical_id uuid,resolved_job_id uuid,actionable_entity_id uuid)
language plpgsql stable set search_path to ''
as $$
declare
  v_kind text:=p_kind;
  v_id uuid:=p_id;
  v_job uuid;
  v_request uuid;
  v_ids uuid[];
  v_previous uuid;
  v_next uuid;
  v_current uuid;
  v_seen uuid[]:='{}'::uuid[];
  v_open uuid;
  v_candidate uuid;
  v_actionable uuid;
begin
  if p_project is null or p_id is null or p_kind is null then return; end if;
  if v_kind not in ('job','request','quote','open_offer','assignment') then return; end if;

  if v_kind='request' then
    if not exists(select 1 from public.service_requests r where r.project_id=p_project and r.id=v_id)
      then return; end if;
    select j.id into v_job from public.jobs j where j.project_id=p_project and j.service_request_id=v_id;
    if v_job is null then
      return query select 'request'::text,v_id,null::uuid,v_id;
      return;
    end if;
    v_kind:='job'; v_id:=v_job;
  end if;

  if v_kind='job' then
    select j.id,j.service_request_id into v_job,v_request from public.jobs j
    where j.project_id=p_project and j.id=v_id and not j.is_test and j.test_deleted_at is null;
    if not found then return; end if;

    select o.id into v_candidate from app_private.marketplace_open_scheduled_offers o
    where o.project_id=p_project and o.job_id=v_job;
    if found then v_kind:='open_offer'; v_id:=v_candidate;
    else
      select array_agg(q.id) into v_ids from public.marketplace_admin_whatsapp_quotes q
      where q.project_id=p_project and q.job_id=v_job;
      if coalesce(cardinality(v_ids),0)>1 then return; end if;
      if cardinality(v_ids)=1 then v_kind:='quote'; v_id:=v_ids[1];
      else
        select l.assignment_id into v_candidate from app_private.marketplace_scheduled_commercial_links l
        where l.project_id=p_project and l.job_id=v_job;
        if found then v_kind:='assignment'; v_id:=v_candidate;
        else return query select 'request'::text,v_request,v_job,v_request; return;
        end if;
      end if;
    end if;
  end if;

  if v_kind='quote' then
    if not exists(select 1 from public.marketplace_admin_whatsapp_quotes q
      where q.project_id=p_project and q.id=v_id) then return; end if;
    -- Compatibility with the independent correction migration: to_jsonb
    -- yields null on the old schema. Correction links are old -> successor.
    -- Walk back to the original commercial request, never the private token.
    loop
      if v_id=any(v_seen) or cardinality(v_seen)>=64 then return; end if;
      v_seen:=array_append(v_seen,v_id);
      select array_agg(q.id) into v_ids
        from public.marketplace_admin_whatsapp_quotes q
        where q.project_id=p_project and to_jsonb(q)->>'superseded_by_quote_id'=v_id::text;
      if coalesce(cardinality(v_ids),0)>1 then return; end if;
      exit when coalesce(cardinality(v_ids),0)=0;
      v_id:=v_ids[1];
    end loop;
    -- Lookup from an earlier reference follows the committed successor chain.
    v_current:=v_id; v_seen:='{}'::uuid[];
    loop
      if v_current=any(v_seen) or cardinality(v_seen)>=64 then return; end if;
      v_seen:=array_append(v_seen,v_current);
      select q.job_id, nullif(to_jsonb(q)->>'superseded_by_quote_id','')::uuid
      into v_candidate,v_next from public.marketplace_admin_whatsapp_quotes q
      where q.project_id=p_project and q.id=v_current;
      if not found then return; end if;
      exit when v_next is null;
      v_current:=v_next;
    end loop;
    v_actionable:=v_current;
    if v_job is null then v_job:=v_candidate;
    elsif v_candidate is distinct from v_job then return;
    end if;
  elsif v_kind='assignment' then
    -- Reassignment is the same service, unlike the independently created return.
    -- A scheduled open offer's accepted assignment retains the offer identity.
    loop
      if v_id=any(v_seen) or cardinality(v_seen)>=64 then return; end if;
      v_seen:=array_append(v_seen,v_id);
      select a.reassigned_from_id into v_previous
      from app_private.marketplace_scheduled_assignments a where a.project_id=p_project and a.id=v_id;
      if not found then return; end if;
      select o.id into v_open from app_private.marketplace_open_scheduled_offers o
      where o.project_id=p_project and o.assignment_id=v_id;
      if found then v_kind:='open_offer'; v_id:=v_open; exit; end if;
      exit when v_previous is null;
      v_id:=v_previous;
    end loop;
    if v_kind='assignment' then
      with recursive descendants as (
        select a.id,a.created_at,array[a.id] path from app_private.marketplace_scheduled_assignments a
        where a.project_id=p_project and a.id=v_id
        union all
        select a.id,a.created_at,d.path||a.id from app_private.marketplace_scheduled_assignments a
        join descendants d on a.reassigned_from_id=d.id
        where a.project_id=p_project and not a.id=any(d.path) and cardinality(d.path)<64
      )
      select d.id,l.job_id into v_actionable,v_candidate from descendants d
      left join app_private.marketplace_scheduled_commercial_links l on l.project_id=p_project and l.assignment_id=d.id
      order by d.created_at desc,d.id desc limit 1;
      if v_job is null then v_job:=v_candidate; end if;
    end if;
  end if;

  if v_kind='open_offer' then
    select o.job_id into v_candidate from app_private.marketplace_open_scheduled_offers o
    where o.project_id=p_project and o.id=v_id;
    if not found then return; end if;
    if v_job is null then v_job:=v_candidate; end if;
  end if;

  if v_job is not null and not exists(select 1 from public.jobs j
    where j.project_id=p_project and j.id=v_job and not j.is_test and j.test_deleted_at is null)
    then return; end if;
  return query select v_kind,v_id,v_job,coalesce(v_actionable,v_id);
end
$$;

-- Both unique keys are exact constraints. Two transactions resolving the same
-- source get the first committed code; independent sources cannot share it.
-- The 32-symbol alphabet uses five unbiased cryptographic random bytes.
create function app_private.ensure_marketplace_dispatch_reference(p_project uuid,p_kind text,p_id uuid)
returns text language plpgsql volatile set search_path to ''
as $$
declare
  v_source record;
  v_ref text;
  v_bytes bytea;
  v_alphabet constant text:='23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
  v_attempt integer;
  v_i integer;
begin
  if not app_private.dispatch_references_live(p_project) then return null; end if;
  select * into v_source from app_private.resolve_marketplace_dispatch_reference(p_project,p_kind,p_id);
  if not found then return null; end if;
  for v_attempt in 1..64 loop
    select r.reference into v_ref from app_private.marketplace_dispatch_references r
    where r.project_id=p_project and r.entity_kind=v_source.canonical_kind and r.entity_id=v_source.canonical_id;
    if found then return v_ref; end if;
    v_bytes:=extensions.gen_random_bytes(5);
    v_ref:='TUK-';
    for v_i in 0..4 loop
      v_ref:=v_ref||substr(v_alphabet,1+get_byte(v_bytes,v_i)%length(v_alphabet),1);
    end loop;
    insert into app_private.marketplace_dispatch_references(project_id,entity_kind,entity_id,reference)
      values(p_project,v_source.canonical_kind,v_source.canonical_id,v_ref)
      on conflict do nothing returning reference into v_ref;
    if found then return v_ref; end if;
  end loop;
  raise exception 'DISPATCH_REFERENCE_ALLOCATION_RETRY' using errcode='40001';
end
$$;

create function public.admin_get_marketplace_dispatch_reference(
  target_project_id uuid,target_entity_kind text,target_entity_id uuid
) returns text language plpgsql volatile security definer set search_path to ''
as $$
begin
  perform app_private.require_marketplace_care_manual_admin(target_project_id);
  return app_private.ensure_marketplace_dispatch_reference(target_project_id,target_entity_kind,target_entity_id);
end
$$;

create function public.admin_lookup_marketplace_dispatch_reference(
  target_project_id uuid,target_reference text
) returns jsonb language plpgsql stable security definer set search_path to ''
as $$
declare v_entry record; v_source record; v_ref text:=upper(trim(target_reference));
begin
  perform app_private.require_marketplace_care_manual_admin(target_project_id);
  if not app_private.dispatch_references_live(target_project_id)
    or v_ref is null or v_ref !~ '^TUK-[2-9A-HJ-NP-Z]{5}$' then return null; end if;
  select r.* into v_entry from app_private.marketplace_dispatch_references r
  where r.project_id=target_project_id and r.reference=v_ref;
  if not found then return null; end if;
  select * into v_source from app_private.resolve_marketplace_dispatch_reference(
    target_project_id,v_entry.entity_kind,v_entry.entity_id);
  if not found or v_source.canonical_kind is distinct from v_entry.entity_kind
    or v_source.canonical_id is distinct from v_entry.entity_id then return null; end if;
  return jsonb_build_object('reference',v_entry.reference,'entity_kind',v_entry.entity_kind,
    'entity_id',v_source.actionable_entity_id,'job_id',v_source.resolved_job_id);
end
$$;

-- Unlike the existing immediate job payload, a future offer has no job yet.
-- Verify the same pilot/admin/open conditions as the native future offer.
-- The only places shared are whitelisted municipality names, never addresses.
create function public.admin_get_marketplace_open_offer_whatsapp_payload(
  target_project_id uuid,target_offer_id uuid
) returns jsonb language plpgsql volatile security definer set search_path to ''
as $$
declare v_payload jsonb; v_ref text;
begin
  perform app_private.require_marketplace_care_manual_admin(target_project_id);
  if not app_private.dispatch_references_live(target_project_id) then
    raise exception 'JOB_NOT_SHAREABLE' using errcode='22023';
  end if;
  perform app_private.require_open_scheduled_admin(target_project_id);
  select jsonb_build_object(
    'serviceCode','passenger','origin',o.origin_area,'destination',o.destination_area,
    'vehicleCategory',o.vehicle_code,'price',o.price_cup,'currency','CUP',
    'scheduledFor',o.pickup_at,'distanceKm',round(p.distance_m::numeric/1000,2),
    'passengers',o.passenger_count,'stopCount',jsonb_array_length(p.waypoints)
  ) into v_payload
  from app_private.marketplace_open_scheduled_offers o
  join app_private.marketplace_open_scheduled_route_proofs p on p.project_id=o.project_id and p.id=o.route_proof_id
  where o.project_id=target_project_id and o.id=target_offer_id and o.status='open'
    and o.claim_deadline>statement_timestamp() and o.pickup_at>statement_timestamp()
    and o.confirmed_at is not null and o.job_id is null and o.assignment_id is null
    and o.claimed_driver_id is null and o.claimed_vehicle_id is null
    and app_private.open_scheduled_valid_area(o.origin_area)
    and app_private.open_scheduled_valid_area(o.destination_area);
  if v_payload is null then raise exception 'JOB_NOT_SHAREABLE' using errcode='22023'; end if;
  v_ref:=app_private.ensure_marketplace_dispatch_reference(target_project_id,'open_offer',target_offer_id);
  if v_ref is null then raise exception 'JOB_NOT_SHAREABLE' using errcode='22023'; end if;
  return v_payload||jsonb_build_object('reference',v_ref);
end
$$;

create function app_private.marketplace_dispatch_reference_on_insert()
returns trigger language plpgsql security definer set search_path to ''
as $$
declare v_kind text;
begin
  if not app_private.dispatch_references_live(new.project_id) then return null; end if;
  v_kind:=case tg_table_name
    when 'marketplace_admin_whatsapp_quotes' then 'quote'
    when 'marketplace_open_scheduled_offers' then 'open_offer'
    when 'marketplace_scheduled_assignments' then 'assignment'
    when 'service_requests' then 'request'
    when 'jobs' then 'job'
    else null end;
  if v_kind is not null then
    perform app_private.ensure_marketplace_dispatch_reference(new.project_id,v_kind,new.id);
  end if;
  return null;
end
$$;

-- No automatic writes unless a reviewed rollout explicitly inserts/enables policy.
create constraint trigger marketplace_dispatch_reference_quote
  after insert on public.marketplace_admin_whatsapp_quotes
  deferrable initially deferred for each row execute function app_private.marketplace_dispatch_reference_on_insert();
create constraint trigger marketplace_dispatch_reference_open_offer
  after insert on app_private.marketplace_open_scheduled_offers
  deferrable initially deferred for each row execute function app_private.marketplace_dispatch_reference_on_insert();
create constraint trigger marketplace_dispatch_reference_assignment
  after insert on app_private.marketplace_scheduled_assignments
  deferrable initially deferred for each row execute function app_private.marketplace_dispatch_reference_on_insert();
create constraint trigger marketplace_dispatch_reference_request
  after insert on public.service_requests
  deferrable initially deferred for each row execute function app_private.marketplace_dispatch_reference_on_insert();
create constraint trigger marketplace_dispatch_reference_job
  after insert on public.jobs
  deferrable initially deferred for each row execute function app_private.marketplace_dispatch_reference_on_insert();

revoke all on function app_private.dispatch_references_live(uuid) from public,anon,authenticated;
revoke all on function app_private.resolve_marketplace_dispatch_reference(uuid,text,uuid) from public,anon,authenticated;
revoke all on function app_private.ensure_marketplace_dispatch_reference(uuid,text,uuid) from public,anon,authenticated;
revoke all on function app_private.marketplace_dispatch_reference_on_insert() from public,anon,authenticated;
revoke all on function public.admin_marketplace_dispatch_references_ready(uuid) from public,anon,authenticated;
revoke all on function public.admin_get_marketplace_dispatch_reference(uuid,text,uuid) from public,anon,authenticated;
revoke all on function public.admin_lookup_marketplace_dispatch_reference(uuid,text) from public,anon,authenticated;
revoke all on function public.admin_get_marketplace_open_offer_whatsapp_payload(uuid,uuid) from public,anon,authenticated;
grant execute on function public.admin_marketplace_dispatch_references_ready(uuid) to authenticated;
grant execute on function public.admin_get_marketplace_dispatch_reference(uuid,text,uuid) to authenticated;
grant execute on function public.admin_lookup_marketplace_dispatch_reference(uuid,text) to authenticated;
grant execute on function public.admin_get_marketplace_open_offer_whatsapp_payload(uuid,uuid) to authenticated;
