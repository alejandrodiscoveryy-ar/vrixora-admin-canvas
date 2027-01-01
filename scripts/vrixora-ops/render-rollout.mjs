#!/usr/bin/env node
// Offline renderer only. NO DB connection, no environment credentials, no
// arbitrary SQL input. Its output is a *review candidate*, never auto applied.
import {readFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
const src=(file)=>readFileSync(new URL('../../docs/security/'+file,import.meta.url),'utf8');
const bootstrap=src('vrixora-delegated-bootstrap-v1-candidate.sql');
const core=src('vrixora-delegated-operator-v1-candidate.sql');
const release=src('vrixora-delegated-release-profile-read-v1-candidate.sql');
const nextReads=src('vrixora-delegated-release-next-reads-v1-candidate.sql');
const hash=s=>createHash('md5').update(s).digest('hex');
function body(sql,name){
 const match=sql.match(new RegExp('create (?:or replace )?function '+name.replaceAll('.','\\.')+'\\([\\s\\S]+?as\\s+(\\$[\\w]*\\$)([\\s\\S]+?)\\1;','i'));
 if(!match)throw Error('Reviewed function missing: '+name);return hash(match[2]);
}
// 2027-01-01 read-only pg_proc metadata; these are function source hashes,
// NOT credential hashes. All checks are performed in the migration transaction
// before opening the schema. A native update requires re-review; no overrides.
const profileDependencies=[
 ['public.admin_tuktuk_company_profile_v2(uuid,uuid)','9d84d3f4b14ab7f15df1df21a7e4083a',false,'s',true],
 ['app_private.admin_tuktuk_company_profile_v2(uuid,uuid)','c1365e5f672b0e99d963fbba15dbec76',true,'s',true],
 ['app_private.tuktuk_company_actor()','e92b73f951a24fcf49a84312cd33411c',true,'s',true],
 ['app_private.tuktuk_company_contact_get(uuid)','5bc9d9a5e1e0e0b72b4a0f666a8f4638',true,'s',true]
];
const nativeCore=[
 ['app_private.tuktuk_company_manager(uuid)','5286dc1d50bd7503f37fa944cd387029',true,'s',true],
 ['public.admin_get_marketplace_driver_360(uuid,uuid)','a52ea7645ac595ce417ce2251a96e224',true,'s',true],
 ['public.admin_get_marketplace_driver_financial_360(uuid,uuid)','8efddd0c4ed841952ecdff2aa1116cdb',true,'s',true],
 ['public.admin_get_marketplace_driver_record(uuid,uuid,integer,timestamptz,uuid)','2dfe72ea7d96b2af19abee211ee25995',true,'s',true],
 ...profileDependencies
];
const bootDefs=[
 ['public.vrixora_delegated_actor_setup_v1(uuid)',body(bootstrap,'public.vrixora_delegated_actor_setup_v1'),true,'s',true],
 ['public.vrixora_owner_check_delegated_actor_setup_v1(uuid,uuid)',body(bootstrap,'public.vrixora_owner_check_delegated_actor_setup_v1'),true,'s',true]
];
const installedCore=[
 ['app_private.tuktuk_company_manager(uuid)',body(core,'app_private.tuktuk_company_manager'),true,'s',true],
 ['app_private.vrixora_delegated_operator_scope_matches_v1(uuid,text[])',body(core,'app_private.vrixora_delegated_operator_scope_matches_v1'),true,'s',false],
 ['app_private.vrixora_delegated_release_allows_v1(text)',body(core,'app_private.vrixora_delegated_release_allows_v1'),true,'s',false],
 ['public.vrixora_delegated_operator_call_v1(uuid,text,uuid,jsonb,text)',body(core,'public.vrixora_delegated_operator_call_v1'),true,'v',true],
 ['public.vrixora_owner_set_delegated_action_v1(uuid,uuid,text,boolean,timestamptz)',body(core,'public.vrixora_owner_set_delegated_action_v1'),true,'v',true],
 ['public.vrixora_owner_set_delegated_console_v1(uuid,boolean)',body(core,'public.vrixora_owner_set_delegated_console_v1'),true,'v',true],
 ['public.vrixora_owner_delegated_console_status_v1(uuid)',body(core,'public.vrixora_owner_delegated_console_status_v1'),true,'s',true],
 ['public.vrixora_delegated_console_status_v1(uuid)',body(core,'public.vrixora_delegated_console_status_v1'),true,'s',true],
 ...profileDependencies,...bootDefs
];
// Live metadata read on 1 January, after approved core installation.
// Patched driver reads have different hashes from the pre-core definitions.
const nextReadDependencies=[
 ['public.admin_get_marketplace_driver_360(uuid,uuid)','68aca6558ae0d6633d320f535b225c2b',true,'s',true],
 ['public.admin_get_marketplace_driver_financial_360(uuid,uuid)','ba263337262fd8b07f4a2e30824f8a78',true,'s',true],
 ['public.admin_get_marketplace_driver_record(uuid,uuid,integer,timestamptz,uuid)','a3d5fc77012c1faeb3f694205900751d',true,'s',true],
 ['public.tuktuk_company_contract_history(uuid)','06730eebf359ffe77b258daceb40f132',false,'s',true],
 ['app_private.tuktuk_company_contract_history(uuid)','2e689595429a3979896e4d13bddeb79e',true,'s',true],
 ['public.tuktuk_company_manual_days_v1(uuid,uuid)','d40ed0b27a786863c87ca19c529d944f',false,'v',true],
 ['app_private.tuktuk_company_manual_days_v1(uuid,uuid)','b4b85618ad193c0c3dd2396d7443bf39',true,'s',true],
 ['app_private.wallet_withdrawal_hold(uuid,uuid)','ed0c09ddbcc8f8c292178628df658f15',true,'s',false],
 ['app_private.marketplace_cash_refund_hold(uuid,uuid)','f484c8a324ea1040e5234880a01f3f49',true,'s',false],
 ['app_private.marketplace_wallet_reserved_balance(uuid,uuid)','3aa1342a414cc2c072fc5043ce066e3d',true,'s',false],
 ['app_private.marketplace_wallet_source_balances(uuid,uuid)','2fb22570baa4f49e69bff48be7d0c8e2',true,'s',false],
 ['app_private.cash_refund_balance_snapshot_v1(uuid,uuid,uuid)','1e73867fa08a9b4ba593d51b3265d3fb',false,'s',false],
];
function guard(expected){
 const values=expected.map(([signature,md5,definer,volatility,auth])=>"('"+signature+"','"+md5+"',"+definer+",'"+volatility+"',"+auth+")").join(',\n');
 return `do $rollout_guard$
declare mismatch text;
begin
 with expected(signature,md5,definer,volatility,authenticated_exec) as (values
 ${values}
 )
 select string_agg(e.signature,',') into mismatch
 from expected e left join pg_proc p on p.oid=to_regprocedure(e.signature)
 where not coalesce(md5(p.prosrc)=e.md5 and p.prosecdef=e.definer and p.provolatile::text=e.volatility
 and pg_get_userbyid(p.proowner)='postgres'
 and p.proconfig @> array['search_path=""']
 and not has_function_privilege('anon',p.oid,'EXECUTE')
 and not has_function_privilege('service_role',p.oid,'EXECUTE')
 and p.proacl::text=case when e.authenticated_exec then '{postgres=X/postgres,authenticated=X/postgres}' else '{postgres=X/postgres}' end
 and has_function_privilege('authenticated',p.oid,'EXECUTE')=e.authenticated_exec,false);
 if mismatch is not null then raise exception 'DELEGATED_ROLLOUT_DRIFT: %',mismatch;end if;
end $rollout_guard$;`;
}
function render(sql,check){
 const marker="set local statement_timeout=";
 const at=sql.indexOf(';',sql.indexOf(marker));if(at<0)throw Error('Reviewed transaction guard missing');
 return sql.slice(0,at+1)+'\n'+guard(check)+'\n'+sql.slice(at+1);
}
const stages={
 bootstrap:()=>render(bootstrap,nativeCore),
 core:()=>render(core,[...nativeCore,...bootDefs]),
 'profile-read':()=>render(release,installedCore),
 'next-reads':()=>render(nextReads,[...installedCore,...nextReadDependencies])
};
const [stage,...extra]=process.argv.slice(2);
if(!Object.hasOwn(stages,stage)||extra.length){process.stderr.write('Uso: node scripts/vrixora-ops/render-rollout.mjs bootstrap|core|profile-read|next-reads\nSolo genera SQL candidato; nunca ejecuta.\n');process.exitCode=1;}
else process.stdout.write(stages[stage]());
