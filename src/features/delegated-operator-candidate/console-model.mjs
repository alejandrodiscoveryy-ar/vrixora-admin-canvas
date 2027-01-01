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
const supportState=field('target_expected_status','Estado actual comprobado','text',1,32);
const supportPrice=field('target_expected_price','Precio acordado CUP','decimal',1,10000000);
const supportVersion=field('target_expected_version','Versión actual comprobada','integer',0,2147483647);
const supportReason=field('target_reason','Motivo real','text',8,300),supportEvidence=field('target_evidence','Referencia a evidencia real','text',8,120);
const supportIdempotency=field('target_idempotency_key','Clave única de operación','uuid');
const supportDriver=field('target_driver_id','ID de conductor confirmado','uuid');
const supportAttested=label=>field('target_attested',label,'boolean');
export const SUPPORT_ACTIONS=Object.freeze(['support-job-state','support-reservation-state','support-cancel-customer','support-republish','support-finish','support-cancel-reservation']);
export const FINANCE_ACTIONS=Object.freeze(['finance-topup-list','finance-topup-state','finance-confirm-verified-topup']);
const topup=field('target_topup_id','ID de solicitud de recarga','uuid');
export const DIRECTORY_ACTIONS=Object.freeze(['directory-customer-find','directory-customer-summary','directory-driver-contact-state','directory-driver-contact-update','directory-driver-verification']);
const directoryDriver=field('target_driver_id','ID de conductor','uuid');
export const REPORTING_ACTIONS=Object.freeze(['reporting-operational-pulse','reporting-system-health','reporting-business-audit','company-intake-list','company-intake-details','company-tracking-summary','company-tracking-position']);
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
 'support-job-state':def('Consultar estado y versión para soporte',false,[job]),
 'support-reservation-state':def('Consultar estado de reserva privada',false,[field('target_reservation_id','ID de reserva','uuid')]),
 'support-cancel-customer':def('Cancelar carrera por solicitud real del cliente',true,[job,supportState,supportVersion,supportPrice,supportReason,supportEvidence,supportAttested('El cliente solicitó realmente cancelar esta carrera'),supportIdempotency]),
 'support-republish':def('Republicar carrera existente con consentimiento actual',true,[job,supportState,supportVersion,supportPrice,supportReason,supportEvidence,supportAttested('El cliente reconfirmó ruta e importe y quiere republicar'),supportIdempotency]),
 'support-finish':def('Finalizar y liquidar servicio realmente concluido',true,[job,supportState,supportVersion,supportPrice,supportDriver,supportReason,supportEvidence,supportAttested('Existe evidencia real de que el servicio terminó'),supportIdempotency]),
 'company-intake-list':def('Consultar solicitudes recientes de Empresa seleccionada',false,[field('target_company_id','ID de empresa','uuid'),field('target_limit','Límite reciente del proyecto (1–50)','integer',1,50)]),
 'company-intake-details':def('Consultar paquetes de una solicitud seleccionada',false,[field('target_company_id','ID de empresa','uuid'),field('target_intake_id','ID de solicitud','uuid')]),
 'company-tracking-summary':def('Consultar actividad de rutas de empresa hoy',false,[field('target_company_id','ID de empresa','uuid'),field('target_day','Fecha Cuba (AAAA-MM-DD)','day',10,10)]),
 'company-tracking-position':def('Consultar posición de ejecución seleccionada hoy',false,[field('target_company_id','ID de empresa','uuid'),field('target_execution_id','ID de ejecución','uuid'),field('target_day','Fecha Cuba (AAAA-MM-DD)','day',10,10)]),
 'reporting-operational-pulse':def('Consultar Pulso agregado de la agencia',false,[]),
 'reporting-system-health':def('Consultar salud y recursos técnicos agregados',false,[]),
 'reporting-business-audit':def('Consultar auditoría empresarial resumida (máximo 14 días)',false,[field('target_from','Desde ISO con zona horaria','timestamp',20,40),field('target_to','Hasta ISO con zona horaria','timestamp',20,40),field('target_limit','Cantidad máxima (1–100)','integer',1,100)]),
 'directory-customer-find':def('Buscar cliente por nombre o teléfono y ver actividad',false,[field('target_query','Nombre o teléfono','text',3,80),field('target_limit','Cantidad máxima (1–50)','integer',1,50),field('target_before_created_at','Fecha cursor ISO (opcional)','timestamp',20,40,true),field('target_before_customer_id','ID cursor (opcional)','uuid',0,36,true)]),
 'directory-customer-summary':def('Consultar ficha y actividad de cliente',false,[field('target_customer_id','ID de cliente','uuid')]),
 'directory-driver-contact-state':def('Consultar contacto exacto del conductor',false,[directoryDriver]),
 'directory-driver-contact-update':def('Corregir nombre y teléfono del conductor verificado',true,[directoryDriver,field('target_expected_name','Nombre actual comprobado','text',0,120,true),field('target_expected_phone','Teléfono actual comprobado','text',0,30,true),field('target_new_name','Nombre corregido','text',2,120),field('target_new_phone','Teléfono internacional corregido','phone',9,16),field('target_reason','Motivo y referencia real','text',5,300),field('target_identity_confirmed','Identidad del conductor y solicitud de corrección verificadas','boolean')]),
 'directory-driver-verification':def('Consultar verificación de conductor sin documentos',false,[directoryDriver]),
 'finance-topup-list':def('Consultar solicitudes de recarga pendientes',false,[field('target_limit','Cantidad máxima (1–50)','integer',1,50),field('target_before_requested_at','Fecha cursor ISO (opcional)','timestamp',20,40,true),field('target_before_topup_id','ID cursor (opcional)','uuid',0,36,true)]),
 'finance-topup-state':def('Consultar estado exacto de recarga',false,[topup]),
 'finance-confirm-verified-topup':def('Confirmar transferencia bancaria verificada por Alejandro',true,[topup,field('target_user_id','ID del conductor titular','uuid'),field('target_amount_cup','Importe exacto CUP','decimal',0.01,100000000),field('target_bank_reference','Número de transacción bancaria (no tarjeta)','text',6,80),field('target_evidence_reference','Referencia a evidencia bancaria verificada','text',8,100),field('target_bank_verified_by_owner','Alejandro verificó el banco y autorizó este importe exacto','boolean'),supportIdempotency]),
 'support-cancel-reservation':def('Cancelar reserva privada futura',true,[field('target_reservation_id','ID de reserva','uuid'),supportState,supportPrice,field('target_expected_pickup_at','Recogida exacta ISO con zona horaria','timestamp',20,40),supportDriver,supportReason,supportEvidence,supportAttested('Se autorizó cancelar esta reserva exacta')]),

});
export const OPERATIONAL_READ_ACTIONS=Object.freeze(['driver-find','ride-list','ride-overview','ride-radar','ride-reference-ready','ride-reference','care-job-detail']);
export const BATCH_READ_ACTIONS=Object.freeze(['company-profile','company-contract-history','company-journals','driver-summary','driver-wallet',...OPERATIONAL_READ_ACTIONS]);
export const BATCH_CARE_ACTIONS=Object.freeze([...BATCH_READ_ACTIONS, ...Object.keys(ACTIONS).filter(x=>x.startsWith('company-')&&ACTIONS[x].write), 'customer-lookup','customer-register','care-ready','care-manual-ready','care-list','care-prepare','care-prepare-manual','care-correct','care-mark-sent','care-confirm','care-publish','care-publish-manual','care-proof-ticket']);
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
  if(f.type==='decimal'){if(!/^\d+(?:\.\d{1,2})?$/.test(v)||Number(v)<f.min||Number(v)>f.max)throw Error('REVISA_'+f.key);args[f.key]=Number(v);continue;}
  if(f.type==='day'){if(!/^\d{4}-\d{2}-\d{2}$/.test(v)||!Number.isFinite(Date.parse(v+'T00:00:00Z'))||new Date(v+'T00:00:00Z').toISOString().slice(0,10)!==v)throw Error('REVISA_'+f.key);args[f.key]=v;continue;}
  if(f.type==='timestamp'){if(!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,3})?(?:Z|[+-]\d{2}:\d{2})$/.test(v)||!Number.isFinite(Date.parse(v)))throw Error('REVISA_'+f.key);args[f.key]=new Date(v).toISOString();continue;}
  if(f.type==='boolean'){if(v!=='true'&&v!=='false')throw Error('REVISA_'+f.key);args[f.key]=v==='true';continue;}
  if(f.type==='uuid'){if(!uuid.test(v))throw Error('REVISA_'+f.key);args[f.key]=v.toLowerCase();continue;}
  if(v.length<f.min||v.length>f.max||(f.type==='email'&&!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(v))||(f.type==='phone'&&!/^\+[1-9]\d{7,14}$/.test(v))||(f.type==='reference'&&!/^TUK-[2-9A-HJ-NP-Z]{5}$/.test(v)))throw Error('REVISA_'+f.key);
  args[f.key]=f.type==='email'?v.toLowerCase():v;
 }
 if(action==='ride-list'&&args.target_status!==null&&!['published','accepted','en_route','pickup','in_progress','completed','settled','expired','cancelled_by_customer','cancelled_by_driver','cancelled','incident','requested'].includes(args.target_status))throw Error('ESTADO_NO_PERMITIDO');
 if(d.write&&(typeof evidence!=='string'||evidence!==evidence.trim()||evidence.length<5||evidence.length>240||/[\x00-\x1f\x7f]/.test(evidence)))throw Error('REFERENCIA_DE_AUTORIZACIÓN_REQUERIDA');
 if(action==='reporting-business-audit'&&(Date.parse(args.target_to)<=Date.parse(args.target_from)||Date.parse(args.target_to)-Date.parse(args.target_from)>14*86400000))throw Error('PERÍODO_NO_PERMITIDO');
 if(action==='directory-customer-find'&&((args.target_before_created_at===null)!==(args.target_before_customer_id===null)))throw Error('CURSOR_INCOMPLETO');
 if(action==='directory-driver-contact-update'&&args.target_identity_confirmed!==true)throw Error('IDENTIDAD_VERIFICADA_REQUERIDA');
 if(action==='finance-topup-list'&&((args.target_before_requested_at===null)!==(args.target_before_topup_id===null)))throw Error('CURSOR_INCOMPLETO');
 if(action==='finance-confirm-verified-topup'&&(args.target_bank_verified_by_owner!==true||evidence.length>100||! /^[A-Za-z0-9 -]{6,80}$/.test(args.target_bank_reference)||args.target_bank_reference.replace(/[^A-Za-z0-9]/g,'').length<6||evidence.length+String(args.target_evidence_reference).length+35>240))throw Error('EVIDENCIA_BANCARIA_REQUERIDA');
 if(action.startsWith('support-')&&d.write){
  if(args.target_attested!==true||evidence.length>100||evidence.length+String(args.target_reason).length+String(args.target_evidence).length+23>240)throw Error('EVIDENCIA_REAL_REQUERIDA');
  const statuses=action==='support-cancel-customer'?['published','accepted','en_route','pickup']:action==='support-republish'?['published','expired']:action==='support-finish'?['in_progress']:['pending','accepted'];
  if(!statuses.includes(args.target_expected_status))throw Error('ESTADO_NO_PERMITIDO');
 }
 if(action==='company-manual-terms'&&args.p_driver+args.p_agency>1000000)throw Error('IMPORTE_INVALIDO');
 if(action==='company-record-journal'&&((args.p_closed&&(args.p_delivered===null||args.p_not_performed===null))||(args.p_delivered??0)+(args.p_not_performed??0)>500))throw Error('CANTIDADES_INVÁLIDAS');
 return Object.freeze({action,args:Object.freeze(args),evidence:d.write?evidence:null,write:d.write});
}
export function validateBefore(plan,before){
 const {action,args}=plan;
 if(!plan.write)return;
 if(action==='directory-driver-contact-update'){if(before?.driver_id!==args.target_driver_id||before.display_name!==args.target_expected_name||before.phone!==args.target_expected_phone||before.cross_project!==false)throw Error('CONTACTO_O_PROYECTO_CAMBIÓ');return;}
 if(action==='finance-confirm-verified-topup'){
  if(before?.topup_id!==args.target_topup_id||before.user_id!==args.target_user_id||Number(before.amount)!==args.target_amount_cup||before.currency!=='CUP'||before.status!=='requested'||before.method!=='transfer'||before.ledger_id!==null)throw Error('RECARGA_CAMBIÓ');
  return;
 }
 if(action.startsWith('support-')){
  if(action==='support-cancel-reservation'){
   if(before?.reservation_id!==args.target_reservation_id||before.status!==args.target_expected_status||Number(before.price_cup)!==args.target_expected_price||before.driver_id!==args.target_driver_id||Date.parse(before.pickup_at)!==Date.parse(args.target_expected_pickup_at))throw Error('RESERVA_CAMBIÓ');
  }else{
   if(before?.job_id!==args.target_job_id||before.status!==args.target_expected_status||Number(before.state_version)!==args.target_expected_version||Number(before.price_cup)!==args.target_expected_price)throw Error('CARRERA_CAMBIÓ');
   if(action==='support-cancel-customer'&&before.assisted!==true)throw Error('CARRERA_NO_ASISTIDA');
   if(action==='support-republish'&&before.driver_id!==null)throw Error('CARRERA_YA_ASIGNADA');
   if(action==='support-finish'&&before.driver_id!==args.target_driver_id)throw Error('CONDUCTOR_CAMBIÓ');
  }return;
 }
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
export const preflightCall=plan=>plan.action==='directory-driver-contact-update'?{action:'directory-driver-contact-state',args:{target_driver_id:plan.args.target_driver_id}}:plan.action==='finance-confirm-verified-topup'?{action:'finance-topup-state',args:{target_topup_id:plan.args.target_topup_id}}:plan.action==='support-cancel-reservation'?{action:'support-reservation-state',args:{target_reservation_id:plan.args.target_reservation_id}}:plan.action.startsWith('support-')?{action:'support-job-state',args:{target_job_id:plan.args.target_job_id}}:plan.action==='company-adjust-journal'||plan.action==='company-record-journal'?{action:'company-journals',args:{p_company:plan.args.p_company}}:{action:'company-profile',args:{p_company:plan.args.p_company}};
export function verifyAfter(plan,before,receipt,after,history){
 const {action,args}=plan;
 if(action==='directory-driver-contact-update')return receipt?.display_name===args.target_new_name&&receipt.phone===args.target_new_phone&&after?.driver_id===args.target_driver_id&&after.display_name===args.target_new_name&&after.phone===args.target_new_phone&&after.cross_project===false;
 if(action==='finance-confirm-verified-topup')return receipt?.topup_id===args.target_topup_id&&receipt.user_id===args.target_user_id&&receipt.status==='confirmed'&&typeof receipt.ledger_id==='string'&&after?.topup_id===args.target_topup_id&&after.user_id===args.target_user_id&&after.currency==='CUP'&&Number(after.amount)===args.target_amount_cup&&after.status==='confirmed'&&after.ledger_id===receipt.ledger_id&&after.received_bank_reference===args.target_bank_reference;

 if(action.startsWith('support-')){
  if(action==='support-cancel-reservation')return receipt?.id===args.target_reservation_id&&receipt.status==='cancelled'&&after?.reservation_id===args.target_reservation_id&&after.status==='cancelled'&&Number(after.price_cup)===args.target_expected_price&&after.driver_id===args.target_driver_id&&Date.parse(after.pickup_at)===Date.parse(args.target_expected_pickup_at);
  const expected=action==='support-cancel-customer'?'cancelled_by_customer':action==='support-finish'?'settled':'published';
  return receipt?.job_id===args.target_job_id&&after?.job_id===args.target_job_id&&after.status===expected&&Number(after.price_cup)===args.target_expected_price&&after.driver_id===before.driver_id&&Number(after.state_version)>args.target_expected_version&&(action==='support-republish'||receipt.status===expected);
 }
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
