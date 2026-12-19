import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {spawn,execFileSync} from "node:child_process";

const id=process.env.TUKTUK_DISPOSABLE_POSTGRES;
if (!/^wallet-transfer-ci-[0-9]+$/.test(id??"")) throw Error("Explicit disposable container name required");
const runargs=["exec","-i",id,"psql","-X","-U","postgres","-d","wallet_fixture","-v","ON_ERROR_STOP=1","-Atq"];
const run=(input,label="fixture")=>execFileSync("docker",["exec","-e","PGAPPNAME="+label,...runargs.slice(1)],{input,encoding:"utf8",maxBuffer:8*1024*1024});
const asyncRun=(input,label)=>new Promise(resolve=>{
 const p=spawn("docker",["exec","-e","PGAPPNAME="+label,...runargs.slice(1)]);
 let stderr="",stdout="";
 p.stderr.on("data",d=>stderr+=d);p.stdout.on("data",d=>stdout+=d);
 p.on("close",code=>resolve({code,stdout,stderr}));p.stdin.end(input);
});
const file=p=>readFileSync(p,"utf8");
const core=file("docs/security/mi-tuktuk-impulsa-finance-adapter-candidate.sql");
const func=(src,name)=>{
 const start=src.indexOf("CREATE OR REPLACE FUNCTION "+name+"(");
 const end=src.indexOf("$function$",src.indexOf("$function$",start)+10);
 assert.ok(start>=0&&end>=0);return src.slice(start,end+10)+";";
};
const extra={
 "/tmp/impulsa-wallet-adapter.sql":[...(core.match(/ALTER TABLE public\.wallet_transactions ADD CONSTRAINT [\s\S]*?;/g)||[]),func(core,"app_private.marketplace_classify_wallet_transaction")].join("\n"),
 "/tmp/impulsa-acceptance-adapter.sql":[file("supabase/verification/impulsa_finance_reservation_baseline.sql"),...["public.accept_job","app_private.finish_marketplace_job_core","public.list_my_marketplace_available_jobs"].map(n=>func(core,n))].join("\n")
};
const sql=file("supabase/verification/wallet_credit_engine_fixture.sql").split("\n").map(line=>{
 if(line.startsWith("\\set"))return "";
 if(line.startsWith("\\i ")){const path=line.slice(3).trim();return extra[path]||file(path);}
 return line;
}).join("\n");
const p="10000000-0000-0000-0000-000000000001";
const operator="90000000-0000-0000-0000-000000000002", verifier="90000000-0000-0000-0000-000000000001";
const u=(n)=>"20000000-0000-0000-0000-0000000000"+String(n).padStart(2,"0");
const [a,b,c,d,e]=[91,92,93,94,95].map(u);
const assume=x=>`select set_config('request.jwt.claim.sub','${x}',false);`;
const migrate="supabase/migrations/20261219234500_marketplace_verified_wallet_account_transfer.sql";
const header=file("supabase/verification/marketplace_wallet_account_transfer_isolated.sql").split("\ndo $$")[0];
run(sql+"\n"+file(migrate)+"\n"+header+`
 insert into app_private.marketplace_wallet_transfer_policy values('${p}',true);
 ${[a,b,c,d,e].map((x,i)=>`select pg_temp.add_driver('${x}','parallel-v${i+1}');`).join("\n")}
 select pg_temp.confirm_topup('${a}',1000);
 select pg_temp.confirm_topup('${d}',1000);
 ${assume(verifier)}
 select public.admin_record_marketplace_wallet_identity_verification('${p}','${a}','${b}','PARALLEL-A1');
 select public.admin_record_marketplace_wallet_identity_verification('${p}','${a}','${c}','PARALLEL-A2');
 select public.admin_record_marketplace_wallet_identity_verification('${p}','${d}','${e}','PARALLEL-B1');
`);
const transfer=(source,dest,amount,ref)=>assume(operator)+`select public.admin_transfer_marketplace_real_balance('${p}','${source}','${dest}',${amount},'${ref}','synthetic parallel case',gen_random_uuid());`;
const sleep=ms=>new Promise(resolve=>setTimeout(resolve,ms));
const waitFor=async(q,expected)=>{
 for(let i=0;i<12;i++){if(run(q).trim()===expected)return;await sleep(100);}
 assert.fail("Did not see expected PostgreSQL lock overlap: "+q);
};
const overlap=async(source,action1,action2)=>{
 const blocker=asyncRun(`begin; select 1 from public.wallets where project_id='${p}' and user_id='${source}' for update; select pg_sleep(5);commit;`,"wallet_barrier");
 await waitFor("select count(*) from pg_stat_activity where application_name='wallet_barrier' and wait_event='PgSleep';","1");
 const a1=asyncRun(action1,"wallet_parallel_1"),a2=asyncRun(action2,"wallet_parallel_2");
 await waitFor("select count(*) from pg_stat_activity where application_name in ('wallet_parallel_1','wallet_parallel_2') and wait_event_type='Lock';","2");
 const out=await Promise.all([a1,a2,blocker]);assert.equal(out[2].code,0,out[2].stderr);return out.slice(0,2);
};
const assertSingleTransfer=out=>{
 assert.equal(out.filter(r=>r.code===0).length,1,JSON.stringify(out));
 assert.match(out.find(r=>r.code!==0).stderr,/WALLET_TRANSFER_INSUFFICIENT_PAID_FUNDS/);
};
let out=await overlap(a,transfer(a,b,700,"PARALLEL-A1"),transfer(a,c,700,"PARALLEL-A2"));
assertSingleTransfer(out);
assert.equal(run(`select count(*)||':'||(sum(amount_delta)=0)::text from public.wallet_transactions where user_id in ('${a}','${b}','${c}') and source_type='account_transfer';`).trim(),"2:true");
assert.equal(Number(run(`select app_private.marketplace_wallet_available_balance('${p}','${a}');`).trim()),300);
assert.equal(Number(run(`select sum(app_private.marketplace_wallet_available_balance('${p}',user_id)) from public.wallets where user_id in ('${b}','${c}');`).trim()),700);
assert.equal(Number(run(`select count(*) from public.topups where user_id in ('${b}','${c}');`).trim()),0);

out=await overlap(d,transfer(d,e,700,"PARALLEL-B1"),transfer(d,e,700,"PARALLEL-B1"));
assert.ok(out.every(x=>x.code===0),JSON.stringify(out));
assert.equal(out.filter(x=>x.stdout.includes('"repeated": true')).length,1);
assert.equal(Number(run(`select count(*) from public.wallet_transactions where user_id='${e}' and source_type='account_transfer';`).trim()),1);
console.log("Concurrent wallet row contention, conservation and replay proven with isolated PostgreSQL.");
