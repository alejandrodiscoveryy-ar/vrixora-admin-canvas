import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import {PGlite} from '@electric-sql/pglite';
import {readFileSync} from 'node:fs';
const db=new PGlite();
const read=p=>readFileSync(p,'utf8');
const core=read('docs/security/mi-tuktuk-impulsa-finance-adapter-candidate.sql');
const func=(src,name)=>{
 const start=src.indexOf('CREATE OR REPLACE FUNCTION '+name+'(');
 if(start<0) throw Error('Missing '+name);
 const end=src.indexOf('$function$',src.indexOf('$function$',start)+10);
 if(end<0) throw Error('Missing end '+name);
 return src.slice(start,end+10)+';';
};
const extra={
 '/tmp/impulsa-wallet-adapter.sql':[...(core.match(/ALTER TABLE public\.wallet_transactions ADD CONSTRAINT [\s\S]*?;/g)||[]),func(core,'app_private.marketplace_classify_wallet_transaction')].join('\n'),
 '/tmp/impulsa-acceptance-adapter.sql':[read('supabase/verification/impulsa_finance_reservation_baseline.sql'),...['public.accept_job','app_private.finish_marketplace_job_core','public.list_my_marketplace_available_jobs'].map(n=>func(core,n))].join('\n')
};
let file=read('supabase/verification/wallet_credit_engine_fixture.sql');
let buffer='',section=0;
try {
 for(const line of file.split('\n')){
  if(line.startsWith('\\set'))continue;
  if(line.startsWith('\\i ')){
   if(buffer.trim())await db.exec(buffer);
   buffer='';
   const path=line.slice(3).trim();
   await db.exec(extra[path]||read(path));
   console.log('applied',++section,path);
  }else buffer+=line+'\n';
 }
 if(buffer.trim())await db.exec(buffer);
 console.log('canonical wallet fixture passed');
 for(const path of [
   'supabase/verification/marketplace_scheduled_wallet_integration_isolated.sql',
   'docs/security/marketplace-scheduled-commercial-bridge-candidate.sql',
   'docs/security/marketplace-scheduled-wallet-snapshot-candidate.sql',
   'docs/security/marketplace-scheduled-finance-core-candidate.sql',
   'docs/security/marketplace-scheduled-real-job-adapter-candidate.sql',
   'supabase/verification/marketplace_scheduled_wallet_cases_isolated.sql',
   'supabase/verification/marketplace_scheduled_real_job_isolated.sql',
 ]) {
   await db.exec(read(path));
   console.log('applied',++section,path);
 }
 console.log('scheduled candidate passed using the canonical synthetic wallet fixture');
 await db.exec(read('supabase/verification/marketplace_scheduled_care_capacity_isolated.sql'));
 console.log('canonical immediate passenger capacity and reserve-only acceptance passed');
 if(process.env.MARKETPLACE_SYNTHETIC_CANCEL_DEFINITIONS) {
 const cancellationDefinitions=pathToFileURL(resolve(process.env.MARKETPLACE_SYNTHETIC_CANCEL_DEFINITIONS)+"/");
 const source="";
 const extract=(file,marker)=>{
   const s=read(source+file), start=s.indexOf(marker), b=s.indexOf("$$",start), e=s.indexOf("$$;",b+2);
   if(start<0||b<0||e<0) throw Error("missing "+marker);
   return s.slice(start,e+3);
 };
 await db.exec(`alter table public.jobs add column if not exists incident_from_status text;
 alter table app_private.marketplace_scheduled_assignments add column cancelled_at timestamptz;
 create function app_private.resolve_marketplace_customer_session(uuid,text) returns uuid language sql stable as $$
 select case when $2='synthetic-session' then current_setting('test.customer_id')::uuid end $$;`);
 for(const [file,marker] of [
 ["supabase/migrations/20260914150000_tuktuk_marketplace_jobs_state_machine.sql","create or replace function app_private.marketplace_job_transition_allowed("],
 ["supabase/migrations/20260914170000_tuktuk_marketplace_work_trial.sql","create or replace function public.cancel_my_marketplace_job("],
 ["supabase/migrations/20260914180000_tuktuk_marketplace_privacy_rls_rpc.sql","create or replace function public.cancel_marketplace_customer_job("],
 ]) if(marker.includes("transition_allowed")) await db.exec(extract(file,marker));
 for(const role of ["driver","customer","admin"]) await db.exec(read(new URL(role+'-cancel-baseline.sql', cancellationDefinitions)));
 const views=read(source+"docs/security/marketplace-scheduled-real-job-views-candidate.sql");
 await db.exec(views.slice(views.indexOf("create function app_private.marketplace_guard_scheduled_linked_cancellation()"),views.lastIndexOf("commit;")));
 await db.exec(read('docs/security/marketplace-scheduled-availability-candidate.sql'));
 await db.exec(read('docs/security/marketplace-scheduled-cancellation-safety-candidate.sql'));
 await db.exec(read('supabase/verification/marketplace_scheduled_financial_cancellation_isolated.sql'));
 console.log("Actual canonical cancellation fixture passed for driver/customer/Admin");

 }
 if(process.env.MARKETPLACE_SCHEDULED_MANUAL_FINISH_ISOLATED==='1') {
   await db.exec(`alter table app_private.marketplace_scheduled_assignments
       add column duration_minutes integer not null default 30 check(duration_minutes between 5 and 720);
     alter table public.marketplace_driver_customer_ratings
       add column customer_id uuid, add column stars smallint, add column internal_note text,
       add column idempotency_key uuid;
     create unique index fixture_driver_customer_rating_job
       on public.marketplace_driver_customer_ratings(project_id,job_id);
     create unique index fixture_driver_customer_rating_key
       on public.marketplace_driver_customer_ratings(project_id,driver_user_id,idempotency_key);
     create function app_private.marketplace_scheduled_pilot_driver_live(uuid,uuid)
     returns boolean language sql stable as $$
       select exists(select 1 from public.driver_profiles
        where project_id=$1 and user_id=$2 and status='active' and suspended_at is null)
     $$;`);
   await db.exec(read('supabase/migrations/20261226151200_marketplace_private_scheduled_manual_finish.sql'));
   await db.exec(read('supabase/verification/marketplace_scheduled_manual_finish_isolated.sql'));
   console.log('private manual finish passed in disposable PostgreSQL');
 }
 if(process.env.MARKETPLACE_WALLET_TRANSFER_ISOLATED==='1') {
   await db.exec(read('supabase/migrations/20261219234500_marketplace_verified_wallet_account_transfer.sql'));
   await db.exec(read('supabase/migrations/20261230121759_marketplace_wallet_owner_authorized_transfer.sql'));
   await db.exec(read('supabase/verification/marketplace_wallet_account_transfer_isolated.sql'));
   console.log('verified paid wallet transfer passed in disposable PostgreSQL');
 }
}catch(e){
 console.error('Fixture section',section,e.code,e.message,e.where??'');
 process.exitCode=1;
}finally{await db.close();}
