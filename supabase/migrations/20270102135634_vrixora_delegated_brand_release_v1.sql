-- One exact owner-approved brand action; no lease, no upload, no catalog mutation.
do $$begin
 if not exists(select 1 from pg_proc p where p.oid='app_private.vrixora_brand_require_lease_v1(uuid)'::regprocedure and md5(pg_get_functiondef(p.oid))='45d6b8a6461d627e7d1c3b79a064f91c' and p.proacl::text='{postgres=X/postgres}')
 or not exists(select 1 from pg_proc p where p.oid='app_private.vrixora_brand_scope_v1(text,text)'::regprocedure and md5(pg_get_functiondef(p.oid))='1f1cbc8931aaab8574871b12170f089c' and p.proacl::text='{postgres=X/postgres}')
 or not exists(select 1 from pg_proc p where p.oid='app_private.vrixora_brand_storage_insert_v1(text,text)'::regprocedure and md5(pg_get_functiondef(p.oid))='bf9942bc7d3a93afe94eead0af43cb43' and p.proacl::text='{postgres=X/postgres,authenticated=X/postgres}')
 or not exists(select 1 from pg_proc p where p.oid='public.admin_save_app_brand_asset_v1(uuid,text,text,text,bigint)'::regprocedure and md5(pg_get_functiondef(p.oid))='902b328f9d30063d648f9873df67dfc9' and p.proacl::text='{postgres=X/postgres,authenticated=X/postgres}')
 or not exists(select 1 from pg_proc p where p.oid='public.vrixora_owner_set_delegated_action_v1(uuid,uuid,text,boolean,timestamptz)'::regprocedure and md5(pg_get_functiondef(p.oid))='6787ee626c9aba72c95d07ed81162064' and p.proacl::text='{postgres=X/postgres,authenticated=X/postgres}')
 or not exists(select 1 from pg_proc p where p.oid='public.vrixora_prepare_brand_upload_v1(uuid,text,text,text,bigint,text)'::regprocedure and md5(pg_get_functiondef(p.oid))='a60adebd3254bc91e06f8cf7c952e7a3' and p.proacl::text='{postgres=X/postgres,authenticated=X/postgres}')
 or not exists(select 1 from pg_constraint where conrelid='app_private.app_brand_assets_v1'::regclass and conname='app_brand_assets_v1_cliente_no_mascot' and convalidated)
 or not coalesce((select relrowsecurity from pg_class where oid='app_private.vrixora_brand_upload_ticket_v1'::regclass),false)
 or not exists(select 1 from pg_policies where schemaname='storage' and tablename='objects' and policyname='vrixora_delegated_brand_insert_v1' and cmd='INSERT')
 or (select count(*) from app_private.vrixora_delegated_release_actions_v1)<>51
 or (select count(*) from app_private.vrixora_delegated_operator_grants_v1 where revoked_at is null and expires_at>now())<>40
 or exists(select 1 from app_private.vrixora_delegated_operator_grants_v1 where action='brand-cliente-conductor')
 or exists(select 1 from app_private.vrixora_brand_upload_ticket_v1)
 then raise exception 'BRAND_RELEASE_PREFLIGHT_FAILED';end if;
 insert into app_private.vrixora_delegated_release_actions_v1(action,release_reference)
 values('brand-cliente-conductor','Owner approved #695; tested da8bca81; deployed ee68ca6a; exact Cliente 3 and Conductor 4 resources, ticket/lease/audit');
end $$;
