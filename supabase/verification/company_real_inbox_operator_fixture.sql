\set ON_ERROR_STOP on
\ir ../../docs/security/tuktuk-company-real-inbox-operator-candidate.sql
reset role;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
do $$begin
 if app_private.tuktuk_company_admin_inbox_operator('00000000-0000-0000-0000-000000000100') then raise exception 'members.manage alone allowed operations';end if;
 begin perform app_private.tuktuk_company_admin_inbox_select('00000000-0000-0000-0000-000000000100',current_setting('v2.rev2')::uuid,'00000000-0000-0000-0000-000000000894');raise exception 'no operation permission';exception when insufficient_privilege then null;end;
end $$;
-- In this disposable fixture only, owner can manage operations as on real Admin.
create or replace function app_private.has_project_permission(target_project_id uuid,target_permission text) returns boolean language sql stable security definer set search_path='' as $$select exists(select 1 from public.project_members where project_id=target_project_id and user_id=auth.uid() and role='owner' and target_permission in ('members.manage','marketplace.manage'))$$;
do $$declare a app_private.tuktuk_company_dispatch_approvals%rowtype;begin
 if not app_private.tuktuk_company_admin_inbox_operator('00000000-0000-0000-0000-000000000100') then raise exception 'operator gate failed';end if;
 select * into strict a from app_private.tuktuk_company_dispatch_approvals where id=current_setting('v2.appr1')::uuid;
 if app_private.tuktuk_company_admin_review_exact_route(a.project_id,a.order_id,a.route_id,a.request_key)<>a.id then raise exception 'review idempotency failed';end if;
 if app_private.tuktuk_company_admin_inbox_select(a.project_id,current_setting('v2.rev2')::uuid,'00000000-0000-0000-0000-000000000894')<>current_setting('v2.rev2')::uuid then raise exception 'selection retry failed';end if;
 begin perform app_private.tuktuk_company_admin_inbox_roster(a.project_id,a.id,'');raise exception 'selected route roster reused';exception when invalid_parameter_value then null;end;
 begin perform app_private.tuktuk_company_admin_review_exact_route(a.project_id,a.order_id,gen_random_uuid(),gen_random_uuid());raise exception 'invented route reviewed';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',false);
do $$begin
 begin perform app_private.tuktuk_company_admin_inbox_select('00000000-0000-0000-0000-000000000100',current_setting('v2.rev2')::uuid,gen_random_uuid());raise exception 'company chose driver';exception when insufficient_privilege then null;end;
 if has_function_privilege('authenticated','public.admin_tuktuk_company_verified_requests(uuid,integer,timestamptz,uuid)','execute') or has_function_privilege('authenticated','public.admin_tuktuk_company_select_revision(uuid,uuid,uuid)','execute') then raise exception 'candidate public grants';end if;
 if exists(select 1 from public.jobs) or exists(select 1 from public.job_assignments) or exists(select 1 from public.wallet_transactions) then raise exception 'native mutation';end if;
end $$;
\echo PASS: independent operations permission, exact review/selection retry, no public grants or native writes.
