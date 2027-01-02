import {BRAND_ACTION} from './brand-api';
import {getSupabaseClient} from '@/lib/supabase';
import {TRANSPORT_GRANTS} from './browser-workflow-api';
import {ACTIONS,PROJECT_ID,setupOriginAllowed,BATCH_READ_ACTIONS,BATCH_ASSIGNMENT_ACTIONS} from './console-model.mjs';
export type Grant={actor_id:string;action:string;expires_at:string;revoked_at:string|null;approved_by:string};
export type OwnerState={server_time:string;enabled:boolean;released_actions:string[];grants:Grant[];recent_audit:Record<string,unknown>[]};
export interface OwnerAPI{
 status():Promise<OwnerState>;
 enable(value:boolean):Promise<OwnerState>;
 grant(actor:string,action:string,days:number|null):Promise<OwnerState>;
 grantBatch(actor:string,actions:string[],days:number):Promise<OwnerState>;
 grantReviewedOperations(actor:string,actions:string[],days:number):Promise<OwnerState>;
}
const id=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
function state(data:unknown):OwnerState{
 if(!data||typeof data!=='object')throw Error('ACCESO_DEL_PROPIETARIO_NO_VERIFICADO');
 const x=data as OwnerState;
 if(typeof x.server_time!=='string'||!Number.isFinite(Date.parse(x.server_time))||typeof x.enabled!=='boolean'||!Array.isArray(x.released_actions)||!Array.isArray(x.grants)||!Array.isArray(x.recent_audit))throw Error('ESTADO_NO_VÁLIDO');
 return x;
}
export function createOwnerAPI():OwnerAPI{
 if(typeof window==='undefined'||!setupOriginAllowed(window.location.origin)||window.location.pathname!=='/admin/operador')throw Error('ORIGEN_NO_AUTORIZADO');
 const client=getSupabaseClient();
 async function status(){
  const {data,error}=await client.rpc('vrixora_owner_delegated_console_status_v1',{p_project:PROJECT_ID});
  if(error)throw Error('ACCESO_DEL_PROPIETARIO_NO_VERIFICADO');return state(data);
 }
 return {status,
  async enable(value){
   await status();const {error}=await client.rpc('vrixora_owner_set_delegated_console_v1',{p_project:PROJECT_ID,p_enabled:value});
   if(error)throw Error('ESTADO_NO_CONFIRMADO');const observed=await status();if(observed.enabled!==value)throw Error('ESTADO_NO_CONFIRMADO');return observed;
  },
  async grantBatch(actor,actions,days){
   if(!id.test(actor)||!Number.isInteger(days)||days<1||days>29||!Array.isArray(actions)||actions.length<1||actions.length>12||new Set(actions).size!==actions.length||actions.some(x=>!BATCH_READ_ACTIONS.includes(x)))throw Error('DATOS_DE_CONCESIÓN_INVÁLIDOS');
   const current=await status();if(actions.some(x=>!current.released_actions.includes(x)))throw Error('ACCIÓN_NO_LIBERADA');
   const expiry=new Date(Date.parse(current.server_time)+days*86400000).toISOString();
   const {data,error}=await client.rpc('vrixora_owner_grant_released_reads_v1',{p_project:PROJECT_ID,p_actor:actor,p_actions:actions,p_expires_at:expiry});
   if(error||data?.actor_id!==actor||data?.granted_actions?.length!==actions.length||actions.some(x=>!data.granted_actions.includes(x))||Date.parse(data.expires_at)!==Date.parse(expiry))throw Error('CONCESIÓN_NO_CONFIRMADA');
   const observed=await status();
   if(actions.some(x=>!observed.grants.some(g=>g.actor_id===actor&&g.action===x&&!g.revoked_at&&Date.parse(g.expires_at)===Date.parse(expiry))))throw Error('CONCESIÓN_NO_CONFIRMADA');
   return observed;
  },
  async grantReviewedOperations(actor,actions,days){
   if(!id.test(actor)||!Number.isInteger(days)||days<1||days>29||!Array.isArray(actions)||actions.length<1||actions.length>40||new Set(actions).size!==actions.length||actions.some(x=>!BATCH_ASSIGNMENT_ACTIONS.includes(x)))throw Error('DATOS_DE_CONCESIÓN_INVÁLIDOS');
   const current=await status();if(actions.some(x=>!current.released_actions.includes(x)))throw Error('ACCIÓN_NO_LIBERADA');
   const expiry=new Date(Date.parse(current.server_time)+days*86400000).toISOString();
   const {data,error}=await client.rpc('vrixora_owner_grant_reviewed_operations_v1',{p_project:PROJECT_ID,p_actor:actor,p_actions:actions,p_expires_at:expiry});
   if(error||data?.actor_id!==actor||data?.granted_actions?.length!==actions.length||actions.some(x=>!data.granted_actions.includes(x))||Date.parse(data.expires_at)!==Date.parse(expiry))throw Error('CONCESIÓN_NO_CONFIRMADA');
   const observed=await status();
   if(actions.some(x=>!observed.grants.some(g=>g.actor_id===actor&&g.action===x&&!g.revoked_at&&Date.parse(g.expires_at)===Date.parse(expiry))))throw Error('CONCESIÓN_NO_CONFIRMADA');
   return observed;
  },
  async grant(actor,action,days){
   if(!id.test(actor)||(!Object.hasOwn(ACTIONS,action)&&!Object.hasOwn(TRANSPORT_GRANTS,action)&&action!==BRAND_ACTION)||(days!==null&&(!Number.isInteger(days)||days<1||days>29)))throw Error('DATOS_DE_CONCESIÓN_INVÁLIDOS');
   const current=await status();
   if(days!==null&&!current.released_actions.includes(action))throw Error('ACCIÓN_NO_LIBERADA');
   // Server checks real owner, identity, expiry and exact action. 29-day UI
   // limit leaves time tolerance under the server's 30-day maximum.
   const expiry=days===null?null:new Date(Date.parse(current.server_time)+days*86400000).toISOString();
   const {error}=await client.rpc('vrixora_owner_set_delegated_action_v1',{p_project:PROJECT_ID,p_actor:actor,p_action:action,p_enabled:days!==null,p_expires_at:expiry});
   if(error)throw Error('CONCESIÓN_NO_CONFIRMADA');
   const observed=await status(),row=observed.grants.find(g=>g.actor_id===actor&&g.action===action);
   if(days===null?row&&!row.revoked_at:!row||row.revoked_at||Date.parse(row.expires_at)!==Date.parse(expiry!))throw Error('CONCESIÓN_NO_CONFIRMADA');
   return observed;
  },
 };
}
