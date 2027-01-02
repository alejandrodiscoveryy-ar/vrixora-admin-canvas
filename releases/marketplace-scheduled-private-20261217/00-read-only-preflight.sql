-- Catalog only. Read-only. No rider/driver records, tokens, or changes.
begin read only;
with expected(signature,fp) as (values
  ('public.admin_cancel_assisted_marketplace_job(uuid,uuid,text,text,uuid)','64f5e487341a696f782f2fd6bae2ba7a'),
  ('public.cancel_marketplace_customer_job(uuid,text,uuid,text,uuid)','f1b73ec11fd0598f89f6673fdadb91aa'),
  ('app_private.marketplace_recover_cancelled_job(uuid,uuid,uuid,text,uuid)','e94d922352d33562510f56572a6129ab'),
  ('app_private.finish_marketplace_job_core(uuid,text,uuid,uuid,text,uuid)','f44bd5e8fe42a03c1a1fda9085f2fc66'),
  ('public.admin_resolve_marketplace_incident(uuid,uuid,text,text,uuid)','435c269a247c5451a9033fe5b095a7bb'),
  ('public.cancel_my_marketplace_job(uuid,text,uuid)','fa8701dbe0768f7e919af4cae7e7d499'),
  ('public.accept_job(uuid,text,uuid)','7073012ef947182179cea75842e28a48')
)
select signature, fp as expected_fingerprint, md5(pg_get_functiondef(to_regprocedure(signature))) actual_fingerprint,
       coalesce(fp=md5(pg_get_functiondef(to_regprocedure(signature))),false) baseline_matches
from expected order by signature;

select relation,to_regclass(relation) is not null as present from (values
 ('app_private.marketplace_scheduled_assignments'), ('app_private.marketplace_scheduled_assignment_policy'),
 ('app_private.marketplace_scheduled_commercial_links'), ('app_private.marketplace_scheduled_commercial_policy'),
 ('app_private.marketplace_scheduled_push_policy'), ('app_private.marketplace_scheduled_pilot_accounts'),
 ('public.marketplace_admin_care_jobs'), ('public.notification_outbox')
) r(relation);
rollback;
