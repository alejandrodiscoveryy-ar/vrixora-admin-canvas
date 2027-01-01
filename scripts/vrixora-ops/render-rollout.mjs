#!/usr/bin/env node
// Offline renderer only. NO DB connection, no environment credentials, no
// arbitrary SQL input. Its output is a *review candidate*, never auto applied.
import {readFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
const src=(file)=>readFileSync(new URL('../../docs/security/'+file,import.meta.url),'utf8');
const bootstrap=src('vrixora-delegated-bootstrap-v1-candidate.sql');
const core=src('vrixora-delegated-operator-v1-candidate.sql');
const release=src('vrixora-delegated-release-profile-read-v1-candidate.sql');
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
 'profile-read':()=>render(release,installedCore)
};
const [stage,...extra]=process.argv.slice(2);
if(!Object.hasOwn(stages,stage)||extra.length){process.stderr.write('Uso: node scripts/vrixora-ops/render-rollout.mjs bootstrap|core|profile-read\nSolo genera SQL candidato; nunca ejecuta.\n');process.exitCode=1;}
else process.stdout.write(stages[stage]());
