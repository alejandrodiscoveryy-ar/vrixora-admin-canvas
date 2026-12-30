-- CANDIDATE ONLY. Read-only approved-route driver roster; depends on #546 proof/quote/approval.
-- No native jobs, assignments, offers, wallet writes, contact details, or grants to callers.
begin;
create function app_private.tuktuk_company_admin_verified_roster(p_project uuid,p_approval uuid,p_prefix text default '',p_limit integer default 20)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare a app_private.tuktuk_company_dispatch_approvals%rowtype; va app_private.tuktuk_company_verified_acceptances%rowtype;
 r app_private.tuktuk_company_route_proof_routes%rowtype; p public.tuktuk_company_route_plans%rowtype;
 e app_private.tuktuk_company_route_proofs%rowtype; b app_private.tuktuk_company_geocode_batches%rowtype;
 q text:=lower(btrim(coalesce(p_prefix,''))); result jsonb;
begin
 if not app_private.tuktuk_company_manager(p_project) then raise exception 'ROSTER_FORBIDDEN' using errcode='42501';end if;
 if p_limit is null or p_limit not between 1 and 20 or length(q)>80 or length(q)=1 then raise exception 'ROSTER_QUERY_INVALID' using errcode='22023';end if;
 select * into a from app_private.tuktuk_company_dispatch_approvals where id=p_approval and project_id=p_project;
 if not found or exists(select 1 from app_private.tuktuk_company_native_offers o where o.approval_id=a.id)
 or exists(select 1 from app_private.tuktuk_company_execution_links l where l.project_id=a.project_id and l.route_id=a.route_id)
 then raise exception 'ROSTER_APPROVAL_UNAVAILABLE' using errcode='42501';end if;
 select * into va from app_private.tuktuk_company_verified_acceptances where company_id=a.company_id and project_id=a.project_id and order_id=a.order_id and plan_id=a.plan_id and proof_id=a.proof_id and quote_id=a.quote_id;
 if not found then raise exception 'ROSTER_APPROVAL_UNAVAILABLE' using errcode='42501';end if;
 select * into e from app_private.tuktuk_company_route_proofs where id=a.proof_id and company_id=a.company_id and project_id=a.project_id and order_id=a.order_id and plan_id=a.plan_id and actor_user_id=va.actor_user_id and expires_at>statement_timestamp();
 if not found then raise exception 'ROSTER_PROOF_STALE' using errcode='22023';end if;
 select * into p from public.tuktuk_company_route_plans where id=a.plan_id and company_id=a.company_id and project_id=a.project_id and order_id=a.order_id and actor_user_id=va.actor_user_id and depart_at>statement_timestamp();
 if not found then raise exception 'ROSTER_PROOF_STALE' using errcode='22023';end if;
 select * into b from app_private.tuktuk_company_geocode_batches where id=e.batch_id and company_id=a.company_id and project_id=a.project_id and order_id=a.order_id and plan_id=p.id and actor_user_id=va.actor_user_id and expires_at>statement_timestamp();
 if not found or e.expires_at>b.expires_at or e.expires_at>p.depart_at or e.created_at>statement_timestamp()
 or va.proof_expires_at is distinct from e.expires_at
 or va.snapshot_digest is distinct from app_private.tuktuk_company_verified_snapshot(a.quote_id,a.proof_id)
 or not exists(select 1 from app_private.tuktuk_company_verified_quote_bindings x where x.quote_id=a.quote_id and x.company_id=a.company_id and x.project_id=a.project_id and x.order_id=a.order_id and x.plan_id=a.plan_id and x.proof_id=a.proof_id and x.batch_id=b.id and x.actor_user_id=va.actor_user_id and x.snapshot_digest=va.snapshot_digest and x.proof_expires_at=e.expires_at)
 or not exists(select 1 from app_private.tuktuk_company_quote_acceptances x where x.quote_id=a.quote_id and x.company_id=a.company_id and x.project_id=a.project_id and x.order_id=a.order_id and x.accepted_by=va.actor_user_id and x.request_key=va.request_key and x.accepted_at=va.accepted_at)
 or not exists(select 1 from public.tuktuk_company_accounts c join public.tuktuk_company_memberships m on m.company_id=c.id and m.project_id=c.project_id join auth.users u on u.id=m.user_id where c.id=a.company_id and c.project_id=a.project_id and c.active and m.user_id=va.actor_user_id and m.active and m.role='empresa' and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=statement_timestamp())
 then raise exception 'ROSTER_PROOF_INVALID' using errcode='42501';end if;
 select * into r from app_private.tuktuk_company_route_proof_routes where proof_id=a.proof_id and route_id=a.route_id and project_id=a.project_id and company_id=a.company_id and order_id=a.order_id and plan_id=p.id and batch_id=b.id;
 if not found or r.completion_at<=p.depart_at then raise exception 'ROSTER_PROOF_INVALID' using errcode='42501';end if;
 -- First bound the matching category/active/verified/approved pool, then run wallet/
 -- dimensional/window checks against at most 100 vehicles. Explicit incomplete marker.
 with pool as materialized (
 select d.user_id,v.id as vehicle_id,v.category_code,trim(pr.display_name) as display_name,
  v.cargo_capacity_kg,v.cargo_volume_m3,v.cargo_length_cm,v.cargo_width_cm,v.cargo_height_cm
 from public.driver_profiles d
 join auth.users u on u.id=d.user_id
 join public.profiles pr on pr.id=d.user_id
 join public.driver_vehicle_assignments dva on dva.project_id=d.project_id and dva.driver_user_id=d.user_id
 join public.vehicles v on v.project_id=dva.project_id and v.id=dva.vehicle_id and v.owner_user_id=d.user_id
 join public.vehicle_categories vc on vc.project_id=v.project_id and vc.code=v.category_code
 where d.project_id=a.project_id and d.status='active' and d.activated_at is not null and d.suspended_at is null
 and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=statement_timestamp()
 and dva.is_active and dva.accepting_jobs and dva.is_available and vc.active and v.category_code=r.category_code and v.marketplace_status='active' and v.deleted_at is null
 and length(btrim(pr.display_name))>0 and (q='' or left(lower(trim(pr.display_name)),length(q))=q)
 and exists(select 1 from public.vehicle_services vs where vs.project_id=v.project_id and vs.vehicle_id=v.id and vs.enabled and vs.service_code in ('cargo','courier'))
 and exists(select 1 from app_private.marketplace_impulsa_applications i where i.project_id=d.project_id and i.driver_user_id=d.user_id and i.status='approved')
 and v.cargo_capacity_kg between 0.001 and 1000000 and v.cargo_volume_m3 between 0.000000001 and 1000000
 and v.cargo_length_cm between 0.1 and 100000 and v.cargo_width_cm between 0.1 and 100000 and v.cargo_height_cm between 0.1 and 100000
 and r.load_weight_g<=floor(v.cargo_capacity_kg*1000) and r.load_volume_mm3<=floor(v.cargo_volume_m3*1000000000)
 order by trim(pr.display_name),d.user_id,v.id limit 101
 ), bounded as materialized (select * from pool order by display_name,user_id,vehicle_id limit 100),
 eligible as materialized (
 select x.user_id,x.vehicle_id,x.category_code,x.display_name from bounded x
 cross join lateral (select array_agg(z order by z) dims from unnest(array[floor(x.cargo_length_cm*10)::integer,floor(x.cargo_width_cm*10)::integer,floor(x.cargo_height_cm*10)::integer]) z) cargo
 where coalesce(app_private.marketplace_driver_identity_verified_v1(a.project_id,x.user_id),false)
 and coalesce(app_private.marketplace_onboarding_requirements_complete(x.user_id,x.vehicle_id),false)
 and coalesce(app_private.marketplace_wallet_available_balance(a.project_id,x.user_id),0)>0 and coalesce(app_private.wallet_debt(a.project_id,x.user_id),1)=0
 and not exists(select 1 from app_private.tuktuk_company_route_proof_stops s join public.tuktuk_company_route_plan_parcels pp on pp.plan_id=a.plan_id and pp.parcel_id=s.parcel_id cross join lateral(select array_agg(z order by z) d from unnest(array[pp.length_mm,pp.width_mm,pp.height_mm]) z) package
 where s.proof_id=a.proof_id and s.route_id=a.route_id and (package.d[1]>cargo.dims[1] or package.d[2]>cargo.dims[2] or package.d[3]>cargo.dims[3]))
 and not exists(select 1 from public.job_assignments j where j.project_id=a.project_id and (j.driver_user_id=x.user_id or j.vehicle_id=x.vehicle_id) and j.completed_at is null and j.cancelled_at is null)
 and not exists(select 1 from app_private.marketplace_scheduled_assignments s where s.project_id=a.project_id and s.driver_id=x.user_id and s.status in ('pending','accepted') and s.cancelled_at is null
 and s.pickup_at<r.completion_at and s.pickup_at+make_interval(mins=>s.duration_minutes)>p.depart_at)
 and not exists(select 1 from app_private.marketplace_open_scheduled_offers s where s.project_id=a.project_id and (s.claimed_driver_id=x.user_id or s.claimed_vehicle_id=x.vehicle_id) and s.status in ('claiming','claimed') and s.cancelled_at is null
 and s.pickup_at<r.completion_at and s.pickup_at+make_interval(mins=>s.duration_minutes)>p.depart_at)
 order by x.display_name,x.user_id,x.vehicle_id limit (p_limit+1)
 )
 select jsonb_build_object('approval_id',a.id,'route_id',a.route_id,'snapshot_only',true,'checked_at',statement_timestamp(),'truncated',(select count(*)>100 from pool) or (select count(*)>p_limit from eligible),
 'candidates',(select coalesce(jsonb_agg(jsonb_build_object('driver_id',z.user_id,'display_name',z.display_name,'vehicle_id',z.vehicle_id,'category_code',z.category_code) order by z.display_name,z.user_id,z.vehicle_id),'[]'::jsonb) from (select * from eligible order by display_name,user_id,vehicle_id limit p_limit) z)) into result;
 return result;
end $$;
create function public.admin_tuktuk_company_verified_roster(p_project uuid,p_approval uuid,p_prefix text default '',p_limit integer default 20)
returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_admin_verified_roster($1,$2,$3,$4)$$;
-- No callable grant before approved route/native activation review, even service_role.
revoke all on function app_private.tuktuk_company_admin_verified_roster(uuid,uuid,text,integer),public.admin_tuktuk_company_verified_roster(uuid,uuid,text,integer) from public,anon,authenticated,service_role;
commit;
