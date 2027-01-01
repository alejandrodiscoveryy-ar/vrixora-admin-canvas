import type {SupabaseClient} from '@supabase/supabase-js';
import {createOpsEngine,stable,WRITES} from '../../../scripts/vrixora-ops/engine.mjs';
import {PROJECT_ID,DELEGATED_READ_RPC,DELEGATED_TRANSPORT_RPC,DELEGATED_DIRECT_RPC,OpsError} from '../../../scripts/vrixora-ops/contracts.mjs';
import type {Operation,OperationInputs,OperationResults} from '../../../scripts/vrixora-ops/client.mjs';
// No token access: uses browser Supabase client's existing dedicated Auth
// session and only the static candidate gateways. No arbitrary RPC or fallback.
const operations=new Set(['lookup-customer','register-customer','geocode','route-quote','prepare-quote','correct-quote','quote-status','recover-quote','mark-sent','confirm-quote','publish-quote','job-status','reference-status','overview','radar','server-time','reservation-drivers','reservation-create','reservation-status','reservation-verify-route','reservation-confirm-customer','direct-drivers','direct-assign']);
const writeRPCs=new Set(['admin_register_marketplace_care_customer','admin_prepare_marketplace_whatsapp_quote','admin_prepare_marketplace_care_manual_quote','admin_prepare_marketplace_care_corrected_quote','admin_mark_marketplace_whatsapp_quote_sent','admin_confirm_marketplace_care_quote_attested','admin_publish_marketplace_whatsapp_accepted_job','admin_publish_marketplace_care_manual_job','admin_create_marketplace_scheduled_assignment','admin_record_marketplace_scheduled_customer_confirmation','admin_assign_marketplace_job_attested_v1']);
export const TRANSPORT_GRANTS=Object.freeze({
 'customer-lookup':'Buscar cliente','customer-register':'Registrar cliente','care-ready':'Validar Care','care-manual-ready':'Validar precio manual','care-list':'Consultar cotizaciones','care-prepare':'Preparar cotización','care-prepare-manual':'Preparar precio manual','care-correct':'Corregir cotización','care-mark-sent':'Registrar envío comprobado','care-confirm':'Registrar aceptación del cliente','care-publish':'Publicar cotización','care-publish-manual':'Publicar precio manual','care-job-detail':'Consultar carrera','care-proof-ticket':'Verificar precio y ruta','reservation-ready':'Validar reservas','reservation-drivers':'Conductores elegibles para reserva','reservation-list':'Consultar reservas','reservation-create':'Crear reserva privada','reservation-proof-points':'Verificar ruta de reserva','reservation-confirm':'Registrar aceptación de reserva','direct-ready':'Validar asignación directa','direct-drivers':'Consultar candidatos directos','direct-assign':'Asignar carrera existente',
} as Record<string,string>);
type Authorization={source_reference:string;intent:string};
export type WorkflowCall=<K extends Operation>(operation:K,input:OperationInputs[K],reference?:string)=>Promise<OperationResults[K]>;
export function createBrowserWorkflow(client:SupabaseClient,actor:string):WorkflowCall {
 async function verifyActor(){const {data,error}=await client.auth.getUser();if(error||data.user?.id!==actor)throw new OpsError('SESSION_IDENTITY_MISMATCH');return actor;}
 function reference(ref:unknown){if(typeof ref!=='string'||ref!==ref.trim()||ref.length<5||ref.length>240||/[\x00-\x1f\x7f]/.test(ref))throw new OpsError('OWNER_AUTHORIZATION_REQUIRED');return ref;}
 const t={
  verifyActor,
  async rpc(name:string,args:Record<string,unknown>={},requestKey?:string,authorizationReference?:string){
   await verifyActor();
   if(name==='marketplace_server_time_v1'){const {data,error}=await client.rpc(name,{});if(error)throw new OpsError('SERVER_CLOCK_UNAVAILABLE');return data;}
   const action=DELEGATED_READ_RPC[name]??DELEGATED_TRANSPORT_RPC[name]??DELEGATED_DIRECT_RPC[name];if(!action)throw new OpsError('DELEGATED_ACTION_NOT_AVAILABLE');
   const rw=writeRPCs.has(name),receipt=crypto.randomUUID();
   const {data,error}=await client.rpc(DELEGATED_DIRECT_RPC[name]?'vrixora_delegated_direct_call_v1':DELEGATED_READ_RPC[name]?'vrixora_delegated_read_call_v1':'vrixora_delegated_transport_call_v1',{p_project:PROJECT_ID,p_action:action,p_request:receipt,p_args:args,...(rw?{p_authorization_ref:reference(authorizationReference)}:{})});
   if(error)throw new OpsError(rw?'WRITE_OUTCOME_UNKNOWN_RECONCILE_FIRST':'SERVER_REJECTED',{uncertain:rw,requestKey:requestKey??receipt});
   return data;
  },
  async gateway(operation:string,args:Record<string,unknown>,authorizationReference?:string){
   await verifyActor();
   if(!['geocode','route_quote','care_route_verify_v2','care_scheduled_route_verify_v1'].includes(operation))throw new OpsError('GATEWAY_OPERATION_NOT_ALLOWLISTED');
   const admin=operation==='care_route_verify_v2'||operation==='care_scheduled_route_verify_v1',receipt=admin?crypto.randomUUID():undefined;
   const {data,error}=await client.functions.invoke(admin?'marketplace-map-admin-gateway':'marketplace-map-gateway',{body:{operation,...args,...(admin?{project_id:PROJECT_ID,delegated_request_id:receipt,delegated_authorization_reference:reference(authorizationReference)}:{})}});
   if(error||!data||!Object.hasOwn(data,'data')||data.error)throw new OpsError(admin?'WRITE_OUTCOME_UNKNOWN_RECONCILE_FIRST':'MAP_GATEWAY_REJECTED',{uncertain:admin,requestKey:receipt});
   return data.data;
  },
 };
 const engine=createOpsEngine({t,actorId:actor,transportMode:'delegated-v1',authorize(auth,a,operation,input){const x=auth as Authorization|undefined;reference(x?.source_reference);if(x?.intent!==stable({actor:a,operation,input}))throw new OpsError('OWNER_AUTHORIZATION_INTENT_MISMATCH');}});
 return async function<K extends Operation>(operation:K,input:OperationInputs[K],ref?:string){
  if(!operations.has(operation))throw new OpsError('OPERATION_NOT_ALLOWLISTED');
  const authorization=WRITES.has(operation)?{source_reference:reference(ref),intent:stable({actor,operation,input})}:undefined;
  return engine.execute(operation,input,authorization);
 };
}
