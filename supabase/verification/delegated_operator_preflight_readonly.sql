-- READ-ONLY exact production metadata preflight. Captured 2027-01-01.
-- This must return exactly 20 rows, all ok=true, before any reviewed installation.
-- Never substitute this for full schema-only staging/authorization tests.
with expected(signature,body_md5,definer,volatility,auth_exec,owner) as (values
  ('app_private.accept_job_with_attested_actor_v1(uuid, text, uuid, boolean, uuid, uuid, numeric, text, text, boolean)','c3770f2f52b0666d7bf8a4ae689413ae',true,'v',false,'postgres'),
  ('app_private.marketplace_scheduled_admin_actor(uuid)','243e0e2f253b300937f68517cd35886d',false,'s',false,'postgres'),
  ('app_private.require_marketplace_care_manual_admin(uuid)','2ef1bb7df1fe8e6d352a926ce4542774',false,'v',false,'postgres'),
  ('app_private.tuktuk_company_manager(uuid)','5286dc1d50bd7503f37fa944cd387029',true,'s',true,'postgres'),
  ('public.admin_get_marketplace_driver_360(uuid, uuid)','a52ea7645ac595ce417ce2251a96e224',true,'s',true,'postgres'),
  ('public.admin_get_marketplace_driver_financial_360(uuid, uuid)','8efddd0c4ed841952ecdff2aa1116cdb',true,'s',true,'postgres'),
  ('public.admin_get_marketplace_driver_record(uuid, uuid, integer, timestamp with time zone, uuid)','2dfe72ea7d96b2af19abee211ee25995',true,'s',true,'postgres'),
  ('public.admin_get_marketplace_job_detail(uuid, uuid)','996da6af48c48edb981171628b7fff81',true,'v',true,'postgres'),
  ('public.admin_list_marketplace_whatsapp_quotes(uuid)','384c48cd77b19d14933842b0b5356b47',true,'v',true,'postgres'),
  ('public.admin_lookup_marketplace_care_customer(uuid, text)','da1de927d5c8f43e3b53be51a886304e',true,'v',true,'postgres'),
  ('public.admin_mark_marketplace_whatsapp_quote_sent(uuid, uuid)','32afeaff099ed54761861d013c1ac326',true,'v',true,'postgres'),
  ('public.admin_marketplace_direct_assignment_ready_v1(uuid)','7524b75b56f890e31837c5d815e06cf5',true,'s',true,'postgres'),
  ('public.admin_prepare_marketplace_whatsapp_quote(uuid, uuid, uuid, uuid, numeric, text, text, text)','f311a9c227288189b35526a3cd437f46',true,'v',true,'postgres'),
  ('public.admin_publish_marketplace_care_job(uuid, uuid, uuid, text, text, text, text, jsonb, jsonb, numeric, integer, numeric, text, numeric, text, uuid)','055994544d1958d97b4accb9f3a21036',true,'v',true,'postgres'),
  ('public.admin_publish_marketplace_whatsapp_accepted_job(uuid, uuid, uuid)','f75b501d456107a9a37de7920955d715',true,'v',true,'postgres'),
  ('public.admin_register_marketplace_care_customer(uuid, text, text)','2d10c62153573b7642382f3c7361dac9',true,'v',true,'postgres')
), checks as (
select e.signature as check_name,coalesce(
 md5(p.prosrc)=e.body_md5 and p.prosecdef=e.definer and p.provolatile::text=e.volatility
 and pg_get_userbyid(p.proowner)=e.owner and has_function_privilege('authenticated',p.oid,'EXECUTE')=e.auth_exec
 and not has_function_privilege('anon',p.oid,'EXECUTE')
 and p.proconfig @> array['search_path=""'],false) as ok
from expected e left join pg_proc p on p.oid=to_regprocedure(e.signature)
union all select 'candidate_objects_absent',not exists(
 select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='app_private' and c.relname like 'vrixora_delegated_%')
 and not exists(select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname in ('app_private','public') and (p.proname like 'vrixora_delegated_%' or p.proname like 'vrixora_owner_%delegated%'))
 and not exists(select 1 from pg_attribute a where a.attrelid=to_regclass('public.marketplace_admin_care_verified_routes') and a.attname='delegated_request_id' and not a.attisdropped)
union all select 'auth_identity_columns',(select count(*)=5 from pg_attribute a where a.attrelid=to_regclass('auth.users') and a.attname in ('id','email_confirmed_at','deleted_at','is_anonymous','banned_until') and not a.attisdropped)
union all select 'native_reservation_pilot_trigger',exists(select 1 from pg_trigger t where t.tgrelid=to_regclass('app_private.marketplace_scheduled_assignments') and t.tgfoid=to_regprocedure('app_private.marketplace_scheduled_pilot_write()') and not t.tgisinternal and t.tgenabled='O')
 and to_regprocedure('app_private.marketplace_scheduled_pilot_member(uuid,uuid,text)') is not null
 and to_regprocedure('app_private.marketplace_scheduled_unscoped_admin_actor(uuid)') is not null
union all select 'dependency_rls',(select count(*)=23 and bool_and(c.relrowsecurity) from pg_class c join pg_namespace n on n.oid=c.relnamespace where (n.nspname='auth' and c.relname='users') or (n.nspname='public' and c.relname in ('projects','project_members','customers','profiles','driver_profiles','vehicles','driver_vehicle_assignments','jobs','service_requests','marketplace_admin_care_verified_routes','commission_reservations','wallet_transactions','tuktuk_company_accounts')) or (n.nspname='app_private' and c.relname in ('marketplace_scheduled_assignment_policy','marketplace_scheduled_assignments','marketplace_scheduled_commercial_links','marketplace_scheduled_commercial_policy','marketplace_scheduled_customer_confirmations','marketplace_scheduled_driver_scope','marketplace_scheduled_pilot_accounts','marketplace_scheduled_push_policy','marketplace_scheduled_route_proofs')))
)
select check_name,ok from checks order by check_name;
