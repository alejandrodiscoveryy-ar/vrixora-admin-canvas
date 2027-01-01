-- SOURCE-ONLY extension candidate. Requires the reviewed default-off v1
-- operator core, canonical Care v2 and scheduled route/confirmation contracts.
-- Never install until exact installed definitions and full isolated tests pass.
begin;
set local lock_timeout='3s';
set local statement_timeout='30s';
alter table app_private.vrixora_delegated_operator_grants_v1 drop constraint vrixora_delegated_operator_grants_v1_action_check;
alter table app_private.vrixora_delegated_operator_grants_v1 add constraint vrixora_delegated_operator_grants_v1_action_check check(action in ('company-profile','company-contract-history','company-journals','company-rename','company-contact','company-contract-terms','company-manual-terms','company-adjust-journal','company-record-journal','driver-summary','driver-wallet','driver-find','ride-list','ride-overview','ride-radar','ride-reference-ready','ride-reference','customer-lookup','customer-register','reservation-ready','reservation-drivers','reservation-list','reservation-create','reservation-proof-points','reservation-confirm','care-ready','care-manual-ready','care-list','care-prepare','care-prepare-manual','care-correct','care-mark-sent','care-confirm','care-publish','care-publish-manual','care-job-detail','care-proof-ticket'));
create or replace function public.vrixora_owner_set_delegated_action_v1(
 p_project uuid,p_actor uuid,p_action text,p_enabled boolean,p_expires_at timestamptz
) returns boolean language plpgsql security definer set search_path='' as $$
declare a uuid:=auth.uid();
begin
 if a is null or a=p_actor or not exists(select 1 from public.projects p where p.id=p_project and p.owner_id=a and p.slug='tuktuk-control')
 or not exists(select 1 from auth.users u where u.id=a and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=clock_timestamp())
 then raise exception 'DELEGATED_OWNER_REQUIRED' using errcode='42501';end if;
 if p_enabled is null or p_action is null or p_action not in ('company-profile','company-contract-history','company-journals','company-rename','company-contact','company-contract-terms','company-manual-terms','company-adjust-journal','company-record-journal','driver-summary','driver-wallet','driver-find','ride-list','ride-overview','ride-radar','ride-reference-ready','ride-reference','customer-lookup','customer-register','reservation-ready','reservation-drivers','reservation-list','reservation-create','reservation-proof-points','reservation-confirm','care-ready','care-manual-ready','care-list','care-prepare','care-prepare-manual','care-correct','care-mark-sent','care-confirm','care-publish','care-publish-manual','care-job-detail','care-proof-ticket')
 then raise exception 'DELEGATED_ACTION_UNKNOWN' using errcode='22023';end if;
 if not p_enabled then
  update app_private.vrixora_delegated_operator_grants_v1 set revoked_at=clock_timestamp()
  where project_id=p_project and actor_id=p_actor and action=p_action and revoked_at is null;
  if found then insert into app_private.vrixora_delegated_operator_audit_v1(project_id,actor_id,action,event,target_id)
   values(p_project,a,p_action,'revoke',p_actor);end if;
  return false;
 end if;
 perform 1 from app_private.vrixora_delegated_release_actions_v1 where action=p_action for share;
 if not found then raise exception 'DELEGATED_ACTION_NOT_RELEASED' using errcode='42501';end if;
 if p_expires_at is null or p_expires_at<=clock_timestamp() or p_expires_at>clock_timestamp()+interval '30 days'
 or exists(select 1 from public.project_members m where m.user_id=p_actor)
 or exists(select 1 from public.projects p where p.owner_id=p_actor)
 or not exists(select 1 from auth.users u where u.id=p_actor and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=clock_timestamp())
 then raise exception 'DELEGATED_IDENTITY_OR_LEASE_INVALID' using errcode='42501';end if;
 insert into app_private.vrixora_delegated_operator_grants_v1(project_id,actor_id,action,expires_at,approved_by)
 values(p_project,p_actor,p_action,p_expires_at,a)
 on conflict(project_id,actor_id,action) do update set expires_at=excluded.expires_at,approved_by=a,approved_at=clock_timestamp(),revoked_at=null;
 insert into app_private.vrixora_delegated_operator_audit_v1(project_id,actor_id,action,event,target_id)
 values(p_project,a,p_action,'grant',p_actor);
 return true;
end $$;

-- Specific canonical guards only; no global role/permission change.
-- The deployed reservation path is additionally gated by the independent
-- scheduled pilot registry. Preserve that exact wrapper and trigger. A
-- delegated transport grant alone NEVER admits an actor to the pilot.
do $pilot_guard$
declare old text; needle text:='v_actor:=app_private.marketplace_scheduled_unscoped_admin_actor(p_project_id);';
begin
 old:=pg_get_functiondef('app_private.marketplace_scheduled_admin_actor(uuid)'::regprocedure);
 if (length(old)-length(replace(old,needle,'')))/length(needle)<>1
 or position('marketplace_scheduled_pilot_member(p_project_id,v_actor,''admin'')' in old)=0
 or to_regprocedure('app_private.marketplace_scheduled_pilot_write()') is null
 then raise exception 'DELEGATED_SCHEDULED_PILOT_GUARD_DRIFT';end if;
 execute replace(old,needle,
 'if app_private.vrixora_delegated_operator_scope_matches_v1(p_project_id,array[''reservation-ready'',''reservation-drivers'',''reservation-list'',''reservation-create'',''reservation-proof-points'',''reservation-confirm'']) then v_actor:=auth.uid(); else '||needle||' end if;');
end $pilot_guard$;
-- Preserve the original native function's SECURITY INVOKER, volatility,
-- permission behavior, ACL and return semantics. Add only an exact scoped branch.
do $manual_guard$
declare old text; needle text:='v_actor:=app_private.require_project_permission(target_project_id,''marketplace.manage'');';
begin
 old:=pg_get_functiondef('app_private.require_marketplace_care_manual_admin(uuid)'::regprocedure);
 if (length(old)-length(replace(old,needle,'')))/length(needle)<>1
 or position('CARE_MANUAL_ADMIN_REQUIRED' in old)=0
 then raise exception 'DELEGATED_CARE_MANUAL_GUARD_DRIFT';end if;
 execute replace(old,needle,
 'if app_private.vrixora_delegated_operator_scope_matches_v1(target_project_id,array[''care-ready'',''care-manual-ready'',''care-prepare'',''care-prepare-manual'',''care-correct'',''care-mark-sent'',''care-confirm'',''care-publish'',''care-publish-manual'']) then if auth.uid() is null or not exists(select 1 from public.projects p where p.id=target_project_id and p.slug=''tuktuk-control'') then raise exception ''CARE_MANUAL_ADMIN_REQUIRED'' using errcode=''42501'';end if; return auth.uid();end if; '||needle);
end $manual_guard$;
-- Pin each reviewed guard anchor; installed body drift fails closed. The
-- full function bodies still require review against deployed source.
do $patch$
declare r record; old text; patched text;
begin
 for r in select * from (values
 ('public.admin_lookup_marketplace_care_customer(uuid,text)'::regprocedure,
  'perform app_private.require_project_permission(target_project_id,''marketplace.view'');'||chr(10)||'  perform app_private.require_project_permission(target_project_id,''customers.view'');',
  'if not app_private.vrixora_delegated_operator_scope_matches_v1(target_project_id,array[''customer-lookup'']) then perform app_private.require_project_permission(target_project_id,''marketplace.view''); perform app_private.require_project_permission(target_project_id,''customers.view''); end if;'),
 ('public.admin_register_marketplace_care_customer(uuid,text,text)'::regprocedure,
  'perform app_private.require_project_permission(target_project_id,''marketplace.manage'');'||chr(10)||'  perform app_private.require_project_permission(target_project_id,''customers.manage'');',
  'if not app_private.vrixora_delegated_operator_scope_matches_v1(target_project_id,array[''customer-register'']) then perform app_private.require_project_permission(target_project_id,''marketplace.manage''); perform app_private.require_project_permission(target_project_id,''customers.manage''); end if;'),
 ('public.admin_list_marketplace_whatsapp_quotes(uuid)'::regprocedure,
  'perform app_private.require_project_permission(target_project_id,''marketplace.manage'');'||chr(10)||'  perform app_private.require_project_permission(target_project_id,''customers.view'');',
  'if not app_private.vrixora_delegated_operator_scope_matches_v1(target_project_id,array[''care-list'']) then perform app_private.require_project_permission(target_project_id,''marketplace.manage''); perform app_private.require_project_permission(target_project_id,''customers.view''); end if;'),
 ('public.admin_list_marketplace_whatsapp_quotes(uuid)'::regprocedure,
  'and (not q.care_immediate_v2 or exists(select 1 from public.project_members m',
  'and (not q.care_immediate_v2 or app_private.vrixora_delegated_operator_scope_matches_v1(target_project_id,array[''care-list'']) or exists(select 1 from public.project_members m'),
 ('public.admin_prepare_marketplace_whatsapp_quote(uuid,uuid,uuid,uuid,numeric,text,text,text)'::regprocedure,
  'v_actor := app_private.require_project_permission(target_project_id,''marketplace.manage'');'||chr(10)||'  perform app_private.require_project_permission(target_project_id,''customers.view'');',
  'if app_private.vrixora_delegated_operator_scope_matches_v1(target_project_id,array[''care-prepare'',''care-correct'']) then v_actor:=auth.uid(); else v_actor:=app_private.require_project_permission(target_project_id,''marketplace.manage''); perform app_private.require_project_permission(target_project_id,''customers.view''); end if;'),
 ('public.admin_mark_marketplace_whatsapp_quote_sent(uuid,uuid)'::regprocedure,
  'v_actor := app_private.require_project_permission(target_project_id,''marketplace.manage'');'||chr(10)||'  perform app_private.require_project_permission(target_project_id,''customers.view'');',
  'if app_private.vrixora_delegated_operator_scope_matches_v1(target_project_id,array[''care-mark-sent'']) then v_actor:=auth.uid(); else v_actor:=app_private.require_project_permission(target_project_id,''marketplace.manage''); perform app_private.require_project_permission(target_project_id,''customers.view''); end if;'),
 ('public.admin_publish_marketplace_whatsapp_accepted_job(uuid,uuid,uuid)'::regprocedure,
  'v_actor := app_private.require_project_permission(target_project_id,''marketplace.manage'');'||chr(10)||'  perform app_private.require_project_permission(target_project_id,''customers.view'');',
  'if app_private.vrixora_delegated_operator_scope_matches_v1(target_project_id,array[''care-publish'']) then v_actor:=auth.uid(); else v_actor:=app_private.require_project_permission(target_project_id,''marketplace.manage''); perform app_private.require_project_permission(target_project_id,''customers.view''); end if;'),
 ('public.admin_publish_marketplace_care_job(uuid,uuid,uuid,text,text,text,text,jsonb,jsonb,numeric,integer,numeric,text,numeric,text,uuid)'::regprocedure,
  'v_actor:=app_private.require_project_permission(target_project_id,''marketplace.manage'');'||chr(10)||'  perform app_private.require_project_permission(target_project_id,''customers.view'');',
  'if app_private.vrixora_delegated_operator_scope_matches_v1(target_project_id,array[''care-publish'']) then v_actor:=auth.uid(); else v_actor:=app_private.require_project_permission(target_project_id,''marketplace.manage''); perform app_private.require_project_permission(target_project_id,''customers.view''); end if;'),
 ('public.admin_get_marketplace_job_detail(uuid,uuid)'::regprocedure,
  'perform app_private.require_project_permission(target_project_id, ''marketplace.view''); can_customers:=app_private.has_project_permission(target_project_id,''customers.view'');',
  'if app_private.vrixora_delegated_operator_scope_matches_v1(target_project_id,array[''care-job-detail'']) then can_customers:=true; else perform app_private.require_project_permission(target_project_id, ''marketplace.view''); can_customers:=app_private.has_project_permission(target_project_id,''customers.view''); end if;')
 ) x(signature,needle,replacement)
 loop
  old:=pg_get_functiondef(r.signature);
  -- Independent operational read release may already have installed the exact
  -- same care-job-detail guard. Preserve it only if the full reviewed body
  -- hash matches; no general drift exception or regrant.
  if r.signature='public.admin_get_marketplace_job_detail(uuid,uuid)'::regprocedure
     and to_regprocedure('public.vrixora_delegated_read_call_v1(uuid,text,uuid,jsonb)') is not null then
   if (select md5(prosrc) from pg_proc where oid=r.signature)<>'a74a58f3788df411183ef6e0c2fff412'
   then raise exception 'DELEGATED_TRANSPORT_EXISTING_READ_DRIFT';end if;
   continue;
  end if;
  if (length(old)-length(replace(old,r.needle,'')))/length(r.needle)<>1 then raise exception 'DELEGATED_TRANSPORT_GUARD_DRIFT:%',r.signature;end if;
  execute replace(old,r.needle,r.replacement);
 end loop;
end $patch$;

-- The existing trusted Edge map provider remains the sole route-price proof
-- writer. No credential is given to the operator. Ticket binds actor, action,
-- actual geometry and request. Care's explicit ticket trigger and scheduled
-- service-only wrapper recheck grant/revocation under lock before consuming.
create table app_private.vrixora_delegated_route_tickets_v1(
 project_id uuid not null references public.projects(id),actor_id uuid not null references auth.users(id),
 request_id uuid not null,action text not null check(action in ('care-proof-ticket','reservation-proof-points')),
 reservation_id uuid,route_facts jsonb not null,expires_at timestamptz not null,consumed_at timestamptz,
 primary key(project_id,actor_id,request_id)
);
alter table app_private.vrixora_delegated_route_tickets_v1 enable row level security;
revoke all on app_private.vrixora_delegated_route_tickets_v1 from public,anon,authenticated,service_role;
alter table public.marketplace_admin_care_verified_routes add column delegated_request_id uuid;
create function app_private.vrixora_valid_care_point_v1(p jsonb) returns boolean language plpgsql immutable set search_path='' as $$
begin
 return jsonb_typeof(p)='object' and p ?& array['lat','lon'] and not exists(select 1 from jsonb_object_keys(p) k where k not in ('lat','lon'))
 and jsonb_typeof(p->'lat')='number' and jsonb_typeof(p->'lon')='number'
 and (p->>'lat')::numeric between 18 and 24.5 and (p->>'lon')::numeric between -85.5 and -73;
exception when others then return false;
end $$;
create function app_private.vrixora_lock_live_route_grant_v1(p_project uuid,p_actor uuid,p_action text) returns void
language plpgsql security definer set search_path='' as $$
begin
 perform 1 from app_private.vrixora_delegated_console_policy_v1 c join public.projects p on p.id=c.project_id and p.owner_id=c.approved_by where c.project_id=p_project and c.enabled and p.slug='tuktuk-control' for share of c;
 if not found then raise exception 'DELEGATED_CONSOLE_DISABLED' using errcode='42501';end if;
 perform 1 from app_private.vrixora_delegated_release_actions_v1 where action=p_action for share;
 if not found then raise exception 'DELEGATED_ACTION_NOT_RELEASED' using errcode='42501';end if;
 perform 1 from app_private.vrixora_delegated_operator_grants_v1 g join public.projects p on p.id=g.project_id and p.owner_id=g.approved_by join auth.users u on u.id=g.actor_id
 where g.project_id=p_project and g.actor_id=p_actor and g.action=p_action and g.revoked_at is null and g.expires_at>clock_timestamp()
 and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=clock_timestamp()
 and not exists(select 1 from public.project_members where user_id=p_actor) and not exists(select 1 from public.projects where owner_id=p_actor)
 for share of g;
 if not found then raise exception 'DELEGATED_PROOF_GRANT_DENIED' using errcode='42501';end if;
end $$;
create function app_private.vrixora_guard_care_route_ticket_v1() returns trigger
language plpgsql security definer set search_path='' as $$
declare ticket app_private.vrixora_delegated_route_tickets_v1%rowtype;
begin
 -- Ordinary/admin proof rows carry no delegated ticket. Leave their trusted
 -- existing service-only path strictly unchanged, even when release is off.
 -- Delegated preparation/publication separately requires a non-null receipt.
 if new.delegated_request_id is null then return new;end if;
 perform app_private.vrixora_lock_live_route_grant_v1(new.project_id,new.actor_user_id,'care-proof-ticket');
 select * into ticket from app_private.vrixora_delegated_route_tickets_v1 t where t.project_id=new.project_id and t.actor_id=new.actor_user_id and t.request_id=new.delegated_request_id and t.action='care-proof-ticket' and t.consumed_at is null and t.expires_at>clock_timestamp() for update;
 if not found or new.service_code<>'passenger' or new.care_immediate_v2 is distinct from true or new.cargo_weight_kg is not null
 or new.origin_point is distinct from ticket.route_facts->'target_origin_point' or new.destination_point is distinct from ticket.route_facts->'target_destination_point'
 or new.vehicle_category_code is distinct from ticket.route_facts->>'target_vehicle_category_code' or new.passenger_count is distinct from (ticket.route_facts->>'target_passenger_count')::integer then raise exception 'DELEGATED_CARE_TICKET_MISMATCH' using errcode='42501';end if;
 update app_private.vrixora_delegated_route_tickets_v1 set consumed_at=clock_timestamp() where project_id=ticket.project_id and actor_id=ticket.actor_id and request_id=ticket.request_id;
 return new;
end $$;
create trigger vrixora_guard_care_route_ticket_v1 before insert on public.marketplace_admin_care_verified_routes for each row execute function app_private.vrixora_guard_care_route_ticket_v1();
-- Independent scheduled proof wrapper, exclusively called by the trusted
-- Edge service AFTER Auth and exact route-ticket issuance. No new trigger on
-- legacy scheduled proof rows, no modification to their canonical service RPC.
create function public.service_record_vrixora_delegated_scheduled_route_v1(
 p_project_id uuid,p_reservation_id uuid,p_actor uuid,p_request_id uuid,
 p_origin_lat numeric,p_origin_lng numeric,p_destination_lat numeric,p_destination_lng numeric,
 p_distance_m integer,p_duration_seconds integer
) returns uuid language plpgsql security definer set search_path='' as $$
declare ticket app_private.vrixora_delegated_route_tickets_v1%rowtype; proof uuid;
begin
 if p_actor is null or p_request_id is null or p_reservation_id is null then
  raise exception 'DELEGATED_RESERVATION_TICKET_MISMATCH' using errcode='42501';end if;
 perform app_private.vrixora_lock_live_route_grant_v1(p_project_id,p_actor,'reservation-proof-points');
 -- Pilot actor/driver authorization is independent and may change during
 -- upstream routing. Never infer permission from an existing ride.
 if not app_private.marketplace_scheduled_pilot_member(p_project_id,p_actor,'admin')
 or not exists(select 1 from app_private.marketplace_scheduled_assignments a
 where a.project_id=p_project_id and a.id=p_reservation_id and app_private.marketplace_scheduled_pilot_driver_live(a.project_id,a.driver_id))
 then raise exception 'SCHEDULED_PILOT_NOT_AUTHORIZED' using errcode='42501';end if;
 select * into ticket from app_private.vrixora_delegated_route_tickets_v1 t
 where t.project_id=p_project_id and t.actor_id=p_actor and t.request_id=p_request_id
 and t.reservation_id=p_reservation_id and t.action='reservation-proof-points'
 and t.consumed_at is null and t.expires_at>clock_timestamp() for update;
 if not found or row(p_origin_lat,p_origin_lng,p_destination_lat,p_destination_lng) is distinct from
 row((ticket.route_facts->>'origin_lat')::numeric,(ticket.route_facts->>'origin_lng')::numeric,(ticket.route_facts->>'destination_lat')::numeric,(ticket.route_facts->>'destination_lng')::numeric)
 then raise exception 'DELEGATED_RESERVATION_TICKET_MISMATCH' using errcode='42501';end if;
 -- Native service RPC preserves immutable saved geometry, pending state,
 -- duration/distance limits and proof uniqueness. No DML bypass.
 proof:=public.service_record_marketplace_scheduled_route(p_project_id,p_reservation_id,p_actor,
 p_origin_lat,p_origin_lng,p_destination_lat,p_destination_lng,p_distance_m,p_duration_seconds);
 if proof is null then raise exception 'SCHEDULED_ROUTE_PROOF_STORE_FAILED';end if;
 update app_private.vrixora_delegated_route_tickets_v1 set consumed_at=clock_timestamp()
 where project_id=ticket.project_id and actor_id=ticket.actor_id and request_id=ticket.request_id;
 return proof;
end $$;
revoke all on function public.service_record_vrixora_delegated_scheduled_route_v1(uuid,uuid,uuid,uuid,numeric,numeric,numeric,numeric,integer,integer) from public,anon,authenticated,service_role;
grant execute on function public.service_record_vrixora_delegated_scheduled_route_v1(uuid,uuid,uuid,uuid,numeric,numeric,numeric,numeric,integer,integer) to service_role;
revoke all on function app_private.vrixora_valid_care_point_v1(jsonb),app_private.vrixora_lock_live_route_grant_v1(uuid,uuid,text),app_private.vrixora_guard_care_route_ticket_v1() from public,anon,authenticated,service_role;
create function public.vrixora_delegated_transport_call_v1(
 p_project uuid,p_action text,p_request uuid,p_args jsonb,p_authorization_ref text default null
) returns jsonb language plpgsql volatile security definer set search_path='' as $$
declare a uuid:=auth.uid();g app_private.vrixora_delegated_operator_grants_v1%rowtype;
 target uuid; required_keys text[]; result jsonb; tx xid8:=pg_current_xact_id();
begin
 if a is null or p_request is null or p_args is null or jsonb_typeof(p_args)<>'object' or pg_column_size(p_args)>8192
 or exists(select 1 from public.project_members m where m.user_id=a)
 or exists(select 1 from public.projects p where p.owner_id=a)
 or not exists(select 1 from auth.users u where u.id=a and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=clock_timestamp())
 then raise exception 'DELEGATED_IDENTITY_REQUIRED' using errcode='42501';end if;
 -- Lock the owner-controlled enable row against concurrent shutdown.
 perform 1 from app_private.vrixora_delegated_console_policy_v1 c join public.projects p on p.id=c.project_id and p.owner_id=c.approved_by
 where c.project_id=p_project and c.enabled and p.slug='tuktuk-control' for share of c;
 if not found then raise exception 'DELEGATED_CONSOLE_DISABLED' using errcode='42501';end if;
 perform 1 from app_private.vrixora_delegated_release_actions_v1 where action=p_action for share;
 if not found then raise exception 'DELEGATED_ACTION_NOT_RELEASED' using errcode='42501';end if;
 -- Lock grant against concurrent revoke/renew; subsequent calls cannot once revoked.
 select * into g from app_private.vrixora_delegated_operator_grants_v1
 where project_id=p_project and actor_id=a and action=p_action for share;
 if not found or g.revoked_at is not null or g.expires_at<=clock_timestamp()
 or not exists(select 1 from public.projects p where p.id=p_project and p.slug='tuktuk-control' and p.owner_id=g.approved_by)
 then raise exception 'DELEGATED_ACTION_DENIED' using errcode='42501';end if;
 -- Exact argument shape; dispatch is static and all ordinary domain constraints
 -- remain in canonical RPCs. No p_project/actor/permission/user override.
 required_keys:=case p_action
 when 'customer-lookup' then array['target_phone']
 when 'customer-register' then array['target_phone','target_display_name']
 when 'reservation-ready' then array[]::text[]
 when 'reservation-drivers' then array['p_vehicle_code']
 when 'reservation-list' then array[]::text[]
 when 'reservation-create' then array['p_customer_id','p_driver_id','p_origin_text','p_origin_lat','p_origin_lng','p_destination_text','p_destination_lat','p_destination_lng','p_vehicle_code','p_pickup_at','p_duration_minutes','p_price_cup','p_notes','p_idempotency_key']
 when 'reservation-proof-points' then array['p_reservation_id']
 when 'reservation-confirm' then array['p_reservation_id','p_price_cup','p_pickup_at','p_channel']
 when 'care-ready' then array[]::text[]
 when 'care-manual-ready' then array[]::text[]
 when 'care-list' then array[]::text[]
 when 'care-prepare' then array['target_customer_id','target_request_key','target_verified_route_id','target_expected_price','target_origin_text','target_destination_text','target_notes']
 when 'care-prepare-manual' then array['target_customer_id','target_request_key','target_verified_route_id','target_expected_price','target_origin_text','target_destination_text','target_notes','target_manual_price','target_manual_reason']
 when 'care-correct' then array['target_old_quote_id','target_customer_id','target_request_key','target_verified_route_id','target_expected_price','target_origin_text','target_destination_text','target_notes','target_price_mode','target_manual_price','target_manual_reason','target_reason']
 when 'care-mark-sent' then array['target_quote_id']
 when 'care-confirm' then array['target_quote_id','target_confirmation_channel','target_confirmation_evidence','target_confirmed_facts']
 when 'care-publish' then array['target_quote_id','target_verified_route_id']
 when 'care-publish-manual' then array['target_quote_id','target_verified_route_id']
 when 'care-job-detail' then array['target_job_id']
 when 'care-proof-ticket' then array['target_origin_point','target_destination_point','target_vehicle_category_code','target_passenger_count']
 else null end;
 if required_keys is null or not (p_args ?& required_keys) or exists(select 1 from jsonb_object_keys(p_args) k where not k=any(required_keys))
 then raise exception 'DELEGATED_ARGUMENTS_INVALID' using errcode='22023';end if;
 if p_action in ('customer-register','reservation-create','reservation-proof-points','reservation-confirm','care-prepare','care-prepare-manual','care-correct','care-mark-sent','care-confirm','care-publish','care-publish-manual','care-proof-ticket') and (p_authorization_ref is null or length(btrim(p_authorization_ref)) not between 5 and 240 or p_authorization_ref~'[[:cntrl:]]')
 then raise exception 'DELEGATED_AUTHORIZATION_REFERENCE_REQUIRED' using errcode='22023';end if;
 if p_action not in ('customer-register','reservation-create','reservation-proof-points','reservation-confirm','care-prepare','care-prepare-manual','care-correct','care-mark-sent','care-confirm','care-publish','care-publish-manual','care-proof-ticket') and p_authorization_ref is not null then raise exception 'DELEGATED_UNEXPECTED_AUTHORIZATION_REFERENCE' using errcode='22023';end if;
 target:=coalesce(p_args->>'target_quote_id',p_args->>'target_old_quote_id',p_args->>'p_reservation_id',p_args->>'target_job_id',p_args->>'target_customer_id',p_args->>'p_customer_id',p_request::text)::uuid;
 -- Only v2 ordinary passenger proofs and quotes from verified actor/project.
 if p_action in ('care-prepare','care-prepare-manual','care-correct','care-publish','care-publish-manual')
 and not exists(select 1 from public.marketplace_admin_care_verified_routes r where r.project_id=p_project and r.actor_user_id=a and r.id=(p_args->>'target_verified_route_id')::uuid and r.care_immediate_v2 and r.service_code='passenger' and r.vehicle_category_code in ('motorcycle','bicitaxi','tricycle','light_car') and r.delegated_request_id is not null)
 then raise exception 'DELEGATED_CARE_PROOF_REQUIRED' using errcode='42501';end if;
 if p_action in ('care-mark-sent','care-confirm','care-publish','care-publish-manual','care-correct')
 and not exists(select 1 from public.marketplace_admin_whatsapp_quotes q where q.project_id=p_project and q.id=target and q.care_immediate_v2 and q.service_code='passenger' and q.vehicle_category_code in ('motorcycle','bicitaxi','tricycle','light_car'))
 then raise exception 'DELEGATED_CARE_QUOTE_REQUIRED' using errcode='42501';end if;
 insert into app_private.vrixora_delegated_operator_audit_v1(project_id,actor_id,action,event,target_id,request_id,authorization_reference)
 values(p_project,a,p_action,'execute',target,p_request,p_authorization_ref);
 insert into app_private.vrixora_delegated_operator_scope_v1 values(pg_backend_pid(),tx,p_project,a,p_action,target);
 case p_action
 when 'customer-lookup' then result:=public.admin_lookup_marketplace_care_customer(p_project,p_args->>'target_phone');
 when 'customer-register' then result:=public.admin_register_marketplace_care_customer(p_project,p_args->>'target_phone',p_args->>'target_display_name');
 when 'reservation-ready' then result:=to_jsonb(public.admin_marketplace_scheduled_assignments_ready(p_project));
 when 'reservation-drivers' then result:=public.admin_list_marketplace_scheduled_drivers(p_project,p_args->>'p_vehicle_code');
 when 'reservation-list' then result:=public.admin_list_marketplace_scheduled_assignments(p_project);
 when 'reservation-create' then result:=public.admin_create_marketplace_scheduled_assignment(p_project,(p_args->>'p_customer_id')::uuid,(p_args->>'p_driver_id')::uuid,p_args->>'p_origin_text',(p_args->>'p_origin_lat')::numeric,(p_args->>'p_origin_lng')::numeric,p_args->>'p_destination_text',(p_args->>'p_destination_lat')::numeric,(p_args->>'p_destination_lng')::numeric,p_args->>'p_vehicle_code',(p_args->>'p_pickup_at')::timestamptz,(p_args->>'p_duration_minutes')::integer,(p_args->>'p_price_cup')::integer,p_args->>'p_notes',(p_args->>'p_idempotency_key')::uuid);
 when 'reservation-proof-points' then
  result:=public.admin_marketplace_scheduled_route_points(p_project,(p_args->>'p_reservation_id')::uuid);
  if result->>'verified_route_id' is null then
   insert into app_private.vrixora_delegated_route_tickets_v1(project_id,actor_id,request_id,action,reservation_id,route_facts,expires_at)
   values(p_project,a,p_request,p_action,target,result,clock_timestamp()+interval '45 seconds');
  end if;
 when 'reservation-confirm' then
  if not exists(select 1 from app_private.marketplace_scheduled_route_proofs r where r.project_id=p_project and r.reservation_id=target)
  then raise exception 'SCHEDULED_PROOF_REQUIRED' using errcode='22023';end if;
  result:=public.admin_record_marketplace_scheduled_customer_confirmation(p_project,(p_args->>'p_reservation_id')::uuid,(p_args->>'p_price_cup')::integer,(p_args->>'p_pickup_at')::timestamptz,p_args->>'p_channel');
 when 'care-ready' then result:=to_jsonb(public.admin_marketplace_care_attested_confirmation_ready(p_project));
 when 'care-manual-ready' then result:=to_jsonb(public.admin_marketplace_care_manual_price_ready(p_project));
 when 'care-list' then select coalesce(jsonb_agg(q),'[]'::jsonb) into result from jsonb_array_elements(public.admin_list_marketplace_whatsapp_quotes(p_project)) q where q->>'care_immediate_v2'='true' and q->>'service_code'='passenger' and q->>'vehicle_category_code' in ('motorcycle','bicitaxi','tricycle','light_car');
 when 'care-prepare' then result:=public.admin_prepare_marketplace_whatsapp_quote(p_project,(p_args->>'target_customer_id')::uuid,(p_args->>'target_request_key')::uuid,(p_args->>'target_verified_route_id')::uuid,(p_args->>'target_expected_price')::numeric,p_args->>'target_origin_text',p_args->>'target_destination_text',p_args->>'target_notes');
 when 'care-prepare-manual' then result:=public.admin_prepare_marketplace_care_manual_quote(p_project,(p_args->>'target_customer_id')::uuid,(p_args->>'target_request_key')::uuid,(p_args->>'target_verified_route_id')::uuid,(p_args->>'target_expected_price')::numeric,p_args->>'target_origin_text',p_args->>'target_destination_text',(p_args->>'target_manual_price')::numeric,p_args->>'target_manual_reason',p_args->>'target_notes');
 when 'care-correct' then result:=public.admin_prepare_marketplace_care_corrected_quote(p_project,(p_args->>'target_customer_id')::uuid,(p_args->>'target_request_key')::uuid,(p_args->>'target_verified_route_id')::uuid,(p_args->>'target_expected_price')::numeric,p_args->>'target_origin_text',p_args->>'target_destination_text',p_args->>'target_notes',(p_args->>'target_old_quote_id')::uuid,p_args->>'target_price_mode',(p_args->>'target_manual_price')::numeric,p_args->>'target_manual_reason',p_args->>'target_reason');
 when 'care-mark-sent' then result:=public.admin_mark_marketplace_whatsapp_quote_sent(p_project,(p_args->>'target_quote_id')::uuid);
 when 'care-confirm' then result:=public.admin_confirm_marketplace_care_quote_attested(p_project,(p_args->>'target_quote_id')::uuid,p_args->>'target_confirmation_channel',p_args->>'target_confirmation_evidence',(p_args->>'target_confirmed_facts')::boolean);
 when 'care-publish' then result:=public.admin_publish_marketplace_whatsapp_accepted_job(p_project,(p_args->>'target_quote_id')::uuid,(p_args->>'target_verified_route_id')::uuid);
 when 'care-publish-manual' then result:=public.admin_publish_marketplace_care_manual_job(p_project,(p_args->>'target_quote_id')::uuid,(p_args->>'target_verified_route_id')::uuid);
 when 'care-job-detail' then result:=public.admin_get_marketplace_job_detail(p_project,(p_args->>'target_job_id')::uuid);

 when 'care-proof-ticket' then
  if not exists(select 1 from app_private.marketplace_care_immediate_v2_policy p where p.project_id=p_project and p.enabled)
  then raise exception 'CARE_IMMEDIATE_V2_DISABLED' using errcode='42501';end if;
  if p_args->>'target_vehicle_category_code' is null or p_args->>'target_vehicle_category_code' not in ('motorcycle','bicitaxi','tricycle','light_car') or jsonb_typeof(p_args->'target_passenger_count') is distinct from 'number' or (p_args->>'target_passenger_count')::integer not between 1 and 64 or (p_args->>'target_vehicle_category_code'='motorcycle' and (p_args->>'target_passenger_count')::integer<>1)
  or not coalesce(app_private.vrixora_valid_care_point_v1(p_args->'target_origin_point'),false) or not coalesce(app_private.vrixora_valid_care_point_v1(p_args->'target_destination_point'),false) or p_args->'target_origin_point'=p_args->'target_destination_point'
  then raise exception 'CARE_PROOF_ARGUMENTS_INVALID' using errcode='22023';end if;
  insert into app_private.vrixora_delegated_route_tickets_v1(project_id,actor_id,request_id,action,reservation_id,route_facts,expires_at)
  values(p_project,a,p_request,p_action,null,p_args,clock_timestamp()+interval '45 seconds');
  result:=jsonb_build_object('proof_ticket',p_request);

 else raise exception 'DELEGATED_ACTION_UNKNOWN' using errcode='42501';
 end case;
 delete from app_private.vrixora_delegated_operator_scope_v1 where backend_pid=pg_backend_pid() and transaction_id=tx;
 return result;
end $$;
revoke all on function public.vrixora_delegated_transport_call_v1(uuid,text,uuid,jsonb,text) from public,anon,authenticated,service_role;
grant execute on function public.vrixora_delegated_transport_call_v1(uuid,text,uuid,jsonb,text) to authenticated;
commit;
