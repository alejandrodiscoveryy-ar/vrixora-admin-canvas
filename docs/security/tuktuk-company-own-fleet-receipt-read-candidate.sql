-- SOURCE ONLY. Read delivery evidence for the current delivered event.
-- A corrected/not-performed stop returns no receipt; immutable audit remains internal.
begin;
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
commit;
