import {BRAND_ACTION} from './brand-api';
import {BrandWorkflow} from './BrandWorkflow';
import {useEffect,useMemo,useRef,useState} from 'react';
import {ACTIONS,prepare,preflightCall,validateBefore,verifyAfter,type Plan} from './console-model.mjs';
import {TransportWorkflow} from './TransportWorkflow';
import {TRANSPORT_GRANTS} from './browser-workflow-api';
import type {OperatorAPI} from './operator-api';
import './operator-console.css';
type Review={plan:Plan;before:unknown;actor:string};
const asDisplay=(value:unknown)=>JSON.stringify(value,null,2);
const key=()=>crypto.randomUUID();
export function OperatorConsole({api}:{api:OperatorAPI}) {
 const [actor,setActor]=useState<string|null>(null),[loading,setLoading]=useState(true),[allowed,setAllowed]=useState<string[]>([]);
 const [action,setAction]=useState('company-profile'),[values,setValues]=useState<Record<string,string>>({}),[evidence,setEvidence]=useState('');
 const [review,setReview]=useState<Review|null>(null),[confirmed,setConfirmed]=useState(false),[result,setResult]=useState<unknown>(null),[status,setStatus]=useState(''),[busy,setBusy]=useState(false);
 const brand=useMemo(()=>actor&&api.brand&&allowed.includes(BRAND_ACTION)?api.brand(actor):null,[actor,api,allowed]);
 const running=useRef(false);const def=ACTIONS[action];
 useEffect(()=>{let active=true;void (async()=>{const a=await api.actor();if(!active)return;setActor(a);if(!a)return;const r=await api.status(a);if(!active)return;const list=r.enabled?r.actions.filter(x=>Object.hasOwn(ACTIONS,x)||Object.hasOwn(TRANSPORT_GRANTS,x)||x===BRAND_ACTION):[];setAllowed(list);const companyList=list.filter(x=>Object.hasOwn(ACTIONS,x));if(companyList.length)reset(companyList.includes('company-profile')?'company-profile':companyList[0]);})().catch(()=>{}).finally(()=>{if(active)setLoading(false);});return()=>{active=false;};},[api]);
 function reset(next:string){setAction(next);setValues({...Object.fromEntries(ACTIONS[next].fields.filter(f=>f.key==='p_key'||f.key==='target_idempotency_key').map(f=>[f.key,key()])),...(['ride-list','finance-topup-list','directory-customer-find','reporting-business-audit','company-intake-list'].includes(next)?{target_limit:'20'}:{})});setEvidence('');setReview(null);setConfirmed(false);setResult(null);setStatus('');}
 function invalidate(){setReview(null);setConfirmed(false);setResult(null);setStatus('');}
 async function preview(){
  if(!actor||!allowed.includes(action)||running.current)return;running.current=true;setBusy(true);invalidate();
  try{
   const plan=prepare(action,values,evidence);
   if(!plan.write){const rid=key();const data=await api.call(actor,plan.action,plan.args,rid);setResult(data);setStatus('Consulta recibida · '+rid);return;}
   const b=preflightCall(plan);const before=await api.call(actor,b.action,b.args,key());validateBefore(plan,before);setReview({plan,before,actor});setStatus('Revisa la operación y los datos actuales. Aún no se han modificado.');
  }catch(e){setStatus(e instanceof Error?e.message:'No se pudo consultar.');}
  finally{running.current=false;setBusy(false);}
 }
 async function execute(){
  if(!review||!allowed.includes(review.plan.action)||!confirmed||running.current)return;
  running.current=true;setBusy(true);
  const {plan,before,actor:reviewedActor}=review;const rid=key();setReview(null);setConfirmed(false);setResult(null);
  try{
   // The actor is checked by API before every call. Never retry a write.
   const b=preflightCall(plan);const fresh=await api.call(reviewedActor,b.action,b.args,key());validateBefore(plan,fresh);
   setStatus('Enviando una sola vez · '+rid);
   const receipt=await api.call(reviewedActor,plan.action,plan.args,rid,plan.evidence??undefined);
   const after=await api.call(reviewedActor,b.action,b.args,key());
   const history=plan.action==='company-contract-terms'?await api.call(reviewedActor,'company-contract-history',{p_company:plan.args.p_company},key()):undefined;
   if(!verifyAfter(plan,before,receipt,after,history))throw Error('RESULTADO_NO_VERIFICADO');
   setResult(after);setStatus('Confirmado mediante nueva lectura. Recibo: '+rid+' · Autorización: '+plan.evidence);
  }catch{setStatus('No se pudo verificar el resultado. No repetir automáticamente. Consulta el estado. Recibo: '+rid);}
  finally{running.current=false;setBusy(false);}
 }
 async function auth(signIn:boolean){
  if(running.current)return;running.current=true;setBusy(true);setStatus('');
  try{if(signIn)await api.signIn();else{await api.signOut();setActor(null);setAllowed([]);reset('company-profile');}}
  catch{setStatus('No se pudo completar el acceso.');}
  finally{running.current=false;setBusy(false);}
 }
 return <main className="operator-console"><header><span className="operator-brand">VRIXORA <small>· Operador</small></span><h1>Consola de operaciones</h1><p>Acceso independiente, acciones autorizadas y auditadas.</p></header>
 {loading?<p role="status">Comprobando sesión…</p>:!actor?<section className="operator-panel"><h2>Cuenta independiente</h2><p>Selecciona únicamente la cuenta de operador autorizada. No se necesitan las credenciales del administrador.</p><button disabled={busy} onClick={()=>void auth(true)}>Iniciar sesión con Google</button></section>:<>
 <section className="operator-panel operator-session"><div><strong>Sesión verificada</strong><small>Identidad: {actor.slice(0,8)} · Permisos comprobados al operar</small></div><button disabled={busy} onClick={()=>void auth(false)}>Cerrar sesión</button></section>
 {allowed.length===0?<section className="operator-panel"><h2>Acceso de operación no habilitado</h2><p>La identidad no tiene acciones vigentes o la consola está deshabilitada. Consulta al propietario; no se realizaron operaciones.</p><button onClick={()=>{window.location.reload();}}>Comprobar autorización</button></section>:<>{allowed.some(x=>Object.hasOwn(ACTIONS,x))&&<><section className="operator-panel"><label>Acción<select aria-label="Acción" disabled={busy} value={action} onChange={e=>reset(e.target.value)}>{Object.entries(ACTIONS).filter(([id])=>allowed.includes(id)).map(([id,d])=><option key={id} value={id}>{d.label}</option>)}</select></label>
 <form onSubmit={e=>{e.preventDefault();void preview();}}><div className="operator-grid">{def.fields.map(f=><label key={f.key}>{f.label}{f.type==='boolean'?<select disabled={busy} value={values[f.key]??''} onChange={e=>{invalidate();setValues(v=>({...v,[f.key]:e.target.value}));}}><option value="">Selecciona</option><option value="false">No</option><option value="true">Sí</option></select>:<input disabled={busy} value={values[f.key]??''} placeholder={f.nullable?'Sin registrar':undefined} inputMode={f.type==='integer'?'numeric':'text'} onChange={e=>{invalidate();setValues(v=>({...v,[f.key]:e.target.value}));}}/>}</label>)}</div>
 {def.write&&<label>Referencia de autorización de Alejandro<input disabled={busy} value={evidence} onChange={e=>{invalidate();setEvidence(e.target.value);}} placeholder="Referencia de la instrucción aprobada"/></label>}
 <button type="submit" disabled={busy}>{def.write?'Revisar operación':'Consultar'}</button></form></section>
 {review&&<section className="operator-panel operator-review" aria-label="Vista previa"><h2>Revisión antes de ejecutar</h2><h3>{ACTIONS[review.plan.action].label}</h3><dl>{Object.entries(review.plan.args).map(([k,v])=><div key={k}><dt>{ACTIONS[review.plan.action].fields.find(f=>f.key===k)?.label}</dt><dd>{v===null?'Sin registrar':String(v)}</dd></div>)}</dl><details><summary>Estado actual consultado</summary><pre>{asDisplay(review.before)}</pre></details><p>Referencia: {review.plan.evidence}</p><label className="operator-check"><input type="checkbox" checked={confirmed} onChange={e=>setConfirmed(e.target.checked)}/>Confirmo que coincide con la instrucción autorizada.</label><div className="operator-buttons"><button onClick={()=>void execute()} disabled={!confirmed||busy}>Ejecutar una vez</button><button onClick={invalidate}>Volver</button></div></section>}
 {result!==null&&<section className="operator-panel"><h2>Resultado</h2><pre aria-label="Resultado">{asDisplay(result)}</pre></section>}</>}{allowed.some(x=>Object.hasOwn(TRANSPORT_GRANTS,x)&&!Object.hasOwn(ACTIONS,x))&&<TransportWorkflow call={api.workflow(actor)} allowed={allowed}/>} {brand&&<BrandWorkflow api={brand}/>}</>}
 </>}
 {status&&<p className="operator-status" role="status">{status}</p>}
 <footer>Acciones candidatas según concesión. Las cancelaciones y cierres requieren acciones específicas liberadas y evidencia real. Acreditar una recarga requiere comprobante bancario verificado por Alejandro y autorización específica. No se permiten cambios de seguridad. Los módulos de transporte requieren sus candidatos de backend independientes.</footer></main>;
}
