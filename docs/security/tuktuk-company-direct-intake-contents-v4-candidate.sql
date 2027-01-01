-- SOURCE ONLY. Direct company intake declared contents, not extra stops.
-- All previous intake/offer/route/financial behavior is unchanged.
-- No activation or runtime grants; release separately after exact review.
begin;
create table app_private.tuktuk_company_intake_content_batches_v4(
 intake_id uuid primary key,company_id uuid not null,project_id uuid not null,
 preferred_vehicles integer check(preferred_vehicles between 1 and 3),
 payload_digest bytea not null check(octet_length(payload_digest)=32),
 created_at timestamptz not null default clock_timestamp(),
 foreign key(company_id,project_id,intake_id) references app_private.tuktuk_company_intakes_v3(company_id,project_id,id)
);
create table app_private.tuktuk_company_intake_contents_v4(
 intake_id uuid not null references app_private.tuktuk_company_intake_content_batches_v4(intake_id),
 parcel_key text not null,
 order_ref text check(order_ref is null or length(btrim(order_ref)) between 1 and 100),
 supplier text check(supplier is null or (supplier=btrim(supplier) and length(supplier) between 1 and 120)),
 package_count integer check(package_count between 1 and 500),
 observations text check(observations is null or length(btrim(observations)) between 1 and 500),
 products jsonb not null check(jsonb_typeof(products)='array' and jsonb_array_length(products)<=100),
 primary key(intake_id,parcel_key),
 foreign key(intake_id,parcel_key) references app_private.tuktuk_company_intake_parcels_v3(intake_id,parcel_key)
);
-- Exact opaque commercial reference is scoped by the exact declared supplier.
-- Unknown supplier is its own scope; missing reference does not merge orders.
create unique index company_intake_supplier_ref_v4 on app_private.tuktuk_company_intake_contents_v4(intake_id,supplier,order_ref) nulls not distinct where order_ref is not null;
alter table app_private.tuktuk_company_intake_content_batches_v4 enable row level security;
alter table app_private.tuktuk_company_intake_contents_v4 enable row level security;
revoke all on app_private.tuktuk_company_intake_content_batches_v4,app_private.tuktuk_company_intake_contents_v4 from public,anon,authenticated,service_role;
create trigger company_intake_content_batch_immutable before update or delete on app_private.tuktuk_company_intake_content_batches_v4 for each row execute function app_private.tuktuk_company_intake_immutable_v3();
create trigger company_intake_contents_immutable before update or delete on app_private.tuktuk_company_intake_contents_v4 for each row execute function app_private.tuktuk_company_intake_immutable_v3();
create function app_private.tuktuk_company_portal_intake_submit_v4(p_company uuid,p_key uuid,p_deliveries jsonb,p_contents jsonb,p_preferred_vehicles integer)
returns jsonb language plpgsql security definer set search_path='' as $$
declare res jsonb;bid uuid;existing uuid;dg bytea;prior bytea;item jsonb;product jsonb;key text;ref text;obs text;sup text;n integer;project uuid;
begin
 if app_private.tuktuk_company_actor() is null then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 if p_key is null or jsonb_typeof(p_deliveries) is distinct from 'array' or jsonb_typeof(p_contents) is distinct from 'array' or pg_column_size(p_contents)>500000
 or (p_preferred_vehicles is not null and p_preferred_vehicles not between 1 and 3)
 then raise exception 'INTAKE_CONTENTS_INVALID' using errcode='22023';end if;
 if jsonb_array_length(p_contents) not between 1 and 500 or jsonb_array_length(p_contents)<>jsonb_array_length(p_deliveries) then raise exception 'INTAKE_CONTENTS_INCOMPLETE' using errcode='22023';end if;
 select project_id into project from public.tuktuk_company_accounts where id=p_company and active for update;
 if not found or not app_private.tuktuk_company_intake_member_v3(p_company,project) then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 -- Same company-row lock and existing v3 gating, payload validation and idempotency.
 select id into existing from app_private.tuktuk_company_intakes_v3 where company_id=p_company and project_id=project and request_key=p_key;
 dg:=sha256(convert_to(jsonb_build_object('contents',p_contents,'preferred_vehicles',p_preferred_vehicles)::text,'UTF8'));
 res:=app_private.tuktuk_company_portal_intake_submit_v3(p_company,p_key,p_deliveries);
 bid:=(res->>'id')::uuid;
 if existing is not null then
  select payload_digest into prior from app_private.tuktuk_company_intake_content_batches_v4 where intake_id=bid and company_id=p_company and project_id=project;
  if prior is distinct from dg then raise exception 'INTAKE_CONTENTS_KEY_CONFLICT' using errcode='22023';end if;
  return res;
 end if;
 insert into app_private.tuktuk_company_intake_content_batches_v4(intake_id,company_id,project_id,preferred_vehicles,payload_digest) values(bid,p_company,project,p_preferred_vehicles,dg);
 for item in select value from jsonb_array_elements(p_contents) loop
  if jsonb_typeof(item) is distinct from 'object' or item-array['parcel_key','order_ref','package_count','products','observations','supplier']::text[]<>'{}'::jsonb
   or not(item ?& array['parcel_key','order_ref','package_count','products','observations','supplier'])
   or jsonb_typeof(item->'parcel_key') is distinct from 'string'
   or jsonb_typeof(item->'order_ref') not in ('string','null') or jsonb_typeof(item->'package_count') not in ('number','null')
   or jsonb_typeof(item->'observations') not in ('string','null') or jsonb_typeof(item->'supplier') not in ('string','null')
   or jsonb_typeof(item->'products') is distinct from 'array' or jsonb_array_length(item->'products')>100
   then raise exception 'INTAKE_CONTENTS_INVALID' using errcode='22023';end if;
  key:=item->>'parcel_key';ref:=item->>'order_ref';sup:=item->>'supplier';obs:=item->>'observations';n:=null;
  if sup is not null and (sup<>btrim(sup) or length(sup) not between 1 and 120 or sup~'[[:cntrl:]]' or sup~'^\s*[=@]') then raise exception 'INTAKE_CONTENTS_INVALID' using errcode='22023';end if;
  if obs is not null and (obs<>btrim(obs) or length(obs) not between 1 and 500 or obs~'[[:cntrl:]]' or obs~'^\s*[=@]') then raise exception 'INTAKE_CONTENTS_INVALID' using errcode='22023';end if;
  if not exists(select 1 from app_private.tuktuk_company_intake_parcels_v3 d where d.intake_id=bid and d.parcel_key=key)
  or exists(select 1 from app_private.tuktuk_company_intake_contents_v4 c where c.intake_id=bid and (c.parcel_key=key or (ref is not null and c.order_ref=ref and c.supplier is not distinct from sup)))
  then raise exception 'INTAKE_CONTENTS_INVALID_KEYS' using errcode='22023';end if;
  if ref is not null and (ref<>btrim(ref) or length(ref) not between 1 and 100 or ref~'[[:cntrl:]]' or ref~'^\s*[=@]') then raise exception 'INTAKE_CONTENTS_INVALID' using errcode='22023';end if;
  if item->>'package_count' is not null then
   if item->>'package_count' !~ '^[0-9]{1,3}$' or (item->>'package_count')::integer not between 1 and 500 then raise exception 'INTAKE_CONTENTS_INVALID' using errcode='22023';end if;n:=(item->>'package_count')::integer;
  end if;
  for product in select value from jsonb_array_elements(item->'products') loop
   if jsonb_typeof(product) is distinct from 'object' or product-array['name','quantity','unit']::text[]<>'{}'::jsonb or not(product ?& array['name','quantity','unit'])
    or jsonb_typeof(product->'name') is distinct from 'string' or length(btrim(product->>'name')) not between 1 and 240 or length(product->>'name')>240
    or product->>'name'~'[[:cntrl:]]' or product->>'name'~'^\s*[=@]'
    or jsonb_typeof(product->'quantity') not in ('string','null') or jsonb_typeof(product->'unit') not in ('string','null')
    then raise exception 'INTAKE_CONTENTS_PRODUCT' using errcode='22023';end if;
   if product->>'quantity' is not null then
    if product->>'quantity' !~ '^[0-9]{1,7}(\.[0-9]{1,3})?$' or (product->>'quantity')::numeric<=0 then raise exception 'INTAKE_CONTENTS_PRODUCT' using errcode='22023';end if;
   end if;
   if product->>'unit' is not null and (length(btrim(product->>'unit')) not between 1 and 40 or length(product->>'unit')>40 or product->>'unit'~'[[:cntrl:]]' or product->>'unit'~'^\s*[=@]') then raise exception 'INTAKE_CONTENTS_PRODUCT' using errcode='22023';end if;
  end loop;
  insert into app_private.tuktuk_company_intake_contents_v4(intake_id,parcel_key,order_ref,package_count,products,observations,supplier) values(bid,key,ref,n,item->'products',obs,sup);
 end loop;
 if (select count(*) from app_private.tuktuk_company_intake_contents_v4 where intake_id=bid)<>(select count(*) from app_private.tuktuk_company_intake_parcels_v3 where intake_id=bid) then raise exception 'INTAKE_CONTENTS_INCOMPLETE' using errcode='22023';end if;
 return res;
end $$;
-- Internal projection, inaccessible to clients. Callers first identify authorized exact intake.
create function app_private.tuktuk_company_intake_contents_projection_v4(p_project uuid,p_company uuid,p_intake uuid)
returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('intake_id',i.id,'company_id',i.company_id,'preferred_vehicles',b.preferred_vehicles,'contents',
  (select coalesce(jsonb_agg(jsonb_build_object('parcel_key',c.parcel_key,'order_ref',c.order_ref,'package_count',c.package_count,'products',c.products,'observations',c.observations,'supplier',c.supplier) order by c.parcel_key),'[]'::jsonb)
    from app_private.tuktuk_company_intake_contents_v4 c where c.intake_id=b.intake_id))
 from app_private.tuktuk_company_intakes_v3 i left join app_private.tuktuk_company_intake_content_batches_v4 b on b.intake_id=i.id
 where i.id=p_intake and i.company_id=p_company and i.project_id=p_project
$$;
create function app_private.tuktuk_company_admin_intake_contents_v4(p_project uuid,p_intake uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare company uuid;
begin
 if app_private.tuktuk_company_actor() is null or not app_private.tuktuk_company_intake_operator_v3(p_project) then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 select i.company_id into company from app_private.tuktuk_company_intakes_v3 i where i.project_id=p_project and i.id=p_intake;
 if not found then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 return app_private.tuktuk_company_intake_contents_projection_v4(p_project,company,p_intake);
end $$;
create function app_private.tuktuk_company_portal_intake_contents_v4(p_company uuid,p_intake uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare ctx jsonb;project uuid;
begin
 ctx:=app_private.tuktuk_company_access_pilot_context(p_company);
 if ctx is null or app_private.tuktuk_company_actor() is null then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 project:=(ctx->>'project_id')::uuid;
 if not app_private.tuktuk_company_intake_member_v3(p_company,project)
 or not exists(select 1 from app_private.tuktuk_company_intakes_v3 where id=p_intake and company_id=p_company and project_id=project)
 then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 return app_private.tuktuk_company_intake_contents_projection_v4(project,p_company,p_intake);
end $$;
create function public.tuktuk_company_portal_intake_submit_v4(p_company uuid,p_key uuid,p_deliveries jsonb,p_contents jsonb,p_preferred_vehicles integer)
returns jsonb language sql security invoker set search_path='' as $$select app_private.tuktuk_company_portal_intake_submit_v4($1,$2,$3,$4,$5)$$;
create function public.admin_tuktuk_company_intake_contents_v4(p_project uuid,p_intake uuid)
returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_admin_intake_contents_v4($1,$2)$$;
create function public.tuktuk_company_portal_intake_contents_v4(p_company uuid,p_intake uuid)
returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_portal_intake_contents_v4($1,$2)$$;
revoke all on function app_private.tuktuk_company_portal_intake_submit_v4(uuid,uuid,jsonb,jsonb,integer),app_private.tuktuk_company_intake_contents_projection_v4(uuid,uuid,uuid),app_private.tuktuk_company_admin_intake_contents_v4(uuid,uuid),app_private.tuktuk_company_portal_intake_contents_v4(uuid,uuid),public.tuktuk_company_portal_intake_submit_v4(uuid,uuid,jsonb,jsonb,integer),public.admin_tuktuk_company_intake_contents_v4(uuid,uuid),public.tuktuk_company_portal_intake_contents_v4(uuid,uuid) from public,anon,authenticated,service_role;
commit;
