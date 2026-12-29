-- CANDIDATE ONLY: actual persisted commercial submissions, not synthetic review summaries.
-- Requires entire v2 candidate chain. No operational writes or callable grants.
begin;
create index company_verified_acceptance_inbox on app_private.tuktuk_company_verified_acceptances(project_id,accepted_at desc,order_id desc);
create function app_private.tuktuk_company_admin_real_inbox(p_project uuid,p_limit integer default 25,p_before timestamptz default null,p_before_order uuid default null)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
 if not app_private.tuktuk_company_manager(p_project) then raise exception 'COMPANY_INBOX_FORBIDDEN' using errcode='42501';end if;
 if p_limit is null or p_limit not between 1 and 50 or (p_before is null)<>(p_before_order is null) then raise exception 'COMPANY_INBOX_INVALID' using errcode='22023';end if;
 with page as materialized (
  select v.*,c.name,q.delivery_count,q.route_count,q.cup_cents as v1_total,p.depart_at,c.active as company_active,
   (proof.expires_at>statement_timestamp() and p.depart_at>statement_timestamp() and v.proof_expires_at=proof.expires_at) as proof_time_current,
   (exists(select 1 from public.tuktuk_company_memberships m join auth.users u on u.id=m.user_id where m.company_id=v.company_id and m.project_id=v.project_id and m.user_id=v.actor_user_id and m.active and m.role='empresa' and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=statement_timestamp())) as member_current
  from app_private.tuktuk_company_verified_acceptances v
  join public.tuktuk_company_accounts c on c.id=v.company_id and c.project_id=v.project_id
  join app_private.tuktuk_company_order_quotes q on q.id=v.quote_id and q.order_id=v.order_id and q.company_id=v.company_id and q.project_id=v.project_id
  join app_private.tuktuk_company_route_proofs proof on proof.id=v.proof_id and proof.order_id=v.order_id and proof.company_id=v.company_id and proof.plan_id=v.plan_id
  join public.tuktuk_company_route_plans p on p.id=v.plan_id and p.order_id=v.order_id and p.company_id=v.company_id and p.project_id=v.project_id
  where v.project_id=p_project and (p_before is null or (v.accepted_at,v.order_id)<(p_before,p_before_order))
  order by v.accepted_at desc,v.order_id desc limit p_limit+1
 ), projected as (
  select page.order_id,page.company_id,page.name,page.accepted_at,page.depart_at,page.delivery_count,page.route_count,page.v1_total,page.proof_time_current,
   rev.id as revision_id, rev.revision as revision_number,rev.gross_cup_cents as revision_total, ra.accepted_at as revision_accepted_at,
   counts.approved,counts.selected,
   case
    when not page.company_active or not page.member_current then 'access_unavailable'
    when counts.selected>0 then 'selection_candidate'
    when not page.proof_time_current then 'proof_time_expired'
    when counts.approved<page.route_count then 'pending_review'
    when rev.id is null then 'pending_revision'
    when ra.revision_id is null then 'pending_revision_acceptance'
    else 'ready_for_selection_recheck'
   end as review_state
  from page
  left join lateral (select r.id,r.revision,r.gross_cup_cents from app_private.tuktuk_company_quote_revisions_v2 r where r.order_id=page.order_id and r.company_id=page.company_id and r.project_id=page.project_id order by r.revision desc limit 1) rev on true
  left join app_private.tuktuk_company_quote_revision_acceptances_v2 ra on ra.revision_id=rev.id and ra.company_id=page.company_id
  cross join lateral (
    select count(a.id)::int as approved,count(s.approval_id)::int as selected
    from app_private.tuktuk_company_dispatch_approvals a
    left join app_private.tuktuk_company_dispatch_selections_v2 s on s.approval_id=a.id
    where a.order_id=page.order_id and a.company_id=page.company_id and a.project_id=page.project_id and a.proof_id=page.proof_id and a.quote_id=page.quote_id
  ) counts
  order by page.accepted_at desc,page.order_id desc limit p_limit
 )
 select jsonb_build_object('candidate_only',true,'more',(select count(*)>p_limit from page),
   'requests',coalesce((select jsonb_agg(jsonb_build_object('order_id',x.order_id,'company_id',x.company_id,'company_name',x.name,'submitted_at',x.accepted_at,'departure_at',x.depart_at,'delivery_count',x.delivery_count,'route_count',x.route_count,'v1_total_cup_cents',x.v1_total,'revision_id',x.revision_id,'revision_number',x.revision_number,'revision_total_cup_cents',x.revision_total,'revision_accepted_at',x.revision_accepted_at,'approved_routes',x.approved,'selected_routes',x.selected,'proof_time_current',x.proof_time_current,'requires_native_recheck',true,'state',x.review_state) order by x.accepted_at desc,x.order_id desc) from projected x),'[]'::jsonb)) into result;
 return result;
end $$;
-- Summary/detail only: no exact recipient contact or geometry in the list. Select separate itinerary under reviewed authority.
create function app_private.tuktuk_company_admin_real_inbox_routes(p_project uuid,p_order uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v app_private.tuktuk_company_verified_acceptances%rowtype; n integer; rv uuid;
begin
 if not app_private.tuktuk_company_manager(p_project) then raise exception 'COMPANY_INBOX_FORBIDDEN' using errcode='42501';end if;
 select * into v from app_private.tuktuk_company_verified_acceptances where project_id=p_project and order_id=p_order;
 if not found then raise exception 'COMPANY_INBOX_FORBIDDEN' using errcode='42501';end if;
 select route_count into strict n from app_private.tuktuk_company_order_quotes where id=v.quote_id and company_id=v.company_id and project_id=p_project and order_id=v.order_id;
 if n>20 then raise exception 'COMPANY_INBOX_ROUTE_LIMIT' using errcode='22023';end if;
 select id into rv from app_private.tuktuk_company_quote_revisions_v2 where order_id=v.order_id and company_id=v.company_id and project_id=p_project order by revision desc limit 1;
 return (select jsonb_build_object('candidate_only',true,'order_id',v.order_id,'routes',coalesce(jsonb_agg(jsonb_build_object('route_id',r.route_id,'ordinal',l.ordinal,'category',r.category_code,'delivery_count',l.delivery_count,'distance_m',r.distance_m,'load_weight_g',r.load_weight_g,'load_volume_mm3',r.load_volume_mm3,'completion_at',r.completion_at,'approval_id',a.id,'proposed_driver_id',rl.driver_id,'proposed_vehicle_id',rl.vehicle_id,'selected_driver_id',s.driver_id,'selected_vehicle_id',s.vehicle_id,'net_cup_cents',rl.net_cup_cents,'helper_cup_cents',rl.helper_cup_cents) order by l.ordinal),'[]'::jsonb))
 from app_private.tuktuk_company_route_proof_routes r
 join app_private.tuktuk_company_quote_route_lines l on l.route_id=r.route_id and l.quote_id=v.quote_id and l.project_id=v.project_id
 left join app_private.tuktuk_company_dispatch_approvals a on a.route_id=r.route_id and a.quote_id=v.quote_id and a.proof_id=v.proof_id
 left join app_private.tuktuk_company_quote_revision_lines_v2 rl on rl.revision_id=rv and rl.route_id=r.route_id and rl.approval_id=a.id
 left join app_private.tuktuk_company_dispatch_selections_v2 s on s.approval_id=a.id and s.revision_id=rv
 where r.proof_id=v.proof_id and r.order_id=v.order_id and r.company_id=v.company_id and r.project_id=v.project_id);
end $$;
revoke all on function app_private.tuktuk_company_admin_real_inbox(uuid,integer,timestamptz,uuid),app_private.tuktuk_company_admin_real_inbox_routes(uuid,uuid) from public,anon,authenticated,service_role;
commit;
