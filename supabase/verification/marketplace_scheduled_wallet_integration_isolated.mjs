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
}catch(e){
 console.error('Fixture section',section,e.code,e.message,e.where??'');
 process.exitCode=1;
}finally{await db.close();}
