import {BRAND_ACTION,createBrandAPI,type BrandAPI} from './brand-api';
import {createClient,type SupabaseClient} from '@supabase/supabase-js';
import {createBrowserWorkflow,TRANSPORT_GRANTS,type WorkflowCall} from './browser-workflow-api';
import {ACTIONS,PROJECT_ID,setupOriginAllowed,OPERATIONAL_READ_ACTIONS,SUPPORT_ACTIONS,FINANCE_ACTIONS,DIRECTORY_ACTIONS,REPORTING_ACTIONS} from './console-model.mjs';
type Args=Readonly<Record<string,string|number|boolean|null>>;
export interface OperatorAPI {
 actor():Promise<string|null>;
 status(actor:string):Promise<{enabled:boolean;actions:string[]}>;
 signIn():Promise<void>;
 signOut():Promise<void>;
 workflow(actor:string):WorkflowCall;
 brand?(actor:string):BrandAPI;
 call(actor:string,action:string,args:Args,requestId:string,authorizationReference?:string):Promise<unknown>;
}
// Unmounted source candidate: activation requires a separate route, allowlisted
// callback, reviewed gateway deployment and owner-created dedicated identity.
// Browser Auth stores its own session. Never exports/accesses token fields.
const URL='https://vvxvnywzgtqhlaqpxyqh.supabase.co';
const CALLBACK='/operador';
function publicKey(key:string):boolean{
 if(/^sb_publishable_[A-Za-z0-9_-]+$/.test(key))return true;
 try{
  const parts=key.split('.');
  if(parts.length!==3)return false;
  const claims=JSON.parse(atob(parts[1].replace(/-/g,'+').replace(/_/g,'/')));
  return claims.role==='anon'&&claims.ref==='vvxvnywzgtqhlaqpxyqh';
 }catch{return false;}
}
export const operatorSetupBuildEnabled=()=>import.meta.env.VITE_VRIXORA_OPERATOR_CONSOLE_SETUP_ENABLED==='true';
export const operatorBuildEnabled=()=>!operatorSetupBuildEnabled()&&import.meta.env.VITE_VRIXORA_OPERATOR_CONSOLE_ENABLED==='true';
export function createDedicatedOperatorClient():SupabaseClient|null{
 if(!operatorBuildEnabled()&&!operatorSetupBuildEnabled())return null;
 if(typeof window==='undefined'||window.location.pathname!==CALLBACK)return null;
 if(!setupOriginAllowed(window.location.origin))return null;
 const configured=import.meta.env.VITE_SUPABASE_URL;
 const key=import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY;
 if(configured!==URL||typeof key!=='string'||!publicKey(key))return null;
 return createClient(URL,key,{auth:{storageKey:'vrixora-dedicated-operator-auth-v1',flowType:'pkce',persistSession:true,autoRefreshToken:true,detectSessionInUrl:true}});
}
export function createOperatorAPI():OperatorAPI|null{
 if(!operatorBuildEnabled())return null;
 const client=createDedicatedOperatorClient();if(!client)return null;
 return {
  async actor(){const {data,error}=await client.auth.getUser();return error?null:data.user?.id??null;},
  async status(actor){const {data:user,error:authError}=await client.auth.getUser();if(authError||user.user?.id!==actor)return {enabled:false,actions:[]};const {data,error}=await client.rpc('vrixora_delegated_console_status_v1',{p_project:PROJECT_ID});if(error||data?.enabled!==true||!Array.isArray(data.actions))return {enabled:false,actions:[]};return {enabled:true,actions:data.actions.filter((x:unknown)=>typeof x==='string'&&(Object.hasOwn(ACTIONS,x)||Object.hasOwn(TRANSPORT_GRANTS,x)||x===BRAND_ACTION))};},
  async signIn(){const {error}=await client.auth.signInWithOAuth({provider:'google',options:{redirectTo:window.location.origin+CALLBACK,queryParams:{prompt:'select_account'}}});if(error)throw Error('NO_SE_PUDO_INICIAR_SESIÓN');},
  async signOut(){const {error}=await client.auth.signOut({scope:'local'});if(error)throw Error('NO_SE_PUDO_CERRAR_SESIÓN');},
  workflow(actor){return createBrowserWorkflow(client,actor);},
  brand(actor){return createBrandAPI(client,actor);},
  async call(actor,action,args,requestId,authorizationReference){
   if(!Object.hasOwn(ACTIONS,action))throw Error('ACCIÓN_NO_DISPONIBLE');
   const {data:user,error:authError}=await client.auth.getUser();
   if(authError||user.user?.id!==actor)throw Error('SESIÓN_NO_VERIFICADA');
   // No direct/legacy fallback; candidate gateway is the sole operational entry.
   const {data,error}=await client.rpc(REPORTING_ACTIONS.includes(action)?'vrixora_delegated_reporting_call_v1':DIRECTORY_ACTIONS.includes(action)?'vrixora_delegated_directory_call_v1':FINANCE_ACTIONS.includes(action)?'vrixora_delegated_finance_call_v1':SUPPORT_ACTIONS.includes(action)?'vrixora_delegated_support_call_v1':OPERATIONAL_READ_ACTIONS.includes(action)?'vrixora_delegated_read_call_v1':'vrixora_delegated_operator_call_v1',{p_project:PROJECT_ID,p_action:action,p_request:requestId,p_args:args,...(ACTIONS[action].write?{p_authorization_ref:authorizationReference}:{})});
   if(error)throw Error('OPERACIÓN_NO_CONFIRMADA');
   return data;
  },
 };
}
