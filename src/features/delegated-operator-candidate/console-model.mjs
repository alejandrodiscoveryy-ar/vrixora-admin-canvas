// Browser-safe, pure model. No SQL, arbitrary RPCs, credentials or navigation.
export const PROJECT_ID='dfb41cea-a812-46f2-b511-7a60bd3d78af';
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const field=(key,label,type='text',min=1,max=300,nullable=false)=>Object.freeze({key,label,type,min,max,nullable});
const job=field('target_job_id','ID de carrera','uuid');
const company=field('p_company','ID de empresa','uuid'),driver=field('target_driver_user_id','ID de conductor','uuid');
const version=field('p_expected','Versión esperada','integer',0,2147483647);
const key=field('p_key','Clave única de operación','uuid');
const day=field('p_day','ID de jornada','uuid');
const usd=(k,label,min=0,max=1000000)=>field(k,label,'integer',min,max);
const helper=field('p_helper','Ayudante (centavos CUP)','integer',0,100000000);
const def=(label,write,fields)=>Object.freeze({label,write,fields:Object.freeze(fields)});
export const ACTIONS=Object.freeze({
 'company-profile':def('Consultar ficha de empresa',false,[company]),
 'company-contract-history':def('Consultar historial de contrato',false,[company]),
 'company-journals':def('Consultar jornadas',false,[company]),
 'company-rename':def('Cambiar nombre de empresa',true,[company,version,field('p_name','Nombre', 'text',1,70)]),
 'company-contact':def('Actualizar contacto comercial',true,[company,version,field('p_email','Correo comercial','email',3,320),field('p_phone','Teléfono internacional','phone',9,16)]),
 'company-contract-terms':def('Revisar acuerdo comercial ordinario',true,[company,version,usd('p_gross','Tarifa (centavos USD)',1),field('p_commission','Comisión (puntos básicos: 2000 = 20 %)','integer',0,10000),helper]),
 'company-manual-terms':def('Revisar acuerdo de liquidación manual',true,[company,version,key,usd('p_driver','Conductor por entrega (centavos USD)',1),usd('p_agency','Agencia por entrega (centavos USD)'),helper,field('p_reason','Motivo del cambio','text',8,300)]),
 'company-adjust-journal':def('Corregir cantidad asignada',true,[company,day,version,key,field('p_assigned','Entregas asignadas','integer',1,500),field('p_reason','Motivo de ajuste','text',8,300)]),
 'company-record-journal':def('Registrar entregas y liquidación manual',true,[company,day,version,key,field('p_delivered','Entregadas','integer',0,500,true),field('p_not_performed','No realizadas','integer',0,500,true),field('p_closed','Cerrar jornada','boolean'),field('p_agency','Agencia cobrada (centavos USD)','integer',0,500000000,true),field('p_driver','Conductor pagado (centavos USD)','integer',0,500000000,true),field('p_helper','Ayudante pagado (centavos CUP)','integer',0,100000000,true),field('p_note','Referencia/nota financiera','text',0,300)]),
 'driver-summary':def('Consultar resumen de conductor',false,[driver]),
 'driver-wallet':def('Consultar billetera (sin acreditar)',false,[driver]),
 'driver-find':def('Buscar conductor por nombre o teléfono',false,[field('target_query','Nombre o teléfono','text',3,80)]),
 'ride-list':def('Consultar carreras recientes',false,[field('target_status','Estado (vacío = todos)','text',0,30,true),field('target_limit','Cantidad máxima (1–50)','integer',1,50)]),
 'ride-overview':def('Consultar resumen operativo',false,[]),
 'ride-radar':def('Consultar radar de carrera',false,[job]),
 'ride-reference-ready':def('Comprobar disponibilidad de referencias',false,[]),
 'ride-reference':def('Buscar carrera por referencia TukTuk',false,[field('target_reference','Referencia TUK-XXXXX','reference',9,9)]),
 'care-job-detail':def('Consultar detalle de carrera',false,[job]),
});
export const OPERATIONAL_READ_ACTIONS=Object.freeze(['driver-find','ride-list','ride-overview','ride-radar','ride-reference-ready','ride-reference','care-job-detail']);
export const BATCH_READ_ACTIONS=Object.freeze(['company-profile','company-contract-history','company-journals','driver-summary','driver-wallet',...OPERATIONAL_READ_ACTIONS]);
export const BATCH_CARE_ACTIONS=Object.freeze([...BATCH_READ_ACTIONS, ...Object.keys(ACTIONS).filter(x=>ACTIONS[x].write), 'customer-lookup','customer-register','care-ready','care-manual-ready','care-list','care-prepare','care-prepare-manual','care-correct','care-mark-sent','care-confirm','care-publish','care-publish-manual','care-proof-ticket']);
export const BATCH_ASSIGNMENT_ACTIONS=Object.freeze([...BATCH_CARE_ACTIONS,'reservation-ready','reservation-drivers','reservation-list','reservation-create','reservation-proof-points','reservation-confirm','direct-ready','direct-drivers','direct-assign']);
export function prepare(action, values, evidence=''){
 const d=Object.hasOwn(ACTIONS,action)?ACTIONS[action]:null;
 if(!d||!values||typeof values!=='object'||Object.keys(values).some(k=>!d.fields.some(f=>f.key===k)))throw Error('ACCIÓN_O_CAMPOS_NO_PERMITIDOS');
 const args={};
 for(const f of d.fields){
  const v=values[f.key]??'';
  if(typeof v!=='string'||v!==v.trim()||/[\x00-\x1f\x7f]/.test(v))throw Error('REVISA_'+f.key);
  if(f.nullable&&v===''){args[f.key]=null;continue;}
  if(f.type==='integer'){if(!/^\d+$/.test(v)||!Number.isSafeInteger(Number(v))||Number(v)<f.min||Number(v)>f.max)throw Error('REVISA_'+f.key);args[f.key]=Number(v);continue;}
  if(f.type==='boolean'){if(v!=='true'&&v!=='false')throw Error('REVISA_'+f.key);args[f.key]=v==='true';continue;}
  if(f.type==='uuid'){if(!uuid.test(v))throw Error('REVISA_'+f.key);args[f.key]=v.toLowerCase();continue;}
  if(v.length<f.min||v.length>f.max||(f.type==='email'&&!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(v))||(f.type==='phone'&&!/^\+[1-9]\d{7,14}$/.test(v))||(f.type==='reference'&&!/^TUK-[2-9A-HJ-NP-Z]{5}$/.test(v)))throw Error('REVISA_'+f.key);
  args[f.key]=f.type==='email'?v.toLowerCase():v;
 }
 if(action==='ride-list'&&args.target_status!==null&&!['published','accepted','en_route','pickup','in_progress','completed','settled','expired','cancelled_by_customer','cancelled_by_driver','cancelled','incident','requested'].includes(args.target_status))throw Error('ESTADO_NO_PERMITIDO');
 if(d.write&&(typeof evidence!=='string'||evidence!==evidence.trim()||evidence.length<5||evidence.length>240||/[\x00-\x1f\x7f]/.test(evidence)))throw Error('REFERENCIA_DE_AUTORIZACIÓN_REQUERIDA');
 if(action==='company-manual-terms'&&args.p_driver+args.p_agency>1000000)throw Error('IMPORTE_INVALIDO');
 if(action==='company-record-journal'&&((args.p_closed&&(args.p_delivered===null||args.p_not_performed===null))||(args.p_delivered??0)+(args.p_not_performed??0)>500))throw Error('CANTIDADES_INVÁLIDAS');
 return Object.freeze({action,args:Object.freeze(args),evidence:d.write?evidence:null,write:d.write});
}
export function validateBefore(plan,before){
 const {action,args}=plan;
 if(!plan.write)return;
 if(action==='company-adjust-journal'||action==='company-record-journal'){
  const row=before?.find?.(x=>x.id===args.p_day);
  if(!row||row.version!==args.p_expected||row.cancelled)throw Error('JORNADA_CAMBIÓ');
  if(action==='company-adjust-journal'){if(row.closed||args.p_assigned<(row.delivered??0)+(row.not_performed??0))throw Error('JORNADA_NO_AJUSTABLE');return;}
  const d=args.p_delivered,m=args.p_not_performed;
  if((d??0)+(m??0)>row.assigned||(args.p_closed&&d+m!==row.assigned)||(row.closed&&(!args.p_closed||d!==row.delivered||m!==row.not_performed)))throw Error('CANTIDADES_NO_CUADRAN');
  if((args.p_agency!==null&&(d===null||args.p_agency>d*row.agency_usd_cents))||(args.p_driver!==null&&(d===null||args.p_driver>d*row.driver_usd_cents))||(args.p_helper!==null&&args.p_helper>row.helper_cup_cents))throw Error('PAGOS_NO_CUADRAN');
  if((args.p_agency!==row.agency_received_usd_cents||args.p_driver!==row.driver_paid_usd_cents||args.p_helper!==row.helper_paid_cup_cents)&&!args.p_note)throw Error('REFERENCIA_FINANCIERA_REQUERIDA');
 }else{
  if(before?.company_id!==args.p_company)throw Error('EMPRESA_NO_COINCIDE');
  const v=action==='company-contact'?before.contact?.version??0:action==='company-manual-terms'?before.manual_terms?.version:before.contract_version;
  if(v!==args.p_expected)throw Error('VERSIÓN_CAMBIÓ');
  if(action==='company-contract-terms'&&(before.manual_terms||before.access?.enabled))throw Error('ACUERDO_AUTOMÁTICO_O_MANUAL');
 }
}
export const preflightCall=plan=>plan.action==='company-adjust-journal'||plan.action==='company-record-journal'?{action:'company-journals',args:{p_company:plan.args.p_company}}:{action:'company-profile',args:{p_company:plan.args.p_company}};
export function verifyAfter(plan,before,receipt,after,history){
 const {action,args}=plan;
 if(action==='company-adjust-journal'||action==='company-record-journal'){
  const old=before.find(x=>x.id===args.p_day),r=after?.find?.(x=>x.id===args.p_day);
  if(!r||receipt!==args.p_expected+1||r.version!==receipt)return false;
  if(action==='company-adjust-journal')return r.assigned===args.p_assigned&&r.assigned_original===(old.assigned_original??old.assigned)&&r.assignment_confirmed===true&&['delivered','not_performed','closed','agency_received_usd_cents','driver_paid_usd_cents','helper_paid_cup_cents'].every(k=>r[k]===old[k]);
  return r.assigned===old.assigned&&r.delivered===args.p_delivered&&r.not_performed===args.p_not_performed&&r.closed===args.p_closed&&r.agency_received_usd_cents===args.p_agency&&r.driver_paid_usd_cents===args.p_driver&&r.helper_paid_cup_cents===args.p_helper;
 }
 if(receipt?.company_id!==args.p_company||after?.company_id!==args.p_company||![args.p_expected,args.p_expected+1].includes(receipt.version))return false;
 if(action==='company-rename')return after.contract_version===receipt.version&&after.name===args.p_name;
 if(action==='company-contact')return after.contact?.version===receipt.version&&after.contact.email===args.p_email&&after.contact.whatsapp===args.p_phone;
 if(action==='company-manual-terms')return after.manual_terms?.version===receipt.version&&after.manual_terms.driver_usd_cents===args.p_driver&&after.manual_terms.agency_usd_cents===args.p_agency&&after.manual_terms.helper_cup_cents===args.p_helper;
 if(action==='company-contract-terms'){const v=history?.[0];return after.contract_version===receipt.version&&v?.version===receipt.version&&v.usd_cents===args.p_gross&&v.commission_bps===args.p_commission&&v.helper_cup_cents===args.p_helper;}
 return false;
}

// Setup-only Google login is pinned to the authorized production origin.
export const setupOriginAllowed=origin=>origin==='https://admin.vrixora.com';
