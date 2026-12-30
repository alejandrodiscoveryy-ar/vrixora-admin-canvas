-- Admin-only route draft versioning on exact persisted intake.
-- A draft is not a verified map route, quote, job, assignment or charge.
begin;
create table app_private.tuktuk_company_intake_route_drafts_v4(
 id uuid primary key default gen_random_uuid(),
 intake_id uuid not null references app_private.tuktuk_company_intake_reviews_v3(intake_id),
 revision integer not null check(revision>0),previous_id uuid references app_private.tuktuk_company_intake_route_drafts_v4(id),
 prepared_by uuid not null,request_key uuid not null,digest bytea not null check(octet_length(digest)=32),
 pickup_address text not null check(length(btrim(pickup_address)) between 1 and 160),depart_at timestamptz not null,
 routes jsonb not null check(jsonb_typeof(routes)='array'),
 prepared_at timestamptz not null default clock_timestamp(),unique(intake_id,revision),unique(prepared_by,request_key)
);
alter table app_private.tuktuk_company_intake_route_drafts_v4 enable row level security;
revoke all on app_private.tuktuk_company_intake_route_drafts_v4 from public,anon,authenticated,service_role;
create trigger company_intake_route_draft_immutable before update or delete on app_private.tuktuk_company_intake_route_drafts_v4 for each row execute function app_private.tuktuk_company_intake_immutable_v3();
create function app_private.tuktuk_company_admin_route_draft_v4(p_project uuid,p_intake uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not app_private.tuktuk_company_manager(p_project) or not exists(select 1 from app_private.tuktuk_company_intakes_v3 where id=p_intake and project_id=p_project) then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 return (select jsonb_build_object('id',d.id,'revision',d.revision,'pickup',d.pickup_address,'depart_at',d.depart_at,'depart_local',to_char(d.depart_at at time zone 'America/Havana','YYYY-MM-DD"T"HH24:MI'),'routes',d.routes,'state','draft_unverified') from app_private.tuktuk_company_intake_route_drafts_v4 d where d.intake_id=p_intake order by d.revision desc limit 1);
end $$;
create function app_private.tuktuk_company_admin_save_route_draft_v4(p_project uuid,p_intake uuid,p_expected uuid,p_key uuid,p_pickup text,p_depart_local text,p_routes jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare i app_private.tuktuk_company_intakes_v3%rowtype;old app_private.tuktuk_company_intake_route_drafts_v4%rowtype;
 existing app_private.tuktuk_company_intake_route_drafts_v4%rowtype;actor uuid:=app_private.tuktuk_company_actor();dg bytea;r jsonb;k jsonb;seen text[]:='{}';departure timestamptz;nk int;
begin
 if actor is null or p_key is null or not app_private.tuktuk_company_intake_operator_v3(p_project) then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 if p_pickup is null or length(btrim(p_pickup)) not between 1 and 160 or p_depart_local is null or p_depart_local !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}$' or jsonb_typeof(p_routes) is distinct from 'array' or pg_column_size(p_routes)>1000000 or jsonb_array_length(p_routes) not between 1 and 20 then raise exception 'INTAKE_INVALID_PLAN' using errcode='22023';end if;
 departure:=p_depart_local::timestamp at time zone 'America/Havana';
 if to_char(departure at time zone 'America/Havana','YYYY-MM-DD"T"HH24:MI')<>p_depart_local then raise exception 'INTAKE_INVALID_DEPARTURE' using errcode='22023';end if;
 select * into i from app_private.tuktuk_company_intakes_v3 where id=p_intake and project_id=p_project for update;
 if not found or not exists(select 1 from app_private.tuktuk_company_intake_reviews_v3 where intake_id=i.id) then raise exception 'INTAKE_REVIEW_REQUIRED' using errcode='42501';end if;
 dg:=sha256(convert_to(jsonb_build_array(p_expected,btrim(p_pickup),extract(epoch from departure),p_routes)::text,'UTF8'));
 select * into existing from app_private.tuktuk_company_intake_route_drafts_v4 where prepared_by=actor and request_key=p_key;
 if found then
  if existing.intake_id<>i.id or existing.digest<>dg then raise exception 'INTAKE_KEY_CONFLICT' using errcode='22023';end if;
  return jsonb_build_object('id',existing.id,'revision',existing.revision,'state','draft_unverified');
 end if;
 select * into old from app_private.tuktuk_company_intake_route_drafts_v4 where intake_id=i.id order by revision desc limit 1;
 if old.id is distinct from p_expected then raise exception 'INTAKE_DRAFT_CHANGED' using errcode='22023';end if;
 if departure<clock_timestamp()+interval '2 minutes' or departure>clock_timestamp()+interval '90 days' then raise exception 'INTAKE_INVALID_DEPARTURE' using errcode='22023';end if;
 for r in select value from jsonb_array_elements(p_routes) loop
  if jsonb_typeof(r)<>'object' or r-array['vehicle_type','parcel_keys']::text[]<>'{}'::jsonb or coalesce(r->>'vehicle_type','') not in ('triciclo','moto','furgoneta','camion') or jsonb_typeof(r->'parcel_keys') is distinct from 'array' or jsonb_array_length(r->'parcel_keys')=0 then raise exception 'INTAKE_INVALID_ROUTE' using errcode='22023';end if;
  for k in select value from jsonb_array_elements(r->'parcel_keys') loop
   if jsonb_typeof(k)<>'string' or (k#>>'{}')=any(seen) or not exists(select 1 from app_private.tuktuk_company_intake_loads_v3 l where l.intake_id=i.id and l.parcel_key=k#>>'{}') then raise exception 'INTAKE_INVALID_ROUTE' using errcode='22023';end if;
   seen:=array_append(seen,k#>>'{}');
  end loop;
 end loop;
 select count(*) into nk from app_private.tuktuk_company_intake_parcels_v3 where intake_id=i.id;
 if cardinality(seen)<>nk then raise exception 'INTAKE_ROUTE_COVERAGE' using errcode='22023';end if;
 if exists(select 1 from app_private.tuktuk_company_intake_parcels_v3 d where d.intake_id=i.id and d.window_until is not null and (((departure at time zone 'America/Havana')::date+d.window_until) at time zone 'America/Havana')<=departure) then raise exception 'INTAKE_WINDOW_MISSED' using errcode='22023';end if;
 insert into app_private.tuktuk_company_intake_route_drafts_v4(intake_id,revision,previous_id,prepared_by,request_key,digest,pickup_address,depart_at,routes) values(i.id,coalesce(old.revision,0)+1,old.id,actor,p_key,dg,btrim(p_pickup),departure,p_routes) returning * into existing;
 return jsonb_build_object('id',existing.id,'revision',existing.revision,'state','draft_unverified');
end $$;
create function public.admin_tuktuk_company_route_draft_v4(p_project uuid,p_intake uuid) returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_admin_route_draft_v4($1,$2)$$;
create function public.admin_tuktuk_company_save_route_draft_v4(p_project uuid,p_intake uuid,p_expected uuid,p_key uuid,p_pickup text,p_depart_local text,p_routes jsonb) returns jsonb language sql security invoker set search_path='' as $$select app_private.tuktuk_company_admin_save_route_draft_v4($1,$2,$3,$4,$5,$6,$7)$$;
revoke all on function app_private.tuktuk_company_admin_route_draft_v4(uuid,uuid),app_private.tuktuk_company_admin_save_route_draft_v4(uuid,uuid,uuid,uuid,text,text,jsonb),public.admin_tuktuk_company_route_draft_v4(uuid,uuid),public.admin_tuktuk_company_save_route_draft_v4(uuid,uuid,uuid,uuid,text,text,jsonb) from public,anon,authenticated,service_role;
grant execute on function app_private.tuktuk_company_admin_route_draft_v4(uuid,uuid),app_private.tuktuk_company_admin_save_route_draft_v4(uuid,uuid,uuid,uuid,text,text,jsonb),public.admin_tuktuk_company_route_draft_v4(uuid,uuid),public.admin_tuktuk_company_save_route_draft_v4(uuid,uuid,uuid,uuid,text,text,jsonb) to authenticated;
commit;
