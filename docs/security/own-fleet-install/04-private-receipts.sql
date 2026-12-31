-- SOURCE-ONLY canonical installation bundle. No grants or data activation.
BEGIN;

-- BEGIN SOURCE tuktuk-company-own-fleet-receipt-media-candidate.sql SHA256 49423080de720a21930aef771c549bb82b80030ed720fec0859109137ae70c08
-- SOURCE CANDIDATE ONLY. Apply only after separate activation approval.
-- Private bucket; trusted gateway verifies identity, normalized bytes and exact Storage object.
create table app_private.tuktuk_own_fleet_receipt_intents_v1(
 id uuid primary key default gen_random_uuid(),execution_id uuid not null references app_private.tuktuk_own_fleet_execution_days_v1(id),
 stop_ordinal integer not null check(stop_ordinal between 1 and 50),parcel_key text not null,
 driver_id uuid not null references auth.users(id),request_key uuid not null,created_at timestamptz not null,expires_at timestamptz not null,
 unique(execution_id,request_key),check(expires_at=created_at+interval '30 minutes')
);
create table app_private.tuktuk_own_fleet_receipt_assets_v1(
 intent_id uuid not null references app_private.tuktuk_own_fleet_receipt_intents_v1(id),
 kind text not null check(kind in ('signature','photo')),object_id uuid not null unique,path text not null unique,
 mime_type text not null,byte_size integer not null,sha256 bytea not null check(octet_length(sha256)=32),verified_at timestamptz not null,
 primary key(intent_id,kind), check((kind='signature' and mime_type='image/png' and byte_size between 1 and 1048576) or (kind='photo' and mime_type='image/jpeg' and byte_size between 1 and 5242880))
);
alter table app_private.tuktuk_own_fleet_receipt_intents_v1 enable row level security;
alter table app_private.tuktuk_own_fleet_receipt_assets_v1 enable row level security;
revoke all on app_private.tuktuk_own_fleet_receipt_intents_v1,app_private.tuktuk_own_fleet_receipt_assets_v1 from public,anon,authenticated,service_role;
create trigger own_fleet_intent_immutable before update or delete on app_private.tuktuk_own_fleet_receipt_intents_v1 for each row execute function app_private.tuktuk_own_fleet_immutable_v1();
create trigger own_fleet_asset_immutable before update or delete on app_private.tuktuk_own_fleet_receipt_assets_v1 for each row execute function app_private.tuktuk_own_fleet_immutable_v1();
-- Defense in depth: direct client reads, writes and signed URL creation are denied
-- regardless of permissive policies already governing driver media.
create policy own_fleet_media_no_direct_client_v1 on storage.objects as restrictive for all to anon,authenticated
 using (not(bucket_id='marketplace-media' and name like 'own-fleet/%'))
 with check (not(bucket_id='marketplace-media' and name like 'own-fleet/%'));
create function app_private.tuktuk_own_fleet_receipt_actor_allowed_v1(p_project uuid,p_org uuid,p_driver uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select p_driver is not null
 and app_private.tuktuk_own_fleet_active_driver_v1(p_project,p_org,p_driver)
 and exists(select 1 from app_private.tuktuk_logistics_orgs_v1 o join app_private.tuktuk_own_fleet_entitlements_v1 e on e.org_id=o.id and e.project_id=o.project_id where o.id=p_org and o.project_id=p_project and o.active and e.enabled)
$$;
create function app_private.tuktuk_own_fleet_record_outcome_core_v2(p_actor uuid,p_execution uuid,p_stop integer,p_key uuid,p_disposition text,p_reason text,p_note text,p_receipt uuid,p_corrects uuid,p_confirmed boolean)
returns uuid language plpgsql security definer set search_path='' as $$
declare d app_private.tuktuk_own_fleet_execution_days_v1%rowtype;old app_private.tuktuk_own_fleet_stop_outcomes_v1%rowtype;
 current_event record;next_stop integer;note_text text:=nullif(btrim(p_note),'');result uuid;
begin
 if p_key is null or p_stop is null or p_stop not between 1 and 50 or p_confirmed is distinct from true or length(note_text)>250 then raise exception 'OWN_FLEET_OUTCOME_INVALID' using errcode='22023';end if;
 select * into d from app_private.tuktuk_own_fleet_execution_days_v1 where id=p_execution and driver_id=p_actor for update;
 if not found or not app_private.tuktuk_own_fleet_receipt_actor_allowed_v1(d.project_id,d.org_id,d.driver_id) then raise exception 'OWN_FLEET_DAY_FORBIDDEN' using errcode='42501';end if;
 select * into old from app_private.tuktuk_own_fleet_stop_outcomes_v1 where execution_id=d.id and request_key=p_key;
 if found then
 if (old.stop_ordinal,old.disposition,old.reason,old.note,old.receipt_id,old.previous_event_id,old.actor_id) is distinct from (p_stop,p_disposition,p_reason,note_text,p_receipt,p_corrects,d.driver_id) then raise exception 'OWN_FLEET_OUTCOME_KEY_CONFLICT' using errcode='22023';end if;return old.id;end if;
 if exists(select 1 from app_private.tuktuk_own_fleet_day_closures_v1 where execution_id=d.id) or not exists(select 1 from app_private.tuktuk_own_fleet_active_occupancies_v1 where id=d.occupancy_id and released_at is null) then raise exception 'OWN_FLEET_DAY_CLOSED' using errcode='22023';end if;
 select * into current_event from app_private.tuktuk_own_fleet_day_outcomes_core_v1(d.id) x where x.stop_ordinal=p_stop;
 if not found then raise exception 'OWN_FLEET_OUTCOME_INVALID' using errcode='22023';end if;
 if p_corrects is null then
 select min(x.stop_ordinal) into next_stop from app_private.tuktuk_own_fleet_day_outcomes_core_v1(d.id) x where x.disposition='pending';
 if p_stop is distinct from next_stop or current_event.disposition<>'pending' then raise exception 'OWN_FLEET_STOP_ORDER' using errcode='22023';end if;
 else
 if current_event.event_id is distinct from p_corrects or current_event.disposition<>'delivered' or p_disposition not in ('incident','not_performed') or note_text is null then raise exception 'OWN_FLEET_CORRECTION_INVALID' using errcode='22023';end if;
 end if;
 if p_disposition='delivered' then
 if p_reason is not null or p_corrects is not null or not exists(select 1 from app_private.tuktuk_own_fleet_verified_receipts_v1 r where r.id=p_receipt and r.execution_id=d.id and r.stop_ordinal=p_stop and r.parcel_key=current_event.parcel_key and r.driver_id=d.driver_id) then raise exception 'OWN_FLEET_RECEIPT_REQUIRED' using errcode='22023';end if;
 elsif p_disposition='incident' then
 if p_receipt is not null or p_reason is null or p_reason not in ('client_absent','client_refused','address_wrong','vehicle_issue','other') or (p_reason='other' and note_text is null) then raise exception 'OWN_FLEET_OUTCOME_INVALID' using errcode='22023';end if;
 elsif p_disposition='not_performed' then
 if p_receipt is not null or p_reason is distinct from 'not_performed' or note_text is null then raise exception 'OWN_FLEET_OUTCOME_INVALID' using errcode='22023';end if;
 else raise exception 'OWN_FLEET_OUTCOME_INVALID' using errcode='22023';end if;
 insert into app_private.tuktuk_own_fleet_stop_outcomes_v1(execution_id,draft_id,route_ordinal,stop_ordinal,parcel_key,request_key,actor_id,disposition,reason,note,source,previous_event_id,receipt_id)
 values(d.id,d.draft_id,d.route_ordinal,p_stop,current_event.parcel_key,p_key,d.driver_id,p_disposition,p_reason,note_text,case when p_corrects is null then 'driver' else 'correction' end,p_corrects,p_receipt)
 returning id into result;
 return result;
end $$;

-- Existing driver RPC remains available for incident/correction only. The
-- trusted finalizer is the only ingress that can mark a new stop delivered.
create or replace function app_private.tuktuk_own_fleet_record_outcome_v1(p_execution uuid,p_stop integer,p_key uuid,p_disposition text,p_reason text,p_note text,p_receipt uuid,p_corrects uuid,p_confirmed boolean)
returns uuid language plpgsql security definer set search_path='' as $$
begin
 if p_disposition='delivered' then raise exception 'OWN_FLEET_TRUSTED_RECEIPT_REQUIRED' using errcode='22023';end if;
 return app_private.tuktuk_own_fleet_record_outcome_core_v2(app_private.tuktuk_company_actor(),p_execution,p_stop,p_key,p_disposition,p_reason,p_note,p_receipt,p_corrects,p_confirmed);
end $$;
create function app_private.tuktuk_own_fleet_media_path_v1(p_execution uuid,p_stop integer,p_key uuid,p_kind text)
returns text language sql immutable set search_path='' as $$
 select 'own-fleet/'||p_execution||'/'||p_stop||'/'||p_key||'/'||case p_kind when 'signature' then 'signature.png' when 'photo' then 'photo.jpg' end
$$;
-- Lock the same execution row as outcome/correction/close. This prevents
-- prepare or finalize crossing a closure and creating an extra delivery.
create function app_private.tuktuk_own_fleet_media_day_lock_v1(p_actor uuid,p_execution uuid)
returns app_private.tuktuk_own_fleet_execution_days_v1 language plpgsql security definer set search_path='' as $$
declare d app_private.tuktuk_own_fleet_execution_days_v1%rowtype;
begin
 select * into d from app_private.tuktuk_own_fleet_execution_days_v1 where id=p_execution and driver_id=p_actor for update;
 if not found or not app_private.tuktuk_own_fleet_receipt_actor_allowed_v1(d.project_id,d.org_id,p_actor) then raise exception 'OWN_FLEET_MEDIA_FORBIDDEN' using errcode='42501';end if;
 return d;
end $$;
create function app_private.tuktuk_own_fleet_media_open_stop_v1(p_execution uuid,p_stop integer)
returns text language plpgsql security definer set search_path='' as $$
declare parcel text;
begin
 if exists(select 1 from app_private.tuktuk_own_fleet_day_closures_v1 where execution_id=p_execution) or not exists(select 1 from app_private.tuktuk_own_fleet_execution_days_v1 d join app_private.tuktuk_own_fleet_active_occupancies_v1 o on o.id=d.occupancy_id where d.id=p_execution and o.released_at is null) then raise exception 'OWN_FLEET_DAY_CLOSED' using errcode='22023';end if;
 select x.parcel_key into parcel from app_private.tuktuk_own_fleet_day_outcomes_core_v1(p_execution) x where x.disposition='pending' order by x.stop_ordinal limit 1;
 if not found or not exists(select 1 from app_private.tuktuk_own_fleet_day_outcomes_core_v1(p_execution) x where x.stop_ordinal=p_stop and x.disposition='pending' and x.parcel_key=parcel) then raise exception 'OWN_FLEET_STOP_ORDER' using errcode='22023';end if;
 return parcel;
end $$;
create function app_private.tuktuk_own_fleet_media_prepare_v1(p_actor uuid,p_execution uuid,p_stop integer,p_request uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare d app_private.tuktuk_own_fleet_execution_days_v1%rowtype;i app_private.tuktuk_own_fleet_receipt_intents_v1%rowtype;parcel text;now_at timestamptz:=clock_timestamp();
begin
 if p_request is null or p_stop is null or p_stop not between 1 and 50 then raise exception 'OWN_FLEET_MEDIA_INVALID' using errcode='22023';end if;
 d:=app_private.tuktuk_own_fleet_media_day_lock_v1(p_actor,p_execution);
 parcel:=app_private.tuktuk_own_fleet_media_open_stop_v1(d.id,p_stop);
 select * into i from app_private.tuktuk_own_fleet_receipt_intents_v1 where execution_id=d.id and request_key=p_request;
 if found then
 if i.stop_ordinal<>p_stop or i.driver_id<>p_actor or i.parcel_key<>parcel or i.expires_at<=now_at then raise exception 'OWN_FLEET_MEDIA_CONFLICT' using errcode='22023';end if;
 else
 if (select count(*) from app_private.tuktuk_own_fleet_receipt_intents_v1 where execution_id=d.id and stop_ordinal=p_stop)>=5 or exists(select 1 from app_private.tuktuk_own_fleet_stop_outcomes_v1 where execution_id=d.id and request_key=p_request) then raise exception 'OWN_FLEET_MEDIA_CONFLICT' using errcode='22023';end if;
 insert into app_private.tuktuk_own_fleet_receipt_intents_v1(execution_id,stop_ordinal,parcel_key,driver_id,request_key,created_at,expires_at) values(d.id,p_stop,parcel,p_actor,p_request,now_at,now_at+interval '30 minutes') returning * into i;
 end if;
 return jsonb_build_object('intent_id',i.id,'expires_at',i.expires_at,'bucket','marketplace-media','signature_path',app_private.tuktuk_own_fleet_media_path_v1(d.id,p_stop,p_request,'signature'),'photo_path',app_private.tuktuk_own_fleet_media_path_v1(d.id,p_stop,p_request,'photo'));
end $$;
create function app_private.tuktuk_own_fleet_storage_matches_v1(p_object uuid,p_path text,p_mime text,p_size integer)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from storage.objects o join storage.buckets b on b.id=o.bucket_id where o.id=p_object and o.bucket_id='marketplace-media' and b.public is false and o.name=p_path and o.metadata->>'mimetype'=p_mime and o.metadata->>'size'=p_size::text)
$$;
create function app_private.tuktuk_own_fleet_media_verify_v1(p_actor uuid,p_intent uuid,p_kind text,p_object uuid,p_mime text,p_size integer,p_sha text)
returns boolean language plpgsql security definer set search_path='' as $$
declare i app_private.tuktuk_own_fleet_receipt_intents_v1%rowtype;d app_private.tuktuk_own_fleet_execution_days_v1%rowtype;a app_private.tuktuk_own_fleet_receipt_assets_v1%rowtype;path_text text;digest_bytes bytea;
begin
 if p_kind is null or p_kind not in ('signature','photo') or p_object is null or p_mime is null or p_size is null or p_size<=0 or p_sha is null or p_sha!~'^[0-9a-f]{64}$' or (p_kind='signature' and (p_mime<>'image/png' or p_size>1048576)) or (p_kind='photo' and (p_mime<>'image/jpeg' or p_size>5242880)) then raise exception 'OWN_FLEET_MEDIA_INVALID' using errcode='22023';end if;
 select * into i from app_private.tuktuk_own_fleet_receipt_intents_v1 where id=p_intent and driver_id=p_actor;
 if not found then raise exception 'OWN_FLEET_MEDIA_FORBIDDEN' using errcode='42501';end if;
 d:=app_private.tuktuk_own_fleet_media_day_lock_v1(p_actor,i.execution_id);
 if i.expires_at<=clock_timestamp() or app_private.tuktuk_own_fleet_media_open_stop_v1(d.id,i.stop_ordinal)<>i.parcel_key then raise exception 'OWN_FLEET_MEDIA_CONFLICT' using errcode='22023';end if;
 path_text:=app_private.tuktuk_own_fleet_media_path_v1(d.id,i.stop_ordinal,i.request_key,p_kind);
 digest_bytes:=decode(p_sha,'hex');
 if not app_private.tuktuk_own_fleet_storage_matches_v1(p_object,path_text,p_mime,p_size) then raise exception 'OWN_FLEET_MEDIA_OBJECT_MISMATCH' using errcode='22023';end if;
 select * into a from app_private.tuktuk_own_fleet_receipt_assets_v1 where intent_id=i.id and kind=p_kind;
 if found then
 if (a.object_id,a.path,a.mime_type,a.byte_size,a.sha256) is distinct from (p_object,path_text,p_mime,p_size,digest_bytes) then raise exception 'OWN_FLEET_MEDIA_CONFLICT' using errcode='22023';end if;
 else
 insert into app_private.tuktuk_own_fleet_receipt_assets_v1(intent_id,kind,object_id,path,mime_type,byte_size,sha256,verified_at) values(i.id,p_kind,p_object,path_text,p_mime,p_size,digest_bytes,clock_timestamp());
 end if;
 return true;
end $$;
create function app_private.tuktuk_own_fleet_media_inspect_v1(p_actor uuid,p_execution uuid,p_stop integer,p_request uuid,p_intent uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare i app_private.tuktuk_own_fleet_receipt_intents_v1%rowtype;d app_private.tuktuk_own_fleet_execution_days_v1%rowtype;result jsonb;existing uuid;
begin
 d:=app_private.tuktuk_own_fleet_media_day_lock_v1(p_actor,p_execution);
 select * into i from app_private.tuktuk_own_fleet_receipt_intents_v1 where id=p_intent and driver_id=p_actor and execution_id=d.id and stop_ordinal=p_stop and request_key=p_request;
 if not found then raise exception 'OWN_FLEET_MEDIA_FORBIDDEN' using errcode='42501';end if;
 select id into existing from app_private.tuktuk_own_fleet_verified_receipts_v1 where execution_id=d.id and request_key=p_request and stop_ordinal=p_stop and driver_id=p_actor;
 if existing is null and (i.expires_at<=clock_timestamp() or app_private.tuktuk_own_fleet_media_open_stop_v1(d.id,p_stop)<>i.parcel_key) then raise exception 'OWN_FLEET_MEDIA_CONFLICT' using errcode='22023';end if;
 if (select count(*) from app_private.tuktuk_own_fleet_receipt_assets_v1 a where a.intent_id=i.id and app_private.tuktuk_own_fleet_storage_matches_v1(a.object_id,a.path,a.mime_type,a.byte_size))<>2 then raise exception 'OWN_FLEET_MEDIA_INCOMPLETE' using errcode='22023';end if;
 select jsonb_object_agg(kind,jsonb_build_object('bucket','marketplace-media','path',path,'object_id',object_id,'mime_type',mime_type,'byte_size',byte_size,'sha256',encode(sha256,'hex'))) into result from app_private.tuktuk_own_fleet_receipt_assets_v1 where intent_id=i.id;
 return result;
end $$;
create function app_private.tuktuk_own_fleet_media_finalize_v1(p_actor uuid,p_execution uuid,p_stop integer,p_request uuid,p_intent uuid,p_name text,p_signature_sha text,p_photo_sha text,p_confirmed boolean)
returns jsonb language plpgsql security definer set search_path='' as $$
declare i app_private.tuktuk_own_fleet_receipt_intents_v1%rowtype;d app_private.tuktuk_own_fleet_execution_days_v1%rowtype;r app_private.tuktuk_own_fleet_verified_receipts_v1%rowtype;assets jsonb;name_text text:=nullif(btrim(p_name),'');event_id uuid;
begin
 if p_confirmed is distinct from true or name_text is null or length(name_text)>120 then raise exception 'OWN_FLEET_MEDIA_INVALID' using errcode='22023';end if;
 assets:=app_private.tuktuk_own_fleet_media_inspect_v1(p_actor,p_execution,p_stop,p_request,p_intent);
 if assets->'signature'->>'sha256' is distinct from p_signature_sha or assets->'photo'->>'sha256' is distinct from p_photo_sha then raise exception 'OWN_FLEET_MEDIA_OBJECT_MISMATCH' using errcode='22023';end if;
 select * into i from app_private.tuktuk_own_fleet_receipt_intents_v1 where id=p_intent;
 select * into r from app_private.tuktuk_own_fleet_verified_receipts_v1 where execution_id=p_execution and request_key=p_request;
 if found then
 if (r.stop_ordinal,r.driver_id,r.receiver_name,r.parcel_key) is distinct from (p_stop,p_actor,name_text,i.parcel_key) then raise exception 'OWN_FLEET_MEDIA_CONFLICT' using errcode='22023';end if;
 else
 insert into app_private.tuktuk_own_fleet_verified_receipts_v1(execution_id,stop_ordinal,parcel_key,driver_id,request_key,receiver_name,signature_object,photo_object,signature_sha256,photo_sha256,verified_at)
 values(p_execution,p_stop,i.parcel_key,p_actor,p_request,name_text,assets->'signature'->>'path',assets->'photo'->>'path',decode(p_signature_sha,'hex'),decode(p_photo_sha,'hex'),clock_timestamp()) returning * into r;
 end if;
 event_id:=app_private.tuktuk_own_fleet_record_outcome_core_v2(p_actor,p_execution,p_stop,p_request,'delivered',null,null,r.id,null,true);
 return jsonb_build_object('receipt_id',r.id,'event_id',event_id);
end $$;
create function public.service_tuktuk_fleet_media_prepare_v1(p_actor uuid,p_execution uuid,p_stop integer,p_request uuid) returns jsonb language sql security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_media_prepare_v1(p_actor,p_execution,p_stop,p_request)$$;
create function public.service_tuktuk_fleet_media_verify_v1(p_actor uuid,p_intent uuid,p_kind text,p_object uuid,p_mime text,p_size integer,p_sha text) returns boolean language sql security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_media_verify_v1(p_actor,p_intent,p_kind,p_object,p_mime,p_size,p_sha)$$;
create function public.service_tuktuk_fleet_media_inspect_v1(p_actor uuid,p_execution uuid,p_stop integer,p_request uuid,p_intent uuid) returns jsonb language sql security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_media_inspect_v1(p_actor,p_execution,p_stop,p_request,p_intent)$$;
create function public.service_tuktuk_fleet_media_finalize_v1(p_actor uuid,p_execution uuid,p_stop integer,p_request uuid,p_intent uuid,p_name text,p_signature_sha text,p_photo_sha text,p_confirmed boolean) returns jsonb language sql security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_media_finalize_v1(p_actor,p_execution,p_stop,p_request,p_intent,p_name,p_signature_sha,p_photo_sha,p_confirmed)$$;
revoke all on function app_private.tuktuk_own_fleet_receipt_actor_allowed_v1(uuid,uuid,uuid),
app_private.tuktuk_own_fleet_record_outcome_core_v2(uuid,uuid,integer,uuid,text,text,text,uuid,uuid,boolean),
app_private.tuktuk_own_fleet_media_path_v1(uuid,integer,uuid,text),
app_private.tuktuk_own_fleet_media_day_lock_v1(uuid,uuid),
app_private.tuktuk_own_fleet_media_open_stop_v1(uuid,integer),
app_private.tuktuk_own_fleet_storage_matches_v1(uuid,text,text,integer),
app_private.tuktuk_own_fleet_media_prepare_v1(uuid,uuid,integer,uuid),
public.service_tuktuk_fleet_media_prepare_v1(uuid,uuid,integer,uuid),
app_private.tuktuk_own_fleet_media_verify_v1(uuid,uuid,text,uuid,text,integer,text),
public.service_tuktuk_fleet_media_verify_v1(uuid,uuid,text,uuid,text,integer,text),
app_private.tuktuk_own_fleet_media_inspect_v1(uuid,uuid,integer,uuid,uuid),
public.service_tuktuk_fleet_media_inspect_v1(uuid,uuid,integer,uuid,uuid),
app_private.tuktuk_own_fleet_media_finalize_v1(uuid,uuid,integer,uuid,uuid,text,text,text,boolean),
public.service_tuktuk_fleet_media_finalize_v1(uuid,uuid,integer,uuid,uuid,text,text,text,boolean) from public,anon,authenticated,service_role;
-- END SOURCE tuktuk-company-own-fleet-receipt-media-candidate.sql

-- BEGIN SOURCE tuktuk-company-own-fleet-receipt-read-candidate.sql SHA256 5c7801d35290a05f9495fe88d881468e5c57bee3e43824ce0216b2c662e64624
-- SOURCE ONLY. Read delivery evidence for the current delivered event.
-- A corrected/not-performed stop returns no receipt; immutable audit remains internal.
create function app_private.tuktuk_own_fleet_media_reader_allowed_v1(p_project uuid,p_org uuid,p_actor uuid,p_driver uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select (p_actor=p_driver and app_private.tuktuk_own_fleet_receipt_actor_allowed_v1(p_project,p_org,p_actor))
 or exists(select 1 from app_private.tuktuk_logistics_orgs_v1 o
 join public.projects p on p.id=o.project_id and p.slug='tuktuk-control'
 join app_private.tuktuk_own_fleet_entitlements_v1 e on e.org_id=o.id and e.project_id=o.project_id and e.enabled
 join app_private.tuktuk_own_fleet_staff_v1 s on s.org_id=o.id and s.project_id=o.project_id and s.status='active' and s.role in ('manager','dispatcher')
 join auth.users u on u.id=s.user_id
 where o.id=p_org and o.project_id=p_project and o.active and s.user_id=p_actor and s.user_id<>p.owner_id
 and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=now()
 and not exists(select 1 from public.project_members m where m.project_id=o.project_id and m.user_id=s.user_id))
$$;
create function app_private.tuktuk_own_fleet_media_read_current_v1(p_actor uuid,p_execution uuid,p_stop integer,p_kind text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare d app_private.tuktuk_own_fleet_execution_days_v1%rowtype;r app_private.tuktuk_own_fleet_verified_receipts_v1%rowtype;i app_private.tuktuk_own_fleet_receipt_intents_v1%rowtype;a app_private.tuktuk_own_fleet_receipt_assets_v1%rowtype;
begin
 if p_actor is null or p_stop is null or p_stop not between 1 and 50 or p_kind is null or p_kind not in ('summary','signature','photo') then raise exception 'OWN_FLEET_MEDIA_FORBIDDEN' using errcode='42501';end if;
 select * into d from app_private.tuktuk_own_fleet_execution_days_v1 where id=p_execution;
 if not found or not app_private.tuktuk_own_fleet_media_reader_allowed_v1(d.project_id,d.org_id,p_actor,d.driver_id) then raise exception 'OWN_FLEET_MEDIA_FORBIDDEN' using errcode='42501';end if;
 select rr.* into r from app_private.tuktuk_own_fleet_day_outcomes_core_v1(d.id) x join app_private.tuktuk_own_fleet_stop_outcomes_v1 o on o.id=x.event_id join app_private.tuktuk_own_fleet_verified_receipts_v1 rr on rr.id=o.receipt_id and rr.execution_id=d.id and rr.stop_ordinal=p_stop and rr.driver_id=d.driver_id
 where x.stop_ordinal=p_stop and x.disposition='delivered';
 if not found then raise exception 'OWN_FLEET_MEDIA_FORBIDDEN' using errcode='42501';end if;
 select * into i from app_private.tuktuk_own_fleet_receipt_intents_v1 where execution_id=d.id and stop_ordinal=p_stop and request_key=r.request_key and driver_id=d.driver_id and parcel_key=r.parcel_key;
 if not found then raise exception 'OWN_FLEET_MEDIA_FORBIDDEN' using errcode='42501';end if;
 if (select count(*) from app_private.tuktuk_own_fleet_receipt_assets_v1 x where x.intent_id=i.id and app_private.tuktuk_own_fleet_storage_matches_v1(x.object_id,x.path,x.mime_type,x.byte_size)
 and ((x.kind='signature' and x.path=r.signature_object and x.sha256=r.signature_sha256) or (x.kind='photo' and x.path=r.photo_object and x.sha256=r.photo_sha256)))<>2 then raise exception 'OWN_FLEET_MEDIA_FORBIDDEN' using errcode='42501';end if;
 if p_kind='summary' then return jsonb_build_object('receipt_id',r.id,'receiver_name',r.receiver_name,'verified_at',r.verified_at,'signature',true,'photo',true);end if;
 select * into a from app_private.tuktuk_own_fleet_receipt_assets_v1 where intent_id=i.id and kind=p_kind;
 return jsonb_build_object('bucket','marketplace-media','path',a.path,'object_id',a.object_id,'mime_type',a.mime_type,'byte_size',a.byte_size,'sha256',encode(a.sha256,'hex'));
end $$;
create function public.service_tuktuk_fleet_media_read_current_v1(p_actor uuid,p_execution uuid,p_stop integer,p_kind text) returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_own_fleet_media_read_current_v1(p_actor,p_execution,p_stop,p_kind)$$;
revoke all on function app_private.tuktuk_own_fleet_media_reader_allowed_v1(uuid,uuid,uuid,uuid),app_private.tuktuk_own_fleet_media_read_current_v1(uuid,uuid,integer,text),public.service_tuktuk_fleet_media_read_current_v1(uuid,uuid,integer,text) from public,anon,authenticated,service_role;
-- END SOURCE tuktuk-company-own-fleet-receipt-read-candidate.sql

COMMIT;
