-- Candidate only. Depends on exact direct-intake-contents-v4 and existing
-- materialization, direct itinerary and unserved recovery schemas. No grant.
begin;
create function app_private.tuktuk_company_direct_itinerary_with_contents_v4(p_execution uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare x app_private.tuktuk_company_execution_links%rowtype; a uuid:=app_private.tuktuk_company_actor();raw jsonb;b jsonb;n integer;
begin
 -- The existing canonical verifier locks the execution and requires the
 -- authenticated verified active driver, exact offer/selection/quote binding.
 x:=app_private.tuktuk_company_require_execution(p_execution,a,false);
 if x.private_offer_id is null or app_private.tuktuk_company_order_cancelled_v7(x.order_id)
 or exists(select 1 from app_private.tuktuk_company_direct_events_v3 where execution_id=x.id and event='completed')
 or not exists(select 1 from app_private.tuktuk_company_private_offers_v2 o
  join app_private.tuktuk_company_private_offer_events_v2 ev on ev.offer_id=o.id and ev.event='accepted_pending_native' and ev.actor=a
  join app_private.tuktuk_company_route_proofs f on f.id=x.proof_id and f.company_id=x.company_id and f.project_id=x.project_id and f.order_id=x.order_id
  join public.tuktuk_company_route_plans p on p.id=f.plan_id and p.company_id=x.company_id and p.project_id=x.project_id and p.order_id=x.order_id
  where o.id=x.private_offer_id and o.driver_id=a and o.project_id=x.project_id and o.company_id=x.company_id and o.route_id=x.route_id
  and ((not exists(select 1 from app_private.tuktuk_company_direct_events_v3 e where e.execution_id=x.id and e.event='started')
    and o.expires_at>statement_timestamp() and p.depart_at>statement_timestamp()
    and not exists(select 1 from app_private.tuktuk_company_route_occupancies_v3 occ where occ.offer_id=o.id))
   or (exists(select 1 from app_private.tuktuk_company_direct_events_v3 e where e.execution_id=x.id and e.event='started' and e.actor=a)
    and exists(select 1 from app_private.tuktuk_company_route_occupancies_v3 occ where occ.offer_id=o.id and occ.project_id=x.project_id and occ.driver_id=a and occ.vehicle_id=o.vehicle_id and occ.released_at is null))))
 then raise exception 'DELIVERY_FORBIDDEN' using errcode='42501';end if;
 raw:=app_private.tuktuk_company_direct_itinerary_with_status_v3(p_execution);
 if raw->>'execution_id' is distinct from x.id::text or jsonb_typeof(raw->'stops') is distinct from 'array' or jsonb_array_length(raw->'stops') not between 1 and 500
 then raise exception 'DELIVERY_FORBIDDEN' using errcode='42501';end if;
 -- Only stops already on the caller's exact canonical itinerary. A declared
 -- commercial reference is not an identity: the immutable materialization
 -- binds order plus plan, and the exact parcel UUID resolves the parcel_key.
 select coalesce(jsonb_agg(z.stop||jsonb_build_object('order_ref',c.order_ref,'package_count',c.package_count,'products',c.products,'observations',c.observations,'supplier',c.supplier) order by z.n),'[]'::jsonb),count(*)::integer into b,n
 from jsonb_array_elements(raw->'stops') with ordinality z(stop,n)
 join app_private.tuktuk_company_route_proof_stops s on s.proof_id=x.proof_id and s.route_id=x.route_id and s.company_id=x.company_id and s.project_id=x.project_id and s.order_id=x.order_id and s.parcel_id=(z.stop->>'parcel_id')::uuid and s.ordinal=(z.stop->>'ordinal')::integer
 join app_private.tuktuk_company_route_proofs f on f.id=s.proof_id and f.company_id=s.company_id and f.project_id=s.project_id and f.order_id=s.order_id and f.plan_id=s.plan_id and f.batch_id=s.batch_id
 join public.tuktuk_company_parcels p on p.id=s.parcel_id and p.company_id=x.company_id and p.project_id=x.project_id and p.order_id=x.order_id
 left join app_private.tuktuk_company_intake_v4_materializations m on m.order_id=x.order_id and m.plan_id=f.plan_id
 left join app_private.tuktuk_company_intakes_v3 i on i.id=m.intake_id and i.company_id=x.company_id and i.project_id=x.project_id
 left join app_private.tuktuk_company_intake_content_batches_v4 cb on cb.intake_id=i.id and cb.company_id=x.company_id and cb.project_id=x.project_id
 left join app_private.tuktuk_company_intake_contents_v4 c on c.intake_id=cb.intake_id and c.parcel_key=p.parcel_key;
 if n<>jsonb_array_length(raw->'stops') or n<>(select count(*) from app_private.tuktuk_company_route_proof_stops where proof_id=x.proof_id and route_id=x.route_id)
 then raise exception 'DELIVERY_FORBIDDEN' using errcode='42501';end if;
 return raw||jsonb_build_object('stops',b);
end $$;
create function public.driver_get_tuktuk_company_itinerary_v4(p_execution uuid)
returns jsonb language sql security invoker set search_path='' as $$select app_private.tuktuk_company_direct_itinerary_with_contents_v4($1)$$;
revoke all on function app_private.tuktuk_company_direct_itinerary_with_contents_v4(uuid),public.driver_get_tuktuk_company_itinerary_v4(uuid) from public,anon,authenticated,service_role;
commit;
