begin;
set local lock_timeout='5s';
set local statement_timeout='60s';
-- Dormant v2 immediate Asistencia. No live row edits; legacy v1 keeps count=1.
create table app_private.marketplace_care_immediate_v2_policy (
 project_id uuid primary key references public.projects(id),
 enabled boolean not null default false
);
alter table app_private.marketplace_care_immediate_v2_policy enable row level security;
revoke all on app_private.marketplace_care_immediate_v2_policy from public,anon,authenticated;
alter table public.marketplace_admin_care_verified_routes
 add column care_immediate_v2 boolean not null default false,
 add column passenger_count integer,
 add constraint care_route_passenger_count_v2 check (
   (not care_immediate_v2 and passenger_count is null)
   or (care_immediate_v2 and ((service_code='passenger' and passenger_count is not null and passenger_count between 1 and 64)
     or (service_code<>'passenger' and passenger_count is null))));
alter table public.marketplace_admin_whatsapp_quotes
 add column care_immediate_v2 boolean not null default false,
 add column passenger_count integer,
 add column confirmation_channel text,
 add column confirmation_evidence text,
 add column acceptance_facts jsonb,
 add column superseded_at timestamptz,
 add column superseded_by uuid,
 add column superseded_by_quote_id uuid,
 add column superseded_reason text,
 add constraint care_quote_passenger_count_v2 check (
   (not care_immediate_v2 and passenger_count is null)
   or (care_immediate_v2 and ((service_code='passenger' and passenger_count is not null and passenger_count between 1 and 64)
     or (service_code<>'passenger' and passenger_count is null)))),
 add constraint care_quote_attested_facts_check check (
   (confirmation_channel is null and confirmation_evidence is null and acceptance_facts is null)
   or (care_immediate_v2 and confirmation_channel is not null and confirmation_channel in ('phone','whatsapp','in_person')
      and confirmation_evidence is not null and char_length(btrim(confirmation_evidence)) between 2 and 240
      and acceptance_facts is not null and jsonb_typeof(acceptance_facts)='object'
      and accepted_by is not null and accepted_at is not null)),
 drop constraint marketplace_admin_whatsapp_quotes_acceptance_consistent,
 add constraint marketplace_admin_whatsapp_quotes_acceptance_consistent check (
   (status not in ('accepted','published') or not care_immediate_v2
    or (confirmation_channel is not null and confirmation_evidence is not null and acceptance_facts is not null
       and accepted_by is not null and accepted_at is not null))
   and (status<>'accepted' or care_immediate_v2 or (sent_at is not null and sent_by is not null and accepted_at is not null))),
 drop constraint marketplace_admin_whatsapp_quotes_status_check,
 add constraint marketplace_admin_whatsapp_quotes_status_check check(status in ('quoted','sent','accepted','published','superseded')),
 add constraint care_quote_supersession_check check(
    (status='superseded' and superseded_at is not null and superseded_by is not null and superseded_by_quote_id is not null
      and superseded_reason is not null and char_length(btrim(superseded_reason)) between 3 and 240 and job_id is null)
    or (status<>'superseded' and superseded_at is null and superseded_by is null and superseded_by_quote_id is null and superseded_reason is null));
create function app_private.require_care_immediate_v2_admin(p_project uuid) returns uuid
language plpgsql stable set search_path='' as $fn$
declare actor uuid;
begin
 actor:=app_private.require_marketplace_care_manual_admin(p_project);
 if not exists(select 1 from app_private.marketplace_care_immediate_v2_policy p where p.project_id=p_project and p.enabled)
 then raise exception 'CARE_IMMEDIATE_V2_DISABLED' using errcode='42501';end if;
 return actor;
end$fn$;
create function public.admin_marketplace_care_attested_confirmation_ready(target_project_id uuid) returns boolean
language plpgsql stable security definer set search_path='' as $fn$
begin
 perform app_private.require_care_immediate_v2_admin(target_project_id);return true;
exception when insufficient_privilege then return false;
end$fn$;
create function app_private.care_immediate_quote_facts(q public.marketplace_admin_whatsapp_quotes) returns jsonb
language sql immutable set search_path='' as $fn$
 select jsonb_build_object('project_id',q.project_id,'customer_id',q.customer_id,'quote_id',q.id,
  'request_key',q.request_key,'service',q.service_code,'vehicle',q.vehicle_category_code,
  'origin_text',q.origin_text,'destination_text',q.destination_text,'origin_point',q.origin_point,'destination_point',q.destination_point,
  'passenger_count',q.passenger_count,'cargo_weight_kg',q.cargo_weight_kg,'notes',q.notes,
  'price_mode',q.price_mode,'price_cup',q.expected_price,'platform_price_cup',coalesce(q.platform_price,q.expected_price),
  'manual_reason',q.manual_reason,'distance_km',q.distance_km,'duration_seconds',q.duration_seconds)
$fn$;
create function app_private.care_immediate_quote_confirmed(q public.marketplace_admin_whatsapp_quotes) returns boolean
language sql immutable set search_path='' as $fn$
 select coalesce(q.status='accepted' and q.accepted_at is not null and
  (case when q.care_immediate_v2 then q.accepted_by is not null
    and q.confirmation_channel in ('phone','whatsapp','in_person') and nullif(btrim(q.confirmation_evidence),'') is not null
    and q.acceptance_facts=app_private.care_immediate_quote_facts(q)
   else q.sent_at is not null and q.sent_by is not null and q.acceptance_excerpt is not null end),false)
$fn$;
create function public.admin_confirm_marketplace_care_quote_attested(
 target_project_id uuid,target_quote_id uuid,target_confirmation_channel text,target_confirmation_evidence text,target_confirmed_facts boolean)
returns jsonb language plpgsql security definer set search_path='' as $fn$
declare actor uuid; q public.marketplace_admin_whatsapp_quotes%rowtype;
 channel text:=nullif(btrim(target_confirmation_channel),''); evidence text:=nullif(btrim(target_confirmation_evidence),'');
begin
 actor:=app_private.require_care_immediate_v2_admin(target_project_id);
 if target_confirmed_facts is not true or channel is null or channel not in ('phone','whatsapp','in_person')
  or evidence is null or char_length(evidence) not between 5 and 240
 then raise exception 'CARE_ATTESTED_CONFIRMATION_REQUIRED' using errcode='22023';end if;
 select * into q from public.marketplace_admin_whatsapp_quotes w where w.project_id=target_project_id and w.id=target_quote_id for update;
 if not found then raise exception 'WHATSAPP_QUOTE_NOT_FOUND' using errcode='P0002';end if;
 if not q.care_immediate_v2 then raise exception 'CARE_IMMEDIATE_V2_QUOTE_REQUIRED' using errcode='42501';end if;
 if q.quote_expires_at<=now() then raise exception 'WHATSAPP_QUOTE_EXPIRED' using errcode='22023';end if;
 if q.status='accepted' and q.accepted_by=actor and q.confirmation_channel=channel and q.confirmation_evidence=evidence
   and app_private.care_immediate_quote_confirmed(q) then return to_jsonb(q);end if;
 if q.status not in ('quoted','sent') then raise exception 'WHATSAPP_QUOTE_INVALID_TRANSITION' using errcode='22023';end if;
 -- Keep sent_at/sent_by and acceptance_excerpt unchanged. Evidence is the operator's
 -- own record of actual acceptance, not fabricated WhatsApp message or delivery.
 update public.marketplace_admin_whatsapp_quotes w set status='accepted',accepted_at=now(),accepted_by=actor,
  confirmation_channel=channel,confirmation_evidence=evidence,acceptance_facts=app_private.care_immediate_quote_facts(q)
 where w.project_id=target_project_id and w.id=q.id returning * into q;
 return to_jsonb(q);
end$fn$;
create function public.admin_supersede_marketplace_care_quote(
 target_project_id uuid,target_old_quote_id uuid,target_new_quote_id uuid,target_reason text)
returns jsonb language plpgsql security definer set search_path='' as $fn$
declare actor uuid; oldq public.marketplace_admin_whatsapp_quotes%rowtype; newq public.marketplace_admin_whatsapp_quotes%rowtype;
 reason text:=nullif(btrim(target_reason),'');
begin
 actor:=app_private.require_care_immediate_v2_admin(target_project_id);
 if target_old_quote_id is null or target_new_quote_id is null or target_old_quote_id=target_new_quote_id
   or reason is null or char_length(reason) not between 3 and 240 then raise exception 'CARE_SUPERSESSION_INVALID' using errcode='22023';end if;
 perform 1 from public.marketplace_admin_whatsapp_quotes w where w.project_id=target_project_id
   and w.id in (target_old_quote_id,target_new_quote_id) order by w.id for update;
 select * into oldq from public.marketplace_admin_whatsapp_quotes w where w.project_id=target_project_id and w.id=target_old_quote_id;
 select * into newq from public.marketplace_admin_whatsapp_quotes w where w.project_id=target_project_id and w.id=target_new_quote_id;
 if oldq.id is null or newq.id is null or oldq.customer_id<>newq.customer_id or not newq.care_immediate_v2
    or newq.prepared_by<>actor then raise exception 'CARE_SUPERSESSION_INVALID' using errcode='42501';end if;
 if oldq.status='superseded' and oldq.superseded_by_quote_id=newq.id and oldq.superseded_by=actor
   and oldq.superseded_reason=reason then return to_jsonb(oldq);end if;
 if oldq.status not in ('quoted','sent','accepted') or oldq.job_id is not null or newq.status<>'quoted' or newq.quote_expires_at<=now()
   or exists(select 1 from public.marketplace_admin_care_jobs cj where cj.project_id=target_project_id
      and cj.idempotency_key in(oldq.request_key,newq.request_key))
 then raise exception 'CARE_SUPERSESSION_INVALID' using errcode='22023';end if;
 update public.marketplace_admin_whatsapp_quotes w set status='superseded',superseded_at=now(),
  superseded_by=actor,superseded_by_quote_id=newq.id,superseded_reason=reason
 where w.project_id=target_project_id and w.id=oldq.id returning * into oldq;
 return to_jsonb(oldq);
end$fn$;
create function app_private.guard_care_immediate_v2_quote_job_link() returns trigger
language plpgsql set search_path='' as $fn$
begin
 if exists(select 1 from public.marketplace_admin_whatsapp_quotes q where q.project_id=new.project_id
  and q.request_key=new.idempotency_key and (q.care_immediate_v2 or q.status='superseded')
  and (q.status<>'published' or q.job_id is distinct from new.job_id))
 then raise exception 'CARE_IMMEDIATE_V2_ACCEPTANCE_REQUIRED' using errcode='42501';end if;
 return new;
end$fn$;
create trigger guard_care_immediate_v2_quote_job_link before insert on public.marketplace_admin_care_jobs
 for each row execute function app_private.guard_care_immediate_v2_quote_job_link();
-- Explicit drift guard for the six production definitions reviewed at main.
do $guard$ begin
 if md5(pg_get_functiondef('admin_confirm_marketplace_whatsapp_quote(uuid,uuid,text)'::regprocedure))<>'99a15c150d263ec389d28a42d15b9540' then raise exception 'CARE_IMMEDIATE_V2_DEPENDENCY_DRIFT: admin_confirm_marketplace_whatsapp_quote(uuid,uuid,text)';end if;
 if md5(pg_get_functiondef('admin_prepare_marketplace_care_manual_quote(uuid,uuid,uuid,uuid,numeric,text,text,numeric,text,text)'::regprocedure))<>'20ef80cbe360fe3ddb0ea1ceb7a939fe' then raise exception 'CARE_IMMEDIATE_V2_DEPENDENCY_DRIFT: admin_prepare_marketplace_care_manual_quote(uuid,uuid,uuid,uuid,numeric,text,text,numeric,text,text)';end if;
 if md5(pg_get_functiondef('admin_prepare_marketplace_whatsapp_quote(uuid,uuid,uuid,uuid,numeric,text,text,text)'::regprocedure))<>'8fed8e6636306b4a201f9e4653fd0b39' then raise exception 'CARE_IMMEDIATE_V2_DEPENDENCY_DRIFT: admin_prepare_marketplace_whatsapp_quote(uuid,uuid,uuid,uuid,numeric,text,text,text)';end if;
 if md5(pg_get_functiondef('admin_publish_marketplace_care_job(uuid,uuid,uuid,text,text,text,text,jsonb,jsonb,numeric,integer,numeric,text,numeric,text,uuid)'::regprocedure))<>'718db5fb4551492571cf8625e73e2744' then raise exception 'CARE_IMMEDIATE_V2_DEPENDENCY_DRIFT: admin_publish_marketplace_care_job(uuid,uuid,uuid,text,text,text,text,jsonb,jsonb,numeric,integer,numeric,text,numeric,text,uuid)';end if;
 if md5(pg_get_functiondef('admin_publish_marketplace_care_manual_job(uuid,uuid,uuid)'::regprocedure))<>'135efc60b9d51ea0a951ef9ec2114fb8' then raise exception 'CARE_IMMEDIATE_V2_DEPENDENCY_DRIFT: admin_publish_marketplace_care_manual_job(uuid,uuid,uuid)';end if;
 if md5(pg_get_functiondef('admin_publish_marketplace_whatsapp_accepted_job(uuid,uuid,uuid)'::regprocedure))<>'275c6c41a129d0e602e01620849cf81d' then raise exception 'CARE_IMMEDIATE_V2_DEPENDENCY_DRIFT: admin_publish_marketplace_whatsapp_accepted_job(uuid,uuid,uuid)';end if;
 if md5(pg_get_functiondef('admin_list_marketplace_whatsapp_quotes(uuid)'::regprocedure))<>'5bf8c72ef2461db7ee3c21bd22595c97' then raise exception 'CARE_IMMEDIATE_V2_DEPENDENCY_DRIFT: admin_list_marketplace_whatsapp_quotes(uuid)';end if;
 if md5(pg_get_functiondef('admin_mark_marketplace_whatsapp_quote_sent(uuid,uuid)'::regprocedure))<>'e6d3b1a6115086f787891a6f610d08dc' then raise exception 'CARE_IMMEDIATE_V2_DEPENDENCY_DRIFT: admin_mark_marketplace_whatsapp_quote_sent(uuid,uuid)';end if;
end $guard$;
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
  if v_quote.care_immediate_v2 then
    perform app_private.require_care_immediate_v2_admin(target_project_id);
  end if;
  if v_quote.quote_expires_at<=now() then
    raise exception 'WHATSAPP_QUOTE_EXPIRED' using errcode='22023';
  end if;
  if v_quote.status<>'sent' then
    raise exception 'WHATSAPP_QUOTE_MUST_BE_SENT_FIRST' using errcode='22023';
  end if;
  update public.marketplace_admin_whatsapp_quotes q
    set status='accepted',accepted_at=now(),accepted_by=v_actor,
      acceptance_excerpt=v_excerpt,
      confirmation_channel=case when v_quote.care_immediate_v2 then 'whatsapp' else null end,
      confirmation_evidence=case when v_quote.care_immediate_v2 then v_excerpt else null end,
      acceptance_facts=case when v_quote.care_immediate_v2 then app_private.care_immediate_quote_facts(v_quote) else null end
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
      and (not q.care_immediate_v2 or exists(select 1 from public.project_members m
        where m.project_id=target_project_id and m.user_id=auth.uid() and m.role in ('admin','owner')))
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
  if v_proof.care_immediate_v2 then
    perform app_private.require_care_immediate_v2_admin(target_project_id);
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
      or v_previous.care_immediate_v2 is distinct from v_proof.care_immediate_v2
      or v_previous.passenger_count is distinct from v_proof.passenger_count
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
    expected_price,cargo_weight_kg,notes,price_mode,platform_price,manual_reason,care_immediate_v2,passenger_count
  ) values(
    target_project_id,target_customer_id,target_request_key,v_actor,
    v_proof.service_code,v_proof.vehicle_category_code,v_origin,v_destination,
    v_proof.origin_point,v_proof.destination_point,v_proof.distance_km,
    v_proof.duration_seconds,target_manual_price,v_proof.cargo_weight_kg,v_notes,'manual',v_proof.recommended_price,v_reason,v_proof.care_immediate_v2,v_proof.passenger_count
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
  -- Same ordering as manual prepare/publish prevents competing claims for a key.
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(
    'care:publish:'||target_project_id::text||':'||target_request_key::text,0));
  select * into v_proof from public.marketplace_admin_care_verified_routes r
    where r.id=target_verified_route_id and r.project_id=target_project_id for update;
  if not found or v_proof.actor_user_id<>v_actor
    or v_proof.consumed_at is not null or v_proof.expires_at<=now()
    or round(v_proof.recommended_price,2)<>round(target_expected_price,2) then
    raise exception 'WHATSAPP_QUOTE_ROUTE_OR_PRICE_CHANGED' using errcode='42501';
  end if;
  if v_proof.care_immediate_v2 then
    perform app_private.require_care_immediate_v2_admin(target_project_id);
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
      or v_previous.care_immediate_v2 is distinct from v_proof.care_immediate_v2
      or v_previous.passenger_count is distinct from v_proof.passenger_count
      or v_previous.notes is distinct from v_notes
      or v_previous.cargo_weight_kg is distinct from v_proof.cargo_weight_kg then
      raise exception 'WHATSAPP_QUOTE_IDEMPOTENCY_CONFLICT' using errcode='22023';
    end if;
    return to_jsonb(v_previous);
  end if;
  if v_proof.care_immediate_v2 and exists(select 1 from public.marketplace_admin_care_jobs c
    where c.project_id=target_project_id and c.idempotency_key=target_request_key) then
    raise exception 'CARE_IDEMPOTENCY_REUSED' using errcode='22023';
  end if;
  insert into public.marketplace_admin_whatsapp_quotes(
    project_id,customer_id,request_key,prepared_by,
    service_code,vehicle_category_code,origin_text,destination_text,
    origin_point,destination_point,distance_km,duration_seconds,
    expected_price,cargo_weight_kg,notes,care_immediate_v2,passenger_count
  ) values(
    target_project_id,target_customer_id,target_request_key,v_actor,
    v_proof.service_code,v_proof.vehicle_category_code,v_origin,v_destination,
    v_proof.origin_point,v_proof.destination_point,v_proof.distance_km,
    v_proof.duration_seconds,v_proof.recommended_price,v_proof.cargo_weight_kg,v_notes,v_proof.care_immediate_v2,v_proof.passenger_count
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
  v_quote public.marketplace_admin_whatsapp_quotes%rowtype;
  v_care_v2 boolean:=false;
  v_passengers integer;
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
  -- Pre-read only to construct the idempotency digest. The proof is locked,
  -- revalidated and matched to the accepted quote below before any creation.
  select r.care_immediate_v2,r.passenger_count into v_care_v2,v_passengers
  from public.marketplace_admin_care_verified_routes r
  where r.project_id=target_project_id and r.id=target_verified_route_id;
  v_care_v2:=coalesce(v_care_v2,false);
  v_passengers:=case when v_service='passenger' then coalesce(v_passengers,1) else null end;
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
  if v_care_v2 then
    v_payload:=v_payload||jsonb_build_object('care_immediate_v2',true,'passenger_count',v_passengers);
  end if;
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
    or v_proof.care_immediate_v2 is distinct from v_care_v2
    or (v_care_v2 and v_proof.passenger_count is distinct from v_passengers)
    or v_proof.cargo_weight_kg is distinct from
       (case when v_service='cargo' then target_cargo_weight_kg else null end)
  then
    raise exception 'CARE_VERIFIED_ROUTE_MISMATCH' using errcode='42501';
  end if;
  if v_care_v2 then
    perform app_private.require_care_immediate_v2_admin(target_project_id);
    select * into v_quote from public.marketplace_admin_whatsapp_quotes q
      where q.project_id=target_project_id and q.request_key=target_idempotency_key for update;
    if not found or not v_quote.care_immediate_v2 or v_quote.price_mode<>'platform'
      or not app_private.care_immediate_quote_confirmed(v_quote) or v_quote.quote_expires_at<=now()
      or v_quote.customer_id<>target_customer_id or v_quote.service_code<>v_service
      or v_quote.vehicle_category_code<>v_category or v_quote.passenger_count is distinct from v_proof.passenger_count
      or v_quote.origin_text<>v_origin or v_quote.destination_text<>v_destination
      or v_quote.origin_point<>v_proof.origin_point or v_quote.destination_point<>v_proof.destination_point
      or v_quote.notes is distinct from v_notes or v_quote.cargo_weight_kg is distinct from v_proof.cargo_weight_kg
      or round(v_quote.expected_price,2)<>round(target_expected_price,2)
      or target_contact_preference is distinct from (case when v_quote.confirmation_channel in ('phone','in_person') then 'phone' else 'whatsapp' end)
    then raise exception 'CARE_IMMEDIATE_V2_ACCEPTANCE_REQUIRED' using errcode='42501'; end if;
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
    v_passengers,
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
  if v_care_v2 then
    update public.marketplace_admin_whatsapp_quotes q set status='published',published_at=now(),job_id=v_create.job_id
      where q.project_id=target_project_id and q.id=v_quote.id;
  end if;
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
  if v_quote.care_immediate_v2 then perform app_private.require_care_immediate_v2_admin(target_project_id);end if;
  if not app_private.care_immediate_quote_confirmed(v_quote)
    or v_quote.accepted_by is null
    or (not v_quote.care_immediate_v2 and nullif(btrim(v_quote.acceptance_excerpt),'') is null) then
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
    or v_proof.care_immediate_v2 is distinct from v_quote.care_immediate_v2
    or v_proof.passenger_count is distinct from v_quote.passenger_count
    or v_proof.cargo_weight_kg is distinct from v_quote.cargo_weight_kg
    or round(v_proof.recommended_price,2)<>round(v_quote.platform_price,2) then
    raise exception 'WHATSAPP_QUOTE_ROUTE_OR_PRICE_CHANGED' using errcode='42501';
  end if;

  v_details:=jsonb_build_object(
    'estimated_distance_km',v_proof.distance_km,'distance_source','provider','stop_count',0,
    'route_origin',v_proof.origin_point,'route_destination',v_proof.destination_point,
    'route_duration_seconds',v_proof.duration_seconds,'booking_channel','admin_customer_care',
    'contact_preference',case when v_quote.care_immediate_v2 and v_quote.confirmation_channel in ('phone','in_person') then 'phone' else 'whatsapp' end,'booked_by_user_id',v_actor);
  -- Sigue el contrato de Asistencia existente (inmediata, sin paradas geolocalizadas).
  -- Se cotiza oficialmente y se crea el snapshot de comisión por el contrato común.
  v_token:=encode(extensions.gen_random_bytes(32),'hex');
  v_token_hash:=encode(extensions.digest(convert_to(v_token,'UTF8'),'sha256'),'hex');
  insert into public.marketplace_customer_sessions(project_id,customer_id,token_hash,start_idempotency_key,expires_at)
  values(target_project_id,v_quote.customer_id,v_token_hash,gen_random_uuid(),now()+interval '2 minutes')
  returning id into v_session_id;
  select * into v_create from public.create_marketplace_customer_request_v2(
    v_session_id,v_token,v_quote.service_code,v_quote.origin_text,v_quote.destination_text,null::timestamptz,
    case when v_quote.service_code='passenger' then coalesce(v_quote.passenger_count,1) else null end,
    case when v_quote.service_code='cargo' then v_quote.cargo_weight_kg else null end,
    null::numeric,null::numeric,null::numeric,null::numeric,
    null::text,v_quote.notes,v_details,v_quote.vehicle_category_code,gen_random_uuid());
  if not found or v_create.job_id is null then raise exception 'CARE_REQUEST_CREATION_FAILED'; end if;
  if round(v_create.recommended_price,2)<>round(v_quote.platform_price,2) then
    raise exception 'CARE_PRICE_CHANGED' using errcode='22023';
  end if;
  v_price_quote:=app_private.calculate_marketplace_customer_quote_smart_v1(
    target_project_id,v_quote.service_code,v_quote.vehicle_category_code,
    case when v_quote.service_code='passenger' then coalesce(v_quote.passenger_count,1) else null end,null::timestamptz,v_details);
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
      'price_warning_required',false,'price_warning_acknowledged',v_job.price_warning_acknowledged)
      ||case when v_quote.care_immediate_v2 then jsonb_build_object('passenger_count',v_quote.passenger_count,'confirmation_channel',v_quote.confirmation_channel,'confirmation_actor',v_quote.accepted_by,'confirmation_at',v_quote.accepted_at) else '{}'::jsonb end);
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
  v_digest:=encode(extensions.digest(convert_to((jsonb_build_object('manual_quote_id',v_quote.id,
    'expected_price',v_quote.expected_price,'platform_price',v_quote.platform_price,
    'manual_reason',v_quote.manual_reason)||case when v_quote.care_immediate_v2 then jsonb_build_object('passenger_count',v_quote.passenger_count,'acceptance_facts',v_quote.acceptance_facts) else '{}'::jsonb end)::text,'UTF8'),'sha256'),'hex');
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
    where q.project_id=target_project_id and q.id=target_quote_id;
  if not found then raise exception 'WHATSAPP_QUOTE_NOT_FOUND' using errcode='P0002'; end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(
    'care:publish:'||target_project_id::text||':'||v_quote.request_key::text,0));
  select * into strict v_quote from public.marketplace_admin_whatsapp_quotes q
    where q.project_id=target_project_id and q.id=target_quote_id for update;
  if v_quote.care_immediate_v2 then perform app_private.require_marketplace_care_manual_admin(target_project_id);end if;
  if v_quote.price_mode='manual' then
    raise exception 'CARE_MANUAL_PRICE_REQUIRES_ADMIN_PUBLICATION' using errcode='42501';
  end if;
  if v_quote.status='published' and v_quote.job_id is not null then
    return jsonb_build_object('job_id',v_quote.job_id,'customer_id',v_quote.customer_id,
      'status','published','repeated',true);
  end if;
  if v_quote.care_immediate_v2 then perform app_private.require_care_immediate_v2_admin(target_project_id);end if;
  if not app_private.care_immediate_quote_confirmed(v_quote) then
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
    or v_proof.care_immediate_v2 is distinct from v_quote.care_immediate_v2
    or v_proof.passenger_count is distinct from v_quote.passenger_count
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
    case when v_quote.care_immediate_v2 and v_quote.confirmation_channel in ('phone','in_person') then 'phone' else 'whatsapp' end,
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
  if v_quote.care_immediate_v2 then perform app_private.require_care_immediate_v2_admin(target_project_id);end if;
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

create function public.admin_prepare_marketplace_care_corrected_quote(
 target_project_id uuid,target_customer_id uuid,target_request_key uuid,target_verified_route_id uuid,
 target_expected_price numeric,target_origin_text text,target_destination_text text,target_notes text,
 target_old_quote_id uuid,target_price_mode text,target_manual_price numeric,target_manual_reason text,target_reason text)
returns jsonb language plpgsql security definer set search_path='' as $fn$
declare q jsonb; actor uuid;
begin
 actor:=app_private.require_care_immediate_v2_admin(target_project_id);
 if target_old_quote_id is null or target_price_mode not in ('platform','manual') or target_price_mode is null
  or (target_price_mode='platform' and (target_manual_price is not null or target_manual_reason is not null))
 then raise exception 'CARE_SUPERSESSION_INVALID' using errcode='22023';end if;
 if not exists(select 1 from public.marketplace_admin_care_verified_routes r
  where r.project_id=target_project_id and r.id=target_verified_route_id and r.care_immediate_v2 and r.actor_user_id=actor)
 then raise exception 'CARE_IMMEDIATE_V2_QUOTE_REQUIRED' using errcode='42501';end if;
 if target_price_mode='manual' then
   q:=public.admin_prepare_marketplace_care_manual_quote(target_project_id,target_customer_id,target_request_key,target_verified_route_id,
     target_expected_price,target_origin_text,target_destination_text,target_manual_price,target_manual_reason,target_notes);
 else
   q:=public.admin_prepare_marketplace_whatsapp_quote(target_project_id,target_customer_id,target_request_key,target_verified_route_id,
     target_expected_price,target_origin_text,target_destination_text,target_notes);
 end if;
 if not coalesce((q->>'care_immediate_v2')::boolean,false) then raise exception 'CARE_IMMEDIATE_V2_QUOTE_REQUIRED' using errcode='42501';end if;
 perform public.admin_supersede_marketplace_care_quote(target_project_id,target_old_quote_id,(q->>'id')::uuid,target_reason);
 return q;
end$fn$;
revoke all on function app_private.require_care_immediate_v2_admin(uuid),app_private.care_immediate_quote_facts(public.marketplace_admin_whatsapp_quotes),
 app_private.care_immediate_quote_confirmed(public.marketplace_admin_whatsapp_quotes),app_private.guard_care_immediate_v2_quote_job_link()
 from public,anon,authenticated;
revoke all on function public.admin_marketplace_care_attested_confirmation_ready(uuid),
 public.admin_confirm_marketplace_care_quote_attested(uuid,uuid,text,text,boolean),
 public.admin_supersede_marketplace_care_quote(uuid,uuid,uuid,text),
 public.admin_prepare_marketplace_care_corrected_quote(uuid,uuid,uuid,uuid,numeric,text,text,text,uuid,text,numeric,text,text) from public,anon,authenticated;
grant execute on function public.admin_marketplace_care_attested_confirmation_ready(uuid),
 public.admin_confirm_marketplace_care_quote_attested(uuid,uuid,text,text,boolean),
 public.admin_prepare_marketplace_care_corrected_quote(uuid,uuid,uuid,uuid,numeric,text,text,text,uuid,text,numeric,text,text) to authenticated;
commit;
