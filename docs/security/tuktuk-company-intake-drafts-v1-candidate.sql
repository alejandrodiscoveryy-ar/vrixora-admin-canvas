-- SOURCE ONLY. Private incremental drafts for direct company intake.
-- No grants, activation, role/policy mutation, live rows, dispatch or finance.
begin;
create table app_private.tuktuk_company_intake_drafts_v1(
 id uuid primary key default gen_random_uuid(),company_id uuid not null,project_id uuid not null,actor uuid not null,
 revision integer not null default 0 check(revision>=0),state text not null default 'open' check(state in ('open','submitted')),
 preferred_vehicles integer check(preferred_vehicles between 1 and 3),submit_key uuid not null unique default gen_random_uuid(),
 submitted_intake_id uuid unique,created_at timestamptz not null default clock_timestamp(),updated_at timestamptz not null default clock_timestamp(),
 unique(id,company_id,project_id,actor),foreign key(company_id,project_id) references public.tuktuk_company_accounts(id,project_id),
 foreign key(company_id,project_id,submitted_intake_id) references app_private.tuktuk_company_intakes_v3(company_id,project_id,id),
 check((state='open' and submitted_intake_id is null) or (state='submitted' and submitted_intake_id is not null))
);
create unique index company_intake_one_open_draft_v1 on app_private.tuktuk_company_intake_drafts_v1(company_id,actor) where state='open';
create table app_private.tuktuk_company_intake_draft_items_v1(
 draft_id uuid not null references app_private.tuktuk_company_intake_drafts_v1(id),parcel_key text not null check(length(parcel_key) between 1 and 80),
 ordinal integer not null check(ordinal between 1 and 2147483646),
 delivery jsonb not null check(jsonb_typeof(delivery)='object' and delivery->>'parcel_key'=parcel_key),
 contents jsonb not null check(jsonb_typeof(contents)='object' and contents->>'parcel_key'=parcel_key),
 primary key(draft_id,parcel_key),unique(draft_id,ordinal)
);
create table app_private.tuktuk_company_intake_draft_events_v1(
 company_id uuid not null,project_id uuid not null,actor uuid not null,request_key uuid not null,draft_id uuid not null,
 action text not null check(action in ('open','upsert','upsert_many','delete','clear','preference','submit')),digest bytea not null check(octet_length(digest)=32),
 resulting_revision integer not null check(resulting_revision>=0),created_at timestamptz not null default clock_timestamp(),
 primary key(company_id,actor,request_key),foreign key(draft_id,company_id,project_id,actor) references app_private.tuktuk_company_intake_drafts_v1(id,company_id,project_id,actor)
);
alter table app_private.tuktuk_company_intake_drafts_v1 enable row level security;
alter table app_private.tuktuk_company_intake_draft_items_v1 enable row level security;
alter table app_private.tuktuk_company_intake_draft_events_v1 enable row level security;
revoke all on app_private.tuktuk_company_intake_drafts_v1,app_private.tuktuk_company_intake_draft_items_v1,app_private.tuktuk_company_intake_draft_events_v1 from public,anon,authenticated,service_role;
create trigger company_intake_draft_events_immutable before update or delete on app_private.tuktuk_company_intake_draft_events_v1 for each row execute function app_private.tuktuk_company_intake_immutable_v3();
-- Internal exact actor/tenant gate; mutating calls take the same lock order
-- as canonical v3/v4 writer, so disable/revocation cannot race a draft write.
create function app_private.tuktuk_company_intake_draft_scope_v1(p_company uuid,p_write boolean)
returns uuid language plpgsql security definer set search_path='' as $$
declare actor uuid:=app_private.tuktuk_company_actor();project uuid;ctx jsonb;
begin
 if actor is null then raise exception 'DRAFT_FORBIDDEN' using errcode='42501';end if;
 if p_write then
  select project_id into project from public.tuktuk_company_accounts where id=p_company and active for update;
  if not found then raise exception 'DRAFT_FORBIDDEN' using errcode='42501';end if;
  perform 1 from app_private.tuktuk_company_access_pilots where company_id=p_company and enabled for share;
  if not found then raise exception 'DRAFT_FORBIDDEN' using errcode='42501';end if;
  perform 1 from app_private.tuktuk_company_intake_policy_v3 where company_id=p_company and enabled for share;
  if not found then raise exception 'DRAFT_FORBIDDEN' using errcode='42501';end if;
 else
  select project_id into project from public.tuktuk_company_accounts where id=p_company and active;
  if not found then raise exception 'DRAFT_FORBIDDEN' using errcode='42501';end if;
 end if;
 ctx:=app_private.tuktuk_company_access_pilot_context(p_company);
 if ctx is null or (ctx->>'project_id')::uuid is distinct from project or app_private.tuktuk_company_intake_member_v3(p_company,project) is distinct from true then raise exception 'DRAFT_FORBIDDEN' using errcode='42501';end if;
 return project;
end $$;
-- Only internal callers with prior exact actor/tenant scope use this view.
create function app_private.tuktuk_company_intake_draft_snapshot_v1(p_draft uuid,p_company uuid,p_project uuid,p_actor uuid)
returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('draft_id',d.id,'company_id',d.company_id,'revision',d.revision,'state',d.state,'preferred_vehicles',d.preferred_vehicles,'submitted_intake_id',d.submitted_intake_id,
 'deliveries',(select coalesce(jsonb_agg(i.delivery order by i.ordinal),'[]'::jsonb) from app_private.tuktuk_company_intake_draft_items_v1 i where i.draft_id=d.id),
 'contents',(select coalesce(jsonb_agg(i.contents order by i.ordinal),'[]'::jsonb) from app_private.tuktuk_company_intake_draft_items_v1 i where i.draft_id=d.id))
 from app_private.tuktuk_company_intake_drafts_v1 d where d.id=p_draft and d.company_id=p_company and d.project_id=p_project and d.actor=p_actor
$$;
-- Mirror the canonical validation boundaries without creating intake/business
-- rows. Submission revalidates all fields using the unchanged canonical v4 writer.
create function app_private.tuktuk_company_intake_draft_validate_item_v1(d jsonb,c jsonb)
returns void language plpgsql immutable set search_path='' as $$
declare k text;ref text;sup text;obs text;product jsonb;phone text;alt text;wf text;wu text;
begin
 if jsonb_typeof(d) is distinct from 'object' or jsonb_typeof(c) is distinct from 'object'
 or pg_column_size(d)>10000 or pg_column_size(c)>100000
 or d-array['parcel_key','recipient_name','address','phone','alternate_phone','reference','weight_g','length_mm','width_mm','height_mm','window_from','window_until']::text[]<>'{}'::jsonb
 or not(d ?& array['parcel_key','recipient_name','address','phone','reference'])
 or jsonb_typeof(d->'parcel_key') is distinct from 'string'
 or length(d->>'parcel_key') not between 1 and 80 or d->>'parcel_key'<>btrim(d->>'parcel_key')
 or jsonb_typeof(d->'recipient_name') is distinct from 'string' or length(btrim(d->>'recipient_name')) not between 1 and 120
 or jsonb_typeof(d->'address') is distinct from 'string' or length(btrim(d->>'address')) not between 1 and 300
 or jsonb_typeof(d->'reference') is distinct from 'string' or length(btrim(d->>'reference')) not between 1 and 300
 or jsonb_typeof(d->'phone') is distinct from 'string' or length(d->>'phone')>40
 or (d ? 'alternate_phone' and jsonb_typeof(d->'alternate_phone') not in ('string','null')) or length(coalesce(d->>'alternate_phone',''))>40
 then raise exception 'DRAFT_INVALID_ITEM' using errcode='22023';end if;
 phone:=regexp_replace(btrim(d->>'phone'),'[[:space:]().-]','','g');alt:=nullif(regexp_replace(btrim(coalesce(d->>'alternate_phone','')),'[[:space:]().-]','','g'),'');
 if phone!~'^[+]?[0-9]{8,15}$' or (alt is not null and alt!~'^[+]?[0-9]{8,15}$') then raise exception 'DRAFT_INVALID_ITEM' using errcode='22023';end if;
 wf:=nullif(d->>'window_from','');wu:=nullif(d->>'window_until','');
 if wf is not null or wu is not null then
  if jsonb_typeof(d->'window_from') is distinct from 'string' or jsonb_typeof(d->'window_until') is distinct from 'string'
   or wf is null or wu is null or wf!~'^(0[0-9]|1[0-9]|2[0-3]):[0-5][0-9]$' or wu!~'^(0[0-9]|1[0-9]|2[0-3]):[0-5][0-9]$' or wu<=wf then raise exception 'DRAFT_INVALID_ITEM' using errcode='22023';end if;
 end if;
 perform app_private.tuktuk_company_intake_measure_v3(d,'weight_g',100000000),app_private.tuktuk_company_intake_measure_v3(d,'length_mm',20000),app_private.tuktuk_company_intake_measure_v3(d,'width_mm',20000),app_private.tuktuk_company_intake_measure_v3(d,'height_mm',20000);
 if c-array['parcel_key','order_ref','supplier','package_count','products','observations']::text[]<>'{}'::jsonb
 or not(c ?& array['parcel_key','order_ref','supplier','package_count','products','observations'])
 or jsonb_typeof(c->'parcel_key') is distinct from 'string' or c->>'parcel_key' is distinct from d->>'parcel_key'
 or jsonb_typeof(c->'order_ref') not in ('string','null') or jsonb_typeof(c->'supplier') not in ('string','null')
 or jsonb_typeof(c->'observations') not in ('string','null') or jsonb_typeof(c->'package_count') not in ('number','null')
 or jsonb_typeof(c->'products') is distinct from 'array' or jsonb_array_length(c->'products')>100
 then raise exception 'DRAFT_INVALID_ITEM' using errcode='22023';end if;
 ref:=c->>'order_ref';sup:=c->>'supplier';obs:=c->>'observations';
 if (ref is not null and (ref<>btrim(ref) or length(ref) not between 1 and 100 or ref~'[[:cntrl:]]' or ref~'^\s*[=@]'))
 or (sup is not null and (sup<>btrim(sup) or length(sup) not between 1 and 120 or sup~'[[:cntrl:]]' or sup~'^\s*[=@]'))
 or (obs is not null and (obs<>btrim(obs) or length(obs) not between 1 and 500 or obs~'[[:cntrl:]]' or obs~'^\s*[=@]'))
 then raise exception 'DRAFT_INVALID_ITEM' using errcode='22023';end if;
 if c->>'package_count' is not null then
 if c->>'package_count'!~'^[0-9]{1,3}$' or (c->>'package_count')::integer not between 1 and 500 then raise exception 'DRAFT_INVALID_ITEM' using errcode='22023';end if;
 end if;
 for product in select value from jsonb_array_elements(c->'products') loop
  if jsonb_typeof(product) is distinct from 'object' or product-array['name','quantity','unit']::text[]<>'{}'::jsonb or not(product ?& array['name','quantity','unit'])
  or jsonb_typeof(product->'name') is distinct from 'string' or length(btrim(product->>'name')) not between 1 and 240 or length(product->>'name')>240
  or product->>'name'~'[[:cntrl:]]' or product->>'name'~'^\s*[=@]'
  or jsonb_typeof(product->'quantity') not in ('string','null') or jsonb_typeof(product->'unit') not in ('string','null')
  then raise exception 'DRAFT_INVALID_ITEM' using errcode='22023';end if;
  if product->>'quantity' is not null then
   if product->>'quantity'!~'^[0-9]{1,7}(\.[0-9]{1,3})?$' or (product->>'quantity')::numeric<=0 then raise exception 'DRAFT_INVALID_ITEM' using errcode='22023';end if;
  end if;
  if product->>'unit' is not null and (length(btrim(product->>'unit')) not between 1 and 40 or length(product->>'unit')>40 or product->>'unit'~'[[:cntrl:]]' or product->>'unit'~'^\s*[=@]') then raise exception 'DRAFT_INVALID_ITEM' using errcode='22023';end if;
 end loop;
end $$;
create function app_private.tuktuk_company_intake_draft_open_v1(p_company uuid,p_key uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare project uuid;a uuid:=app_private.tuktuk_company_actor();d app_private.tuktuk_company_intake_drafts_v1%rowtype;e app_private.tuktuk_company_intake_draft_events_v1%rowtype;dg bytea:=sha256(convert_to('open','UTF8'));
begin
 if p_key is null then raise exception 'DRAFT_INVALID' using errcode='22023';end if;
 project:=app_private.tuktuk_company_intake_draft_scope_v1(p_company,true);
 select * into e from app_private.tuktuk_company_intake_draft_events_v1 where company_id=p_company and actor=a and request_key=p_key;
 if found then
  if e.action<>'open' or e.digest<>dg then raise exception 'DRAFT_KEY_CONFLICT' using errcode='22023';end if;
  return app_private.tuktuk_company_intake_draft_snapshot_v1(e.draft_id,p_company,project,a);
 end if;
 select * into d from app_private.tuktuk_company_intake_drafts_v1 where company_id=p_company and project_id=project and actor=a and state='open' for update;
 if not found then
 insert into app_private.tuktuk_company_intake_drafts_v1(company_id,project_id,actor) values(p_company,project,a) returning * into d;end if;
 insert into app_private.tuktuk_company_intake_draft_events_v1(company_id,project_id,actor,request_key,draft_id,action,digest,resulting_revision) values(p_company,project,a,p_key,d.id,'open',dg,d.revision);
 return app_private.tuktuk_company_intake_draft_snapshot_v1(d.id,p_company,project,a);
end $$;
create function app_private.tuktuk_company_intake_draft_read_v1(p_company uuid,p_draft uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare project uuid;r jsonb;
begin
 project:=app_private.tuktuk_company_intake_draft_scope_v1(p_company,false);
 r:=app_private.tuktuk_company_intake_draft_snapshot_v1(p_draft,p_company,project,app_private.tuktuk_company_actor());
 if r is null then raise exception 'DRAFT_FORBIDDEN' using errcode='42501';end if;return r;
end $$;
create function app_private.tuktuk_company_intake_draft_apply_v1(p_company uuid,p_draft uuid,p_expected_revision integer,p_key uuid,p_action text,p_payload jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare project uuid;a uuid:=app_private.tuktuk_company_actor();d app_private.tuktuk_company_intake_drafts_v1%rowtype;e app_private.tuktuk_company_intake_draft_events_v1%rowtype;dg bytea;k text;pos integer;pv integer;c jsonb;r jsonb;delivery_row jsonb;items jsonb;item jsonb;
begin
 if p_key is null or p_expected_revision is null or p_expected_revision<0 or p_action is null or p_action not in ('upsert','upsert_many','delete','clear','preference') or jsonb_typeof(p_payload) is distinct from 'object' or pg_column_size(p_payload)>(case when p_action='upsert_many' then 500000 else 120000 end) then raise exception 'DRAFT_INVALID' using errcode='22023';end if;
 project:=app_private.tuktuk_company_intake_draft_scope_v1(p_company,true);
 select * into d from app_private.tuktuk_company_intake_drafts_v1 where id=p_draft and company_id=p_company and project_id=project and actor=a for update;
 if not found then raise exception 'DRAFT_FORBIDDEN' using errcode='42501';end if;
 dg:=sha256(convert_to(jsonb_build_array(p_action,p_expected_revision,p_payload)::text,'UTF8'));
 select * into e from app_private.tuktuk_company_intake_draft_events_v1 where company_id=p_company and actor=a and request_key=p_key;
 if found then
  if e.draft_id<>d.id or e.action<>p_action or e.digest<>dg then raise exception 'DRAFT_KEY_CONFLICT' using errcode='22023';end if;
  return app_private.tuktuk_company_intake_draft_snapshot_v1(d.id,p_company,project,a);
 end if;
 if d.state<>'open' then raise exception 'DRAFT_CLOSED' using errcode='22023';end if;
 if d.revision<>p_expected_revision then raise exception 'DRAFT_VERSION_CONFLICT' using errcode='40001';end if;
 if p_action in ('upsert','upsert_many') then
  if p_action='upsert' then items:=jsonb_build_array(p_payload);
  else
   if p_payload-array['items']::text[]<>'{}'::jsonb or jsonb_typeof(p_payload->'items') is distinct from 'array' or jsonb_array_length(p_payload->'items') not between 1 and 50 then raise exception 'DRAFT_INVALID' using errcode='22023';end if;
   items:=p_payload->'items';
   if (select count(distinct z->'delivery'->>'parcel_key') from jsonb_array_elements(items) z)<>jsonb_array_length(items) then raise exception 'DRAFT_DUPLICATE_KEY' using errcode='22023';end if;
  end if;
  for item in select value from jsonb_array_elements(items) loop
  if jsonb_typeof(item) is distinct from 'object' or item-array['delivery','contents']::text[]<>'{}'::jsonb or not(item ?& array['delivery','contents']) then raise exception 'DRAFT_INVALID' using errcode='22023';end if;
  perform app_private.tuktuk_company_intake_draft_validate_item_v1(item->'delivery',item->'contents');
  delivery_row:=item->'delivery';
  k:=delivery_row->>'parcel_key';c:=item->'contents';
  -- Store complete normalized v3 payload, no extra fields or inferred data.
  delivery_row:=jsonb_build_object('parcel_key',k,'recipient_name',btrim(delivery_row->>'recipient_name'),'address',btrim(delivery_row->>'address'),
   'phone',regexp_replace(btrim(delivery_row->>'phone'),'[[:space:]().-]','','g'),'alternate_phone',nullif(regexp_replace(btrim(coalesce(delivery_row->>'alternate_phone','')),'[[:space:]().-]','','g'),''),
   'reference',btrim(delivery_row->>'reference'),'weight_g',delivery_row->'weight_g','length_mm',delivery_row->'length_mm','width_mm',delivery_row->'width_mm','height_mm',delivery_row->'height_mm',
   'window_from',nullif(delivery_row->>'window_from',''),'window_until',nullif(delivery_row->>'window_until',''));
  if c->>'order_ref' is not null and exists(select 1 from app_private.tuktuk_company_intake_draft_items_v1 i where i.draft_id=d.id and i.parcel_key<>k and i.contents->>'order_ref'=c->>'order_ref' and (i.contents->>'supplier') is not distinct from (c->>'supplier')) then raise exception 'DRAFT_DUPLICATE_ORDER' using errcode='22023';end if;
  select ordinal into pos from app_private.tuktuk_company_intake_draft_items_v1 where draft_id=d.id and parcel_key=k;
  if not found then
   if (select count(*) from app_private.tuktuk_company_intake_draft_items_v1 where draft_id=d.id)>=500 then raise exception 'DRAFT_LIMIT' using errcode='22023';end if;
   select coalesce(max(ordinal),0)+1 into pos from app_private.tuktuk_company_intake_draft_items_v1 where draft_id=d.id;
  end if;
  insert into app_private.tuktuk_company_intake_draft_items_v1(draft_id,parcel_key,ordinal,delivery,contents) values(d.id,k,pos,delivery_row,c)
   on conflict(draft_id,parcel_key) do update set delivery=excluded.delivery,contents=excluded.contents;
  end loop;
 elsif p_action='delete' then
  if p_payload-array['parcel_key']::text[]<>'{}'::jsonb or jsonb_typeof(p_payload->'parcel_key') is distinct from 'string' then raise exception 'DRAFT_INVALID' using errcode='22023';end if;
  delete from app_private.tuktuk_company_intake_draft_items_v1 where draft_id=d.id and parcel_key=p_payload->>'parcel_key';
  if not found then raise exception 'DRAFT_ITEM_MISSING' using errcode='22023';end if;
 elsif p_action='clear' then
  if p_payload<>'{}'::jsonb then raise exception 'DRAFT_INVALID' using errcode='22023';end if;
  delete from app_private.tuktuk_company_intake_draft_items_v1 where draft_id=d.id;
  update app_private.tuktuk_company_intake_drafts_v1 set preferred_vehicles=null where id=d.id;
 else
  if p_payload-array['preferred_vehicles']::text[]<>'{}'::jsonb or not(p_payload?'preferred_vehicles') or jsonb_typeof(p_payload->'preferred_vehicles') not in ('number','null') then raise exception 'DRAFT_INVALID' using errcode='22023';end if;
  pv:=null;if p_payload->>'preferred_vehicles' is not null then
   if p_payload->>'preferred_vehicles'!~'^[123]$' then raise exception 'DRAFT_INVALID' using errcode='22023';end if;pv:=(p_payload->>'preferred_vehicles')::integer;
  end if;
  update app_private.tuktuk_company_intake_drafts_v1 set preferred_vehicles=pv where id=d.id;
 end if;
 r:=app_private.tuktuk_company_intake_draft_snapshot_v1(d.id,p_company,project,a);
 if pg_column_size(r->'deliveries')>1000000 or pg_column_size(r->'contents')>500000 then raise exception 'DRAFT_LIMIT' using errcode='22023';end if;
 update app_private.tuktuk_company_intake_drafts_v1 set revision=revision+1,updated_at=clock_timestamp() where id=d.id returning * into d;
 insert into app_private.tuktuk_company_intake_draft_events_v1(company_id,project_id,actor,request_key,draft_id,action,digest,resulting_revision) values(p_company,project,a,p_key,d.id,p_action,dg,d.revision);
 return app_private.tuktuk_company_intake_draft_snapshot_v1(d.id,p_company,project,a);
end $$;
create function app_private.tuktuk_company_intake_draft_submit_v1(p_company uuid,p_draft uuid,p_expected_revision integer,p_key uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare project uuid;a uuid:=app_private.tuktuk_company_actor();d app_private.tuktuk_company_intake_drafts_v1%rowtype;e app_private.tuktuk_company_intake_draft_events_v1%rowtype;dg bytea;r jsonb;res jsonb;intake uuid;
begin
 if p_key is null or p_expected_revision is null or p_expected_revision<0 then raise exception 'DRAFT_INVALID' using errcode='22023';end if;
 project:=app_private.tuktuk_company_intake_draft_scope_v1(p_company,true);
 select * into d from app_private.tuktuk_company_intake_drafts_v1 where id=p_draft and company_id=p_company and project_id=project and actor=a for update;
 if not found then raise exception 'DRAFT_FORBIDDEN' using errcode='42501';end if;
 dg:=sha256(convert_to(jsonb_build_array('submit',p_expected_revision)::text,'UTF8'));
 select * into e from app_private.tuktuk_company_intake_draft_events_v1 where company_id=p_company and actor=a and request_key=p_key;
 if found then
  if e.draft_id<>d.id or e.action<>'submit' or e.digest<>dg then raise exception 'DRAFT_KEY_CONFLICT' using errcode='22023';end if;
  return app_private.tuktuk_company_intake_draft_snapshot_v1(d.id,p_company,project,a);
 end if;
 if d.state<>'open' then raise exception 'DRAFT_CLOSED' using errcode='22023';end if;
 if d.revision<>p_expected_revision then raise exception 'DRAFT_VERSION_CONFLICT' using errcode='40001';end if;
 r:=app_private.tuktuk_company_intake_draft_snapshot_v1(d.id,p_company,project,a);
 if jsonb_array_length(r->'deliveries')<1 then raise exception 'DRAFT_EMPTY' using errcode='22023';end if;
 -- Canonical v4 rechecks every row, exact tenant scope, duplicate references
 -- and bounded size. Its stable hidden server key cannot be created twice.
 res:=app_private.tuktuk_company_portal_intake_submit_v4(p_company,d.submit_key,r->'deliveries',r->'contents',d.preferred_vehicles);
 intake:=(res->>'id')::uuid;
 if intake is null or res->>'company_id' is distinct from p_company::text or not exists(select 1 from app_private.tuktuk_company_intakes_v3 i where i.id=intake and i.company_id=p_company and i.project_id=project and i.actor=a and i.request_key=d.submit_key) then raise exception 'DRAFT_SUBMIT_VERIFY' using errcode='22023';end if;
 delete from app_private.tuktuk_company_intake_draft_items_v1 where draft_id=d.id;
 update app_private.tuktuk_company_intake_drafts_v1 set state='submitted',submitted_intake_id=intake,revision=revision+1,updated_at=clock_timestamp() where id=d.id returning * into d;
 insert into app_private.tuktuk_company_intake_draft_events_v1(company_id,project_id,actor,request_key,draft_id,action,digest,resulting_revision) values(p_company,project,a,p_key,d.id,'submit',dg,d.revision);
 return app_private.tuktuk_company_intake_draft_snapshot_v1(d.id,p_company,project,a);
end $$;
create function public.tuktuk_company_intake_draft_open_v1(p_company uuid,p_key uuid) returns jsonb language sql security invoker set search_path='' as $$select app_private.tuktuk_company_intake_draft_open_v1($1,$2)$$;
create function public.tuktuk_company_intake_draft_read_v1(p_company uuid,p_draft uuid) returns jsonb language sql security invoker set search_path='' as $$select app_private.tuktuk_company_intake_draft_read_v1($1,$2)$$;
create function public.tuktuk_company_intake_draft_apply_v1(p_company uuid,p_draft uuid,p_expected_revision integer,p_key uuid,p_action text,p_payload jsonb) returns jsonb language sql security invoker set search_path='' as $$select app_private.tuktuk_company_intake_draft_apply_v1($1,$2,$3,$4,$5,$6)$$;
create function public.tuktuk_company_intake_draft_submit_v1(p_company uuid,p_draft uuid,p_expected_revision integer,p_key uuid) returns jsonb language sql security invoker set search_path='' as $$select app_private.tuktuk_company_intake_draft_submit_v1($1,$2,$3,$4)$$;
revoke all on function app_private.tuktuk_company_intake_draft_scope_v1(uuid,boolean),app_private.tuktuk_company_intake_draft_snapshot_v1(uuid,uuid,uuid,uuid),app_private.tuktuk_company_intake_draft_validate_item_v1(jsonb,jsonb),app_private.tuktuk_company_intake_draft_open_v1(uuid,uuid),app_private.tuktuk_company_intake_draft_read_v1(uuid,uuid),app_private.tuktuk_company_intake_draft_apply_v1(uuid,uuid,integer,uuid,text,jsonb),app_private.tuktuk_company_intake_draft_submit_v1(uuid,uuid,integer,uuid),public.tuktuk_company_intake_draft_open_v1(uuid,uuid),public.tuktuk_company_intake_draft_read_v1(uuid,uuid),public.tuktuk_company_intake_draft_apply_v1(uuid,uuid,integer,uuid,text,jsonb),public.tuktuk_company_intake_draft_submit_v1(uuid,uuid,integer,uuid) from public,anon,authenticated,service_role;
commit;
