import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {ACTIONS,prepare,preflightCall,validateBefore,verifyAfter,setupOriginAllowed,BATCH_READ_ACTIONS,OPERATIONAL_READ_ACTIONS,BATCH_ASSIGNMENT_ACTIONS,SUPPORT_ACTIONS,FINANCE_ACTIONS,DIRECTORY_ACTIONS,REPORTING_ACTIONS} from '../src/features/delegated-operator-candidate/console-model.mjs';
const c='00000000-0000-4000-8000-000000000001',d='00000000-0000-4000-8000-000000000002',k='00000000-0000-4000-8000-000000000003';
test('only exact action and typed fields, no SQL or project override, authorization required on writes',()=>{
 assert.equal(Object.keys(ACTIONS).length,39);
 assert.throws(()=>prepare('SELECT * FROM auth.users',{}),/NO_PERMITIDOS/);
 assert.throws(()=>prepare('company-profile',{p_company:c,p_project:c}),/NO_PERMITIDOS/);
 assert.throws(()=>prepare('company-rename',{p_company:c,p_expected:'2',p_name:'Empresa'}),/AUTORIZACIÓN/);
 assert.throws(()=>prepare('company-contact',{p_company:c,p_expected:'1',p_email:'invalid',p_phone:'+5355555555'},'Orden 123'),/p_email/);
 const p=prepare('company-contact',{p_company:c,p_expected:'1',p_email:'New@example.test',p_phone:'+5355555555'},'Orden 123');
 assert.equal(p.args.p_email,'new@example.test');assert.equal(p.args.p_expected,1);assert.equal(p.write,true);assert.ok(Object.isFrozen(p.args));
});
test('ordinary and manual contracts remain separate and readback must match revision and exact amounts',()=>{
 const p=prepare('company-contract-terms',{p_company:c,p_expected:'1',p_gross:'250',p_commission:'2000',p_helper:'300000'},'Orden 123');
 assert.throws(()=>validateBefore(p,{company_id:c,contract_version:1,manual_terms:{version:1}}),/ACUERDO/);
 const before={company_id:c,contract_version:1};validateBefore(p,before);
 assert.equal(preflightCall(p).action,'company-profile');
 const receipt={company_id:c,version:2},after={company_id:c,contract_version:2},history=[{version:2,usd_cents:250,commission_bps:2000,helper_cup_cents:300000}];
 assert.ok(verifyAfter(p,before,receipt,after,history));
 assert.equal(verifyAfter(p,before,receipt,after,[{...history[0],commission_bps:1500}]),false);
});
test('journal correction and close preserve historical assignment, nulls and payment evidence',()=>{
 const row={id:d,version:1,assigned:10,assigned_original:10,closed:false,cancelled:false,delivered:null,not_performed:null,agency_received_usd_cents:null,driver_paid_usd_cents:null,helper_paid_cup_cents:null,agency_usd_cents:50,driver_usd_cents:200,helper_cup_cents:300000};
 const p=prepare('company-adjust-journal',{p_company:c,p_day:d,p_expected:'1',p_key:k,p_assigned:'8',p_reason:'Llegaron ocho paquetes'},'Orden 123');
 validateBefore(p,[row]);assert.ok(verifyAfter(p,[row],2,[{...row,version:2,assigned:8,assignment_confirmed:true}]));
 const next={...row,assigned:8,version:2};
 const base={p_company:c,p_day:d,p_expected:'2',p_key:k,p_delivered:'8',p_not_performed:'0',p_closed:'true',p_agency:'',p_driver:'',p_helper:'',p_note:''};
 const close=prepare('company-record-journal',base,'Orden 456');validateBefore(close,[next]);
 assert.throws(()=>validateBefore(prepare('company-record-journal',{...base,p_agency:'400'},'Orden 456'),[next]),/REFERENCIA_FINANCIERA/);
 assert.throws(()=>validateBefore(prepare('company-record-journal',{...base,p_delivered:'7'},'Orden 456'),[next]),/CANTIDADES/);
 assert.ok(verifyAfter(close,[next],3,[{...next,version:3,delivered:8,not_performed:0,closed:true}]));
});

test('owner-approved production enables first-read console only and restricts login to the exact Admin origin',()=>{
 const flags=readFileSync(new URL('../.env.production',import.meta.url),'utf8');
 assert.match(flags,/^VITE_VRIXORA_OPERATOR_CONSOLE_SETUP_ENABLED=false$/m);
 assert.match(flags,/^VITE_VRIXORA_OPERATOR_CONSOLE_ENABLED=true$/m);
 assert.equal(setupOriginAllowed('https://admin.vrixora.com'),true);
 for(const origin of ['https://vrixora.com','https://admin.vrixora.com.example.test','http://admin.vrixora.com','http://localhost:3000','https://preview.example.test'])
  assert.equal(setupOriginAllowed(origin),false);
});

test('read forms exact inputs and batch scope list exclude every write',()=>{
 assert.equal(BATCH_READ_ACTIONS.length,12);assert.equal(OPERATIONAL_READ_ACTIONS.length,7);
 assert.ok(BATCH_READ_ACTIONS.every(x=>ACTIONS[x]&&!ACTIONS[x].write));
 assert.deepEqual(prepare('ride-reference',{target_reference:'TUK-ABCDE'}).args,{target_reference:'TUK-ABCDE'});
 assert.throws(()=>prepare('ride-reference',{target_reference:'TUK-invalid'}),/REVISA/);
 assert.throws(()=>prepare('ride-list',{target_status:'anything',target_limit:'20'}),/ESTADO/);
 assert.deepEqual(prepare('ride-list',{target_status:'',target_limit:'20'}).args,{target_status:null,target_limit:20});
 assert.throws(()=>prepare('driver-find',{target_query:'A'}),/REVISA/);
 assert.throws(()=>prepare('ride-radar',{target_job_id:c,arbitrary:'x'}),/NO_PERMITIDOS/);
});

test('support validates exact state/version/driver/price and evidence; 40 grant batch never widens',()=>{
 assert.equal(BATCH_ASSIGNMENT_ACTIONS.length,40);assert.ok(SUPPORT_ACTIONS.every(x=>!BATCH_ASSIGNMENT_ACTIONS.includes(x)));
 const f={target_job_id:c,target_expected_status:'in_progress',target_expected_version:'3',target_expected_price:'1000.50',target_driver_id:d,target_reason:'Servicio confirmado',target_evidence:'Llamada verificada',target_attested:'true',target_idempotency_key:k};
 assert.throws(()=>prepare('support-finish',{...f,target_attested:'false'},'Orden 123'),/EVIDENCIA_REAL/);
 assert.throws(()=>prepare('support-finish',{...f,target_expected_status:'accepted'},'Orden 123'),/ESTADO_NO_PERMITIDO/);
 const plan=prepare('support-finish',f,'Orden 123'),before={job_id:c,status:'in_progress',state_version:3,price_cup:1000.5,driver_id:d};
 assert.equal(preflightCall(plan).action,'support-job-state');validateBefore(plan,before);
 assert.throws(()=>validateBefore(plan,{...before,driver_id:k}),/CONDUCTOR_CAMBIÓ/);
 assert.equal(verifyAfter(plan,before,{job_id:c,status:'settled'},{...before,status:'settled',state_version:5}),true);
 assert.equal(verifyAfter(plan,before,{job_id:c,status:'settled'},{...before,status:'settled',state_version:5,price_cup:999}),false);
});

test('finance requires explicit owner verified bank reference, exact transfer and ledger readback, no grant batch widening',()=>{
 assert.equal(BATCH_ASSIGNMENT_ACTIONS.length,40);assert.ok(FINANCE_ACTIONS.every(x=>!BATCH_ASSIGNMENT_ACTIONS.includes(x)));
 const f={target_topup_id:c,target_user_id:d,target_amount_cup:'2350',target_bank_reference:'BANK-FIXTURE-456',target_evidence_reference:'Owner verified bank message',target_bank_verified_by_owner:'true',target_idempotency_key:k};
 assert.throws(()=>prepare('finance-confirm-verified-topup',{...f,target_bank_verified_by_owner:'false'},'Orden 123'),/EVIDENCIA_BANCARIA/);
 const p=prepare('finance-confirm-verified-topup',f,'Orden 123');
 const before={topup_id:c,user_id:d,amount:2350,currency:'CUP',status:'requested',method:'transfer',ledger_id:null};validateBefore(p,before);
 assert.throws(()=>validateBefore(p,{...before,amount:2300}),/RECARGA_CAMBIÓ/);assert.equal(preflightCall(p).action,'finance-topup-state');
 const receipt={topup_id:c,user_id:d,status:'confirmed',ledger_id:k},after={...before,status:'confirmed',ledger_id:k,received_bank_reference:f.target_bank_reference};
 assert.equal(verifyAfter(p,before,receipt,after),true);assert.equal(verifyAfter(p,before,receipt,{...after,ledger_id:d}),false);
});

test('directory contact requires real identity, exact old contact and no cross-project effect',()=>{
 assert.equal(BATCH_ASSIGNMENT_ACTIONS.length,40);assert.ok(DIRECTORY_ACTIONS.every(x=>!BATCH_ASSIGNMENT_ACTIONS.includes(x)));
 const f={target_driver_id:c,target_expected_name:'Conductor anterior',target_expected_phone:'+5355555555',target_new_name:'Conductor corregido',target_new_phone:'+5355555557',target_reason:'Solicitud verificada',target_identity_confirmed:'true'};
 assert.throws(()=>prepare('directory-driver-contact-update',{...f,target_identity_confirmed:'false'},'Orden 123'),/IDENTIDAD/);
 const p=prepare('directory-driver-contact-update',f,'Orden 123'),before={driver_id:c,display_name:f.target_expected_name,phone:f.target_expected_phone,cross_project:false};
 validateBefore(p,before);assert.equal(preflightCall(p).action,'directory-driver-contact-state');
 assert.throws(()=>validateBefore(p,{...before,cross_project:true}),/PROYECTO_CAMBIÓ/);
 assert.equal(verifyAfter(p,before,{display_name:f.target_new_name,phone:f.target_new_phone},{...before,display_name:f.target_new_name,phone:f.target_new_phone}),true);
});

test('reports are read-only with exact bounded interval, not broad settings or audit grants',()=>{
 assert.equal(BATCH_ASSIGNMENT_ACTIONS.length,40);assert.ok(REPORTING_ACTIONS.every(x=>!ACTIONS[x].write&&!BATCH_ASSIGNMENT_ACTIONS.includes(x)));
 assert.equal(prepare('reporting-system-health',{}).write,false);assert.equal(prepare('company-tracking-position',{target_company_id:c,target_execution_id:d,target_day:'2027-01-01'}).args.target_day,'2027-01-01');assert.throws(()=>prepare('company-tracking-summary',{target_company_id:c,target_day:'2027-02-31'}),/target_day/);
 assert.throws(()=>prepare('reporting-business-audit',{target_from:'2027-01-01T00:00:00Z',target_to:'2027-02-01T00:00:00Z',target_limit:'20'}),/PERÍODO_NO_PERMITIDO/);
 assert.equal(prepare('reporting-business-audit',{target_from:'2027-01-01T00:00:00Z',target_to:'2027-01-02T00:00:00Z',target_limit:'20'}).args.target_limit,20);
});
