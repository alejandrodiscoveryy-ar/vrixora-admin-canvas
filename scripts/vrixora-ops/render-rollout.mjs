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
const operationalReads=src('vrixora-delegated-operational-reads-v1-candidate.sql');
const companyWrites=src('vrixora-delegated-release-company-writes-v1-candidate.sql');
const hash=s=>createHash('md5').update(s).digest('hex');
function sourceBody(sql,name){
 const match=sql.match(new RegExp('create (?:or replace )?function '+name.replaceAll('.','\\.')+'\\([\\s\\S]+?as\\s+(\\$[\\w]*\\$)([\\s\\S]+?)\\1;','i'));
 if(!match)throw Error('Reviewed function missing: '+name);return match[2];
}
const body=(sql,name)=>hash(sourceBody(sql,name));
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
// Metadata-only production read contracts. No table data or credentials.
const operationalReadDependencies=[
 ['public.admin_list_marketplace_drivers(uuid,integer,timestamptz,uuid)','0e2f3abab1726d0834b83b54a0c73fa2',true,'v',true],
 ['public.admin_list_marketplace_jobs(uuid,text,text,integer,timestamptz,uuid)','e2ca4f9a847e88b33f6b982f6b745c1b',true,'v',true],
 ['public.admin_get_marketplace_overview(uuid)','4ce014a01e952fa75b088f69792bab52',true,'v',true],
 ['public.admin_get_marketplace_job_radar_analysis(uuid,uuid)','30a5558eb91c341ec52a5cb1ca0f15e5',true,'s',true],
 ['public.admin_get_marketplace_job_detail(uuid,uuid)','996da6af48c48edb981171628b7fff81',true,'v',true],
 ['public.admin_lookup_marketplace_dispatch_reference(uuid,text)','bd16f7636273f82833841b6a6e7cf4c1',true,'s',true],
 ['public.admin_marketplace_dispatch_references_ready(uuid)','c96c4de9ba5e0dc9f827153fd52f480d',true,'s',true],
 ['app_private.dispatch_references_live(uuid)','73a06d55f7d6ae28a92a8790416718fd',false,'s',false],
 ['app_private.resolve_marketplace_dispatch_reference(uuid,text,uuid)','8c4d897a2a4e3f6c8ce210b0401975cf',false,'s',false],
 ['app_private.require_marketplace_care_manual_admin(uuid)','2ef1bb7df1fe8e6d352a926ce4542774',false,'v',false],
];
const oldGrantActions="'company-adjust-journal','company-record-journal','driver-summary','driver-wallet')";
const newGrantActions="'company-adjust-journal','company-record-journal','driver-summary','driver-wallet','driver-find','ride-list','ride-overview','ride-radar','ride-reference-ready','ride-reference','care-job-detail')";
const grantBody=sourceBody(core,'public.vrixora_owner_set_delegated_action_v1');
if(grantBody.split(oldGrantActions).length!==2)throw Error('Reviewed owner grant source drift');
const installedReadCore=[
 ...installedCore.map(row=>row[0].startsWith('public.vrixora_owner_set_delegated_action_v1(')?[row[0],hash(grantBody.replace(oldGrantActions,newGrantActions)),...row.slice(2)]:row),
 ['public.vrixora_delegated_read_call_v1(uuid,text,uuid,jsonb)',body(operationalReads,'public.vrixora_delegated_read_call_v1'),true,'v',true],
 ['public.vrixora_owner_grant_released_reads_v1(uuid,uuid,text[],timestamptz)',body(operationalReads,'public.vrixora_owner_grant_released_reads_v1'),true,'v',true],
];
const companyWriteDependencies=[
 ['app_private.admin_tuktuk_company_contract_terms_v2(uuid,uuid,integer,integer,integer,bigint)','c0c913913cb1991912de959c30ef8037',true,'v',true],
 ['app_private.admin_tuktuk_company_manual_terms_v2(uuid,uuid,integer,uuid,integer,integer,integer,text)','58d762cff8828f123fcc7368b2762cc3',true,'v',true],
 ['app_private.admin_tuktuk_company_profile_contact_v2(uuid,uuid,integer,text,text)','e96b584c4087a6d7a537beda9d8b167b',true,'v',true],
 ['app_private.admin_tuktuk_company_profile_rename_v2(uuid,uuid,integer,text)','eb5bc99c13cb38a3b428087a2c56a9dd',true,'v',true],
 ['app_private.tuktuk_company_manual_adjust_assignment_v1(uuid,uuid,uuid,uuid,integer,integer,text)','2fd671ca70c842ac3aa6e5e67d7785a2',true,'v',true],
 ['app_private.tuktuk_company_manual_record_v1(uuid,uuid,uuid,uuid,integer,integer,integer,boolean,bigint,bigint,bigint,text)','2032a62ec34431c10c563fb2e766e96e',true,'v',true],
 ['public.admin_tuktuk_company_contract_terms_v2(uuid,uuid,integer,integer,integer,bigint)','07818a56d83419f09acb216766fae231',false,'v',true],
 ['public.admin_tuktuk_company_manual_terms_v2(uuid,uuid,integer,uuid,integer,integer,integer,text)','1ccd533bd27f4979d2466d943c25a19a',false,'v',true],
 ['public.admin_tuktuk_company_profile_contact_v2(uuid,uuid,integer,text,text)','1dce0b5be2b5da3a8b90f2fcf40ebd40',false,'v',true],
 ['public.admin_tuktuk_company_profile_rename_v2(uuid,uuid,integer,text)','610f0180ab59e1926e7fce2ce83cd5a8',false,'v',true],
 ['public.tuktuk_company_manual_adjust_assignment_v1(uuid,uuid,uuid,uuid,integer,integer,text)','b1f2c273fc657914e903161e8726657c',false,'v',true],
 ['public.tuktuk_company_manual_record_v1(uuid,uuid,uuid,uuid,integer,integer,integer,boolean,bigint,bigint,bigint,text)','a3338ef6d666bbbe6b2f1335017c9842',false,'v',true],
 ['app_private.tuktuk_company_contact_save(uuid,text,text)','114dd738bc2688503236053126e67f9a',true,'v',true],
 ['app_private.tuktuk_company_save_contract(uuid,uuid,text,integer,integer,bigint)','3913606f28e043e52f4ed95611c303ce',true,'v',true],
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
 'next-reads':()=>render(nextReads,[...installedCore,...nextReadDependencies]),
 'operational-reads':()=>render(operationalReads,[...installedCore,...nextReadDependencies,...operationalReadDependencies]),
 'company-writes':()=>render(companyWrites,[...installedReadCore,...companyWriteDependencies])
};
const [stage,...extra]=process.argv.slice(2);
if(!Object.hasOwn(stages,stage)||extra.length){process.stderr.write('Uso: node scripts/vrixora-ops/render-rollout.mjs bootstrap|core|profile-read|next-reads|operational-reads|company-writes\nSolo genera SQL candidato; nunca ejecuta.\n');process.exitCode=1;}
else process.stdout.write(stages[stage]());
