-- SOURCE ONLY after candidate intake-draft. Adds optional order contents to
-- the same immutable delivery, not new stops. No live grants or deployment.
begin;
create table app_private.tuktuk_own_fleet_order_content_batches_v2(
 batch_id uuid primary key,org_id uuid not null,project_id uuid not null,
 payload_digest bytea not null check(octet_length(payload_digest)=32),created_at timestamptz not null default clock_timestamp(),
 unique(batch_id,org_id,project_id),foreign key(batch_id,org_id,project_id) references app_private.tuktuk_own_fleet_batches_v1(id,org_id,project_id)
);
create table app_private.tuktuk_own_fleet_order_contents_v2(
 batch_id uuid not null,org_id uuid not null,project_id uuid not null,parcel_key text not null,
 order_ref text check(order_ref is null or length(btrim(order_ref)) between 1 and 100),
 package_count integer check(package_count between 1 and 500),
 products jsonb not null check(jsonb_typeof(products)='array' and jsonb_array_length(products)<=100),
 primary key(batch_id,parcel_key),unique(batch_id,order_ref),
 foreign key(batch_id,org_id,project_id) references app_private.tuktuk_own_fleet_order_content_batches_v2(batch_id,org_id,project_id),
 foreign key(batch_id,org_id,project_id,parcel_key) references app_private.tuktuk_own_fleet_parcels_v1(batch_id,org_id,project_id,parcel_key)
);
alter table app_private.tuktuk_own_fleet_order_content_batches_v2 enable row level security;
alter table app_private.tuktuk_own_fleet_order_contents_v2 enable row level security;
revoke all on app_private.tuktuk_own_fleet_order_content_batches_v2,app_private.tuktuk_own_fleet_order_contents_v2 from public,anon,authenticated,service_role;
create trigger own_fleet_content_batch_immutable before update or delete on app_private.tuktuk_own_fleet_order_content_batches_v2 for each row execute function app_private.tuktuk_own_fleet_immutable_v1();
create trigger own_fleet_order_contents_immutable before update or delete on app_private.tuktuk_own_fleet_order_contents_v2 for each row execute function app_private.tuktuk_own_fleet_immutable_v1();
-- Validate and save delivery rows and content rows in the SAME transaction.
-- The input delivery weight and dimensions remain the reviewed aggregate of
-- the physical load; product quantities do not determine weight or bultos.
create function app_private.tuktuk_own_fleet_submit_order_batch_v2(p_project uuid,p_org uuid,p_key uuid,p_deliveries jsonb,p_contents jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare bid uuid;existing uuid;dg bytea;prior bytea;item jsonb;product jsonb;key text;ref text;n integer;
begin
 if not app_private.tuktuk_own_fleet_planner_v1(p_project,p_org) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 if p_key is null or jsonb_typeof(p_deliveries) is distinct from 'array' or jsonb_typeof(p_contents) is distinct from 'array' or pg_column_size(p_contents)>500000
 then raise exception 'OWN_FLEET_CONTENTS_INVALID' using errcode='22023';end if;
 if jsonb_array_length(p_contents) not between 1 and 500 or jsonb_array_length(p_contents)<>jsonb_array_length(p_deliveries) then raise exception 'OWN_FLEET_CONTENTS_INCOMPLETE' using errcode='22023';end if;
 perform 1 from app_private.tuktuk_logistics_orgs_v1 where id=p_org and project_id=p_project and active for update;
 if not found or not app_private.tuktuk_own_fleet_planner_v1(p_project,p_org) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 -- A legacy v1 idempotency key cannot add contents after the fact.
 select id into existing from app_private.tuktuk_own_fleet_batches_v1 where org_id=p_org and project_id=p_project and request_key=p_key;
 dg:=sha256(convert_to(p_contents::text,'UTF8'));
 bid:=app_private.tuktuk_own_fleet_submit_batch_v1(p_project,p_org,p_key,p_deliveries);
 if existing is not null then
  select payload_digest into prior from app_private.tuktuk_own_fleet_order_content_batches_v2 where batch_id=bid and org_id=p_org and project_id=p_project;
  if prior is distinct from dg then raise exception 'OWN_FLEET_CONTENTS_KEY_CONFLICT' using errcode='22023';end if;
  return bid;
 end if;
 insert into app_private.tuktuk_own_fleet_order_content_batches_v2(batch_id,org_id,project_id,payload_digest) values(bid,p_org,p_project,dg);
 for item in select value from jsonb_array_elements(p_contents) loop
  if jsonb_typeof(item) is distinct from 'object' or item-array['parcel_key','order_ref','package_count','products']::text[]<>'{}'::jsonb
   or not(item ?& array['parcel_key','order_ref','package_count','products'])
   or jsonb_typeof(item->'parcel_key') is distinct from 'string'
   or jsonb_typeof(item->'order_ref') not in ('string','null') or jsonb_typeof(item->'package_count') not in ('number','null')
   or jsonb_typeof(item->'products') is distinct from 'array' or jsonb_array_length(item->'products')>100
   then raise exception 'OWN_FLEET_CONTENTS_INVALID' using errcode='22023';end if;
  key:=item->>'parcel_key';ref:=item->>'order_ref';n:=null;
  if ref is not null and (ref<>btrim(ref) or length(ref) not between 1 and 100 or ref~'[[:cntrl:]]' or ref~'^\s*[=@]') then raise exception 'OWN_FLEET_CONTENTS_INVALID' using errcode='22023';end if;
  if item->>'package_count' is not null then
   if item->>'package_count' !~ '^[0-9]{1,3}$' or (item->>'package_count')::integer not between 1 and 500 then raise exception 'OWN_FLEET_CONTENTS_INVALID' using errcode='22023';end if;n:=(item->>'package_count')::integer;
  end if;
  for product in select value from jsonb_array_elements(item->'products') loop
   if jsonb_typeof(product) is distinct from 'object' or product-array['name','quantity','unit']::text[]<>'{}'::jsonb or not (product ?& array['name','quantity','unit'])
    or jsonb_typeof(product->'name') is distinct from 'string' or length(btrim(product->>'name')) not between 1 and 240 or length(product->>'name')>240
    or product->>'name'~'[[:cntrl:]]' or product->>'name'~'^\s*[=@]'
    or jsonb_typeof(product->'quantity') not in ('string','null') or jsonb_typeof(product->'unit') not in ('string','null')
    then raise exception 'OWN_FLEET_CONTENTS_PRODUCT' using errcode='22023';end if;
   if product->>'quantity' is not null then
    if product->>'quantity' !~ '^[0-9]{1,7}(\.[0-9]{1,3})?$' or (product->>'quantity')::numeric<=0 then raise exception 'OWN_FLEET_CONTENTS_PRODUCT' using errcode='22023';end if;
   end if;
   if product->>'unit' is not null and (length(btrim(product->>'unit')) not between 1 and 40 or length(product->>'unit')>40 or product->>'unit'~'[[:cntrl:]]' or product->>'unit'~'^\s*[=@]') then raise exception 'OWN_FLEET_CONTENTS_PRODUCT' using errcode='22023';end if;
  end loop;
  insert into app_private.tuktuk_own_fleet_order_contents_v2(batch_id,org_id,project_id,parcel_key,order_ref,package_count,products) values(bid,p_org,p_project,key,ref,n,item->'products');
 end loop;
 if (select count(*) from app_private.tuktuk_own_fleet_order_contents_v2 where batch_id=bid)<>(select count(*) from app_private.tuktuk_own_fleet_parcels_v1 where batch_id=bid) then raise exception 'OWN_FLEET_CONTENTS_INCOMPLETE' using errcode='22023';end if;
 return bid;
end $$;
create function app_private.tuktuk_own_fleet_order_contents_read_v2(p_project uuid,p_org uuid,p_batch uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare r jsonb;begin
 if not app_private.tuktuk_own_fleet_planner_v1(p_project,p_org) or not exists(select 1 from app_private.tuktuk_own_fleet_batches_v1 where id=p_batch and org_id=p_org and project_id=p_project) then raise exception 'OWN_FLEET_FORBIDDEN' using errcode='42501';end if;
 select coalesce(jsonb_agg(to_jsonb(v) order by v.parcel_key),'[]'::jsonb) into r from (
 select parcel_key,order_ref,package_count,products from app_private.tuktuk_own_fleet_order_contents_v2 where batch_id=p_batch and org_id=p_org and project_id=p_project)v;
 return r;
end $$;
revoke all on function app_private.tuktuk_own_fleet_submit_order_batch_v2(uuid,uuid,uuid,jsonb,jsonb),app_private.tuktuk_own_fleet_order_contents_read_v2(uuid,uuid,uuid) from public,anon,authenticated,service_role;
create function public.tuktuk_fleet_submit_order_batch_v2(p_project uuid,p_org uuid,p_key uuid,p_deliveries jsonb,p_contents jsonb) returns uuid language sql security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_submit_order_batch_v2(p_project,p_org,p_key,p_deliveries,p_contents)$$;
create function public.tuktuk_fleet_order_contents_read_v2(p_project uuid,p_org uuid,p_batch uuid) returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_order_contents_read_v2(p_project,p_org,p_batch)$$;
revoke all on function public.tuktuk_fleet_submit_order_batch_v2(uuid,uuid,uuid,jsonb,jsonb),public.tuktuk_fleet_order_contents_read_v2(uuid,uuid,uuid) from public,anon,authenticated,service_role;
commit;
