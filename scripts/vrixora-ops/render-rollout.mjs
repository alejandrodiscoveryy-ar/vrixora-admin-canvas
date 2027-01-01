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
const transport=src('vrixora-delegated-transport-v1-candidate.sql');
const reporting=src('vrixora-delegated-reporting-v1-candidate.sql');
const directoryRelease=src('vrixora-delegated-release-directory-v1-candidate.sql');
const directory=src('vrixora-delegated-directory-v1-candidate.sql');
const finance=src('vrixora-delegated-finance-v1-candidate.sql');
const bankSafety=src('marketplace-topup-bank-reference-uniqueness-v1-candidate.sql');
const supportRelease=src('vrixora-delegated-release-support-v1-candidate.sql');
const support=src('vrixora-delegated-support-v1-candidate.sql');
const assignmentRelease=src('vrixora-delegated-release-assignment-v1-candidate.sql');
const direct=src('vrixora-delegated-direct-assignment-v1-candidate.sql');
const careRelease=src('vrixora-delegated-release-care-v1-candidate.sql');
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
const transportDependencies=[
 ["app_private.admin_list_marketplace_scheduled_assignments(uuid)","1abf74ecc39c401a271fcbd596a26e14",true,"s",false,false],
 ["app_private.admin_list_marketplace_scheduled_drivers(uuid,text)","6cb4d46a28b22911c42e26107a823251",true,"s",false,false],
 ["app_private.marketplace_scheduled_admin_actor(uuid)","243e0e2f253b300937f68517cd35886d",false,"s",false,false],
 ["app_private.marketplace_scheduled_pilot_driver_live(uuid,uuid)","9244b763e248a822b554125199fed618",false,"s",false,false],
 ["app_private.marketplace_scheduled_pilot_member(uuid,uuid,text)","70b05910715894f9d7b0312bb04ee393",false,"s",false,false],
 ["app_private.require_marketplace_care_manual_admin(uuid)","2ef1bb7df1fe8e6d352a926ce4542774",false,"v",false,false],
 ["public.admin_confirm_marketplace_care_quote_attested(uuid,uuid,text,text,boolean)","fa7c328528cbfe45bb8f198f1339fed1",true,"v",true,false],
 ["public.admin_create_marketplace_scheduled_assignment(uuid,uuid,uuid,text,numeric,numeric,text,numeric,numeric,text,timestamp with time zone,integer,integer,text,uuid)","1045a60fd1b78500ce2028666521565d",true,"v",true,false],
 ["public.admin_get_marketplace_job_detail(uuid,uuid)","a74a58f3788df411183ef6e0c2fff412",true,"v",true,false],
 ["public.admin_list_marketplace_scheduled_assignments(uuid)","f791602cfad098b6eeda4bc51bb2f478",true,"s",true,false],
 ["public.admin_list_marketplace_scheduled_drivers(uuid,text)","698cfabef3f4e7752accd124350161c0",true,"s",true,false],
 ["public.admin_list_marketplace_whatsapp_quotes(uuid)","384c48cd77b19d14933842b0b5356b47",true,"v",true,false],
 ["public.admin_lookup_marketplace_care_customer(uuid,text)","da1de927d5c8f43e3b53be51a886304e",true,"v",true,false],
 ["public.admin_mark_marketplace_whatsapp_quote_sent(uuid,uuid)","32afeaff099ed54761861d013c1ac326",true,"v",true,false],
 ["public.admin_marketplace_care_attested_confirmation_ready(uuid)","75ebceaf4472d3e5bda340159e5c11ce",true,"s",true,false],
 ["public.admin_marketplace_care_manual_price_ready(uuid)","2d61e2a4aa803113ec86a76f62d36d1a",true,"s",true,false],
 ["public.admin_marketplace_scheduled_assignments_ready(uuid)","7682aee3903c6a7f2bb9df2bcdccdca9",true,"s",true,false],
 ["public.admin_marketplace_scheduled_route_points(uuid,uuid)","5073737885c9bd47e8ce86cae08d6b06",true,"v",true,false],
 ["public.admin_prepare_marketplace_care_corrected_quote(uuid,uuid,uuid,uuid,numeric,text,text,text,uuid,text,numeric,text,text)","069afbc700c38f5358ea2fa73668765d",true,"v",true,false],
 ["public.admin_prepare_marketplace_care_manual_quote(uuid,uuid,uuid,uuid,numeric,text,text,numeric,text,text)","f193c1a35dd9de34e2dc78858665aa9a",true,"v",true,false],
 ["public.admin_prepare_marketplace_whatsapp_quote(uuid,uuid,uuid,uuid,numeric,text,text,text)","f311a9c227288189b35526a3cd437f46",true,"v",true,false],
 ["public.admin_publish_marketplace_care_job(uuid,uuid,uuid,text,text,text,text,jsonb,jsonb,numeric,integer,numeric,text,numeric,text,uuid)","055994544d1958d97b4accb9f3a21036",true,"v",true,false],
 ["public.admin_publish_marketplace_care_manual_job(uuid,uuid,uuid)","d18ace79a962096b3d400d68c73b8a7b",true,"v",true,false],
 ["public.admin_register_marketplace_care_customer(uuid,text,text)","2d10c62153573b7642382f3c7361dac9",true,"v",true,false],
 ["public.service_record_marketplace_scheduled_route(uuid,uuid,uuid,numeric,numeric,numeric,numeric,integer,integer)","22addb0a61af64e8016eda9e005f792c",true,"v",false,true],
 ["app_private.marketplace_scheduled_pilot_write()","0a3535e2d5ae06c77d7bc50c15c88c17",true,"v",false,false],
 ["app_private.marketplace_scheduled_unscoped_admin_actor(uuid)","d38abcdae9e762b754aca7bbc8b99860",false,"s",false,false],
 ["public.admin_publish_marketplace_whatsapp_accepted_job(uuid,uuid,uuid)","f75b501d456107a9a37de7920955d715",true,"v",true,false],
 ["public.admin_record_marketplace_scheduled_customer_confirmation(uuid,uuid,integer,timestamp with time zone,text)","66e85496911d92f58bcd068450260901",true,"v",true,false]
];
const installedTransportDependencies=[
 ["app_private.admin_list_marketplace_scheduled_assignments(uuid)","1abf74ecc39c401a271fcbd596a26e14",true,"s",false,false],
 ["app_private.admin_list_marketplace_scheduled_drivers(uuid,text)","6cb4d46a28b22911c42e26107a823251",true,"s",false,false],
 ["app_private.marketplace_scheduled_admin_actor(uuid)","dd7470f7b18df82b22482e541309ab90",false,"s",false,false],
 ["app_private.marketplace_scheduled_pilot_driver_live(uuid,uuid)","9244b763e248a822b554125199fed618",false,"s",false,false],
 ["app_private.marketplace_scheduled_pilot_member(uuid,uuid,text)","70b05910715894f9d7b0312bb04ee393",false,"s",false,false],
 ["app_private.marketplace_scheduled_pilot_write()","0a3535e2d5ae06c77d7bc50c15c88c17",true,"v",false,false],
 ["app_private.marketplace_scheduled_unscoped_admin_actor(uuid)","d38abcdae9e762b754aca7bbc8b99860",false,"s",false,false],
 ["app_private.require_marketplace_care_manual_admin(uuid)","ecbd0a6add4adb33195488e321dcd99a",false,"v",false,false],
 ["app_private.vrixora_guard_care_route_ticket_v1()","29aa85ebb4a33ec2de8831187dd6a38f",true,"v",false,false],
 ["app_private.vrixora_lock_live_route_grant_v1(uuid,uuid,text)","62ec7ed61d10b71a9594c5c96ac1dccb",true,"v",false,false],
 ["app_private.vrixora_valid_care_point_v1(jsonb)","d7fad4217c6f8e5e5af52833a53216ef",false,"i",false,false],
 ["public.admin_confirm_marketplace_care_quote_attested(uuid,uuid,text,text,boolean)","fa7c328528cbfe45bb8f198f1339fed1",true,"v",true,false],
 ["public.admin_create_marketplace_scheduled_assignment(uuid,uuid,uuid,text,numeric,numeric,text,numeric,numeric,text,timestamp with time zone,integer,integer,text,uuid)","1045a60fd1b78500ce2028666521565d",true,"v",true,false],
 ["public.admin_get_marketplace_job_detail(uuid,uuid)","a74a58f3788df411183ef6e0c2fff412",true,"v",true,false],
 ["public.admin_list_marketplace_scheduled_assignments(uuid)","f791602cfad098b6eeda4bc51bb2f478",true,"s",true,false],
 ["public.admin_list_marketplace_scheduled_drivers(uuid,text)","698cfabef3f4e7752accd124350161c0",true,"s",true,false],
 ["public.admin_list_marketplace_whatsapp_quotes(uuid)","f27f7af070d6f7ceb48ea540c43fde93",true,"v",true,false],
 ["public.admin_lookup_marketplace_care_customer(uuid,text)","35c9d02a8994378f26852ccd5a1c46d7",true,"v",true,false],
 ["public.admin_mark_marketplace_whatsapp_quote_sent(uuid,uuid)","5ad396d92c26b7a8988335758ec6ae4f",true,"v",true,false],
 ["public.admin_marketplace_care_attested_confirmation_ready(uuid)","75ebceaf4472d3e5bda340159e5c11ce",true,"s",true,false],
 ["public.admin_marketplace_care_manual_price_ready(uuid)","2d61e2a4aa803113ec86a76f62d36d1a",true,"s",true,false],
 ["public.admin_marketplace_scheduled_assignments_ready(uuid)","7682aee3903c6a7f2bb9df2bcdccdca9",true,"s",true,false],
 ["public.admin_marketplace_scheduled_route_points(uuid,uuid)","5073737885c9bd47e8ce86cae08d6b06",true,"v",true,false],
 ["public.admin_prepare_marketplace_care_corrected_quote(uuid,uuid,uuid,uuid,numeric,text,text,text,uuid,text,numeric,text,text)","069afbc700c38f5358ea2fa73668765d",true,"v",true,false],
 ["public.admin_prepare_marketplace_care_manual_quote(uuid,uuid,uuid,uuid,numeric,text,text,numeric,text,text)","f193c1a35dd9de34e2dc78858665aa9a",true,"v",true,false],
 ["public.admin_prepare_marketplace_whatsapp_quote(uuid,uuid,uuid,uuid,numeric,text,text,text)","2f5a02e699c91ed11aaa1352af026803",true,"v",true,false],
 ["public.admin_publish_marketplace_care_job(uuid,uuid,uuid,text,text,text,text,jsonb,jsonb,numeric,integer,numeric,text,numeric,text,uuid)","21a6a2d46b2937ae540247c6dc70f401",true,"v",true,false],
 ["public.admin_publish_marketplace_care_manual_job(uuid,uuid,uuid)","d18ace79a962096b3d400d68c73b8a7b",true,"v",true,false],
 ["public.admin_publish_marketplace_whatsapp_accepted_job(uuid,uuid,uuid)","a4560e11d7d882edd4210b536c9db4e0",true,"v",true,false],
 ["public.admin_record_marketplace_scheduled_customer_confirmation(uuid,uuid,integer,timestamp with time zone,text)","66e85496911d92f58bcd068450260901",true,"v",true,false],
 ["public.admin_register_marketplace_care_customer(uuid,text,text)","8512ef1e890360eb77ebd77350641a3c",true,"v",true,false],
 ["public.service_record_marketplace_scheduled_route(uuid,uuid,uuid,numeric,numeric,numeric,numeric,integer,integer)","22addb0a61af64e8016eda9e005f792c",true,"v",false,true],
 ["public.service_record_vrixora_delegated_scheduled_route_v1(uuid,uuid,uuid,uuid,numeric,numeric,numeric,numeric,integer,integer)","d5d578056685c9add19aa9550ffbc0c9",true,"v",false,true],
 ["public.vrixora_delegated_transport_call_v1(uuid,text,uuid,jsonb,text)","e93d510fdf661716d3c2175151ad41ef",true,"v",true,false],
 ["public.vrixora_owner_set_delegated_action_v1(uuid,uuid,text,boolean,timestamp with time zone)","50e9e1b05e932b7c888a1ed15b4576ae",true,"v",true,false]
];
const directDependencies=[
 ["app_private.accept_job_with_attested_actor_v1(uuid,text,uuid,boolean,uuid,uuid,numeric,text,text,boolean)","c3770f2f52b0666d7bf8a4ae689413ae",true,"v",false,false],
 ["public.admin_assign_marketplace_job_attested_v1(uuid,uuid,uuid,text,numeric,text,text,boolean,uuid)","66503c70741028d610481ddc03a0be44",true,"v",true,false],
 ["public.admin_list_marketplace_direct_assignment_drivers_v1(uuid,uuid)","782558e789f89254fd7846b93b14ac1c",true,"s",true,false],
 ["public.admin_marketplace_direct_assignment_ready_v1(uuid)","7524b75b56f890e31837c5d815e06cf5",true,"s",true,false],
 ["app_private.guard_marketplace_direct_assignment_notice_v1()","fa6598d047a6060c3e4e574710b7076f",true,"v",false,false]
];
const installedDirectDependencies=[
 ["app_private.accept_job_with_attested_actor_v1(uuid,text,uuid,boolean,uuid,uuid,numeric,text,text,boolean)","c1d01eff8dc8b3994993b95313471dc3",true,"v",false,false],
 ["app_private.guard_marketplace_direct_assignment_notice_v1()","fa6598d047a6060c3e4e574710b7076f",true,"v",false,false],
 ["public.admin_assign_marketplace_job_attested_v1(uuid,uuid,uuid,text,numeric,text,text,boolean,uuid)","66503c70741028d610481ddc03a0be44",true,"v",true,false],
 ["public.admin_list_marketplace_direct_assignment_drivers_v1(uuid,uuid)","782558e789f89254fd7846b93b14ac1c",true,"s",true,false],
 ["public.admin_marketplace_direct_assignment_ready_v1(uuid)","33b87055aa4c0696ea62296c984a4680",true,"s",true,false],
 ["public.vrixora_delegated_direct_call_v1(uuid,text,uuid,jsonb,text)","5c06c66566440309351227c9992ae42d",true,"v",true,false],
 ["public.vrixora_owner_grant_reviewed_operations_v1(uuid,uuid,text[],timestamp with time zone)","3719edf73f888e68921fca139b98845f",true,"v",true,false],
 ["public.vrixora_owner_set_delegated_action_v1(uuid,uuid,text,boolean,timestamp with time zone)","4ae3de93ee669a07522fb82b930e5215",true,"v",true,false]
];
const supportDependencies=[
 ["app_private.enqueue_marketplace_job_offer_wave(uuid)","8b7ce500dba18ffb2379311e93ed726b",true,"v",false,false],
 ["app_private.finish_marketplace_job_core(uuid,text,uuid,uuid,text,uuid)","a547c63d5dccddd6eb7639fe186553e7",true,"v",false,false],
 ["app_private.marketplace_job_transition_allowed(text,text,text)","b7638f0668c8769602590996f734b360",false,"i",false,false],
 ["app_private.marketplace_scheduled_admin_actor(uuid)","dd7470f7b18df82b22482e541309ab90",false,"s",false,false],
 ["app_private.marketplace_scheduled_before_departure(uuid,uuid,text)","1b909d8e2229db6fa8361c571c6fe4ed",false,"s",false,false],
 ["public.admin_cancel_assisted_marketplace_job(uuid,uuid,text,text,uuid)","c8aee0e6bb754d3cf680af0c93a1556f",true,"v",true,false],
 ["public.admin_cancel_marketplace_scheduled_assignment(uuid,uuid)","eb214bdfbf830db60a1d7b8ec1963585",true,"v",true,false],
 ["public.admin_finish_marketplace_job(uuid,text,uuid)","94af76c2752b0a7c5341618ce57f4d1e",true,"v",true,false],
 ["public.admin_republish_marketplace_job(uuid,uuid,uuid)","d7e503fe318004271603cc7197b50fcc",true,"v",true,false],
 ["public.vrixora_owner_grant_reviewed_operations_v1(uuid,uuid,text[],timestamp with time zone)","7732b3d28588890694da4002d31f75f6",true,"v",true,false]
];
const installedSupportDependencies=[
 ["app_private.enqueue_marketplace_job_offer_wave(uuid)","8b7ce500dba18ffb2379311e93ed726b",true,"v",false,false],
 ["app_private.finish_marketplace_job_core(uuid,text,uuid,uuid,text,uuid)","a547c63d5dccddd6eb7639fe186553e7",true,"v",false,false],
 ["app_private.marketplace_job_transition_allowed(text,text,text)","b7638f0668c8769602590996f734b360",false,"i",false,false],
 ["app_private.marketplace_scheduled_admin_actor(uuid)","131ec96d852ccc2154efbe41a2743ded",false,"s",false,false],
 ["app_private.marketplace_scheduled_before_departure(uuid,uuid,text)","1b909d8e2229db6fa8361c571c6fe4ed",false,"s",false,false],
 ["public.admin_cancel_assisted_marketplace_job(uuid,uuid,text,text,uuid)","ffc2a199c43337023776839435132b85",true,"v",true,false],
 ["public.admin_cancel_marketplace_scheduled_assignment(uuid,uuid)","eb214bdfbf830db60a1d7b8ec1963585",true,"v",true,false],
 ["public.admin_finish_marketplace_job(uuid,text,uuid)","9f4cd3c713ea98d2fe5ff8a2b68a156c",true,"v",true,false],
 ["public.admin_republish_marketplace_job(uuid,uuid,uuid)","f26be2cfdcaade9928a89f0c846304d4",true,"v",true,false],
 ["public.vrixora_delegated_support_call_v1(uuid,text,uuid,jsonb,text)","f6ebd4d82ad6bf1ef975ef59b6b15524",true,"v",true,false],
 ["public.vrixora_owner_grant_reviewed_operations_v1(uuid,uuid,text[],timestamp with time zone)","7732b3d28588890694da4002d31f75f6",true,"v",true,false],
 ["public.vrixora_owner_set_delegated_action_v1(uuid,uuid,text,boolean,timestamp with time zone)","c5b5fd288629af11bfb78d1ec47c21f4",true,"v",true,false]
];
const financeDependencies=[
 ["app_private.issue_marketplace_topup_receipt(uuid,uuid,uuid,uuid)","f29ea5b2ed9e832c193e14ce02833b75",true,"v",false,false],
 ["app_private.marketplace_wallet_total_balance(uuid,uuid)","c7d1bf485a76da95c667b53889966f7a",true,"s",false,false],
 ["public.admin_confirm_marketplace_topup(uuid,uuid,uuid)","942446bdb7a2a52f094d2f26fb6ab77d",true,"v",true,false],
 ["public.admin_confirm_marketplace_topup_with_reference(uuid,uuid,uuid,text)","43089717b1fdf9b1ebb79a82763b5495",true,"v",true,false],
 ["public.admin_list_marketplace_topups(uuid,text,integer,timestamp with time zone,uuid)","e3954c4d142ec8224198d1b803d203f5",true,"v",true,false],
 ['app_private.marketplace_assert_unique_topup_bank_reference_v1(uuid,uuid,text)',body(bankSafety,'app_private.marketplace_assert_unique_topup_bank_reference_v1'),true,'v',false,false]
];
const directoryDependencies=[
 ["app_private.marketplace_driver_identity_verified_v1(uuid,uuid)","d99231cd18480f656e7d89cfa9ce371e",false,"s",false,false],
 ["public.admin_get_marketplace_customer_360(uuid,uuid)","76b45bdee017c388b85a34caa2820cec",true,"v",true,false],
 ["public.admin_get_marketplace_driver_verifications_v1(uuid,uuid[])","73b1af14323f80b6151b1f1fd1f32ab6",true,"s",true,false],
 ["public.admin_list_marketplace_customers_v2(uuid,text,text,integer,timestamp with time zone,bigint,uuid)","2229e1b1e0f85189676708de3f7efa25",true,"v",true,false],
 ["public.admin_update_marketplace_driver_contact_v1(uuid,uuid,text,text,text)","aa48c60e494b6137b1435d16c89982ec",true,"v",true,false]
];
const installedDirectoryDependencies=[
 ["app_private.marketplace_driver_identity_verified_v1(uuid,uuid)","d99231cd18480f656e7d89cfa9ce371e",false,"s",false,false],
 ["public.admin_get_marketplace_customer_360(uuid,uuid)","a23347ec78c0e58c075316bf98891a76",true,"v",true,false],
 ["public.admin_get_marketplace_driver_verifications_v1(uuid,uuid[])","2b76187154ecb92778f47e549a19070c",true,"s",true,false],
 ["public.admin_list_marketplace_customers_v2(uuid,text,text,integer,timestamp with time zone,bigint,uuid)","ca085f8c3466d139ca3bb35a91a29d97",true,"v",true,false],
 ["public.admin_update_marketplace_driver_contact_v1(uuid,uuid,text,text,text)","8d4ad59783a2054626e4defe4650620d",true,"v",true,false],
 ["public.vrixora_delegated_directory_call_v1(uuid,text,uuid,jsonb,text)","b0bf9fa49e44c492f7d547c49fd4427d",true,"v",true,false],
 ["public.vrixora_owner_set_delegated_action_v1(uuid,uuid,text,boolean,timestamp with time zone)","3086f2d5f8989e58e9e74b418b97f8dd",true,"v",true,false]
];
const reportingDependencies=[
 ["app_private.marketplace_havana_official_time(timestamp with time zone,text)","b9d0c7b3c30c20f6645972483c3ccc27",false,"s",false,false,"search_path=pg_catalog"],
 ["public.admin_get_operational_pulse_v1(uuid)","e92a7ff3c2069dbd7d0449cacd1bf173",true,"s",true,false,"search_path=\"\""],
 ["public.admin_get_system_health_v2(uuid)","17037c0f5216a7e4f0ff29c3a57eff04",true,"v",true,false,"search_path=\"\""],
 ["public.admin_get_system_health_v3(uuid)","af7a6c2e115117e8be3b5a9090a8b6e9",true,"v",true,false,"search_path=\"\""],
 ["public.admin_get_system_health_v4(uuid)","933b7daf7df0a338971ee2f525cf9636",true,"v",true,false,"search_path=\"\""],
 ["public.admin_get_system_health_v5(uuid)","13ba4ea6768d30203d4fd54f8d06bae8",true,"v",true,false,"search_path=\"\""],
 ["public.admin_list_business_audit_events(uuid,timestamp with time zone,timestamp with time zone,integer)","50461069b88a20ea900ac8dbdb56254c",true,"v",true,false,"search_path=\"\""],
 ["app_private.admin_tuktuk_company_tracking_position_v1(uuid,uuid,uuid,date)","141ab96531a4bbacf690a99fa2e3e3b4",true,"s",true,false,"search_path=\"\""],
 ["app_private.admin_tuktuk_company_tracking_v1(uuid,uuid,date)","cb89372d8b0cb19684468c96a64cac14",true,"s",true,false,"search_path=\"\""],
 ["app_private.tuktuk_company_admin_intake_details_v3(uuid,uuid)","912f2560d7bcba9170557bfdcd307ca9",true,"s",true,false,"search_path=\"\""],
 ["app_private.tuktuk_company_admin_intakes_v3(uuid,integer)","acdc5a4c699fc26b0b2294fe68e9ebb2",true,"s",true,false,"search_path=\"\""],
 ["app_private.tuktuk_company_manager(uuid)","fd89a1869936f5b75a0a7eadeaaedba8",true,"s",true,false,"search_path=\"\""],
 ["app_private.tuktuk_company_manual_tracking_position_v1(uuid,uuid,uuid,date)","467ac1d1e50dab98113ece7e3546513e",true,"s",false,false,"search_path=\"\""],
 ["app_private.tuktuk_company_tracking_merge_manual_v1(uuid,uuid,date)","defdc95ccabd02f6312149a78e1eaec4",true,"s",false,false,"search_path=\"\""],
 ["app_private.tuktuk_company_tracking_position_core_v1(uuid,uuid,uuid,date)","f94a8e607da196f2aa9fa7c37ea2c3e5",true,"s",false,false,"search_path=\"\""],
 ["app_private.tuktuk_company_tracking_with_own_v2(uuid,uuid,date,boolean,jsonb)","b2dd339e30898a12d1cf7c6d11e078d8",true,"s",false,false,"search_path=\"\""],
 ["app_private.tuktuk_own_fleet_tracking_position_v2(uuid,uuid,uuid,date,boolean)","9d8e04ccd9ef18cc18be336cf5f19276",true,"s",false,false,"search_path=\"\""],
 ["public.admin_tuktuk_company_intake_details_v3(uuid,uuid)","296da1e503dae75a15cd9f9365fbc9df",false,"s",true,false,"search_path=\"\""],
 ["public.admin_tuktuk_company_intake_list_v3(uuid,integer)","b67200d0ca5ecf1eaedb1f69210a62e0",false,"s",true,false,"search_path=\"\""],
 ["public.admin_tuktuk_company_tracking_position_v1(uuid,uuid,uuid,date)","aa549167574b1f4503e7483856299637",false,"v",true,false,"search_path=\"\""],
 ["public.admin_tuktuk_company_tracking_v1(uuid,uuid,date)","5d9a93174df04dd99cde7bcf654f5282",false,"v",true,false,"search_path=\"\""]
];
function guard(expected){
 const values=expected.map(([signature,md5,definer,volatility,auth,service=false,path='search_path=""'])=>"('"+signature+"','"+md5+"',"+definer+",'"+volatility+"',"+auth+","+service+",'"+path+"')").join(',\n');
 return `do $rollout_guard$
declare mismatch text;
begin
 with expected(signature,md5,definer,volatility,authenticated_exec,service_exec,search_config) as (values
 ${values}
 )
 select string_agg(e.signature,',') into mismatch
 from expected e left join pg_proc p on p.oid=to_regprocedure(e.signature)
 where not coalesce(md5(p.prosrc)=e.md5 and p.prosecdef=e.definer and p.provolatile::text=e.volatility
 and pg_get_userbyid(p.proowner)='postgres'
 and p.proconfig @> array[e.search_config]
 and not has_function_privilege('anon',p.oid,'EXECUTE')
 and has_function_privilege('service_role',p.oid,'EXECUTE')=e.service_exec
 and p.proacl::text=case when e.authenticated_exec then '{postgres=X/postgres,authenticated=X/postgres}' when e.service_exec then '{postgres=X/postgres,service_role=X/postgres}' else '{postgres=X/postgres}' end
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
 'company-writes':()=>render(companyWrites,[...installedReadCore,...companyWriteDependencies]),
 'reporting-install':()=>render(reporting,[...installedReadCore.filter(x=>!x[0].startsWith('public.vrixora_owner_set_delegated_action_v1(')),...installedTransportDependencies.filter(x=>!x[0].startsWith('public.vrixora_owner_set_delegated_action_v1(')&&!x[0].startsWith('app_private.marketplace_scheduled_admin_actor(')),...installedDirectDependencies.filter(x=>!x[0].startsWith('public.vrixora_owner_grant_reviewed_operations_v1(')&&!x[0].startsWith('public.vrixora_owner_set_delegated_action_v1(')),...installedSupportDependencies.filter(x=>!x[0].startsWith('public.vrixora_owner_set_delegated_action_v1(')),...installedDirectoryDependencies,...reportingDependencies]).replace('end $rollout_guard$;',`end $rollout_guard$;
 do $reporting_stage$
 begin
 if (select count(*) from app_private.vrixora_delegated_release_actions_v1)<>51
 or exists(select 1 from app_private.vrixora_delegated_release_actions_v1 where action like 'reporting-%' or action like 'company-intake-%' or action like 'company-tracking-%' or action like 'finance-%')
 or exists(select 1 from app_private.vrixora_delegated_operator_grants_v1 where action like 'reporting-%' or action like 'company-intake-%' or action like 'company-tracking-%' or action like 'finance-%')
 or exists(select 1 from app_private.vrixora_delegated_operator_scope_v1)
 or to_regprocedure('public.vrixora_delegated_reporting_call_v1(uuid,text,uuid,jsonb,text)') is not null
 or to_regprocedure('public.vrixora_delegated_finance_call_v1(uuid,text,uuid,jsonb,text)') is not null
 then raise exception 'DELEGATED_REPORTING_INSTALL_STAGE_INVALID';end if;
 end $reporting_stage$;`),
 'directory-release':()=>render(directoryRelease,[...installedReadCore.filter(x=>!x[0].startsWith('public.vrixora_owner_set_delegated_action_v1(')),...installedTransportDependencies.filter(x=>!x[0].startsWith('public.vrixora_owner_set_delegated_action_v1(')&&!x[0].startsWith('app_private.marketplace_scheduled_admin_actor(')),...installedDirectDependencies.filter(x=>!x[0].startsWith('public.vrixora_owner_grant_reviewed_operations_v1(')&&!x[0].startsWith('public.vrixora_owner_set_delegated_action_v1(')),...installedSupportDependencies.filter(x=>!x[0].startsWith('public.vrixora_owner_set_delegated_action_v1(')),...installedDirectoryDependencies]),
 'directory-install':()=>render(directory,[...installedReadCore.filter(x=>!x[0].startsWith('public.vrixora_owner_set_delegated_action_v1(')),...installedTransportDependencies.filter(x=>!x[0].startsWith('public.vrixora_owner_set_delegated_action_v1(')&&!x[0].startsWith('app_private.marketplace_scheduled_admin_actor(')),...installedDirectDependencies.filter(x=>!x[0].startsWith('public.vrixora_owner_grant_reviewed_operations_v1(')&&!x[0].startsWith('public.vrixora_owner_set_delegated_action_v1(')),...installedSupportDependencies,...directoryDependencies]).replace('end $rollout_guard$;',`end $rollout_guard$;
 do $directory_stage$
 begin
 if (select count(*) from app_private.vrixora_delegated_release_actions_v1)<>46
 or exists(select 1 from app_private.vrixora_delegated_release_actions_v1 where action like 'directory-%' or action like 'finance-%')
 or exists(select 1 from app_private.vrixora_delegated_operator_grants_v1 where action like 'directory-%' or action like 'finance-%')
 or exists(select 1 from app_private.vrixora_delegated_operator_scope_v1)
 or to_regprocedure('public.vrixora_delegated_directory_call_v1(uuid,text,uuid,jsonb,text)') is not null
 or to_regprocedure('public.vrixora_delegated_finance_call_v1(uuid,text,uuid,jsonb,text)') is not null
 then raise exception 'DELEGATED_DIRECTORY_INSTALL_STAGE_INVALID';end if;
 end $directory_stage$;`),
 'finance-install':()=>render(finance,[...installedReadCore.filter(x=>!x[0].startsWith('public.vrixora_owner_set_delegated_action_v1(')),...installedTransportDependencies.filter(x=>!x[0].startsWith('public.vrixora_owner_set_delegated_action_v1(')&&!x[0].startsWith('app_private.marketplace_scheduled_admin_actor(')),...installedDirectDependencies.filter(x=>!x[0].startsWith('public.vrixora_owner_grant_reviewed_operations_v1(')&&!x[0].startsWith('public.vrixora_owner_set_delegated_action_v1(')),...installedSupportDependencies,...financeDependencies]).replace('end $rollout_guard$;',`end $rollout_guard$;
 do $finance_stage$
 begin
 if (select count(*) from app_private.vrixora_delegated_release_actions_v1)<>46
 or exists(select 1 from app_private.vrixora_delegated_release_actions_v1 where action like 'finance-%')
 or exists(select 1 from app_private.vrixora_delegated_operator_grants_v1 where action like 'finance-%')
 or exists(select 1 from app_private.vrixora_delegated_operator_scope_v1)
 or to_regprocedure('public.vrixora_delegated_finance_call_v1(uuid,text,uuid,jsonb,text)') is not null
 then raise exception 'DELEGATED_FINANCE_INSTALL_STAGE_INVALID';end if;
 end $finance_stage$;`),
 'support-release':()=>render(supportRelease,[...installedReadCore.filter(x=>!x[0].startsWith('public.vrixora_owner_set_delegated_action_v1(')),...installedTransportDependencies.filter(x=>!x[0].startsWith('public.vrixora_owner_set_delegated_action_v1(')&&!x[0].startsWith('app_private.marketplace_scheduled_admin_actor(')),...installedDirectDependencies.filter(x=>!x[0].startsWith('public.vrixora_owner_grant_reviewed_operations_v1(')&&!x[0].startsWith('public.vrixora_owner_set_delegated_action_v1(')),...installedSupportDependencies]),
 'support-install':()=>render(support,[...installedReadCore.filter(x=>!x[0].startsWith('public.vrixora_owner_set_delegated_action_v1(')),...installedTransportDependencies.filter(x=>!x[0].startsWith('public.vrixora_owner_set_delegated_action_v1(')),...installedDirectDependencies.filter(x=>!x[0].startsWith('public.vrixora_owner_grant_reviewed_operations_v1(')),...supportDependencies]).replace('end $rollout_guard$;',`end $rollout_guard$;
 do $support_stage$
 begin
 if (select count(*) from app_private.vrixora_delegated_release_actions_v1)<>40
 or exists(select 1 from app_private.vrixora_delegated_release_actions_v1 where action like 'support-%')
 or exists(select 1 from app_private.vrixora_delegated_operator_grants_v1 where action like 'support-%')
 or exists(select 1 from app_private.vrixora_delegated_operator_scope_v1)
 or to_regprocedure('public.vrixora_delegated_support_call_v1(uuid,text,uuid,jsonb,text)') is not null
 then raise exception 'DELEGATED_SUPPORT_INSTALL_STAGE_INVALID';end if;
 end $support_stage$;`),
 'assignment-release':()=>render(assignmentRelease,[...installedReadCore.filter(x=>!x[0].startsWith('public.vrixora_owner_set_delegated_action_v1(')),...installedTransportDependencies.filter(x=>!x[0].startsWith('public.vrixora_owner_set_delegated_action_v1(')),...installedDirectDependencies]),
 'direct-install':()=>render(direct,[...installedReadCore.filter(x=>!x[0].startsWith('public.vrixora_owner_set_delegated_action_v1(')),...installedTransportDependencies,...directDependencies,['public.vrixora_owner_grant_reviewed_operations_v1(uuid,uuid,text[],timestamptz)',body(careRelease,'public.vrixora_owner_grant_reviewed_operations_v1'),true,'v',true]]).replace('end $rollout_guard$;',`end $rollout_guard$;
 do $direct_stage$
 begin
 if (select count(*) from app_private.vrixora_delegated_release_actions_v1)<>31
 or exists(select 1 from app_private.vrixora_delegated_release_actions_v1 where action like 'reservation-%' or action like 'direct-%')
 or exists(select 1 from app_private.vrixora_delegated_operator_grants_v1 where action like 'reservation-%' or action like 'direct-%')
 or exists(select 1 from app_private.vrixora_delegated_operator_scope_v1)
 or to_regprocedure('public.vrixora_owner_grant_reviewed_operations_v1(uuid,uuid,text[],timestamptz)') is null
 or to_regprocedure('public.vrixora_delegated_direct_call_v1(uuid,text,uuid,jsonb,text)') is not null
 then raise exception 'DELEGATED_DIRECT_INSTALL_STAGE_INVALID';end if;
 end $direct_stage$;`),
 'care-release':()=>render(careRelease,[...installedReadCore.filter(x=>!x[0].startsWith('public.vrixora_owner_set_delegated_action_v1(')),...installedTransportDependencies]),
 'transport-install':()=>render(transport,[...installedReadCore,...transportDependencies]).replace('end $rollout_guard$;',`end $rollout_guard$;
 do $transport_stage$
 begin
 if (select count(*) from app_private.vrixora_delegated_release_actions_v1) not in (12,18)
 or exists(select 1 from app_private.vrixora_delegated_release_actions_v1 where action like 'reservation-%' or action like 'customer-%' or (action like 'care-%' and action<>'care-job-detail'))
 or exists(select 1 from app_private.vrixora_delegated_operator_grants_v1 where action like 'reservation-%' or action like 'customer-%' or (action like 'care-%' and action<>'care-job-detail'))
 or exists(select 1 from app_private.vrixora_delegated_operator_scope_v1)
 or to_regprocedure('public.vrixora_delegated_transport_call_v1(uuid,text,uuid,jsonb,text)') is not null
 or to_regprocedure('public.vrixora_delegated_direct_call_v1(uuid,text,uuid,jsonb,text)') is not null
 then raise exception 'DELEGATED_TRANSPORT_INSTALL_STAGE_INVALID';end if;
 end $transport_stage$;`)
};
const [stage,...extra]=process.argv.slice(2);
if(!Object.hasOwn(stages,stage)||extra.length){process.stderr.write('Uso: node scripts/vrixora-ops/render-rollout.mjs bootstrap|core|profile-read|next-reads|operational-reads|company-writes|transport-install|care-release|direct-install|assignment-release|support-install|support-release|finance-install|directory-install|directory-release|reporting-install\nSolo genera SQL candidato; nunca ejecuta.\n');process.exitCode=1;}
else process.stdout.write(stages[stage]());
