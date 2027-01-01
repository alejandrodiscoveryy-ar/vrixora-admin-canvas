import {createHash} from 'node:crypto';
import {createTransport,OpsError,UUID,PROJECT_ID} from './transport.mjs';
import {createOpsEngine,WRITES,stable} from './engine.mjs';
export {OpsError,PROJECT_ID};
const fail=code=>{throw new OpsError(code);};
function normalizedId(v){if(typeof v!=='string'||!UUID.test(v))fail('INVALID_ID');return v.toLowerCase();}
function keys(v,required){if(!v||typeof v!=='object'||Array.isArray(v)||Object.keys(v).length!==required.length||required.some(k=>!Object.hasOwn(v,k)))fail('INVALID_INPUT_FIELDS');}
function s(v,min=1,max=240){if(typeof v!=='string'||v!==v.trim()||v.length<min||v.length>max||/[\x00-\x1f\x7f]/.test(v))fail('INVALID_TEXT');return v;}
/** Fingerprint exact action and actor/project. This is an intent binding, NOT proof the owner approved. */
export function intentDigest(actorId, operation, input) {
  if(!WRITES.has(operation))fail('OPERATION_NOT_WRITE');
  return createHash('sha256').update(stable({actor_id:normalizedId(actorId),project_id:PROJECT_ID,operation,input}),'utf8').digest('hex');
}
function checkAuthorization(auth, actor, op, input) {
  keys(auth,['approved_by','source_reference','intent_sha256']);
  s(auth.approved_by,1,120);s(auth.source_reference,5,240);
  if(auth.intent_sha256!==intentDigest(actor,op,input))fail('OWNER_AUTHORIZATION_INTENT_MISMATCH');
}

export function createOpsClient(config,fetchImpl=fetch){
 return createOpsEngine({t:createTransport(config,fetchImpl),actorId:config.actorId,transportMode:config.transportMode,authorize:checkAuthorization});
}
