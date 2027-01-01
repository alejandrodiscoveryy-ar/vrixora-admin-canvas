import {useEffect,useRef,useState} from 'react';
import type {SetupAPI,SetupState,OwnerSetupAPI} from './setup-api';
import './operator-console.css';
export function SetupConsole({api}:{api:SetupAPI}){
 const [state,setState]=useState<SetupState|null>(null),[message,setMessage]=useState('Comprobando identidad...'),[busy,setBusy]=useState(false);
 const running=useRef(false);
 useEffect(()=>{void api.status().then(s=>{setState(s);setMessage('');}).catch(()=>setMessage('No se verificó la identidad. Ningún acceso concedido.'));},[api]);
 async function auth(signIn:boolean){
  if(running.current)return;running.current=true;setBusy(true);
  try{if(signIn)await api.signIn();else{await api.signOut();setState(null);}setMessage('');}
  catch{setMessage('No se pudo confirmar el acceso.');}finally{setBusy(false);running.current=false;}
 }
 return <main className="operator-console"><header><span className="operator-brand">VRIXORA · Preparación</span><h1>Identidad operativa</h1><p>Solo comprobación de acceso. No hay permisos ni operaciones disponibles.</p></header><section className="operator-panel">
 {state?<><h2>{state.eligible?'Identidad apta para revisión':'Identidad no apta'}</h2><p>Identificador Auth de esta cuenta (no es una contraseña):</p><input aria-label="Identificador Auth" readOnly value={state.actor_id}/><p>El propietario debe comprobar este identificador por separado. Todavía no puede operar.</p><button disabled={busy} onClick={()=>void auth(false)}>Cerrar sesión</button></>:<><h2>Cuenta Google independiente</h2><p>No uses la cuenta del propietario ni compartas claves.</p><button disabled={busy} onClick={()=>void auth(true)}>Iniciar sesión con Google</button></>}
 </section>{message&&<p role="status">{message}</p>}</main>;
}
export function OwnerSetupConsole({api}:{api:OwnerSetupAPI}){
 const [owner,setOwner]=useState(false),[actor,setActor]=useState(''),[message,setMessage]=useState('Comprobando propietario...'),[result,setResult]=useState<boolean|null>(null),[busy,setBusy]=useState(false);
 useEffect(()=>{void api.check().then(()=>{setOwner(true);setMessage('');}).catch(()=>setMessage('Propietario no verificado.'));},[api]);
 async function check(){setBusy(true);setResult(null);setMessage('');try{const r=await api.check(actor.trim().toLowerCase());setResult(r.eligible);}catch{setMessage('No se pudo verificar la identidad.');}finally{setBusy(false);}}
 return <main className="operator-console"><header><span className="operator-brand">VRIXORA · Propietario</span><h1>Comprobar cuenta operativa</h1><p>Solo identificación. Sin conceder permisos ni cambiar registros.</p></header>
 {owner&&<section className="operator-panel"><h2>Propietario verificado</h2><form onSubmit={e=>{e.preventDefault();void check();}}><label>UUID de la cuenta operativa<input value={actor} required pattern="[0-9a-fA-F-]{36}" onChange={e=>{setActor(e.target.value);setResult(null);}}/></label><button disabled={busy}>Comprobar identidad</button></form>{result!==null&&<p role="status">{result?'Identidad apta. Ningún permiso concedido.':'Identidad no apta. No se puede conceder acceso.'}</p>}</section>}
 {message&&<p role="status">{message}</p>}</main>;
}
