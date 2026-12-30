-- SOURCE ONLY. Independent own-fleet coordinate review and network evidence.
-- No production apply, role grants, capacity approval, occupancy, execution or activation.
begin;
create table app_private.tuktuk_own_fleet_location_reviews_v1(
 id uuid primary key default gen_random_uuid(),draft_id uuid not null,batch_id uuid not null,org_id uuid not null,project_id uuid not null,
 request_key uuid not null,reviewer uuid not null references auth.users(id),points jsonb not null,payload_digest bytea not null check(octet_length(payload_digest)=32),
 created_at timestamptz not null default clock_timestamp(),unique(draft_id,request_key),unique(id,draft_id,batch_id,org_id,project_id),
 foreign key(draft_id,batch_id,org_id,project_id) references app_private.tuktuk_own_fleet_draft_revisions_v1(id,batch_id,org_id,project_id)
);
create index own_fleet_location_latest_v1 on app_private.tuktuk_own_fleet_location_reviews_v1(draft_id,created_at desc,id desc);
create table app_private.tuktuk_own_fleet_network_proofs_v1(
 id uuid primary key default gen_random_uuid(),review_id uuid not null unique,draft_id uuid not null,batch_id uuid not null,org_id uuid not null,project_id uuid not null,
 verified_by uuid not null references auth.users(id),proof_digest bytea not null check(octet_length(proof_digest)=32),
 index_sha text not null check(index_sha='6d69c4a1b23f974cd94600b1373745eccaebee418659d8a7d6016394964ba40d'),
 graph_sha text not null check(graph_sha='44d6a9eca010ea655c257243ed04360050f688bb51f384abadff8a578c8eab4d'),
 routes jsonb not null,created_at timestamptz not null default clock_timestamp(),
 foreign key(review_id,draft_id,batch_id,org_id,project_id) references app_private.tuktuk_own_fleet_location_reviews_v1(id,draft_id,batch_id,org_id,project_id)
);
alter table app_private.tuktuk_own_fleet_location_reviews_v1 enable row level security;
alter table app_private.tuktuk_own_fleet_network_proofs_v1 enable row level security;
revoke all on app_private.tuktuk_own_fleet_location_reviews_v1,app_private.tuktuk_own_fleet_network_proofs_v1 from public,anon,authenticated,service_role;
create trigger own_fleet_location_immutable before update or delete on app_private.tuktuk_own_fleet_location_reviews_v1 for each row execute function app_private.tuktuk_own_fleet_immutable_v1();
create trigger own_fleet_network_immutable before update or delete on app_private.tuktuk_own_fleet_network_proofs_v1 for each row execute function app_private.tuktuk_own_fleet_immutable_v1();
-- Bound and whitelist points; operator-confirmed point does not establish physical address accuracy.
create function app_private.tuktuk_own_fleet_point_ok_v1(p jsonb)
returns boolean language plpgsql immutable security invoker set search_path='' as $$
begin
 if jsonb_typeof(p) is distinct from 'object' or p-array['lat','lon','source']::text[]<>'{}'::jsonb or not (p ?& array['lat','lon','source']) or
 jsonb_typeof(p->'lat') is distinct from 'number' or jsonb_typeof(p->'lon') is distinct from 'number' or
 jsonb_typeof(p->'source') is distinct from 'string' or p->>'source' not in ('mapped_address','mapped_block','operator_point') then return false;end if;
 return (p->>'lat')::numeric between 22.87 and 23.23 and (p->>'lon')::numeric between -82.60 and -82.10;
end $$;
create function app_private.tuktuk_own_fleet_review_locations_v1(p_project uuid,p_org uuid,p_draft uuid,p_key uuid,p_points jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare d app_private.tuktuk_own_fleet_draft_revisions_v1%rowtype;r app_private.tuktuk_own_fleet_location_reviews_v1%rowtype;k text;v jsonb;dg bytea;n integer:=0;
begin
 if not app_private.tuktuk_own_fleet_planner_v1(p_project,p_org) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 if p_key is null or jsonb_typeof(p_points) is distinct from 'object' or pg_column_size(p_points)>20000 or p_points-array['pickup','parcels','service_minutes']::text[]<>'{}'::jsonb or
 not app_private.tuktuk_own_fleet_point_ok_v1(p_points->'pickup') or jsonb_typeof(p_points->'parcels') is distinct from 'object' or
 jsonb_typeof(p_points->'service_minutes') is distinct from 'number' or (p_points->>'service_minutes') !~ '^[0-9]{1,3}$' or (p_points->>'service_minutes')::integer>120
 then raise exception 'OWN_FLEET_LOCATION_INVALID' using errcode='22023';end if;
 perform 1 from app_private.tuktuk_logistics_orgs_v1 where id=p_org and project_id=p_project and active for update;
 if not found or not app_private.tuktuk_own_fleet_planner_v1(p_project,p_org) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 select * into d from app_private.tuktuk_own_fleet_draft_revisions_v1 where id=p_draft and org_id=p_org and project_id=p_project;
 if not found or exists(select 1 from app_private.tuktuk_own_fleet_draft_revisions_v1 n where n.batch_id=d.batch_id and n.revision>d.revision) then raise exception 'OWN_FLEET_DRAFT_STALE' using errcode='40001';end if;
 for k,v in select key,value from jsonb_each(p_points->'parcels') loop
  if not app_private.tuktuk_own_fleet_point_ok_v1(v) or not exists(select 1 from app_private.tuktuk_own_fleet_parcels_v1 x where x.batch_id=d.batch_id and x.org_id=p_org and x.project_id=p_project and x.parcel_key=k) then raise exception 'OWN_FLEET_LOCATION_INVALID' using errcode='22023';end if;n:=n+1;
 end loop;
 if n not between 1 and 15 or n<>(select count(*) from app_private.tuktuk_own_fleet_parcels_v1 where batch_id=d.batch_id and org_id=p_org and project_id=p_project) then raise exception 'OWN_FLEET_LOCATION_INCOMPLETE' using errcode='22023';end if;
 dg:=sha256(convert_to(p_points::text,'UTF8'));
 select * into r from app_private.tuktuk_own_fleet_location_reviews_v1 where draft_id=p_draft and request_key=p_key;
 if found then if r.reviewer<>app_private.tuktuk_company_actor() or r.payload_digest<>dg then raise exception 'OWN_FLEET_LOCATION_CONFLICT' using errcode='22023';end if;return r.id;end if;
 insert into app_private.tuktuk_own_fleet_location_reviews_v1(draft_id,batch_id,org_id,project_id,request_key,reviewer,points,payload_digest)
 values(d.id,d.batch_id,p_org,p_project,p_key,app_private.tuktuk_company_actor(),p_points,dg) returning * into r;return r.id;
end $$;
-- service-only checked actor from validated JWT, independent from Admin/legacy transport.
create function app_private.tuktuk_own_fleet_service_actor_v1(p_project uuid,p_org uuid,p_actor uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from app_private.tuktuk_logistics_orgs_v1 o
 join app_private.tuktuk_own_fleet_entitlements_v1 e on e.org_id=o.id and e.project_id=o.project_id and e.enabled
 join app_private.tuktuk_own_fleet_staff_v1 s on s.org_id=o.id and s.project_id=o.project_id and s.status='active' and s.role in ('manager','dispatcher')
 join auth.users u on u.id=s.user_id and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=now()
 join public.projects p on p.id=o.project_id and p.slug='tuktuk-control'
 where o.id=p_org and o.project_id=p_project and o.active and u.id=p_actor and p.owner_id<>p_actor
 and not exists(select 1 from public.project_members m where m.project_id=p_project and m.user_id=p_actor))
$$;
create function app_private.tuktuk_own_fleet_evidence_input_v1(p_project uuid,p_org uuid,p_actor uuid,p_review uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare r app_private.tuktuk_own_fleet_location_reviews_v1%rowtype;d app_private.tuktuk_own_fleet_draft_revisions_v1%rowtype;
begin
 if current_setting('role',true) is distinct from 'service_role' or not app_private.tuktuk_own_fleet_service_actor_v1(p_project,p_org,p_actor) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 select * into r from app_private.tuktuk_own_fleet_location_reviews_v1 where id=p_review and org_id=p_org and project_id=p_project;
 if not found then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 select * into d from app_private.tuktuk_own_fleet_draft_revisions_v1 where id=r.draft_id and batch_id=r.batch_id and org_id=p_org and project_id=p_project;
 if not found or exists(select 1 from app_private.tuktuk_own_fleet_draft_revisions_v1 n where n.batch_id=d.batch_id and n.revision>d.revision)
 or r.id is distinct from (select x.id from app_private.tuktuk_own_fleet_location_reviews_v1 x where x.draft_id=d.id order by x.created_at desc,x.id desc limit 1)
 then raise exception 'OWN_FLEET_EVIDENCE_STALE' using errcode='40001';end if;
 return jsonb_build_object('draft_id',d.id,'review_id',r.id,'review_digest',encode(r.payload_digest,'hex'),'pickup',d.pickup,'depart_local',d.depart_local,'points',r.points,
 'existing_proof',(select x.id from app_private.tuktuk_own_fleet_network_proofs_v1 x where x.review_id=r.id),
 'routes',(select jsonb_agg(jsonb_build_object('ordinal',route.ordinal,'stops',
 (select jsonb_agg(jsonb_build_object('parcel_key',s.parcel_key,'address',p.address,'reference',p.reference,'window_from',p.window_from,'window_until',p.window_until) order by s.stop_ordinal)
 from app_private.tuktuk_own_fleet_draft_stops_v1 s join app_private.tuktuk_own_fleet_parcels_v1 p on p.batch_id=s.batch_id and p.org_id=s.org_id and p.project_id=s.project_id and p.parcel_key=s.parcel_key
 where s.revision_id=d.id and s.route_ordinal=route.ordinal)) order by route.ordinal) from app_private.tuktuk_own_fleet_draft_routes_v1 route where route.revision_id=d.id));
end $$;
-- Only reviewed service-role Edge may call this in a future release. Bound exact
-- original ordered keys and metrics, recheck current review/draft and actor under org lock.
-- No capacity approval, position accuracy, driver, occupancy, route release or tracking.
create function app_private.tuktuk_own_fleet_record_network_v1(p_project uuid,p_org uuid,p_actor uuid,p_review uuid,p_digest text,p_index_sha text,p_graph_sha text,p_routes jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare inp jsonb;r app_private.tuktuk_own_fleet_location_reviews_v1%rowtype;pr app_private.tuktuk_own_fleet_network_proofs_v1%rowtype;route jsonb;leg jsonb;idx integer:=0;pos integer;dg bytea;total_m bigint;total_s bigint;expected jsonb;
begin
 if current_setting('role',true) is distinct from 'service_role' or not app_private.tuktuk_own_fleet_service_actor_v1(p_project,p_org,p_actor) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 perform 1 from app_private.tuktuk_logistics_orgs_v1 where id=p_org and project_id=p_project and active for update;
 if not found then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 inp:=app_private.tuktuk_own_fleet_evidence_input_v1(p_project,p_org,p_actor,p_review);
 if p_digest is distinct from inp->>'review_digest' or p_index_sha is distinct from '6d69c4a1b23f974cd94600b1373745eccaebee418659d8a7d6016394964ba40d' or p_graph_sha is distinct from '44d6a9eca010ea655c257243ed04360050f688bb51f384abadff8a578c8eab4d' or
 jsonb_typeof(p_routes) is distinct from 'array' or pg_column_size(p_routes)>100000 or jsonb_array_length(p_routes)<>jsonb_array_length(inp->'routes') then raise exception 'OWN_FLEET_NETWORK_INVALID' using errcode='22023';end if;
 for route in select value from jsonb_array_elements(p_routes) loop
  expected:=inp->'routes'->idx;idx:=idx+1;pos:=0;total_m:=0;total_s:=0;
  if jsonb_typeof(route) is distinct from 'object' or route-array['ordinal','legs']::text[]<>'{}'::jsonb or route->'ordinal' is distinct from expected->'ordinal'
  or jsonb_typeof(route->'legs') is distinct from 'array' or jsonb_array_length(route->'legs')<>jsonb_array_length(expected->'stops') then raise exception 'OWN_FLEET_NETWORK_INVALID' using errcode='22023';end if;
  for leg in select value from jsonb_array_elements(route->'legs') loop
   if jsonb_typeof(leg) is distinct from 'object' or leg-array['parcel_key','distance_m','duration_seconds']::text[]<>'{}'::jsonb or leg->'parcel_key' is distinct from expected->'stops'->pos->'parcel_key'
   or jsonb_typeof(leg->'distance_m') is distinct from 'number' or (leg->>'distance_m') !~ '^[0-9]{1,6}$' or (leg->>'distance_m')::integer>500000
   or jsonb_typeof(leg->'duration_seconds') is distinct from 'number' or (leg->>'duration_seconds') !~ '^[0-9]{1,6}$' or (leg->>'duration_seconds')::integer>360000 then raise exception 'OWN_FLEET_NETWORK_INVALID' using errcode='22023';end if;
   total_m:=total_m+(leg->>'distance_m')::integer;total_s:=total_s+(leg->>'duration_seconds')::integer;pos:=pos+1;
  end loop;
  if total_m>500000 or total_s>360000 then raise exception 'OWN_FLEET_NETWORK_LIMIT' using errcode='22023';end if;
 end loop;
 dg:=sha256(convert_to(jsonb_build_object('review',p_digest,'index',p_index_sha,'graph',p_graph_sha,'routes',p_routes)::text,'UTF8'));
 select * into pr from app_private.tuktuk_own_fleet_network_proofs_v1 where review_id=p_review;
 if found then if pr.proof_digest<>dg then raise exception 'OWN_FLEET_NETWORK_CONFLICT' using errcode='22023';end if;return pr.id;end if;
 select * into r from app_private.tuktuk_own_fleet_location_reviews_v1 where id=p_review and org_id=p_org and project_id=p_project;
 insert into app_private.tuktuk_own_fleet_network_proofs_v1(review_id,draft_id,batch_id,org_id,project_id,verified_by,proof_digest,index_sha,graph_sha,routes)
 values(r.id,r.draft_id,r.batch_id,p_org,p_project,p_actor,dg,p_index_sha,p_graph_sha,p_routes) returning * into pr;return pr.id;
end $$;
create function app_private.tuktuk_own_fleet_evidence_status_v1(p_project uuid,p_org uuid,p_draft uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare r app_private.tuktuk_own_fleet_location_reviews_v1%rowtype;d app_private.tuktuk_own_fleet_draft_revisions_v1%rowtype;proof uuid;
begin
 if not app_private.tuktuk_own_fleet_planner_v1(p_project,p_org) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 select * into d from app_private.tuktuk_own_fleet_draft_revisions_v1 where id=p_draft and org_id=p_org and project_id=p_project;
 if not found or exists(select 1 from app_private.tuktuk_own_fleet_draft_revisions_v1 n where n.batch_id=d.batch_id and n.revision>d.revision) then raise exception 'OWN_FLEET_DRAFT_STALE' using errcode='40001';end if;
 select * into r from app_private.tuktuk_own_fleet_location_reviews_v1 where draft_id=d.id order by created_at desc,id desc limit 1;
 if not found then return jsonb_build_object('draft_id',d.id,'review_id',null,'proof_id',null,'state','location_pending');end if;
 select id into proof from app_private.tuktuk_own_fleet_network_proofs_v1 where review_id=r.id;
 return jsonb_build_object('draft_id',d.id,'review_id',r.id,'proof_id',proof,'state',case when proof is null then 'network_pending' else 'network_checked_only' end);
end $$;
revoke all on function app_private.tuktuk_own_fleet_point_ok_v1(jsonb),app_private.tuktuk_own_fleet_review_locations_v1(uuid,uuid,uuid,uuid,jsonb),
 app_private.tuktuk_own_fleet_service_actor_v1(uuid,uuid,uuid),app_private.tuktuk_own_fleet_evidence_input_v1(uuid,uuid,uuid,uuid),
 app_private.tuktuk_own_fleet_record_network_v1(uuid,uuid,uuid,uuid,text,text,text,jsonb),app_private.tuktuk_own_fleet_evidence_status_v1(uuid,uuid,uuid) from public,anon,authenticated,service_role;
create function public.tuktuk_fleet_review_locations_v1(p_project uuid,p_org uuid,p_draft uuid,p_key uuid,p_points jsonb) returns uuid language sql security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_review_locations_v1(p_project,p_org,p_draft,p_key,p_points)$$;
create function public.tuktuk_fleet_evidence_status_v1(p_project uuid,p_org uuid,p_draft uuid) returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_evidence_status_v1(p_project,p_org,p_draft)$$;
create function public.service_tuktuk_fleet_evidence_input_v1(p_project uuid,p_org uuid,p_actor uuid,p_review uuid) returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_evidence_input_v1(p_project,p_org,p_actor,p_review)$$;
create function public.service_tuktuk_fleet_record_network_v1(p_project uuid,p_org uuid,p_actor uuid,p_review uuid,p_digest text,p_index_sha text,p_graph_sha text,p_routes jsonb) returns uuid language sql security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_record_network_v1(p_project,p_org,p_actor,p_review,p_digest,p_index_sha,p_graph_sha,p_routes)$$;
revoke all on function public.tuktuk_fleet_review_locations_v1(uuid,uuid,uuid,uuid,jsonb),public.tuktuk_fleet_evidence_status_v1(uuid,uuid,uuid),
 public.service_tuktuk_fleet_evidence_input_v1(uuid,uuid,uuid,uuid),public.service_tuktuk_fleet_record_network_v1(uuid,uuid,uuid,uuid,text,text,text,jsonb) from public,anon,authenticated,service_role;
commit;
