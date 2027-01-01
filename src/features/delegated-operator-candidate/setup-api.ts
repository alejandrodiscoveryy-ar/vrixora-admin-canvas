import {getSupabaseClient} from '@/lib/supabase';
import {createDedicatedOperatorClient,operatorSetupBuildEnabled} from './operator-api';
import {PROJECT_ID,setupOriginAllowed} from './console-model.mjs';
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export type SetupState={actor_id:string;eligible:boolean;setup_only:true};
export interface SetupAPI{status():Promise<SetupState|null>;signIn():Promise<void>;signOut():Promise<void>;}
export interface OwnerSetupAPI{check(actor?:string):Promise<{owner_verified:true;actor_id:string|null;eligible:boolean;setup_only:true}>;}
export function createSetupAPI():SetupAPI|null{
 if(!operatorSetupBuildEnabled())return null;
 const client=createDedicatedOperatorClient();if(!client)return null;
 return {
  async status(){const {data,error}=await client.auth.getUser();if(error||!data.user)return null;
   const {data:s,error:e}=await client.rpc('vrixora_delegated_actor_setup_v1',{p_project:PROJECT_ID});
   if(e||s?.actor_id!==data.user.id||s?.setup_only!==true||typeof s.eligible!=='boolean')throw Error('IDENTIDAD_NO_VERIFICADA');return s;
  },
  async signIn(){const {error}=await client.auth.signInWithOAuth({provider:'google',options:{redirectTo:window.location.origin+'/operador',queryParams:{prompt:'select_account'}}});if(error)throw Error('ACCESO_NO_CONFIRMADO');},
  async signOut(){const {error}=await client.auth.signOut({scope:'local'});if(error)throw Error('CIERRE_NO_CONFIRMADO');}
 };
}
export function createOwnerSetupAPI():OwnerSetupAPI|null{
 if(!operatorSetupBuildEnabled()||typeof window==='undefined'||!setupOriginAllowed(window.location.origin)||window.location.pathname!=='/admin/operador')return null;
 const client=getSupabaseClient();
 return {async check(actor){if(actor!==undefined&&!uuid.test(actor))throw Error('UUID_NO_VÁLIDO');
 const {data,error}=await client.rpc('vrixora_owner_check_delegated_actor_setup_v1',{p_project:PROJECT_ID,p_actor:actor??null});
 if(error||data?.owner_verified!==true||data.setup_only!==true||data.actor_id!==(actor?.toLowerCase()??null)||typeof data.eligible!=='boolean')throw Error('PROPIETARIO_NO_VERIFICADO');return data;
 }};
}
