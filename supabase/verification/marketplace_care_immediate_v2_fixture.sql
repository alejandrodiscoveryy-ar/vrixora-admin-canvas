\set ON_ERROR_STOP on
-- Only fresh disposable PostgreSQL. Legacy tests run first and roll back.
\ir marketplace_care_manual_price_fixture.sql
alter table public.jobs add column service_request_id uuid;
create table public.service_requests(id uuid primary key default gen_random_uuid(),project_id uuid,customer_id uuid,
 passenger_count integer,service_code text,vehicle_category_code text,origin_text text,destination_text text);
create or replace function public.create_marketplace_customer_request_v2(
 session_id uuid,token text,service text,origin text,destination text,scheduled_for timestamptz,
 passengers int,weight numeric,volume numeric,clength numeric,width numeric,height numeric,
 body text,notes text,details jsonb,category text,idem uuid
) returns table(job_id uuid,recommended_price numeric,pricing_version text) language plpgsql as $$
declare pid uuid; cid uuid; j uuid; sr uuid;
begin
 if scheduled_for is not null then raise exception 'fixture must be immediate'; end if;
 if service='passenger' and coalesce(passengers,0)<=0 then raise exception 'invalid fixture passenger count';end if;
 select s.project_id,s.customer_id into strict pid,cid from public.marketplace_customer_sessions s where s.id=session_id;
 insert into public.service_requests(project_id,customer_id,passenger_count,service_code,vehicle_category_code,origin_text,destination_text)
 values(pid,cid,passengers,service,category,origin,destination) returning id into sr;
 insert into public.jobs(project_id,status,final_price,recommended_price,service_request_id)
 values(pid,'requested',1975,1975,sr) returning id into j;
 return query select j,1975::numeric,'fixture'::text;
end$$;
create function public.publish_marketplace_customer_job_v2(
 session_id uuid,session_token text,target_id uuid,expected_price numeric,warning_acknowledged boolean,idem uuid)
returns table(status text,recommended_price numeric,final_price numeric,expires_at timestamptz)
language plpgsql as $$
begin
 return query update public.jobs j set status='published',final_price=expected_price,published_at=now(),expires_at=now()+interval '3 hours'
 where j.id=target_id and j.status='requested' and j.recommended_price=expected_price
 returning j.status,j.recommended_price,j.final_price,j.expires_at;
end$$;
-- Replace only old fixture's simplified direct publisher with the production
-- function definitions; price engine and canonical customer dispatch are
-- isolated deterministic stubs. The guarded migration checks exact hashes.
drop function public.admin_publish_marketplace_care_job(uuid,uuid,uuid,text,text,text,text,jsonb,jsonb,numeric,integer,numeric,text,numeric,text,uuid);
CREATE OR REPLACE FUNCTION public.admin_confirm_marketplace_whatsapp_quote(target_project_id uuid, target_quote_id uuid, target_acceptance_excerpt text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_actor uuid;
  v_quote public.marketplace_admin_whatsapp_quotes%rowtype;
  v_excerpt text := nullif(btrim(target_acceptance_excerpt),'');
begin
  v_actor := app_private.require_project_permission(target_project_id,'marketplace.manage');
  perform app_private.require_project_permission(target_project_id,'customers.view');
  if v_excerpt is null or char_length(v_excerpt)<2 or char_length(v_excerpt)>240 then
    raise exception 'WHATSAPP_QUOTE_ACCEPTANCE_REQUIRED' using errcode='22023';
  end if;
  select * into v_quote from public.marketplace_admin_whatsapp_quotes q
    where q.project_id=target_project_id and q.id=target_quote_id for update;
  if not found then raise exception 'WHATSAPP_QUOTE_NOT_FOUND' using errcode='P0002'; end if;
  if v_quote.quote_expires_at<=now() then
    raise exception 'WHATSAPP_QUOTE_EXPIRED' using errcode='22023';
  end if;
  if v_quote.status<>'sent' then
    raise exception 'WHATSAPP_QUOTE_MUST_BE_SENT_FIRST' using errcode='22023';
  end if;
  update public.marketplace_admin_whatsapp_quotes q
    set status='accepted',accepted_at=now(),accepted_by=v_actor,
      acceptance_excerpt=v_excerpt
    where q.id=target_quote_id and q.project_id=target_project_id
    returning * into v_quote;
  return to_jsonb(v_quote);
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_list_marketplace_whatsapp_quotes(target_project_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_rows jsonb;
begin
  perform app_private.require_project_permission(target_project_id,'marketplace.manage');
  perform app_private.require_project_permission(target_project_id,'customers.view');
  select coalesce(jsonb_agg(to_jsonb(q) order by q.created_at desc),'[]'::jsonb)
  into v_rows
  from (
    select q.*,c.display_name as customer_name,c.whatsapp_phone
    from public.marketplace_admin_whatsapp_quotes q
    join public.customers c on c.project_id=q.project_id and c.id=q.customer_id
    where q.project_id=target_project_id and q.quote_expires_at>now()
      and q.status in ('quoted','sent','accepted')
    order by q.created_at desc
    limit 30
  ) q;
  return v_rows;
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_prepare_marketplace_care_manual_quote(target_project_id uuid, target_customer_id uuid, target_request_key uuid, target_verified_route_id uuid, target_expected_price numeric, target_origin_text text, target_destination_text text, target_manual_price numeric, target_manual_reason text, target_notes text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_actor uuid;
  v_proof public.marketplace_admin_care_verified_routes%rowtype;
  v_customer public.customers%rowtype;
  v_previous public.marketplace_admin_whatsapp_quotes%rowtype;
  v_quote public.marketplace_admin_whatsapp_quotes%rowtype;
  v_origin text := nullif(btrim(target_origin_text),'');
  v_destination text := nullif(btrim(target_destination_text),'');
  v_notes text := nullif(btrim(target_notes),'');
  v_reason text := nullif(btrim(target_manual_reason),'');
begin
  v_actor := app_private.require_marketplace_care_manual_admin(target_project_id);
  if target_manual_price is null or target_manual_price not between 1 and 100000
    or target_manual_price <> trunc(target_manual_price) then
    raise exception 'CARE_MANUAL_PRICE_INVALID' using errcode='22023';
  end if;
  if v_reason is null or char_length(v_reason)<3 or char_length(v_reason)>240 then
    raise exception 'CARE_MANUAL_REASON_REQUIRED' using errcode='22023';
  end if;
  if not exists(select 1 from public.projects p
    where p.id=target_project_id and p.slug='tuktuk-control') then
    raise exception 'CARE_PROJECT_INVALID' using errcode='22023';
  end if;
  if target_customer_id is null or target_request_key is null
    or target_verified_route_id is null then
    raise exception 'WHATSAPP_QUOTE_FIELDS_REQUIRED' using errcode='22023';
  end if;
  if v_origin is null or v_destination is null
    or char_length(v_origin)>240 or char_length(v_destination)>240
    or (v_notes is not null and char_length(v_notes)>500) then
    raise exception 'WHATSAPP_QUOTE_TEXT_INVALID' using errcode='22023';
  end if;
  if target_expected_price is null or target_expected_price<=0
    or target_expected_price>100000 then
    raise exception 'WHATSAPP_QUOTE_PRICE_INVALID' using errcode='22023';
  end if;
  select * into v_customer from public.customers c
    where c.project_id=target_project_id and c.id=target_customer_id;
  if not found or exists(select 1 from public.marketplace_admin_test_customers tc
    where tc.project_id=target_project_id and tc.customer_id=target_customer_id) then
    raise exception 'CARE_CUSTOMER_NOT_FOUND' using errcode='P0002';
  end if;
  -- Comparte el candado de la publicación directa. Se toma antes de la prueba
  -- de ruta para que preparar y publicar no puedan competir por la misma clave.
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(
    'care:publish:'||target_project_id::text||':'||target_request_key::text,0));
  select * into v_proof from public.marketplace_admin_care_verified_routes r
    where r.id=target_verified_route_id and r.project_id=target_project_id for update;
  if not found or v_proof.actor_user_id<>v_actor
    or v_proof.consumed_at is not null or v_proof.expires_at<=now()
    or round(v_proof.recommended_price,2)<>round(target_expected_price,2) then
    raise exception 'WHATSAPP_QUOTE_ROUTE_OR_PRICE_CHANGED' using errcode='42501';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(
    'care:whatsapp:quote:'||target_project_id::text||':'||target_request_key::text,0));
  select * into v_previous from public.marketplace_admin_whatsapp_quotes q
    where q.project_id=target_project_id and q.request_key=target_request_key for update;
  if found then
    if v_previous.prepared_by<>v_actor or v_previous.customer_id<>target_customer_id
      or v_previous.origin_text<>v_origin or v_previous.destination_text<>v_destination
      or v_previous.price_mode<>'manual'
      or v_previous.expected_price<>target_manual_price
      or v_previous.platform_price<>v_proof.recommended_price
      or v_previous.manual_reason is distinct from v_reason
      or v_previous.origin_point<>v_proof.origin_point
      or v_previous.destination_point<>v_proof.destination_point
      or v_previous.service_code<>v_proof.service_code
      or v_previous.vehicle_category_code<>v_proof.vehicle_category_code
      or v_previous.notes is distinct from v_notes
      or v_previous.cargo_weight_kg is distinct from v_proof.cargo_weight_kg then
      raise exception 'WHATSAPP_QUOTE_IDEMPOTENCY_CONFLICT' using errcode='22023';
    end if;
    return to_jsonb(v_previous);
  end if;
  if exists(select 1 from public.marketplace_admin_care_jobs c
    where c.project_id=target_project_id and c.idempotency_key=target_request_key) then
    raise exception 'CARE_IDEMPOTENCY_REUSED' using errcode='22023';
  end if;
  insert into public.marketplace_admin_whatsapp_quotes(
    project_id,customer_id,request_key,prepared_by,
    service_code,vehicle_category_code,origin_text,destination_text,
    origin_point,destination_point,distance_km,duration_seconds,
    expected_price,cargo_weight_kg,notes,price_mode,platform_price,manual_reason
  ) values(
    target_project_id,target_customer_id,target_request_key,v_actor,
    v_proof.service_code,v_proof.vehicle_category_code,v_origin,v_destination,
    v_proof.origin_point,v_proof.destination_point,v_proof.distance_km,
    v_proof.duration_seconds,target_manual_price,v_proof.cargo_weight_kg,v_notes,'manual',v_proof.recommended_price,v_reason
  ) returning * into v_quote;
  return to_jsonb(v_quote);
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_prepare_marketplace_whatsapp_quote(target_project_id uuid, target_customer_id uuid, target_request_key uuid, target_verified_route_id uuid, target_expected_price numeric, target_origin_text text, target_destination_text text, target_notes text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_actor uuid;
  v_proof public.marketplace_admin_care_verified_routes%rowtype;
  v_customer public.customers%rowtype;
  v_previous public.marketplace_admin_whatsapp_quotes%rowtype;
  v_quote public.marketplace_admin_whatsapp_quotes%rowtype;
  v_origin text := nullif(btrim(target_origin_text),'');
  v_destination text := nullif(btrim(target_destination_text),'');
  v_notes text := nullif(btrim(target_notes),'');
begin
  v_actor := app_private.require_project_permission(target_project_id,'marketplace.manage');
  perform app_private.require_project_permission(target_project_id,'customers.view');
  if not exists(select 1 from public.projects p
    where p.id=target_project_id and p.slug='tuktuk-control') then
    raise exception 'CARE_PROJECT_INVALID' using errcode='22023';
  end if;
  if target_customer_id is null or target_request_key is null
    or target_verified_route_id is null then
    raise exception 'WHATSAPP_QUOTE_FIELDS_REQUIRED' using errcode='22023';
  end if;
  if v_origin is null or v_destination is null
    or char_length(v_origin)>240 or char_length(v_destination)>240
    or (v_notes is not null and char_length(v_notes)>500) then
    raise exception 'WHATSAPP_QUOTE_TEXT_INVALID' using errcode='22023';
  end if;
  if target_expected_price is null or target_expected_price<=0
    or target_expected_price>100000 then
    raise exception 'WHATSAPP_QUOTE_PRICE_INVALID' using errcode='22023';
  end if;
  select * into v_customer from public.customers c
    where c.project_id=target_project_id and c.id=target_customer_id;
  if not found or exists(select 1 from public.marketplace_admin_test_customers tc
    where tc.project_id=target_project_id and tc.customer_id=target_customer_id) then
    raise exception 'CARE_CUSTOMER_NOT_FOUND' using errcode='P0002';
  end if;
  select * into v_proof from public.marketplace_admin_care_verified_routes r
    where r.id=target_verified_route_id and r.project_id=target_project_id for update;
  if not found or v_proof.actor_user_id<>v_actor
    or v_proof.consumed_at is not null or v_proof.expires_at<=now()
    or round(v_proof.recommended_price,2)<>round(target_expected_price,2) then
    raise exception 'WHATSAPP_QUOTE_ROUTE_OR_PRICE_CHANGED' using errcode='42501';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(
    'care:whatsapp:quote:'||target_project_id::text||':'||target_request_key::text,0));
  select * into v_previous from public.marketplace_admin_whatsapp_quotes q
    where q.project_id=target_project_id and q.request_key=target_request_key for update;
  if found then
    if v_previous.prepared_by<>v_actor or v_previous.customer_id<>target_customer_id
      or v_previous.origin_text<>v_origin or v_previous.destination_text<>v_destination
      or v_previous.expected_price<>v_proof.recommended_price
      or v_previous.origin_point<>v_proof.origin_point
      or v_previous.destination_point<>v_proof.destination_point
      or v_previous.service_code<>v_proof.service_code
      or v_previous.vehicle_category_code<>v_proof.vehicle_category_code
      or v_previous.notes is distinct from v_notes
      or v_previous.cargo_weight_kg is distinct from v_proof.cargo_weight_kg then
      raise exception 'WHATSAPP_QUOTE_IDEMPOTENCY_CONFLICT' using errcode='22023';
    end if;
    return to_jsonb(v_previous);
  end if;
  insert into public.marketplace_admin_whatsapp_quotes(
    project_id,customer_id,request_key,prepared_by,
    service_code,vehicle_category_code,origin_text,destination_text,
    origin_point,destination_point,distance_km,duration_seconds,
    expected_price,cargo_weight_kg,notes
  ) values(
    target_project_id,target_customer_id,target_request_key,v_actor,
    v_proof.service_code,v_proof.vehicle_category_code,v_origin,v_destination,
    v_proof.origin_point,v_proof.destination_point,v_proof.distance_km,
    v_proof.duration_seconds,v_proof.recommended_price,v_proof.cargo_weight_kg,v_notes
  ) returning * into v_quote;
  return to_jsonb(v_quote);
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_publish_marketplace_care_job(target_project_id uuid, target_customer_id uuid, target_idempotency_key uuid, target_service_code text, target_vehicle_category_code text, target_origin_text text, target_destination_text text, target_origin_point jsonb, target_destination_point jsonb, target_distance_km numeric, target_route_duration_seconds integer, target_expected_price numeric, target_notes text DEFAULT NULL::text, target_cargo_weight_kg numeric DEFAULT NULL::numeric, target_contact_preference text DEFAULT 'phone'::text, target_verified_route_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_actor uuid;
  v_customer public.customers%rowtype;
  v_details jsonb;
  v_payload jsonb;
  v_digest text;
  v_previous public.marketplace_admin_care_jobs%rowtype;
  v_proof public.marketplace_admin_care_verified_routes%rowtype;
  v_token text;
  v_token_hash text;
  v_session_id uuid;
  v_create record;
  v_publish record;
  v_service text:=nullif(btrim(target_service_code),'');
  v_category text:=nullif(btrim(target_vehicle_category_code),'');
  v_origin text:=nullif(btrim(target_origin_text),'');
  v_destination text:=nullif(btrim(target_destination_text),'');
  v_notes text:=nullif(btrim(target_notes),'');
  v_origin_lat numeric;
  v_origin_lon numeric;
  v_dest_lat numeric;
  v_dest_lon numeric;
begin
  v_actor:=app_private.require_project_permission(target_project_id,'marketplace.manage');
  perform app_private.require_project_permission(target_project_id,'customers.view');
  if target_idempotency_key is null or target_customer_id is null then
    raise exception 'CARE_IDEMPOTENCY_OR_CUSTOMER_REQUIRED' using errcode='22023';
  end if;
  if not exists(select 1 from public.projects p where p.id=target_project_id and p.slug='tuktuk-control') then
    raise exception 'CARE_PROJECT_INVALID' using errcode='22023';
  end if;
  if v_service not in ('passenger','courier','cargo') or v_category is null then
    raise exception 'CARE_SERVICE_INVALID' using errcode='22023';
  end if;
  if v_origin is null or v_destination is null or char_length(v_origin)>240 or char_length(v_destination)>240 then
    raise exception 'CARE_ROUTE_TEXT_INVALID' using errcode='22023';
  end if;
  if target_contact_preference not in ('phone','whatsapp','sms') then
    raise exception 'CARE_CONTACT_PREFERENCE_INVALID' using errcode='22023';
  end if;
  if v_notes is not null and char_length(v_notes)>500 then
    raise exception 'CARE_NOTES_TOO_LONG' using errcode='22023';
  end if;
  if target_distance_km is null or target_distance_km<=0 or target_distance_km>500
    or target_route_duration_seconds is null or target_route_duration_seconds<=0 or target_route_duration_seconds>86400
    or target_expected_price is null or target_expected_price<=0 or target_expected_price>100000 then
    raise exception 'CARE_ROUTE_PRICE_INVALID' using errcode='22023';
  end if;
  if target_origin_point is null or jsonb_typeof(target_origin_point)<>'object'
    or target_destination_point is null or jsonb_typeof(target_destination_point)<>'object'
    or coalesce(target_origin_point->>'lat','') !~ '^-?[0-9]+([.][0-9]+)?$'
    or coalesce(target_origin_point->>'lon','') !~ '^-?[0-9]+([.][0-9]+)?$'
    or coalesce(target_destination_point->>'lat','') !~ '^-?[0-9]+([.][0-9]+)?$'
    or coalesce(target_destination_point->>'lon','') !~ '^-?[0-9]+([.][0-9]+)?$' then
    raise exception 'CARE_COORDINATES_INVALID' using errcode='22023';
  end if;
  v_origin_lat:=(target_origin_point->>'lat')::numeric;
  v_origin_lon:=(target_origin_point->>'lon')::numeric;
  v_dest_lat:=(target_destination_point->>'lat')::numeric;
  v_dest_lon:=(target_destination_point->>'lon')::numeric;
  if v_origin_lat not between 18 and 24.5 or v_dest_lat not between 18 and 24.5
    or v_origin_lon not between -85.5 and -73 or v_dest_lon not between -85.5 and -73
    or (v_origin_lat=v_dest_lat and v_origin_lon=v_dest_lon) then
    raise exception 'CARE_COORDINATES_OUTSIDE_CUBA' using errcode='22023';
  end if;
  if v_service='cargo' and (target_cargo_weight_kg is null or target_cargo_weight_kg<=0 or target_cargo_weight_kg>10000) then
    raise exception 'CARE_CARGO_WEIGHT_REQUIRED' using errcode='22023';
  end if;
  if target_cargo_weight_kg is not null and (target_cargo_weight_kg<0 or target_cargo_weight_kg>10000) then
    raise exception 'CARE_CARGO_WEIGHT_INVALID' using errcode='22023';
  end if;
  select * into v_customer from public.customers c
    where c.project_id=target_project_id and c.id=target_customer_id;
  if not found or exists(select 1 from public.marketplace_admin_test_customers tc
    where tc.project_id=target_project_id and tc.customer_id=target_customer_id) then
    raise exception 'CARE_CUSTOMER_NOT_FOUND' using errcode='P0002';
  end if;
  v_details:=jsonb_build_object(
    'estimated_distance_km',target_distance_km,
    'distance_source','provider',
    'stop_count',0,
    'route_origin',jsonb_build_object('lat',v_origin_lat,'lon',v_origin_lon),
    'route_destination',jsonb_build_object('lat',v_dest_lat,'lon',v_dest_lon),
    'route_duration_seconds',target_route_duration_seconds,
    'booking_channel','admin_customer_care',
    'contact_preference',target_contact_preference,
    'booked_by_user_id',v_actor
  );
  v_payload:=jsonb_build_object(
    'customer',target_customer_id,'service',v_service,'vehicle',v_category,
    'origin',v_origin,'destination',v_destination,
    'origin_point',target_origin_point,'destination_point',target_destination_point,
    'distance_km',target_distance_km,'duration_seconds',target_route_duration_seconds,
    'expected_price',target_expected_price,'notes',v_notes,'cargo_weight_kg',target_cargo_weight_kg,
    'contact_preference',target_contact_preference
  );
  v_digest:=encode(extensions.digest(convert_to(v_payload::text,'UTF8'),'sha256'),'hex');
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('care:publish:'||target_project_id::text||':'||target_idempotency_key::text,0));
  select * into v_previous from public.marketplace_admin_care_jobs c
    where c.project_id=target_project_id and c.idempotency_key=target_idempotency_key;
  if found then
    if v_previous.payload_hash<>v_digest or v_previous.actor_user_id<>v_actor then
      raise exception 'CARE_IDEMPOTENCY_REUSED' using errcode='22023';
    end if;
    return jsonb_build_object('job_id',v_previous.job_id,'customer_id',v_previous.customer_id,
      'status',(select status from public.jobs where id=v_previous.job_id and project_id=target_project_id),
      'repeated',true);
  end if;

  if target_verified_route_id is null then
    raise exception 'CARE_VERIFIED_ROUTE_REQUIRED' using errcode='42501';
  end if;
  select * into v_proof from public.marketplace_admin_care_verified_routes q
  where q.id=target_verified_route_id and q.project_id=target_project_id for update;
  if not found or v_proof.consumed_at is not null or v_proof.expires_at<=now() then
    raise exception 'CARE_VERIFIED_ROUTE_EXPIRED' using errcode='42501';
  end if;
  if v_proof.actor_user_id<>v_actor or v_proof.service_code<>v_service
    or v_proof.vehicle_category_code<>v_category
    or v_proof.origin_point<>jsonb_build_object('lat',v_origin_lat,'lon',v_origin_lon)
    or v_proof.destination_point<>jsonb_build_object('lat',v_dest_lat,'lon',v_dest_lon)
    or round(v_proof.distance_km,5)<>round(target_distance_km,5)
    or v_proof.duration_seconds<>target_route_duration_seconds
    or round(v_proof.recommended_price,2)<>round(target_expected_price,2)
    or v_proof.cargo_weight_kg is distinct from
       (case when v_service='cargo' then target_cargo_weight_kg else null end)
  then
    raise exception 'CARE_VERIFIED_ROUTE_MISMATCH' using errcode='42501';
  end if;
  -- Credencial transitoria generada en el servidor, nunca entregada al operador.
  -- Se revoca en la misma transaccion tras reutilizar los contratos de Cliente.
  v_token:=encode(extensions.gen_random_bytes(32),'hex');
  v_token_hash:=encode(extensions.digest(convert_to(v_token,'UTF8'),'sha256'),'hex');
  insert into public.marketplace_customer_sessions(project_id,customer_id,token_hash,start_idempotency_key,expires_at)
  values(target_project_id,target_customer_id,v_token_hash,gen_random_uuid(),now()+interval '2 minutes')
  returning id into v_session_id;
  select * into v_create from public.create_marketplace_customer_request_v2(
    v_session_id,v_token,v_service,v_origin,v_destination,null::timestamptz,
    case when v_service='passenger' then 1 else null end,
    case when v_service='cargo' then target_cargo_weight_kg else null end,
    null::numeric,null::numeric,null::numeric,null::numeric,
    null::text,v_notes,v_details,v_category,gen_random_uuid());
  if not found or v_create.job_id is null then
    raise exception 'CARE_REQUEST_CREATION_FAILED';
  end if;
  if round(v_create.recommended_price,2)<>round(target_expected_price,2) then
    raise exception 'CARE_PRICE_CHANGED' using errcode='22023';
  end if;
  select * into v_publish from public.publish_marketplace_customer_job_v2(
    v_session_id,v_token,v_create.job_id,target_expected_price,false,gen_random_uuid());
  if not found or v_publish.status<>'published' then
    raise exception 'CARE_PUBLICATION_FAILED';
  end if;
  update public.marketplace_customer_sessions set status='revoked' where id=v_session_id and project_id=target_project_id;
  insert into public.marketplace_admin_care_jobs(project_id,customer_id,job_id,actor_user_id,idempotency_key,payload_hash)
  values(target_project_id,target_customer_id,v_create.job_id,v_actor,target_idempotency_key,v_digest);
  update public.marketplace_admin_care_verified_routes set consumed_at=now() where id=target_verified_route_id;
  return jsonb_build_object('job_id',v_create.job_id,'customer_id',target_customer_id,
    'status',v_publish.status,'recommended_price',v_publish.recommended_price,
    'final_price',v_publish.final_price,'expires_at',v_publish.expires_at,
    'repeated',false);
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_publish_marketplace_care_manual_job(target_project_id uuid, target_quote_id uuid, target_verified_route_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_actor uuid;
  v_quote public.marketplace_admin_whatsapp_quotes%rowtype;
  v_proof public.marketplace_admin_care_verified_routes%rowtype;
  v_job public.jobs%rowtype;
  v_create record;
  v_details jsonb;
  v_price_quote jsonb;
  v_digest text;
  v_token text;
  v_token_hash text;
  v_session_id uuid;
  v_ttl integer;
  v_publish_key uuid:=gen_random_uuid();
  v_publish_digest text;
begin
  v_actor:=app_private.require_marketplace_care_manual_admin(target_project_id);
  select * into v_quote from public.marketplace_admin_whatsapp_quotes q
    where q.project_id=target_project_id and q.id=target_quote_id;
  if not found then raise exception 'WHATSAPP_QUOTE_NOT_FOUND' using errcode='P0002'; end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(
    'care:publish:'||target_project_id::text||':'||v_quote.request_key::text,0));
  select * into strict v_quote from public.marketplace_admin_whatsapp_quotes q
    where q.project_id=target_project_id and q.id=target_quote_id for update;
  if v_quote.price_mode<>'manual' then
    raise exception 'CARE_MANUAL_QUOTE_REQUIRED' using errcode='22023';
  end if;
  -- Una respuesta perdida después del commit debe recuperar la misma carrera,
  -- incluso si la prueba de ruta o la cotización ya vencieron.
  if v_quote.status='published' and v_quote.job_id is not null then
    select * into strict v_job from public.jobs j
      where j.id=v_quote.job_id and j.project_id=target_project_id;
    return jsonb_build_object('job_id',v_job.id,'customer_id',v_quote.customer_id,
      'status',v_job.status,'recommended_price',v_job.recommended_price,
      'final_price',v_job.final_price,'expires_at',v_job.expires_at,'repeated',true);
  end if;
  if v_quote.status<>'accepted' or v_quote.accepted_at is null
    or v_quote.accepted_by is null or v_quote.sent_at is null
    or v_quote.sent_by is null or nullif(btrim(v_quote.acceptance_excerpt),'') is null then
    raise exception 'WHATSAPP_QUOTE_NOT_ACCEPTED' using errcode='42501';
  end if;
  if v_quote.quote_expires_at<=now() then
    raise exception 'WHATSAPP_QUOTE_EXPIRED' using errcode='22023';
  end if;
  if exists(select 1 from public.marketplace_admin_test_customers tc
    where tc.project_id=target_project_id and tc.customer_id=v_quote.customer_id) then
    raise exception 'CARE_CUSTOMER_NOT_FOUND' using errcode='P0002';
  end if;
  if exists(select 1 from public.marketplace_admin_care_jobs c where
    c.project_id=target_project_id and c.idempotency_key=v_quote.request_key) then
    raise exception 'CARE_IDEMPOTENCY_REUSED' using errcode='22023';
  end if;
  select * into v_proof from public.marketplace_admin_care_verified_routes p
    where p.project_id=target_project_id and p.id=target_verified_route_id for update;
  if not found or v_proof.actor_user_id<>v_actor
    or v_proof.expires_at<=now() or v_proof.consumed_at is not null
    or v_proof.service_code<>v_quote.service_code
    or v_proof.vehicle_category_code<>v_quote.vehicle_category_code
    or v_proof.origin_point<>v_quote.origin_point
    or v_proof.destination_point<>v_quote.destination_point
    or v_proof.cargo_weight_kg is distinct from v_quote.cargo_weight_kg
    or round(v_proof.recommended_price,2)<>round(v_quote.platform_price,2) then
    raise exception 'WHATSAPP_QUOTE_ROUTE_OR_PRICE_CHANGED' using errcode='42501';
  end if;

  v_details:=jsonb_build_object(
    'estimated_distance_km',v_proof.distance_km,'distance_source','provider','stop_count',0,
    'route_origin',v_proof.origin_point,'route_destination',v_proof.destination_point,
    'route_duration_seconds',v_proof.duration_seconds,'booking_channel','admin_customer_care',
    'contact_preference','whatsapp','booked_by_user_id',v_actor);
  -- Sigue el contrato de Asistencia existente (inmediata, sin paradas geolocalizadas).
  -- Se cotiza oficialmente y se crea el snapshot de comisión por el contrato común.
  v_token:=encode(extensions.gen_random_bytes(32),'hex');
  v_token_hash:=encode(extensions.digest(convert_to(v_token,'UTF8'),'sha256'),'hex');
  insert into public.marketplace_customer_sessions(project_id,customer_id,token_hash,start_idempotency_key,expires_at)
  values(target_project_id,v_quote.customer_id,v_token_hash,gen_random_uuid(),now()+interval '2 minutes')
  returning id into v_session_id;
  select * into v_create from public.create_marketplace_customer_request_v2(
    v_session_id,v_token,v_quote.service_code,v_quote.origin_text,v_quote.destination_text,null::timestamptz,
    case when v_quote.service_code='passenger' then 1 else null end,
    case when v_quote.service_code='cargo' then v_quote.cargo_weight_kg else null end,
    null::numeric,null::numeric,null::numeric,null::numeric,
    null::text,v_quote.notes,v_details,v_quote.vehicle_category_code,gen_random_uuid());
  if not found or v_create.job_id is null then raise exception 'CARE_REQUEST_CREATION_FAILED'; end if;
  if round(v_create.recommended_price,2)<>round(v_quote.platform_price,2) then
    raise exception 'CARE_PRICE_CHANGED' using errcode='22023';
  end if;
  v_price_quote:=app_private.calculate_marketplace_customer_quote_smart_v1(
    target_project_id,v_quote.service_code,v_quote.vehicle_category_code,
    case when v_quote.service_code='passenger' then 1 else null end,null::timestamptz,v_details);
  if v_price_quote->>'currency' is distinct from 'CUP'
    or round((v_price_quote->>'recommended_price')::numeric,2) is distinct from round(v_quote.platform_price,2)
    or v_price_quote->>'pricing_version' is distinct from v_create.pricing_version then
    raise exception 'CARE_PRICE_CHANGED' using errcode='22023';
  end if;
  v_ttl:=(v_price_quote->>'publication_ttl_minutes')::integer;
  if v_ttl is null or v_ttl<=0 then raise exception 'CARE_PUBLICATION_FAILED'; end if;
  if not app_private.marketplace_job_transition_allowed('requested','published','customer') then
    raise exception 'INVALID_JOB_TRANSITION' using errcode='22023';
  end if;
  -- Cambia el importe antes y en la misma transición que dispara ofertas y
  -- snapshots de comisión/Impulsa; nunca se modifica después de publicar.
  update public.jobs j set status='published',final_price=v_quote.expected_price,
    published_at=now(),expires_at=now()+make_interval(mins=>v_ttl),state_version=j.state_version+1
    where j.id=v_create.job_id and j.project_id=target_project_id and j.status='requested'
      and not j.is_test
    returning * into v_job;
  if not found or v_job.status<>'published' or v_job.final_price<>v_quote.expected_price then
    raise exception 'CARE_PUBLICATION_FAILED';
  end if;
  insert into public.job_events(project_id,job_id,from_status,to_status,action,actor_kind,actor_user_id,
    customer_id,operation_idempotency_key,metadata)
  values(target_project_id,v_job.id,'requested','published','publish','admin',v_actor,
    v_quote.customer_id,v_publish_key,
    jsonb_build_object('price_mode','manual','quote_id',v_quote.id,
      'recommended_price',v_job.recommended_price,'final_price',v_job.final_price,'currency','CUP',
      'pricing_version',v_job.pricing_version,
      'pricing_engine_version',v_job.pricing_engine_version,
      'pricing_vehicle_category_code',v_job.pricing_vehicle_category_code,
      'price_warning_required',false,'price_warning_acknowledged',v_job.price_warning_acknowledged));
  -- Conserva también el mismo registro de operación que genera el publicador
  -- común; su clave coincide con job_events y queda dentro de la transacción.
  v_publish_digest:=encode(extensions.digest(convert_to(jsonb_build_object(
    'job_id',v_job.id,'final_price',v_job.final_price,
    'price_warning_acknowledged',false)::text,'UTF8'),'sha256'),'hex');
  insert into public.marketplace_customer_request_operations(
    project_id,customer_id,operation_kind,idempotency_key,payload_hash,job_id)
    values(target_project_id,v_quote.customer_id,'publish_job',v_publish_key,v_publish_digest,v_job.id);
  update public.marketplace_customer_sessions set status='revoked'
    where id=v_session_id and project_id=target_project_id;
  v_digest:=encode(extensions.digest(convert_to(jsonb_build_object('manual_quote_id',v_quote.id,
    'expected_price',v_quote.expected_price,'platform_price',v_quote.platform_price,
    'manual_reason',v_quote.manual_reason)::text,'UTF8'),'sha256'),'hex');
  -- El enlace manual se registra en la cotización antes de insertar la
  -- trazabilidad común. El trigger valida ambos; todo vive en una transacción.
  update public.marketplace_admin_whatsapp_quotes q set status='published',published_at=now(),job_id=v_job.id
    where q.project_id=target_project_id and q.id=v_quote.id;
  insert into public.marketplace_admin_care_jobs(project_id,customer_id,job_id,actor_user_id,idempotency_key,payload_hash)
    values(target_project_id,v_quote.customer_id,v_job.id,v_actor,v_quote.request_key,v_digest);
  update public.marketplace_admin_care_verified_routes set consumed_at=now() where id=target_verified_route_id;
  return jsonb_build_object('job_id',v_job.id,'customer_id',v_quote.customer_id,'quote_id',v_quote.id,
    'status',v_job.status,'recommended_price',v_job.recommended_price,
    'final_price',v_job.final_price,'expires_at',v_job.expires_at,'repeated',false);
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_publish_marketplace_whatsapp_accepted_job(target_project_id uuid, target_quote_id uuid, target_verified_route_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_actor uuid;
  v_quote public.marketplace_admin_whatsapp_quotes%rowtype;
  v_proof public.marketplace_admin_care_verified_routes%rowtype;
  v_result jsonb;
begin
  v_actor := app_private.require_project_permission(target_project_id,'marketplace.manage');
  perform app_private.require_project_permission(target_project_id,'customers.view');
  select * into v_quote from public.marketplace_admin_whatsapp_quotes q
    where q.project_id=target_project_id and q.id=target_quote_id for update;
  if not found then raise exception 'WHATSAPP_QUOTE_NOT_FOUND' using errcode='P0002'; end if;
  if v_quote.price_mode='manual' then
    raise exception 'CARE_MANUAL_PRICE_REQUIRES_ADMIN_PUBLICATION' using errcode='42501';
  end if;
  if v_quote.status='published' and v_quote.job_id is not null then
    return jsonb_build_object('job_id',v_quote.job_id,'customer_id',v_quote.customer_id,
      'status','published','repeated',true);
  end if;
  if v_quote.status<>'accepted' or v_quote.accepted_at is null
    or v_quote.sent_at is null or v_quote.sent_by is null
    or v_quote.acceptance_excerpt is null then
    raise exception 'WHATSAPP_QUOTE_NOT_ACCEPTED' using errcode='42501';
  end if;
  if v_quote.quote_expires_at<=now() then
    raise exception 'WHATSAPP_QUOTE_EXPIRED' using errcode='22023';
  end if;
  select * into v_proof from public.marketplace_admin_care_verified_routes p
    where p.project_id=target_project_id and p.id=target_verified_route_id for update;
  if not found or v_proof.actor_user_id<>v_actor
    or v_proof.expires_at<=now() or v_proof.consumed_at is not null
    or v_proof.service_code<>v_quote.service_code
    or v_proof.vehicle_category_code<>v_quote.vehicle_category_code
    or v_proof.origin_point<>v_quote.origin_point
    or v_proof.destination_point<>v_quote.destination_point
    or v_proof.cargo_weight_kg is distinct from v_quote.cargo_weight_kg
    or round(v_proof.recommended_price,2)<>round(v_quote.expected_price,2) then
    raise exception 'WHATSAPP_QUOTE_ROUTE_OR_PRICE_CHANGED' using errcode='42501';
  end if;
  v_result := public.admin_publish_marketplace_care_job(
    target_project_id,
    v_quote.customer_id,
    v_quote.request_key,
    v_quote.service_code,
    v_quote.vehicle_category_code,
    v_quote.origin_text,
    v_quote.destination_text,
    v_quote.origin_point,
    v_quote.destination_point,
    v_proof.distance_km,
    v_proof.duration_seconds,
    v_proof.recommended_price,
    v_quote.notes,
    v_quote.cargo_weight_kg,
    'whatsapp',
    target_verified_route_id
  );
  update public.marketplace_admin_whatsapp_quotes q
    set status='published',published_at=now(),
      job_id=(v_result->>'job_id')::uuid
    where q.project_id=target_project_id and q.id=target_quote_id;
  return v_result||jsonb_build_object('quote_id',target_quote_id);
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_mark_marketplace_whatsapp_quote_sent(target_project_id uuid, target_quote_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_actor uuid;
  v_quote public.marketplace_admin_whatsapp_quotes%rowtype;
begin
  v_actor := app_private.require_project_permission(target_project_id,'marketplace.manage');
  perform app_private.require_project_permission(target_project_id,'customers.view');
  select * into v_quote from public.marketplace_admin_whatsapp_quotes q
    where q.project_id=target_project_id and q.id=target_quote_id for update;
  if not found then raise exception 'WHATSAPP_QUOTE_NOT_FOUND' using errcode='P0002'; end if;
  if v_quote.quote_expires_at<=now() then
    raise exception 'WHATSAPP_QUOTE_EXPIRED' using errcode='22023';
  end if;
  if v_quote.status='sent' then return to_jsonb(v_quote); end if;
  if v_quote.status<>'quoted' then
    raise exception 'WHATSAPP_QUOTE_INVALID_TRANSITION' using errcode='22023';
  end if;
  update public.marketplace_admin_whatsapp_quotes q
    set status='sent',sent_at=now(),sent_by=v_actor
    where q.id=target_quote_id and q.project_id=target_project_id
    returning * into v_quote;
  return to_jsonb(v_quote);
end;
$function$;
revoke all on function public.admin_publish_marketplace_care_job(uuid,uuid,uuid,text,text,text,text,jsonb,jsonb,numeric,integer,numeric,text,numeric,text,uuid) from public,anon;
grant execute on function public.admin_publish_marketplace_care_job(uuid,uuid,uuid,text,text,text,text,jsonb,jsonb,numeric,integer,numeric,text,numeric,text,uuid) to authenticated;
\ir ../migrations/20261226163000_marketplace_care_immediate_passengers_attestation.sql
begin;
do $tests$
declare
 p constant uuid:='00000000-0000-4000-8000-000000000001';
 cid constant uuid:='00000000-0000-4000-8000-000000000002';
 owner_id constant uuid:='00000000-0000-4000-8000-000000000003';
 support_id constant uuid:='00000000-0000-4000-8000-000000000004';
 outsider constant uuid:='00000000-0000-4000-8000-000000000099';
 origin constant jsonb:='{"lat":23.1,"lon":-82.4}';
 destination constant jsonb:='{"lat":23.11,"lon":-82.42}';
 other_destination constant jsonb:='{"lat":23.12,"lon":-82.42}';
 old_proof uuid:=gen_random_uuid(); proof3 uuid:=gen_random_uuid(); proof4 uuid:=gen_random_uuid();
 wrong_price uuid:=gen_random_uuid(); wrong_route uuid:=gen_random_uuid();
 q jsonb; r jsonb; old_id uuid; new_id uuid; jid uuid; key3 uuid:=gen_random_uuid(); key4 uuid:=gen_random_uuid();
 begin
 insert into public.projects values(p,'tuktuk-control');
 insert into public.project_members values(p,owner_id,'owner'),(p,support_id,'support');
 insert into public.customers values(p,cid,'Fixture','+5300000000');
 insert into public.marketplace_admin_care_verified_routes(id,project_id,actor_user_id,service_code,vehicle_category_code,origin_point,destination_point,distance_km,duration_seconds,recommended_price,care_immediate_v2,passenger_count)
 values(old_proof,p,owner_id,'passenger','tricycle',origin,destination,3.8,660,1975,false,null),
       (proof3,p,owner_id,'passenger','tricycle',origin,destination,3.8,660,1975,true,3),
       (proof4,p,owner_id,'passenger','tricycle',origin,destination,3.8,660,1975,true,4),
       (wrong_price,p,owner_id,'passenger','tricycle',origin,destination,3.8,660,2000,true,4),
       (wrong_route,p,owner_id,'passenger','tricycle',origin,other_destination,3.8,660,1975,true,4);
 perform set_config('request.jwt.claim.sub',owner_id::text,true);
 if public.admin_marketplace_care_attested_confirmation_ready(p) then raise exception 'gate live at install';end if;
 if has_function_privilege('anon','public.admin_confirm_marketplace_care_quote_attested(uuid,uuid,text,text,boolean)','execute')
   or has_function_privilege('authenticated','public.admin_supersede_marketplace_care_quote(uuid,uuid,uuid,text)','execute')
   or has_table_privilege('authenticated','app_private.marketplace_care_immediate_v2_policy','update')
 then raise exception 'v2 ACL too broad';end if;
 begin
  perform public.admin_prepare_marketplace_whatsapp_quote(p,cid,key3,proof3,1975,'Origen','Destino',null);
  raise exception 'dormant quote allowed';exception when insufficient_privilege then null;end;
 -- Legacy direct path stays functional with count=1 and no fabricated acceptance.
 r:=public.admin_publish_marketplace_care_job(p,cid,gen_random_uuid(),'passenger','tricycle','Origen','Destino',
  origin,destination,3.8,660,1975,null,null,'phone',old_proof);
 jid:=(r->>'job_id')::uuid;
 if (select passenger_count from public.service_requests s join public.jobs j on j.service_request_id=s.id where j.id=jid)<>1
 then raise exception 'legacy passenger count regression';end if;
 insert into app_private.marketplace_care_immediate_v2_policy values(p,true);
 perform set_config('request.jwt.claim.sub',support_id::text,true);
 if public.admin_marketplace_care_attested_confirmation_ready(p) then raise exception 'support allowed';end if;
 perform set_config('request.jwt.claim.sub',owner_id::text,true);
 if not public.admin_marketplace_care_attested_confirmation_ready(p) then raise exception 'owner denied';end if;
 -- Direct v2 proof cannot bypass an accepted quote, even for an owner.
 begin perform public.admin_publish_marketplace_care_job(p,cid,gen_random_uuid(),'passenger','tricycle','Origen','Destino',
   origin,destination,3.8,660,1975,null,null,'phone',proof3);
   raise exception 'v2 direct bypass';exception when insufficient_privilege then null;end;
 -- Atomic correction with a missing prior quote must not create an orphan.
 begin perform public.admin_prepare_marketplace_care_corrected_quote(p,cid,gen_random_uuid(),proof3,1975,'Origen','Destino',null,
  outsider,'platform',null,null,'Corrección de prueba');
  raise exception 'missing prior allowed';exception when insufficient_privilege then null;end;
 if exists(select 1 from public.marketplace_admin_whatsapp_quotes) then raise exception 'orphan quote committed';end if;
 -- Customer originally said three, actual agreed manual fare 2500.
 q:=public.admin_prepare_marketplace_care_manual_quote(p,cid,key3,proof3,1975,'Origen','Destino',2500,'Acuerdo previo',null);
 old_id:=(q->>'id')::uuid;
 if q->>'passenger_count'<>'3' then raise exception 'count 3 not persisted';end if;
 begin perform public.admin_confirm_marketplace_care_quote_attested(p,old_id,'phone','Cliente confirma tres y 2500',false);
   raise exception 'unchecked attestation';exception when sqlstate '22023' then null;end;
 r:=public.admin_confirm_marketplace_care_quote_attested(p,old_id,'phone','Cliente confirma tres y 2500',true);
 if r->>'confirmation_channel'<>'phone' or r->>'sent_at' is not null or r->>'acceptance_excerpt' is not null
  or r->'acceptance_facts'->>'passenger_count'<>'3' or r->'acceptance_facts'->>'price_cup'<>'2500'
 then raise exception 'fake sent or missing accepted facts';end if;
 -- Correcting quantity creates a new quote atomically; same accepted fare is
 -- re-attested as an actual customer correction, no exact WhatsApp phrase.
 q:=public.admin_prepare_marketplace_care_corrected_quote(p,cid,key4,proof4,1975,'Origen','Destino',null,
  old_id,'manual',2500,'Acuerdo previo','Corrección comunicada por el cliente');
 new_id:=(q->>'id')::uuid;
 if q->>'passenger_count'<>'4' or q->>'status'<>'quoted' or q->>'expected_price'<>'2500'
  or (select status from public.marketplace_admin_whatsapp_quotes where id=old_id)<>'superseded'
 then raise exception 'atomic correction failed';end if;
 r:=public.admin_prepare_marketplace_care_corrected_quote(p,cid,key4,proof4,1975,'Origen','Destino',null,
  old_id,'manual',2500,'Acuerdo previo','Corrección comunicada por el cliente');
 if r->>'id'<>new_id::text then raise exception 'correction replay duplicated';end if;
 begin perform public.admin_publish_marketplace_care_manual_job(p,old_id,proof3);
   raise exception 'superseded quote published';exception when insufficient_privilege then null;end;
 begin perform public.admin_publish_marketplace_care_manual_job(p,new_id,proof4);
   raise exception 'corrected quote published without actual acceptance';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub',support_id::text,true);
 if jsonb_array_length(public.admin_list_marketplace_whatsapp_quotes(p))<>0 then raise exception 'v2 quote leaked to support';end if;
 begin perform public.admin_confirm_marketplace_care_quote_attested(p,new_id,'phone','Cliente confirma cuatro',true);
   raise exception 'support attested';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub',owner_id::text,true);
 r:=public.admin_confirm_marketplace_care_quote_attested(p,new_id,'whatsapp','Cliente corrigió a cuatro y mantuvo 2500',true);
 if r->'acceptance_facts'->>'passenger_count'<>'4' or r->'acceptance_facts'->>'price_cup'<>'2500'
   or r->>'accepted_by'<>owner_id::text or r->>'accepted_at' is null or r->>'sent_at' is not null
 then raise exception 'corrected attestation mismatch';end if;
 r:=public.admin_confirm_marketplace_care_quote_attested(p,new_id,'whatsapp','Cliente corrigió a cuatro y mantuvo 2500',true);
 if r->>'id'<>new_id::text then raise exception 'attestation replay failed';end if;
 if not exists(select 1 from jsonb_array_elements(public.admin_list_marketplace_whatsapp_quotes(p)) v
  where v->>'id'=new_id::text and v->>'passenger_count'='4' and v->>'confirmation_channel'='whatsapp')
 then raise exception 'reopen lost accepted facts';end if;
 begin perform public.admin_publish_marketplace_care_manual_job(p,new_id,proof3);
   raise exception 'count drift accepted';exception when insufficient_privilege then null;end;
 begin perform public.admin_publish_marketplace_care_manual_job(p,new_id,wrong_price);
   raise exception 'fare drift accepted';exception when insufficient_privilege then null;end;
 begin perform public.admin_publish_marketplace_care_manual_job(p,new_id,wrong_route);
   raise exception 'route drift accepted';exception when insufficient_privilege then null;end;
 r:=public.admin_publish_marketplace_care_manual_job(p,new_id,proof4);jid:=(r->>'job_id')::uuid;
 if (r->>'final_price')::numeric<>2500 or (r->>'recommended_price')::numeric<>1975
  or (select passenger_count from public.service_requests s join public.jobs j on j.service_request_id=s.id where j.id=jid)<>4
  or not exists(select 1 from public.fixture_offers f where f.job_id=jid and f.final_price=2500 and f.commission_rate=.15)
 then raise exception 'manual price/count/commission drift';end if;
 r:=public.admin_publish_marketplace_care_manual_job(p,new_id,null);
 if r->>'job_id'<>jid::text or r->>'repeated'<>'true' then raise exception 'manual publication replay failed';end if;
 -- Official v2 path supports actual in-person acceptance without fake WhatsApp.
 insert into public.marketplace_admin_care_verified_routes(id,project_id,actor_user_id,service_code,vehicle_category_code,origin_point,destination_point,distance_km,duration_seconds,recommended_price,care_immediate_v2,passenger_count)
 values(gen_random_uuid(),p,owner_id,'passenger','tricycle',origin,destination,3.8,660,1975,true,3) returning id into proof3;
 q:=public.admin_prepare_marketplace_whatsapp_quote(p,cid,gen_random_uuid(),proof3,1975,'Origen','Destino',null);
 new_id:=(q->>'id')::uuid;
 perform public.admin_confirm_marketplace_care_quote_attested(p,new_id,'in_person','Cliente acepta tres personas y 1975',true);
 r:=public.admin_publish_marketplace_whatsapp_accepted_job(p,new_id,proof3);jid:=(r->>'job_id')::uuid;
 if (select passenger_count from public.service_requests s join public.jobs j on j.service_request_id=s.id where j.id=jid)<>3
  or (r->>'final_price')::numeric<>1975 then raise exception 'official count/price not persisted';end if;
 -- Legacy WhatsApp confirmation and publish are unchanged after v2 enabled.
 insert into public.marketplace_admin_care_verified_routes(id,project_id,actor_user_id,service_code,vehicle_category_code,origin_point,destination_point,distance_km,duration_seconds,recommended_price)
 values(gen_random_uuid(),p,owner_id,'passenger','tricycle',origin,destination,3.8,660,1975) returning id into old_proof;
 q:=public.admin_prepare_marketplace_whatsapp_quote(p,cid,gen_random_uuid(),old_proof,1975,'Origen','Destino',null);
 new_id:=(q->>'id')::uuid;
 perform public.admin_mark_marketplace_whatsapp_quote_sent(p,new_id);
 perform public.admin_confirm_marketplace_whatsapp_quote(p,new_id,'ACEPTO');
 r:=public.admin_publish_marketplace_whatsapp_accepted_job(p,new_id,old_proof);jid:=(r->>'job_id')::uuid;
 if (select passenger_count from public.service_requests s join public.jobs j on j.service_request_id=s.id where j.id=jid)<>1 then raise exception 'legacy WhatsApp changed';end if;
 -- V2 actual WhatsApp send/response remains available, with exact signed facts.
 insert into public.marketplace_admin_care_verified_routes(id,project_id,actor_user_id,service_code,vehicle_category_code,origin_point,destination_point,distance_km,duration_seconds,recommended_price,care_immediate_v2,passenger_count)
 values(gen_random_uuid(),p,owner_id,'passenger','tricycle',origin,destination,3.8,660,1975,true,4) returning id into proof4;
 q:=public.admin_prepare_marketplace_whatsapp_quote(p,cid,gen_random_uuid(),proof4,1975,'Origen','Destino',null);
 new_id:=(q->>'id')::uuid;
 perform public.admin_mark_marketplace_whatsapp_quote_sent(p,new_id);
 r:=public.admin_confirm_marketplace_whatsapp_quote(p,new_id,'Sí, acepto cuatro y 1975');
 if r->>'confirmation_channel'<>'whatsapp' or r->'acceptance_facts'->>'passenger_count'<>'4'
  or r->>'sent_at' is null or r->>'acceptance_excerpt'<>'Sí, acepto cuatro y 1975' then raise exception 'v2 legacy WhatsApp evidence changed';end if;
 r:=public.admin_publish_marketplace_whatsapp_accepted_job(p,new_id,proof4);jid:=(r->>'job_id')::uuid;
 if (select passenger_count from public.service_requests s join public.jobs j on j.service_request_id=s.id where j.id=jid)<>4 then raise exception 'v2 WhatsApp count lost';end if;
 if (select count(*) from public.jobs)<>5 then raise exception 'duplicate/unauthorized jobs';end if;
 raise notice 'immediate v2 exact count 3→4, same fare correction, explicit evidence, reopen, drift rejection, legacy and publication replay passed';
end $tests$;
rollback;
