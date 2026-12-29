-- CANDIDATE ONLY: isolated review exercise, no real parcel data or dispatch.
-- Depends on access-only baseline and pilot policy; never apply automatically.
begin;
create table app_private.tuktuk_company_review_pilots(
 company_id uuid primary key references app_private.tuktuk_company_access_pilots(company_id),
 enabled boolean not null default false
);
create table app_private.tuktuk_company_review_requests(
 id uuid primary key default gen_random_uuid(),
 company_id uuid not null, project_id uuid not null, requested_by uuid not null,
 request_key uuid not null, delivery_count integer not null check(delivery_count between 1 and 20),
 vehicle text not null check(vehicle in ('moto','triciclo','furgoneta','camion')),
 route_counts integer[] not null, state text not null default 'pending' check(state in ('pending','reviewed','returned')),
 reason text check(reason in ('datos','capacidad','horario','otro')),
 created_at timestamptz not null default now(), decided_at timestamptz, decided_by uuid,
 foreign key(company_id,project_id) references public.tuktuk_company_accounts(id,project_id),
 unique(company_id,requested_by,request_key),
 check((state='pending')=(decided_at is null)), check((state='pending')=(decided_by is null)),
 check((state='returned')=(reason is not null))
);
create index company_review_project_state_idx on app_private.tuktuk_company_review_requests(project_id,state,created_at desc);
alter table app_private.tuktuk_company_review_pilots enable row level security;
alter table app_private.tuktuk_company_review_requests enable row level security;
revoke all on app_private.tuktuk_company_review_pilots,app_private.tuktuk_company_review_requests from public,anon,authenticated,service_role;
create function app_private.tuktuk_company_review_allowed(p_company uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select coalesce((app_private.tuktuk_company_access_pilot_context(p_company) is not null)
 and exists(select 1 from app_private.tuktuk_company_review_pilots p where p.company_id=p_company and p.enabled),false)
$$;
-- Explicit future owner action. Creating access does not enable review.
create function app_private.tuktuk_company_review_enable(p_company uuid,p_enabled boolean)
returns boolean language plpgsql security definer set search_path='' as $$
declare p uuid; active_access boolean;
begin
 select c.project_id,a.enabled into p,active_access from public.tuktuk_company_accounts c join app_private.tuktuk_company_access_pilots a on a.company_id=c.id where c.id=p_company and c.active for update of c;
 if not found or not app_private.tuktuk_company_manager(p) or p_enabled is null or (p_enabled and not active_access) then raise exception 'REVIEW_FORBIDDEN' using errcode='42501';end if;
 insert into app_private.tuktuk_company_review_pilots(company_id,enabled) values(p_company,p_enabled) on conflict(company_id) do update set enabled=excluded.enabled;
 return p_enabled;
end $$;
create function app_private.tuktuk_company_review_projection(r app_private.tuktuk_company_review_requests)
returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('id',r.id,'company_id',r.company_id,'delivery_count',r.delivery_count,'vehicle',r.vehicle,'route_counts',r.route_counts,'state',r.state,'reason',r.reason,'created_at',r.created_at,'decided_at',r.decided_at)
$$;
create function app_private.tuktuk_company_review_submit(p_company uuid,p_key uuid,p_deliveries integer,p_vehicle text,p_route_counts integer[])
returns jsonb language plpgsql security definer set search_path='' as $$
declare r app_private.tuktuk_company_review_requests%rowtype; project uuid; actor uuid:=app_private.tuktuk_company_actor(); total integer; capacity integer;
begin
 -- Serialize against enable/disable, member revocation and simultaneous same-company drafts.
 select project_id into project from public.tuktuk_company_accounts where id=p_company and active for update;
 if not found or not app_private.tuktuk_company_review_allowed(p_company) or actor is null then raise exception 'REVIEW_FORBIDDEN' using errcode='42501';end if;
 capacity:=case p_vehicle when 'moto' then 5 when 'triciclo' then 10 when 'furgoneta' then 20 when 'camion' then 20 else null end;
 if p_key is null or p_deliveries is null or p_deliveries not between 1 and 20 or capacity is null
 or p_route_counts is null or array_ndims(p_route_counts)<>1 or cardinality(p_route_counts) not between 1 and 20
 or exists(select 1 from unnest(p_route_counts) v where v is null or v<1 or v>capacity) then raise exception 'REVIEW_INVALID' using errcode='22023';end if;
 select sum(v) into total from unnest(p_route_counts) v;
 if total<>p_deliveries then raise exception 'REVIEW_INVALID' using errcode='22023';end if;
 select * into r from app_private.tuktuk_company_review_requests where company_id=p_company and requested_by=actor and request_key=p_key;
 if found then
  if r.delivery_count<>p_deliveries or r.vehicle<>p_vehicle or r.route_counts<>p_route_counts then raise exception 'REVIEW_KEY_CONFLICT' using errcode='22023';end if;
  return app_private.tuktuk_company_review_projection(r);
 end if;
 -- Bounded pilot storage and review queue; no bulk user inputs or addresses.
 if (select count(*) from app_private.tuktuk_company_review_requests where company_id=p_company and created_at>=now()-interval '24 hours')>=20
 or (select count(*) from app_private.tuktuk_company_review_requests where company_id=p_company and state='pending')>=20 then raise exception 'REVIEW_LIMIT' using errcode='22023';end if;
 insert into app_private.tuktuk_company_review_requests(company_id,project_id,requested_by,request_key,delivery_count,vehicle,route_counts)
 values(p_company,project,actor,p_key,p_deliveries,p_vehicle,p_route_counts) returning * into r;
 return app_private.tuktuk_company_review_projection(r);
end $$;
create function app_private.tuktuk_company_review_list(p_company uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not app_private.tuktuk_company_review_allowed(p_company) then raise exception 'REVIEW_FORBIDDEN' using errcode='42501';end if;
 return (select coalesce(jsonb_agg(app_private.tuktuk_company_review_projection(r::app_private.tuktuk_company_review_requests) order by r.created_at desc),'[]'::jsonb) from (select * from app_private.tuktuk_company_review_requests x where x.company_id=p_company and x.requested_by=app_private.tuktuk_company_actor() order by x.created_at desc limit 100) r);
end $$;
create function app_private.tuktuk_company_review_admin_list(p_project uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not app_private.tuktuk_company_manager(p_project) then raise exception 'REVIEW_FORBIDDEN' using errcode='42501';end if;
 return (select coalesce(jsonb_agg(app_private.tuktuk_company_review_projection(r::app_private.tuktuk_company_review_requests)||jsonb_build_object('company_name',c.name) order by (r.state='pending') desc,r.created_at desc),'[]'::jsonb)
 from (select * from app_private.tuktuk_company_review_requests x where x.project_id=p_project order by (x.state='pending') desc,x.created_at desc limit 100) r join public.tuktuk_company_accounts c on c.id=r.company_id and c.project_id=r.project_id);
end $$;
create function app_private.tuktuk_company_review_decide(p_project uuid,p_request uuid,p_state text,p_reason text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare r app_private.tuktuk_company_review_requests%rowtype; actor uuid:=app_private.tuktuk_company_actor();
begin
 if not app_private.tuktuk_company_manager(p_project) or actor is null then raise exception 'REVIEW_FORBIDDEN' using errcode='42501';end if;
 if p_state is null or p_state not in ('reviewed','returned') or (p_state='reviewed' and p_reason is not null) or (p_state='returned' and (p_reason is null or p_reason not in ('datos','capacidad','horario','otro'))) then raise exception 'REVIEW_INVALID' using errcode='22023';end if;
 select * into r from app_private.tuktuk_company_review_requests where id=p_request and project_id=p_project for update;
 if not found then raise exception 'REVIEW_FORBIDDEN' using errcode='42501';end if;
 if not exists(select 1 from app_private.tuktuk_company_review_pilots p join app_private.tuktuk_company_access_pilots a on a.company_id=p.company_id and a.enabled where p.company_id=r.company_id and p.enabled) then raise exception 'REVIEW_FORBIDDEN' using errcode='42501';end if;
 if r.state<>'pending' then
  if r.state<>p_state or r.reason is distinct from p_reason then raise exception 'REVIEW_DECIDED' using errcode='22023';end if;
  return app_private.tuktuk_company_review_projection(r);
 end if;
 update app_private.tuktuk_company_review_requests set state=p_state,reason=p_reason,decided_at=now(),decided_by=actor where id=r.id returning * into r;
 return app_private.tuktuk_company_review_projection(r);
end $$;
create function public.tuktuk_company_review_enable(p_company uuid,p_enabled boolean) returns boolean language sql security invoker set search_path='' as $$select app_private.tuktuk_company_review_enable($1,$2)$$;
create function public.tuktuk_company_review_submit(p_company uuid,p_key uuid,p_deliveries integer,p_vehicle text,p_route_counts integer[]) returns jsonb language sql security invoker set search_path='' as $$select app_private.tuktuk_company_review_submit($1,$2,$3,$4,$5)$$;
create function public.tuktuk_company_review_list(p_company uuid) returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_review_list($1)$$;
create function public.tuktuk_company_review_admin_list(p_project uuid) returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_review_admin_list($1)$$;
create function public.tuktuk_company_review_decide(p_project uuid,p_request uuid,p_state text,p_reason text default null) returns jsonb language sql security invoker set search_path='' as $$select app_private.tuktuk_company_review_decide($1,$2,$3,$4)$$;
revoke all on function app_private.tuktuk_company_review_allowed(uuid),app_private.tuktuk_company_review_projection(app_private.tuktuk_company_review_requests) from public,anon,authenticated,service_role;
revoke all on function app_private.tuktuk_company_review_enable(uuid,boolean),public.tuktuk_company_review_enable(uuid,boolean),app_private.tuktuk_company_review_submit(uuid,uuid,integer,text,integer[]),public.tuktuk_company_review_submit(uuid,uuid,integer,text,integer[]),app_private.tuktuk_company_review_list(uuid),public.tuktuk_company_review_list(uuid),app_private.tuktuk_company_review_admin_list(uuid),public.tuktuk_company_review_admin_list(uuid),app_private.tuktuk_company_review_decide(uuid,uuid,text,text),public.tuktuk_company_review_decide(uuid,uuid,text,text) from public,anon,authenticated,service_role;
grant execute on function app_private.tuktuk_company_review_enable(uuid,boolean),public.tuktuk_company_review_enable(uuid,boolean),app_private.tuktuk_company_review_submit(uuid,uuid,integer,text,integer[]),public.tuktuk_company_review_submit(uuid,uuid,integer,text,integer[]),app_private.tuktuk_company_review_list(uuid),public.tuktuk_company_review_list(uuid),app_private.tuktuk_company_review_admin_list(uuid),public.tuktuk_company_review_admin_list(uuid),app_private.tuktuk_company_review_decide(uuid,uuid,text,text),public.tuktuk_company_review_decide(uuid,uuid,text,text) to authenticated;
-- Company business contacts are private versioned admin data; no invitation or message.
create table app_private.tuktuk_company_contact_versions(
 company_id uuid not null references public.tuktuk_company_accounts(id),
 version integer not null check(version>0), contact_email text not null,
 whatsapp text not null, created_by uuid not null, created_at timestamptz not null default now(),
 primary key(company_id,version), check(contact_email=lower(btrim(contact_email)) and length(contact_email)<=320),
 check(whatsapp ~ '^\+[0-9]{8,15}$')
);
alter table app_private.tuktuk_company_contact_versions enable row level security;
revoke all on app_private.tuktuk_company_contact_versions from public,anon,authenticated,service_role;
create function app_private.tuktuk_company_contact_get(p_company uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare p uuid;
begin
 select project_id into p from public.tuktuk_company_accounts where id=p_company and active;
 if p is null or not app_private.tuktuk_company_manager(p) then raise exception 'CONTACT_FORBIDDEN' using errcode='42501';end if;
 return (select jsonb_build_object('company_id',v.company_id,'version',v.version,'email',v.contact_email,'whatsapp',v.whatsapp) from app_private.tuktuk_company_contact_versions v where v.company_id=p_company order by v.version desc limit 1);
end $$;
create function app_private.tuktuk_company_contact_save(p_company uuid,p_email text,p_whatsapp text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare p uuid; actor uuid:=app_private.tuktuk_company_actor(); e text:=lower(btrim(p_email)); w text:=btrim(p_whatsapp); old app_private.tuktuk_company_contact_versions%rowtype;
begin
 select project_id into p from public.tuktuk_company_accounts where id=p_company and active for update;
 if p is null or not app_private.tuktuk_company_manager(p) or actor is null then raise exception 'CONTACT_FORBIDDEN' using errcode='42501';end if;
 if e is null or length(e)>320 or e !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$' or w is null or w !~ '^\+[0-9]{8,15}$' then raise exception 'CONTACT_INVALID' using errcode='22023';end if;
 select * into old from app_private.tuktuk_company_contact_versions where company_id=p_company order by version desc limit 1;
 if not found or old.contact_email<>e or old.whatsapp<>w then
 insert into app_private.tuktuk_company_contact_versions(company_id,version,contact_email,whatsapp,created_by) values(p_company,coalesce(old.version,0)+1,e,w,actor);
 end if;
 return app_private.tuktuk_company_contact_get(p_company);
end $$;
create function public.tuktuk_company_contact_get(p_company uuid) returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_contact_get($1)$$;
create function public.tuktuk_company_contact_save(p_company uuid,p_email text,p_whatsapp text) returns jsonb language sql security invoker set search_path='' as $$select app_private.tuktuk_company_contact_save($1,$2,$3)$$;
revoke all on function app_private.tuktuk_company_contact_get(uuid),public.tuktuk_company_contact_get(uuid),app_private.tuktuk_company_contact_save(uuid,text,text),public.tuktuk_company_contact_save(uuid,text,text) from public,anon,authenticated,service_role;
grant execute on function app_private.tuktuk_company_contact_get(uuid),public.tuktuk_company_contact_get(uuid),app_private.tuktuk_company_contact_save(uuid,text,text),public.tuktuk_company_contact_save(uuid,text,text) to authenticated;
-- Synthetic assignment intent only, never native driver ID or a dispatch event.
create table app_private.tuktuk_company_review_route_intents(
 request_id uuid not null references app_private.tuktuk_company_review_requests(id),
 route_ordinal integer not null check(route_ordinal between 1 and 20),
 synthetic_slot integer not null check(synthetic_slot between 1 and 20),
 selected_by uuid not null, selected_at timestamptz not null default now(),
 primary key(request_id,route_ordinal), unique(request_id,synthetic_slot)
);
alter table app_private.tuktuk_company_review_route_intents enable row level security;
revoke all on app_private.tuktuk_company_review_route_intents from public,anon,authenticated,service_role;
create function app_private.tuktuk_company_review_route_intent(p_project uuid,p_request uuid,p_ordinal integer,p_slot integer)
returns jsonb language plpgsql security definer set search_path='' as $$
declare r app_private.tuktuk_company_review_requests%rowtype; v app_private.tuktuk_company_review_route_intents%rowtype; actor uuid:=app_private.tuktuk_company_actor();
begin
 if actor is null or not app_private.tuktuk_company_manager(p_project) then raise exception 'REVIEW_FORBIDDEN' using errcode='42501';end if;
 select * into r from app_private.tuktuk_company_review_requests where id=p_request and project_id=p_project for update;
 if not found then raise exception 'REVIEW_FORBIDDEN' using errcode='42501';end if;
 if r.state<>'reviewed' or not exists(select 1 from app_private.tuktuk_company_review_pilots p join app_private.tuktuk_company_access_pilots a on a.company_id=p.company_id and a.enabled where p.company_id=r.company_id and p.enabled) or p_ordinal is null or p_ordinal not between 1 and cardinality(r.route_counts) or p_slot is null or p_slot not between 1 and 20 then raise exception 'REVIEW_INTENT_INVALID' using errcode='22023';end if;
 if exists(select 1 from app_private.tuktuk_company_review_route_intents where request_id=p_request and synthetic_slot=p_slot and route_ordinal<>p_ordinal) then raise exception 'REVIEW_INTENT_DUPLICATE' using errcode='22023';end if;
 insert into app_private.tuktuk_company_review_route_intents(request_id,route_ordinal,synthetic_slot,selected_by)
 values(p_request,p_ordinal,p_slot,actor)
 on conflict(request_id,route_ordinal) do update set synthetic_slot=excluded.synthetic_slot,selected_by=excluded.selected_by,selected_at=now()
 where app_private.tuktuk_company_review_route_intents.synthetic_slot<>excluded.synthetic_slot;
 select * into v from app_private.tuktuk_company_review_route_intents where request_id=p_request and route_ordinal=p_ordinal;
 return jsonb_build_object('request_id',v.request_id,'route_ordinal',v.route_ordinal,'synthetic_slot',v.synthetic_slot);
end $$;
create function public.tuktuk_company_review_route_intent(p_project uuid,p_request uuid,p_ordinal integer,p_slot integer) returns jsonb language sql security invoker set search_path='' as $$select app_private.tuktuk_company_review_route_intent($1,$2,$3,$4)$$;
revoke all on function app_private.tuktuk_company_review_route_intent(uuid,uuid,integer,integer),public.tuktuk_company_review_route_intent(uuid,uuid,integer,integer) from public,anon,authenticated,service_role;
grant execute on function app_private.tuktuk_company_review_route_intent(uuid,uuid,integer,integer),public.tuktuk_company_review_route_intent(uuid,uuid,integer,integer) to authenticated;
-- Admin only, extend projection with synthetic slot selections; portal stays unchanged.
create or replace function app_private.tuktuk_company_review_admin_list(p_project uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not app_private.tuktuk_company_manager(p_project) then raise exception 'REVIEW_FORBIDDEN' using errcode='42501';end if;
 return (select coalesce(jsonb_agg(app_private.tuktuk_company_review_projection(r::app_private.tuktuk_company_review_requests)||jsonb_build_object('company_name',c.name,'pilot_assignments',(select coalesce(jsonb_agg(jsonb_build_object('route_ordinal',i.route_ordinal,'synthetic_slot',i.synthetic_slot) order by i.route_ordinal),'[]'::jsonb) from app_private.tuktuk_company_review_route_intents i where i.request_id=r.id)) order by (r.state='pending') desc,r.created_at desc),'[]'::jsonb)
 from (select * from app_private.tuktuk_company_review_requests x where x.project_id=p_project order by (x.state='pending') desc,x.created_at desc limit 100) r join public.tuktuk_company_accounts c on c.id=r.company_id and c.project_id=r.project_id);
end $$;
commit;
