begin;
set local lock_timeout='5s';
set local statement_timeout='60s';
-- Fase 1: importe manual de Asistencia (solo carreras inmediatas).
-- No cambia tarifas globales, RPC Cliente, Conductor, reservas ni crea carreras al instalar.
alter table public.marketplace_admin_whatsapp_quotes
  add column price_mode text not null default 'platform',
  add column platform_price numeric,
  add column manual_reason text,
  add constraint care_quote_price_mode_check check (
    (price_mode='platform' and platform_price is null and manual_reason is null)
    or (price_mode='manual' and platform_price is not null
      and platform_price between 0.01 and 100000
      and expected_price between 1 and 100000 and expected_price=trunc(expected_price)
      and manual_reason is not null and char_length(btrim(manual_reason)) between 3 and 240)
  );

-- Una clave ya vinculada a cotización manual no puede convertirse en una
-- publicación directa de tarifa oficial. La verificación ocurre en el mismo
-- commit que crea el trabajo; cualquier carrera previa se revierte si falla.
create or replace function app_private.guard_care_manual_quote_job_link()
returns trigger language plpgsql security invoker set search_path to '' as $fn$
begin
  if exists(select 1 from public.marketplace_admin_whatsapp_quotes q
    where q.project_id=new.project_id and q.request_key=new.idempotency_key
      and q.price_mode='manual'
      and (q.status<>'published' or q.job_id is distinct from new.job_id)) then
    raise exception 'CARE_MANUAL_PRICE_REQUIRES_ADMIN_PUBLICATION' using errcode='42501';
  end if;
  return new;
end;
$fn$;
revoke all on function app_private.guard_care_manual_quote_job_link() from public,anon,authenticated;
create trigger guard_care_manual_quote_job_link before insert on public.marketplace_admin_care_jobs
  for each row execute function app_private.guard_care_manual_quote_job_link();

-- marketplace.manage también lo tiene soporte; para fijar un precio excepcional
-- se exige expresamente owner/admin del proyecto, no metadata del navegador.
create or replace function app_private.require_marketplace_care_manual_admin(target_project_id uuid)
returns uuid language plpgsql security invoker set search_path to '' as $fn$
declare
  v_actor uuid;
begin
  v_actor:=app_private.require_project_permission(target_project_id,'marketplace.manage');
  perform app_private.require_project_permission(target_project_id,'customers.view');
  if not exists (select 1 from public.project_members m
    join public.projects p on p.id=m.project_id
    where m.project_id=target_project_id and m.user_id=v_actor
      and m.role in ('owner','admin') and p.slug='tuktuk-control') then
    raise exception 'CARE_MANUAL_ADMIN_REQUIRED' using errcode='42501';
  end if;
  return v_actor;
end;
$fn$;
revoke all on function app_private.require_marketplace_care_manual_admin(uuid) from public,anon,authenticated;

create or replace function public.admin_marketplace_care_manual_price_ready(target_project_id uuid)
returns boolean language plpgsql stable security definer set search_path to '' as $fn$
begin
  perform app_private.require_marketplace_care_manual_admin(target_project_id);
  return true;
exception when insufficient_privilege then return false;
end;
$fn$;

create or replace function public.admin_prepare_marketplace_care_manual_quote(
  target_project_id uuid,
  target_customer_id uuid,
  target_request_key uuid,
  target_verified_route_id uuid,
  target_expected_price numeric,
  target_origin_text text,
  target_destination_text text,
  target_manual_price numeric,
  target_manual_reason text,
  target_notes text default null
) returns jsonb language plpgsql security definer set search_path to '' as $fn$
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
$fn$;



-- Una cotización manual aceptada nunca puede pasar por el publicador habitual.
create or replace function public.admin_publish_marketplace_whatsapp_accepted_job(
  target_project_id uuid,target_quote_id uuid,target_verified_route_id uuid
) returns jsonb language plpgsql security definer set search_path to '' as $fn$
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
$fn$;



create or replace function public.admin_publish_marketplace_care_manual_job(
  target_project_id uuid,target_quote_id uuid,target_verified_route_id uuid
) returns jsonb language plpgsql security definer set search_path to '' as $fn$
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
$fn$;

revoke all on function public.admin_marketplace_care_manual_price_ready(uuid) from public,anon,authenticated;
grant execute on function public.admin_marketplace_care_manual_price_ready(uuid) to authenticated;
revoke all on function public.admin_prepare_marketplace_care_manual_quote(uuid,uuid,uuid,uuid,numeric,text,text,numeric,text,text) from public,anon,authenticated;
grant execute on function public.admin_prepare_marketplace_care_manual_quote(uuid,uuid,uuid,uuid,numeric,text,text,numeric,text,text) to authenticated;
revoke all on function public.admin_publish_marketplace_care_manual_job(uuid,uuid,uuid) from public,anon,authenticated;
grant execute on function public.admin_publish_marketplace_care_manual_job(uuid,uuid,uuid) to authenticated;

commit;
