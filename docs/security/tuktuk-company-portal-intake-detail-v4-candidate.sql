-- SOURCE ONLY. Exact private company tenant history, independent of draft UI.
-- No grants, business rows, activation, dispatch or payment.
begin;
create function app_private.tuktuk_company_portal_intake_detail_v4(p_company uuid,p_intake uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare ctx jsonb;project uuid;r jsonb;
begin
 ctx:=app_private.tuktuk_company_access_pilot_context(p_company);
 if ctx is null or app_private.tuktuk_company_actor() is null then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 project:=(ctx->>'project_id')::uuid;
 if app_private.tuktuk_company_intake_member_v3(p_company,project) is distinct from true then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;
 select jsonb_build_object('intake_id',i.id,'company_id',i.company_id,'preferred_vehicles',b.preferred_vehicles,'deliveries',
 (select coalesce(jsonb_agg(jsonb_build_object('parcel_key',p.parcel_key,'recipient_name',p.recipient_name,'address',p.address,'phone',p.phone,'alternate_phone',p.alternate_phone,'reference',p.reference,'weight_g',p.weight_g,'length_mm',p.length_mm,'width_mm',p.width_mm,'height_mm',p.height_mm,
 'window_from',case when p.window_from is null then null else to_char(date '2000-01-01'+p.window_from,'HH24:MI') end,'window_until',case when p.window_until is null then null else to_char(date '2000-01-01'+p.window_until,'HH24:MI') end,
 'order_ref',c.order_ref,'package_count',c.package_count,'products',c.products,'observations',c.observations,'supplier',c.supplier) order by p.parcel_key),'[]'::jsonb)
 from app_private.tuktuk_company_intake_parcels_v3 p left join app_private.tuktuk_company_intake_contents_v4 c on c.intake_id=b.intake_id and c.parcel_key=p.parcel_key where p.intake_id=i.id))
 into r from app_private.tuktuk_company_intakes_v3 i left join app_private.tuktuk_company_intake_content_batches_v4 b on b.intake_id=i.id and b.company_id=i.company_id and b.project_id=i.project_id
 where i.id=p_intake and i.company_id=p_company and i.project_id=project;
 if r is null then raise exception 'INTAKE_FORBIDDEN' using errcode='42501';end if;return r;
end $$;
create function public.tuktuk_company_portal_intake_detail_v4(p_company uuid,p_intake uuid) returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_portal_intake_detail_v4($1,$2)$$;
revoke all on function app_private.tuktuk_company_portal_intake_detail_v4(uuid,uuid),public.tuktuk_company_portal_intake_detail_v4(uuid,uuid) from public,anon,authenticated,service_role;
commit;
