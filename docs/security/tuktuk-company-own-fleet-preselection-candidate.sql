-- SOURCE ONLY; no deployment, activation, grants, jobs, payments or occupancy.
-- Independent fleet identity and one candidate driver per whole vehicle day.
-- Exact registration evidence may link an existing native vehicle, never creates one.
begin;
create function app_private.tuktuk_own_fleet_registration_key_v1(p_registration text)
returns text language sql immutable security invoker set search_path='' as $$
 select case when p_registration is not null and length(p_registration) between 3 and 32
   and p_registration ~ '^[A-Za-z0-9 -]+$'
   and upper(regexp_replace(btrim(p_registration),'[ -]','','g')) ~ '^[A-Z0-9]{3,16}$'
  then upper(regexp_replace(btrim(p_registration),'[ -]','','g')) else null end
$$;
create table app_private.tuktuk_own_fleet_physical_identity_v1(
 id uuid primary key default gen_random_uuid(),project_id uuid not null,org_id uuid not null,vehicle_id uuid not null,
 registration_key text not null check(registration_key ~ '^[A-Z0-9]{3,16}$'),
 native_vehicle_id text,native_owner_user_id uuid references auth.users(id),native_updated_at timestamptz,
 request_key uuid not null,prepared_by uuid not null references auth.users(id),attested boolean not null check(attested),
 created_at timestamptz not null default clock_timestamp(),
 unique(project_id,registration_key),unique(project_id,vehicle_id),unique(project_id,native_vehicle_id),unique(project_id,request_key),
 check((native_vehicle_id is null)=(native_owner_user_id is null) and (native_vehicle_id is null)=(native_updated_at is null)),
 foreign key(vehicle_id,org_id,project_id) references app_private.tuktuk_own_fleet_vehicles_v1(id,org_id,project_id),
 foreign key(project_id,native_vehicle_id) references public.vehicles(project_id,id)
);
alter table app_private.tuktuk_own_fleet_physical_identity_v1 enable row level security;
revoke all on app_private.tuktuk_own_fleet_physical_identity_v1 from public,anon,authenticated,service_role;
create trigger own_fleet_physical_identity_immutable before update or delete on app_private.tuktuk_own_fleet_physical_identity_v1 for each row execute function app_private.tuktuk_own_fleet_immutable_v1();

create function app_private.tuktuk_own_fleet_prepare_physical_identity_v1(p_project uuid,p_org uuid,p_vehicle uuid,p_key uuid,p_registration text,p_native_id text,p_attested boolean)
returns uuid language plpgsql security definer set search_path='' as $$
declare reg text:=app_private.tuktuk_own_fleet_registration_key_v1(p_registration);actor uuid:=app_private.tuktuk_company_actor();
 found_count integer;native_id text;native_owner uuid;native_revision timestamptz;prior app_private.tuktuk_own_fleet_physical_identity_v1%rowtype;result uuid;
begin
 if not app_private.tuktuk_own_fleet_admin_v1(p_project) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 if p_key is null or reg is null or p_attested is distinct from true or (p_native_id is not null and (length(p_native_id) not between 1 and 200 or p_native_id<>btrim(p_native_id))) then raise exception 'OWN_FLEET_PHYSICAL_INVALID' using errcode='22023';end if;
 -- Same order as existing owner preparation: project, organization, vehicle.
 perform 1 from public.projects where id=p_project and owner_id=actor and slug='tuktuk-control' for update;
 if not found or not app_private.tuktuk_own_fleet_admin_v1(p_project) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 perform 1 from app_private.tuktuk_logistics_orgs_v1 where id=p_org and project_id=p_project and active for update;
 if not found then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 perform 1 from app_private.tuktuk_own_fleet_vehicles_v1 where id=p_vehicle and org_id=p_org and project_id=p_project and status in ('prepared','active') for share;
 if not found then raise exception 'OWN_FLEET_PHYSICAL_INVALID' using errcode='22023';end if;
 -- Exact matching only; ambiguity or newly discovered native counterpart blocks.
 -- This advisory lock protects candidate preparations, NOT native activity.
 perform pg_advisory_xact_lock(hashtextextended('own_fleet_physical:'||p_project::text||':'||reg,0));
 perform 1 from public.vehicles v where v.project_id=p_project and v.deleted_at is null
  and app_private.tuktuk_own_fleet_registration_key_v1(v.registration)=reg order by v.id for share;
 select count(*) into found_count from public.vehicles v where v.project_id=p_project and v.deleted_at is null and app_private.tuktuk_own_fleet_registration_key_v1(v.registration)=reg;
 if found_count>1 then raise exception 'OWN_FLEET_PHYSICAL_AMBIGUOUS' using errcode='22023';end if;
 if found_count=1 then
  select v.id,v.owner_user_id,v.updated_at into native_id,native_owner,native_revision from public.vehicles v where v.project_id=p_project and v.deleted_at is null and app_private.tuktuk_own_fleet_registration_key_v1(v.registration)=reg;
 end if;
 if p_native_id is distinct from native_id then raise exception 'OWN_FLEET_PHYSICAL_NATIVE_MISMATCH' using errcode='22023';end if;
 select * into prior from app_private.tuktuk_own_fleet_physical_identity_v1 where project_id=p_project and request_key=p_key;
 if found then
  if prior.org_id<>p_org or prior.vehicle_id<>p_vehicle or prior.registration_key<>reg or prior.native_vehicle_id is distinct from native_id or prior.native_owner_user_id is distinct from native_owner or prior.native_updated_at is distinct from native_revision or prior.prepared_by<>actor then raise exception 'OWN_FLEET_PHYSICAL_KEY_CONFLICT' using errcode='22023';end if;
  return prior.id;
 end if;
 if exists(select 1 from app_private.tuktuk_own_fleet_physical_identity_v1 where project_id=p_project and (registration_key=reg or vehicle_id=p_vehicle)) then raise exception 'OWN_FLEET_PHYSICAL_ALREADY_LINKED' using errcode='23505';end if;
 insert into app_private.tuktuk_own_fleet_physical_identity_v1(project_id,org_id,vehicle_id,registration_key,native_vehicle_id,native_owner_user_id,native_updated_at,request_key,prepared_by,attested)
 values(p_project,p_org,p_vehicle,reg,native_id,native_owner,native_revision,p_key,actor,true) returning id into result;
 return result;
end $$;
-- A prepared identity is never proof of availability. Changes in native tag,
-- owner, deletion or duplicate native registrations invalidate it immediately.
create function app_private.tuktuk_own_fleet_physical_ready_v1(p_id uuid,p_project uuid,p_org uuid,p_vehicle uuid)
returns boolean language plpgsql stable security definer set search_path='' as $$
declare ident app_private.tuktuk_own_fleet_physical_identity_v1%rowtype;n integer;
begin
 select * into ident from app_private.tuktuk_own_fleet_physical_identity_v1 where id=p_id and project_id=p_project and org_id=p_org and vehicle_id=p_vehicle;
 if not found or not exists(select 1 from app_private.tuktuk_own_fleet_vehicles_v1 v where v.id=p_vehicle and v.project_id=p_project and v.org_id=p_org and v.status='active') then return false;end if;
 select count(*) into n from public.vehicles v where v.project_id=p_project and v.deleted_at is null and app_private.tuktuk_own_fleet_registration_key_v1(v.registration)=ident.registration_key;
 if ident.native_vehicle_id is null then return n=0;end if;
 return n=1 and exists(select 1 from public.vehicles v where v.project_id=p_project and v.id=ident.native_vehicle_id and v.deleted_at is null and v.owner_user_id=ident.native_owner_user_id and v.updated_at=ident.native_updated_at and app_private.tuktuk_own_fleet_registration_key_v1(v.registration)=ident.registration_key);
end $$;

create table app_private.tuktuk_own_fleet_preselections_v1(
 id uuid primary key default gen_random_uuid(),draft_id uuid not null,batch_id uuid not null,org_id uuid not null,project_id uuid not null,
 journey_id uuid not null references app_private.tuktuk_own_fleet_journey_segments_v1(id),
 load_review_id uuid not null references app_private.tuktuk_own_fleet_load_reviews_v1(id),
 request_key uuid not null,prepared_by uuid not null references auth.users(id),source_digest bytea not null check(octet_length(source_digest)=32),
 payload_digest bytea not null check(octet_length(payload_digest)=32),selection jsonb not null,
 created_at timestamptz not null default clock_timestamp(),unique(draft_id,request_key),
 foreign key(draft_id,batch_id,org_id,project_id) references app_private.tuktuk_own_fleet_draft_revisions_v1(id,batch_id,org_id,project_id)
);
create index own_fleet_preselection_latest_v1 on app_private.tuktuk_own_fleet_preselections_v1(draft_id,created_at desc,id desc);
alter table app_private.tuktuk_own_fleet_preselections_v1 enable row level security;
revoke all on app_private.tuktuk_own_fleet_preselections_v1 from public,anon,authenticated,service_role;
create trigger own_fleet_preselection_immutable before update or delete on app_private.tuktuk_own_fleet_preselections_v1 for each row execute function app_private.tuktuk_own_fleet_immutable_v1();

-- Own-fleet driver eligibility is independent of native commercial verification,
-- wallet or balance. Existing ordinary native profiles are allowed, but no
-- owner/project-members privilege barrier is weakened.
create function app_private.tuktuk_own_fleet_active_driver_v1(p_project uuid,p_org uuid,p_user uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from app_private.tuktuk_own_fleet_staff_v1 s
 join auth.users u on u.id=s.user_id join public.projects p on p.id=s.project_id
 where s.project_id=p_project and s.org_id=p_org and s.user_id=p_user and s.role='driver' and s.status='active'
 and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false)
 and coalesce(u.banned_until,'-infinity'::timestamptz)<=now() and p.owner_id<>u.id
 and not exists(select 1 from public.project_members m where m.project_id=p_project and m.user_id=u.id))
$$;

-- A large segmented proof must still match the exact latest journey overlay.
-- The legacy aggregate is kept, but new segmentation invalidates this preparation
-- until all current segment proofs exist and reproduce the aggregate.
create function app_private.tuktuk_own_fleet_preselection_segments_ready_v1(p_project uuid,p_org uuid,p_journey uuid,p_proof uuid)
returns boolean language plpgsql stable security definer set search_path='' as $$
declare j app_private.tuktuk_own_fleet_journey_segments_v1%rowtype;p app_private.tuktuk_own_fleet_network_proofs_v1%rowtype;
 r jsonb;s jsonb;part jsonb;all_legs jsonb;keys jsonb;expected integer:=0;rn integer;sn integer;
begin
 select * into j from app_private.tuktuk_own_fleet_journey_segments_v1 where id=p_journey and project_id=p_project and org_id=p_org;
 if not found then return false;end if;
 select * into p from app_private.tuktuk_own_fleet_network_proofs_v1 where id=p_proof and project_id=p_project and org_id=p_org and draft_id=j.draft_id;
 if not found then return false;end if;
 if (select count(*) from app_private.tuktuk_own_fleet_draft_stops_v1 where revision_id=j.draft_id)<=15 then return true;end if;
 for r in select value from jsonb_array_elements(j.segments) loop
  rn:=(r->>'route_ordinal')::integer;all_legs:='[]';
  for s in select value from jsonb_array_elements(r->'segments') loop
   sn:=(s->>'ordinal')::integer;expected:=expected+1;
   select legs into part from app_private.tuktuk_own_fleet_segment_network_v2 where review_id=p.review_id and journey_id=j.id and project_id=p_project and org_id=p_org and route_ordinal=rn and segment_ordinal=sn;
   if not found then return false;end if;
   select jsonb_agg(value->'parcel_key' order by ordinality) into keys from jsonb_array_elements(part) with ordinality;
   if keys is distinct from s->'parcel_keys' then return false;end if;
   all_legs:=all_legs||part;
  end loop;
  if all_legs is distinct from p.routes->(rn-1)->'legs' then return false;end if;
 end loop;
 return expected=(select count(*) from app_private.tuktuk_own_fleet_segment_network_v2 where review_id=p.review_id and journey_id=j.id and project_id=p_project and org_id=p_org);
end $$;

-- Canonical proof, full day load, exact latest jornada, active vehicles and driver
-- roster. Never returns recipient/location/phone data, gross or wallet.
create function app_private.tuktuk_own_fleet_preselection_input_v1(p_project uuid,p_org uuid,p_draft uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare d app_private.tuktuk_own_fleet_draft_revisions_v1%rowtype;j app_private.tuktuk_own_fleet_journey_segments_v1%rowtype;
 latest app_private.tuktuk_own_fleet_preselections_v1%rowtype;load_data jsonb;routes jsonb;drivers jsonb;source jsonb;dg bytea;state text;
begin
 if not app_private.tuktuk_own_fleet_planner_v1(p_project,p_org) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 load_data:=app_private.tuktuk_own_fleet_load_input_v1(p_project,p_org,p_draft);
 select * into d from app_private.tuktuk_own_fleet_draft_revisions_v1 where id=p_draft and project_id=p_project and org_id=p_org;
 if not found then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 select * into j from app_private.tuktuk_own_fleet_journey_segments_v1 where draft_id=d.id and project_id=p_project and org_id=p_org order by created_at desc,id desc limit 1;
 select coalesce(jsonb_agg(jsonb_build_object('route_ordinal',r.ordinal,'vehicle_id',r.vehicle_id,'vehicle_code',v.vehicle_code,
 'identity_id',i.id,'physical_ready',coalesce(app_private.tuktuk_own_fleet_physical_ready_v1(i.id,p_project,p_org,r.vehicle_id),false)) order by r.ordinal),'[]') into routes
 from app_private.tuktuk_own_fleet_draft_routes_v1 r
 left join app_private.tuktuk_own_fleet_vehicles_v1 v on v.id=r.vehicle_id and v.org_id=p_org and v.project_id=p_project
 left join app_private.tuktuk_own_fleet_physical_identity_v1 i on i.vehicle_id=r.vehicle_id and i.org_id=p_org and i.project_id=p_project
 where r.revision_id=d.id and r.org_id=p_org and r.project_id=p_project;
 select coalesce(jsonb_agg(jsonb_build_object('driver_id',s.user_id,'label',u.email,'activated_at',s.activated_at) order by s.user_id),'[]') into drivers
 from app_private.tuktuk_own_fleet_staff_v1 s join auth.users u on u.id=s.user_id
 where s.org_id=p_org and s.project_id=p_project and app_private.tuktuk_own_fleet_active_driver_v1(p_project,p_org,s.user_id);
 state:=case when d.depart_local is null then 'departure_pending'
  when j.id is null then 'journey_pending'
  when load_data->>'state'<>'load_reviewed_only' then 'load_pending'
  when not app_private.tuktuk_own_fleet_preselection_segments_ready_v1(p_project,p_org,j.id,(load_data->>'proof_id')::uuid) then 'segment_evidence_pending'
  when exists(select 1 from jsonb_array_elements(routes) r where r->>'physical_ready' is distinct from 'true') then 'physical_identity_pending'
  when jsonb_array_length(drivers)<jsonb_array_length(routes) then 'drivers_pending'
  else 'preselection_ready' end;
 source:=jsonb_build_object('draft_id',d.id,'journey_id',j.id,'journey_digest',encode(j.payload_digest,'hex'),
 'load_review_id',load_data->'load_review_id','proof_id',load_data->'proof_id','departure',d.depart_local,'routes',routes,'drivers',drivers,'state',state);
 dg:=sha256(convert_to(source::text,'UTF8'));
 select * into latest from app_private.tuktuk_own_fleet_preselections_v1 where draft_id=d.id order by created_at desc,id desc limit 1;
 return source||jsonb_build_object('source_digest',encode(dg,'hex'),
 'preselection_id',case when state='preselection_ready' and latest.source_digest=dg then latest.id else null end,
 'selection',case when state='preselection_ready' and latest.source_digest=dg then latest.selection else null end,
 'state',case when state='preselection_ready' and latest.source_digest=dg then 'preselected_only' else state end);
end $$;

create function app_private.tuktuk_own_fleet_prepare_preselection_v1(p_project uuid,p_org uuid,p_draft uuid,p_key uuid,p_source text,p_assignments jsonb,p_confirmed boolean)
returns uuid language plpgsql security definer set search_path='' as $$
declare inp jsonb;d app_private.tuktuk_own_fleet_draft_revisions_v1%rowtype;prior app_private.tuktuk_own_fleet_preselections_v1%rowtype;
 a jsonb;r jsonb;uid uuid;seen uuid[]:='{}';rn integer:=0;chosen jsonb:='[]';dg bytea;result uuid;
begin
 if not app_private.tuktuk_own_fleet_planner_v1(p_project,p_org) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 if p_key is null or p_confirmed is distinct from true or jsonb_typeof(p_assignments) is distinct from 'array' or pg_column_size(p_assignments)>20000 then raise exception 'OWN_FLEET_PRESELECTION_INVALID' using errcode='22023';end if;
 perform 1 from app_private.tuktuk_logistics_orgs_v1 where id=p_org and project_id=p_project and active for update;
 if not found or not app_private.tuktuk_own_fleet_planner_v1(p_project,p_org) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 -- Read-only candidate locks, not an occupancy reservation. Future shared
 -- native/own-fleet start must acquire cross-mode occupancy locks separately.
 perform 1 from app_private.tuktuk_own_fleet_staff_v1 where project_id=p_project and org_id=p_org order by user_id for share;
 perform 1 from app_private.tuktuk_own_fleet_vehicles_v1 v join app_private.tuktuk_own_fleet_draft_routes_v1 r on r.vehicle_id=v.id and r.org_id=v.org_id and r.project_id=v.project_id
 where r.revision_id=p_draft and r.org_id=p_org and r.project_id=p_project order by v.id for share of v;
 inp:=app_private.tuktuk_own_fleet_preselection_input_v1(p_project,p_org,p_draft);
 if inp->>'state' not in ('preselection_ready','preselected_only') or p_source is distinct from inp->>'source_digest' then raise exception 'OWN_FLEET_PRESELECTION_STALE' using errcode='40001';end if;
 if jsonb_array_length(p_assignments) not between 1 and 50 or jsonb_array_length(p_assignments)<>jsonb_array_length(inp->'routes') then raise exception 'OWN_FLEET_PRESELECTION_INVALID' using errcode='22023';end if;
 for a in select value from jsonb_array_elements(p_assignments) loop
  rn:=rn+1;r:=inp->'routes'->(rn-1);
  if jsonb_typeof(a) is distinct from 'object' or a-array['route_ordinal','driver_id']::text[]<>'{}'::jsonb or jsonb_typeof(a->'route_ordinal') is distinct from 'number' or a->>'route_ordinal'<>rn::text or jsonb_typeof(a->'driver_id') is distinct from 'string' or coalesce(a->>'driver_id','') !~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$' then raise exception 'OWN_FLEET_PRESELECTION_INVALID' using errcode='22023';end if;
  uid:=(a->>'driver_id')::uuid;
  if uid=any(seen) or not app_private.tuktuk_own_fleet_active_driver_v1(p_project,p_org,uid) or not app_private.tuktuk_own_fleet_physical_ready_v1((r->>'identity_id')::uuid,p_project,p_org,(r->>'vehicle_id')::uuid) then raise exception 'OWN_FLEET_PRESELECTION_INVALID' using errcode='22023';end if;
  seen:=array_append(seen,uid);
  chosen:=chosen||jsonb_build_array(jsonb_build_object('route_ordinal',rn,'vehicle_id',r->'vehicle_id','identity_id',r->'identity_id','driver_id',uid));
 end loop;
 dg:=sha256(convert_to(jsonb_build_object('source',p_source,'selection',chosen)::text,'UTF8'));
 select * into prior from app_private.tuktuk_own_fleet_preselections_v1 where draft_id=p_draft and request_key=p_key;
 if found then
  if prior.prepared_by<>app_private.tuktuk_company_actor() or prior.payload_digest<>dg then raise exception 'OWN_FLEET_PRESELECTION_KEY_CONFLICT' using errcode='22023';end if;
  return prior.id;
 end if;
 select * into d from app_private.tuktuk_own_fleet_draft_revisions_v1 where id=p_draft and project_id=p_project and org_id=p_org;
 insert into app_private.tuktuk_own_fleet_preselections_v1(draft_id,batch_id,org_id,project_id,journey_id,load_review_id,request_key,prepared_by,source_digest,payload_digest,selection)
 values(d.id,d.batch_id,p_org,p_project,(inp->>'journey_id')::uuid,(inp->>'load_review_id')::uuid,p_key,app_private.tuktuk_company_actor(),decode(p_source,'hex'),dg,chosen) returning id into result;
 return result;
end $$;
revoke all on function app_private.tuktuk_own_fleet_registration_key_v1(text),app_private.tuktuk_own_fleet_prepare_physical_identity_v1(uuid,uuid,uuid,uuid,text,text,boolean),app_private.tuktuk_own_fleet_physical_ready_v1(uuid,uuid,uuid,uuid),app_private.tuktuk_own_fleet_active_driver_v1(uuid,uuid,uuid),app_private.tuktuk_own_fleet_preselection_segments_ready_v1(uuid,uuid,uuid,uuid),app_private.tuktuk_own_fleet_preselection_input_v1(uuid,uuid,uuid),app_private.tuktuk_own_fleet_prepare_preselection_v1(uuid,uuid,uuid,uuid,text,jsonb,boolean) from public,anon,authenticated,service_role;
create function public.tuktuk_fleet_prepare_physical_identity_v1(p_project uuid,p_org uuid,p_vehicle uuid,p_key uuid,p_registration text,p_native_id text,p_attested boolean) returns uuid language sql security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_prepare_physical_identity_v1(p_project,p_org,p_vehicle,p_key,p_registration,p_native_id,p_attested)$$;
create function public.tuktuk_fleet_preselection_input_v1(p_project uuid,p_org uuid,p_draft uuid) returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_preselection_input_v1(p_project,p_org,p_draft)$$;
create function public.tuktuk_fleet_prepare_preselection_v1(p_project uuid,p_org uuid,p_draft uuid,p_key uuid,p_source text,p_assignments jsonb,p_confirmed boolean) returns uuid language sql security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_prepare_preselection_v1(p_project,p_org,p_draft,p_key,p_source,p_assignments,p_confirmed)$$;
revoke all on function public.tuktuk_fleet_prepare_physical_identity_v1(uuid,uuid,uuid,uuid,text,text,boolean),public.tuktuk_fleet_preselection_input_v1(uuid,uuid,uuid),public.tuktuk_fleet_prepare_preselection_v1(uuid,uuid,uuid,uuid,text,jsonb,boolean) from public,anon,authenticated,service_role;
-- Owner-only exact lookup. Does not expose native owner data or other tenant IDs.
-- A prepared vehicle can have its identity recorded without becoming active.
create function app_private.tuktuk_own_fleet_physical_lookup_v1(p_project uuid,p_org uuid,p_vehicle uuid,p_registration text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare reg text:=app_private.tuktuk_own_fleet_registration_key_v1(p_registration);
 native_id text; native_owner uuid; native_revision timestamptz; n integer;
 prior app_private.tuktuk_own_fleet_physical_identity_v1%rowtype; state text; result_id uuid;
begin
 if not app_private.tuktuk_own_fleet_admin_v1(p_project) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 if reg is null then raise exception 'OWN_FLEET_PHYSICAL_INVALID' using errcode='22023';end if;
 if not exists(select 1 from app_private.tuktuk_logistics_orgs_v1 where id=p_org and project_id=p_project and active)
 or not exists(select 1 from app_private.tuktuk_own_fleet_vehicles_v1 where id=p_vehicle and org_id=p_org and project_id=p_project and status in ('prepared','active')) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 select count(*) into n from public.vehicles v where v.project_id=p_project and v.deleted_at is null and app_private.tuktuk_own_fleet_registration_key_v1(v.registration)=reg;
 if n=1 then select v.id,v.owner_user_id,v.updated_at into native_id,native_owner,native_revision from public.vehicles v where v.project_id=p_project and v.deleted_at is null and app_private.tuktuk_own_fleet_registration_key_v1(v.registration)=reg;end if;
 select * into prior from app_private.tuktuk_own_fleet_physical_identity_v1 where project_id=p_project and org_id=p_org and vehicle_id=p_vehicle;
 if found then
  if prior.registration_key<>reg then state:='conflict';
  else
   result_id:=prior.id;
   state:=case when n<=1 and prior.native_vehicle_id is not distinct from native_id and prior.native_owner_user_id is not distinct from native_owner and prior.native_updated_at is not distinct from native_revision then 'recorded_current' else 'recorded_stale' end;
  end if;
 elsif exists(select 1 from app_private.tuktuk_own_fleet_physical_identity_v1 where project_id=p_project and registration_key=reg) then state:='conflict';
 elsif n>1 then state:='ambiguous';
 elsif n=1 and (native_owner is null or native_revision is null) then state:='conflict';
 elsif n=1 then state:='native_match';
 else state:='independent_candidate';end if;
 return jsonb_build_object('vehicle_id',p_vehicle,'registration_key',reg,'native_vehicle_id',case when state in ('native_match','recorded_current') then native_id else null end,'identity_id',result_id,'state',state);
end $$;
create function public.tuktuk_fleet_physical_lookup_v1(p_project uuid,p_org uuid,p_vehicle uuid,p_registration text) returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_physical_lookup_v1(p_project,p_org,p_vehicle,p_registration)$$;
revoke all on function app_private.tuktuk_own_fleet_physical_lookup_v1(uuid,uuid,uuid,text),public.tuktuk_fleet_physical_lookup_v1(uuid,uuid,uuid,text) from public,anon,authenticated,service_role;

commit;
