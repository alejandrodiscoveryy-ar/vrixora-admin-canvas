#!/usr/bin/env node
import { fileURLToPath } from 'node:url';
import { createOpsClient, intentDigest, OpsError, PROJECT_ID } from './client.mjs';
import { catalog } from './catalog.mjs';
const help = `Uso: node scripts/vrixora-ops/cli.mjs <operación> < entrada.json\nOperaciones: catalog, plan, identify, lookup-customer, register-customer, geocode, route-quote, prepare-quote, correct-quote, quote-status, recover-quote, mark-sent, confirm-quote, publish-quote, job-status, reference-status, ensure-reference, reservation-status, reservation-drivers, overview, radar, company-profile, company-contract-history, company-journals, company-rename, company-contact, company-contract-terms, company-manual-terms, company-adjust-journal, company-record-journal, driver-summary, driver-wallet, server-time, reservation-create, reservation-verify-route, reservation-confirm-customer, direct-drivers, direct-assign.\nplan: {"operation":"...","input":{...}} (no red; devuelve hash de intención).\nEjecución: {"input":{...},"authorization":{...}}; las lecturas no requieren authorization.\nLas credenciales deben inyectarse mediante gestor seguro (no argumentos, no archivos de entrada). Consulte docs/VRIXORA_DELEGATED_OPERATIONS.md.`;
async function readInput(stream) {
  let chunks=[],size=0;for await(const c of stream){const b=Buffer.from(c);size+=b.length;if(size>65_536)throw new OpsError('INPUT_TOO_LARGE');chunks.push(b);}
  let value;try{value=JSON.parse(Buffer.concat(chunks).toString('utf8')||'{}');}catch{throw new OpsError('INVALID_JSON');}
  if(!value||typeof value!=='object'||Array.isArray(value))throw new OpsError('INVALID_INPUT_FIELDS');return value;
}
export async function runCli({argv,env,stdin,stdout,stderr,fetchImpl}) {
  const [op,...extra]=argv;
  try {
    if(extra.length)throw new OpsError('DO_NOT_PASS_DATA_OR_CREDENTIALS_AS_ARGUMENTS');
    if(!op||op==='help'||op==='--help'){stdout.write(help+'\n');return 0;}
    if(op==='catalog'){stdout.write(JSON.stringify(catalog,null,2)+'\n');return 0;}
    const payload=await readInput(stdin);
    if(op==='plan'){
      if(Object.keys(payload).some(k=>!['operation','input'].includes(k))||!payload.operation||!payload.input)throw new OpsError('INVALID_INPUT_FIELDS');
      stdout.write(JSON.stringify({operation:payload.operation,project_id:PROJECT_ID,actor_id:env.VRIXORA_OPS_ACTOR_ID,intent_sha256:intentDigest(env.VRIXORA_OPS_ACTOR_ID,payload.operation,payload.input),executed:false})+'\n');return 0;
    }
    if(Object.keys(payload).some(k=>!['input','authorization'].includes(k)))throw new OpsError('INVALID_INPUT_FIELDS');
    const client=createOpsClient({actorId:env.VRIXORA_OPS_ACTOR_ID,projectId:env.VRIXORA_OPS_PROJECT_ID,accessToken:env.VRIXORA_OPS_ACCESS_TOKEN,publishableKey:env.VRIXORA_OPS_PUBLISHABLE_KEY,transportMode:env.VRIXORA_OPS_TRANSPORT_MODE},fetchImpl);
    const result=await client.execute(op,payload.input??{},payload.authorization);
    stdout.write(JSON.stringify({ok:true,operation:op,result})+'\n');return 0;
  } catch(error){
    const e=error instanceof OpsError?error:new OpsError('UNEXPECTED_LOCAL_ERROR');
    // Never print raw server bodies, stack traces, access tokens or user input.
    stderr.write(JSON.stringify({ok:false,code:e.code,uncertain:e.uncertain===true,...(e.requestKey?{request_key:e.requestKey}:{})})+'\n');return e.uncertain?2:1;
  }
}
if(process.argv[1]&&fileURLToPath(import.meta.url)===process.argv[1])process.exitCode=await runCli({argv:process.argv.slice(2),env:process.env,stdin:process.stdin,stdout:process.stdout,stderr:process.stderr});
