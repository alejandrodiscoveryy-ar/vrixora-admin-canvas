-- CANDIDATE ONLY, no production migration or storage change.
-- Depends on company access/orders candidates. Dispatch must first validate an accepted verified route proof
-- and be explicitly integrated with the existing TukTuk native jobs/assignments. This file exposes NO method
-- to create operational links; only a future reviewed dispatch transaction may insert one. Existing billing
-- modes cannot satisfy the candidate binding. No vehicle, job, wallet, charge, GPS or storage write is made.
begin;
create table app_private.tuktuk_company_execution_links (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null, project_id uuid not null, order_id uuid not null, route_id uuid not null, quote_id uuid not null, proof_id uuid not null references app_private.tuktuk_company_verified_acceptances(proof_id),
  native_job_id uuid not null, native_assignment_id uuid not null,
  created_at timestamptz not null default now(),
  unique(route_id), unique(native_job_id), unique(native_assignment_id),
  foreign key(company_id,project_id,order_id,route_id) references public.tuktuk_company_routes(company_id,project_id,order_id,id),
  foreign key(company_id,project_id,order_id,quote_id) references app_private.tuktuk_company_order_quotes(company_id,project_id,order_id,id),
  foreign key(project_id,native_job_id) references public.jobs(project_id,id),
  foreign key(project_id,native_assignment_id) references public.job_assignments(project_id,id)
);
create table app_private.tuktuk_company_delivery_intents (
  id uuid primary key default gen_random_uuid(),
  execution_id uuid not null references app_private.tuktuk_company_execution_links(id),
  parcel_id uuid not null references public.tuktuk_company_parcels(id),
  driver_id uuid not null, request_key uuid not null,
  created_at timestamptz not null default now(), expires_at timestamptz not null,
  check(expires_at>created_at and expires_at<=created_at+interval '15 minutes'),
  unique(execution_id,parcel_id,request_key), unique(id,execution_id,parcel_id)
);
create table app_private.tuktuk_company_delivery_assets (
  intent_id uuid not null references app_private.tuktuk_company_delivery_intents(id),
  kind text not null check(kind in ('signature','photo')),
  object_id uuid not null unique,
  storage_bucket text not null check(storage_bucket='marketplace-media'),
  storage_path text not null unique,
  mime_type text not null,
  byte_size integer not null check(byte_size>0 and byte_size<=5242880),
  sha256 text not null check(sha256 ~ '^[0-9a-f]{64}$'),
  verified_at timestamptz not null default now(),
  check((kind='signature' and mime_type='image/png' and byte_size<=1048576) or (kind='photo' and mime_type='image/jpeg')),
  primary key(intent_id,kind)
);
create table app_private.tuktuk_company_delivery_receipts (
  id uuid primary key default gen_random_uuid(),
  execution_id uuid not null references app_private.tuktuk_company_execution_links(id),
  parcel_id uuid not null references public.tuktuk_company_parcels(id),
  intent_id uuid not null unique, actor_id uuid not null, request_key uuid not null,
  recipient_name text not null check(length(btrim(recipient_name)) between 1 and 120),
  delivered_at timestamptz not null default now(),
  unique(execution_id,parcel_id), unique(execution_id,request_key),
  foreign key(intent_id,execution_id,parcel_id) references app_private.tuktuk_company_delivery_intents(id,execution_id,parcel_id),
  foreign key(intent_id) references app_private.tuktuk_company_delivery_intents(id)
);
alter table app_private.tuktuk_company_execution_links enable row level security;
alter table app_private.tuktuk_company_delivery_intents enable row level security;
alter table app_private.tuktuk_company_delivery_assets enable row level security;
alter table app_private.tuktuk_company_delivery_receipts enable row level security;
revoke all on app_private.tuktuk_company_execution_links,app_private.tuktuk_company_delivery_intents,
 app_private.tuktuk_company_delivery_assets,app_private.tuktuk_company_delivery_receipts from public,anon,authenticated,service_role;
create index tuktuk_company_intents_parcel on app_private.tuktuk_company_delivery_intents(execution_id,parcel_id,expires_at);
create index tuktuk_company_receipts_parcel on app_private.tuktuk_company_delivery_receipts(execution_id,parcel_id);
-- Future audited redaction/retention is an explicit pre-activation gate; ordinary writes cannot rewrite receipts.
create trigger tuktuk_company_receipt_immutable before update or delete on app_private.tuktuk_company_delivery_receipts
 for each row execute function app_private.tuktuk_company_immutable_order_row();
create trigger tuktuk_company_delivery_asset_immutable before update or delete on app_private.tuktuk_company_delivery_assets
 for each row execute function app_private.tuktuk_company_immutable_order_row();

-- Driver is resolved from the canonical native assignment, not caller-supplied vehicle or company role.
-- Gate fails closed against existing real jobs because company_net_paid is a proposed future billing mode.
create function app_private.tuktuk_company_require_execution(p_execution uuid,p_actor uuid,p_in_progress boolean)
returns app_private.tuktuk_company_execution_links language plpgsql security definer set search_path='' as $$
declare x app_private.tuktuk_company_execution_links%rowtype;
begin
 if p_actor is null or not exists(select 1 from auth.users u where u.id=p_actor and u.email_confirmed_at is not null
    and u.deleted_at is null and not u.is_anonymous and coalesce(u.banned_until,'-infinity'::timestamptz)<=now()) then
   raise exception 'DELIVERY_FORBIDDEN' using errcode='42501'; end if;
 select e.* into x from app_private.tuktuk_company_execution_links e
 join public.tuktuk_company_accounts c on c.id=e.company_id and c.project_id=e.project_id and c.active
 join app_private.tuktuk_company_quote_acceptances z on z.order_id=e.order_id and z.company_id=e.company_id and z.project_id=e.project_id and z.quote_id=e.quote_id
 join app_private.tuktuk_company_verified_acceptances va on va.order_id=e.order_id and va.company_id=e.company_id and va.project_id=e.project_id and va.quote_id=e.quote_id and va.proof_id=e.proof_id
 join app_private.tuktuk_company_quote_route_lines l on l.quote_id=e.quote_id and l.route_id=e.route_id and l.order_id=e.order_id
 join public.jobs j on j.id=e.native_job_id and j.project_id=e.project_id
 join public.job_assignments a on a.id=e.native_assignment_id and a.project_id=e.project_id and a.job_id=j.id
 join public.driver_profiles d on d.project_id=e.project_id and d.user_id=a.driver_user_id and d.status='active' and d.suspended_at is null and d.activated_at is not null
 join app_private.marketplace_impulsa_applications imp on imp.project_id=e.project_id and imp.driver_user_id=d.user_id and imp.status='approved'
 join public.vehicles v on v.project_id=e.project_id and v.id=a.vehicle_id and v.deleted_at is null and v.marketplace_status='active'
 where e.id=p_execution and a.driver_user_id=p_actor and a.accepted_at<=now() and not j.is_test and j.test_deleted_at is null
 and j.currency='CUP' and j.final_price=l.driver_net_cup_cents::numeric/100
 and a.billing_mode='company_net_paid' and a.commission_amount_snapshot=0
 and ((p_in_progress and j.status='in_progress' and a.completed_at is null) or
      (not p_in_progress and j.status in ('in_progress','completed','settled')))
 for update of j,a;
 if not found then raise exception 'DELIVERY_FORBIDDEN' using errcode='42501'; end if;
 return x;
end $$;
create function app_private.tuktuk_company_delivery_asset_path(p_intent uuid,p_kind text)
returns text language sql stable security definer set search_path='' as $$
 select 'empresas/'||x.project_id||'/'||x.company_id||'/'||x.route_id||'/'||i.parcel_id||'/'||i.id||'/'||
 case p_kind when 'signature' then 'signature.png' when 'photo' then 'photo.jpg' else null end
 from app_private.tuktuk_company_delivery_intents i join app_private.tuktuk_company_execution_links x on x.id=i.execution_id
 where i.id=p_intent
$$;
-- Only a trusted Edge handler may prepare an intent after verifying the driver's Auth identity.
-- Handler exposes ONLY the opaque intent ID/expiry; private paths stay server-side.
-- Validate and proxy authenticated image upload via existing Storage API with upsert disabled;
-- do not expose a signed upload token that could remain valid for two hours after revocation.
create function public.service_tuktuk_company_prepare_delivery(p_actor uuid,p_execution uuid,p_parcel uuid,p_request uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare x app_private.tuktuk_company_execution_links%rowtype; i app_private.tuktuk_company_delivery_intents%rowtype;
begin
 x:=app_private.tuktuk_company_require_execution(p_execution,p_actor,true);
 if p_request is null or not exists(select 1 from public.tuktuk_company_route_stops s where s.company_id=x.company_id and s.project_id=x.project_id and s.order_id=x.order_id and s.route_id=x.route_id and s.parcel_id=p_parcel) then
   raise exception 'DELIVERY_FORBIDDEN' using errcode='42501'; end if;
 if exists(select 1 from app_private.tuktuk_company_delivery_receipts where execution_id=x.id and parcel_id=p_parcel) then
   raise exception 'ALREADY_DELIVERED' using errcode='22023'; end if;
 select * into i from app_private.tuktuk_company_delivery_intents where execution_id=x.id and parcel_id=p_parcel and request_key=p_request;
 if found then
   if i.driver_id<>p_actor or i.expires_at<=now() then raise exception 'DELIVERY_INTENT_EXPIRED' using errcode='22023';end if;
 else
   if (select count(*) from app_private.tuktuk_company_delivery_intents where execution_id=x.id and parcel_id=p_parcel and expires_at>now())>=3 then raise exception 'DELIVERY_INTENT_LIMIT' using errcode='22023';end if;
   insert into app_private.tuktuk_company_delivery_intents(execution_id,parcel_id,driver_id,request_key,expires_at)
    values(x.id,p_parcel,p_actor,p_request,now()+interval '15 minutes') returning * into i;
 end if;
 return jsonb_build_object('intent_id',i.id,'expires_at',i.expires_at,'bucket','marketplace-media',
   'signature_path',app_private.tuktuk_company_delivery_asset_path(i.id,'signature'),
   'photo_path',app_private.tuktuk_company_delivery_asset_path(i.id,'photo'));
end $$;

-- Called ONLY after Edge retrieves/decodes actual bytes through private Storage API, validates PNG signature is nonblank,
-- photo is normalized JPEG, checks magic/MIME/dimensions/size and calculates SHA-256 server-side.
-- Client metadata and client hash alone are not evidence. DB checks the exact immutable object metadata as an extra guard.
create function public.service_tuktuk_company_verify_delivery_asset(p_actor uuid,p_intent uuid,p_kind text,p_object uuid,p_mime text,p_size integer,p_sha text)
returns boolean language plpgsql security definer set search_path='' as $$
declare i app_private.tuktuk_company_delivery_intents%rowtype; x app_private.tuktuk_company_execution_links%rowtype; path text; a app_private.tuktuk_company_delivery_assets%rowtype;
begin
 select * into i from app_private.tuktuk_company_delivery_intents where id=p_intent;
 if not found or i.driver_id is distinct from p_actor or i.expires_at<=now() then raise exception 'DELIVERY_FORBIDDEN' using errcode='42501';end if;
 x:=app_private.tuktuk_company_require_execution(i.execution_id,p_actor,true);
 if p_kind not in ('signature','photo') or p_kind is null or p_sha is null or p_sha !~ '^[0-9a-f]{64}$' or p_size is null or p_size<=0 or p_size>5242880
   or (p_kind='signature' and (p_mime is distinct from 'image/png' or p_size>1048576))
   or (p_kind='photo' and p_mime is distinct from 'image/jpeg') then raise exception 'DELIVERY_ASSET_INVALID' using errcode='22023';end if;
 path:=app_private.tuktuk_company_delivery_asset_path(i.id,p_kind);
 if not exists(select 1 from storage.objects o where o.id=p_object and o.bucket_id='marketplace-media' and o.name=path
   and o.metadata->>'mimetype'=p_mime and o.metadata->>'size'=p_size::text) then raise exception 'DELIVERY_ASSET_INVALID' using errcode='22023';end if;
 select * into a from app_private.tuktuk_company_delivery_assets where intent_id=i.id and kind=p_kind;
 if found then
   if a.object_id is distinct from p_object or a.sha256 is distinct from p_sha or a.byte_size is distinct from p_size or a.mime_type is distinct from p_mime then
    raise exception 'DELIVERY_ASSET_IMMUTABLE' using errcode='22023';end if;
 else
   insert into app_private.tuktuk_company_delivery_assets(intent_id,kind,object_id,storage_bucket,storage_path,mime_type,byte_size,sha256)
    values(i.id,p_kind,p_object,'marketplace-media',path,p_mime,p_size,p_sha);
 end if;
 return true;
end $$;
create function app_private.tuktuk_company_confirm_delivery(p_execution uuid,p_parcel uuid,p_intent uuid,p_name text,p_request uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=app_private.tuktuk_company_actor(); x app_private.tuktuk_company_execution_links%rowtype; i app_private.tuktuk_company_delivery_intents%rowtype; r app_private.tuktuk_company_delivery_receipts%rowtype;
begin
 x:=app_private.tuktuk_company_require_execution(p_execution,actor,false);
 if p_name is null or length(btrim(p_name)) not between 1 and 120 or p_request is null then raise exception 'DELIVERY_RECIPIENT_REQUIRED' using errcode='22023';end if;
 select * into r from app_private.tuktuk_company_delivery_receipts where execution_id=x.id and request_key=p_request;
 if found then
   if r.parcel_id is distinct from p_parcel or r.intent_id is distinct from p_intent or r.actor_id is distinct from actor or r.recipient_name is distinct from btrim(p_name) then raise exception 'DELIVERY_IDEMPOTENCY_CONFLICT' using errcode='22023';end if;
   return jsonb_build_object('receipt_id',r.id,'delivered_at',r.delivered_at);
 end if;
 x:=app_private.tuktuk_company_require_execution(p_execution,actor,true);
 select * into i from app_private.tuktuk_company_delivery_intents where id=p_intent and execution_id=x.id and parcel_id=p_parcel and driver_id=actor for update;
 if not found or i.expires_at<=now() or not exists(select 1 from public.tuktuk_company_route_stops s where s.company_id=x.company_id and s.project_id=x.project_id and s.order_id=x.order_id and s.route_id=x.route_id and s.parcel_id=p_parcel) then raise exception 'DELIVERY_FORBIDDEN' using errcode='42501';end if;
 if (select count(*) from app_private.tuktuk_company_delivery_assets a join storage.objects o on o.id=a.object_id and o.bucket_id=a.storage_bucket and o.name=a.storage_path and o.metadata->>'mimetype'=a.mime_type and o.metadata->>'size'=a.byte_size::text
   where a.intent_id=i.id and a.kind in ('signature','photo'))<>2 then raise exception 'DELIVERY_SIGNATURE_AND_PHOTO_REQUIRED' using errcode='22023';end if;
 if exists(select 1 from app_private.tuktuk_company_delivery_receipts where execution_id=x.id and parcel_id=p_parcel) then raise exception 'ALREADY_DELIVERED' using errcode='22023';end if;
 insert into app_private.tuktuk_company_delivery_receipts(execution_id,parcel_id,intent_id,actor_id,request_key,recipient_name)
 values(x.id,p_parcel,i.id,actor,p_request,btrim(p_name)) returning * into r;
 return jsonb_build_object('receipt_id',r.id,'delivered_at',r.delivered_at);
end $$;
create function public.tuktuk_company_confirm_delivery(p_execution uuid,p_parcel uuid,p_intent uuid,p_name text,p_request uuid)
returns jsonb language sql security invoker set search_path='' as $$select app_private.tuktuk_company_confirm_delivery($1,$2,$3,$4,$5)$$;

-- Empresa reads receipt metadata only for current active own membership. No signature/photo paths or URLs in this result.
create function app_private.tuktuk_company_list_delivery_receipts(p_company uuid,p_order uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype;
begin
 select * into c from public.tuktuk_company_accounts where id=p_company and active;
 if not found or not app_private.tuktuk_company_member(c.id,c.project_id) or not exists(select 1 from public.tuktuk_company_orders where id=p_order and company_id=c.id and project_id=c.project_id) then raise exception 'COMPANY_FORBIDDEN' using errcode='42501';end if;
 return (select coalesce(jsonb_agg(jsonb_build_object('receipt_id',r.id,'parcel_id',r.parcel_id,'recipient_name',r.recipient_name,'delivered_at',r.delivered_at,'signature',true,'photo',true) order by r.delivered_at,r.id),'[]'::jsonb)
 from app_private.tuktuk_company_delivery_receipts r join app_private.tuktuk_company_execution_links x on x.id=r.execution_id
 where x.company_id=c.id and x.project_id=c.project_id and x.order_id=p_order);
end $$;
create function public.tuktuk_company_list_delivery_receipts(p_company uuid,p_order uuid)
returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_list_delivery_receipts($1,$2)$$;

-- Trusted media proxy only: after verifying JWT, derive actor ID and request one asset of one receipt.
-- Recheck access on every download and stream via Storage API with Cache-Control: no-store;
-- never expose a signed bearer URL, private path, service key or file contents in logs.
create function public.service_tuktuk_company_receipt_asset(p_actor uuid,p_receipt uuid,p_kind text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare asset app_private.tuktuk_company_delivery_assets%rowtype;
begin
 if p_kind not in ('signature','photo') or p_kind is null then raise exception 'DELIVERY_FORBIDDEN' using errcode='42501';end if;
 select a.* into asset from app_private.tuktuk_company_delivery_receipts r
 join app_private.tuktuk_company_execution_links x on x.id=r.execution_id
 join public.tuktuk_company_accounts c on c.id=x.company_id and c.project_id=x.project_id and c.active
 join public.tuktuk_company_memberships m on m.company_id=c.id and m.project_id=c.project_id and m.active and m.user_id=p_actor
 join auth.users u on u.id=m.user_id and u.email_confirmed_at is not null and u.deleted_at is null and not u.is_anonymous and coalesce(u.banned_until,'-infinity'::timestamptz)<=now()
 join app_private.tuktuk_company_delivery_assets a on a.intent_id=r.intent_id and a.kind=p_kind
 join storage.objects o on o.id=a.object_id and o.name=a.storage_path and o.bucket_id=a.storage_bucket and o.metadata->>'mimetype'=a.mime_type and o.metadata->>'size'=a.byte_size::text
 where r.id=p_receipt;
 if not found then raise exception 'DELIVERY_FORBIDDEN' using errcode='42501';end if;
 return jsonb_build_object('bucket',asset.storage_bucket,'path',asset.storage_path,'object_id',asset.object_id,'sha256',asset.sha256,'byte_size',asset.byte_size,'mime_type',asset.mime_type);
end $$;
revoke all on function app_private.tuktuk_company_require_execution(uuid,uuid,boolean),app_private.tuktuk_company_delivery_asset_path(uuid,text) from public,anon,authenticated,service_role;
revoke all on function public.service_tuktuk_company_prepare_delivery(uuid,uuid,uuid,uuid),public.service_tuktuk_company_verify_delivery_asset(uuid,uuid,text,uuid,text,integer,text),public.service_tuktuk_company_receipt_asset(uuid,uuid,text) from public,anon,authenticated,service_role;
grant execute on function public.service_tuktuk_company_prepare_delivery(uuid,uuid,uuid,uuid),public.service_tuktuk_company_verify_delivery_asset(uuid,uuid,text,uuid,text,integer,text),public.service_tuktuk_company_receipt_asset(uuid,uuid,text) to service_role;
revoke all on function app_private.tuktuk_company_confirm_delivery(uuid,uuid,uuid,text,uuid),public.tuktuk_company_confirm_delivery(uuid,uuid,uuid,text,uuid),app_private.tuktuk_company_list_delivery_receipts(uuid,uuid),public.tuktuk_company_list_delivery_receipts(uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function app_private.tuktuk_company_confirm_delivery(uuid,uuid,uuid,text,uuid),public.tuktuk_company_confirm_delivery(uuid,uuid,uuid,text,uuid),app_private.tuktuk_company_list_delivery_receipts(uuid,uuid),public.tuktuk_company_list_delivery_receipts(uuid,uuid) to authenticated;
commit;
