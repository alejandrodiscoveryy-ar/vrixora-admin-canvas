import {useEffect,useRef,useState} from 'react';
import {TRANSPORT_GRANTS} from './browser-workflow-api';
import {ACTIONS} from './console-model.mjs';
import type {OwnerAPI,OwnerState} from './owner-api';
import './operator-console.css';
export function OwnerConsole({api}:{api:OwnerAPI}){
 const [state,setState]=useState<OwnerState|null>(null),[message,setMessage]=useState('Comprobando propietario…'),[busy,setBusy]=useState(false);
 const [actor,setActor]=useState(''),[action,setAction]=useState('company-profile'),[days,setDays]=useState('7'),[review,setReview]=useState<{kind:'enable';value:boolean}|{kind:'grant';actor:string;action:string;days:number|null}|null>(null);
 const running=useRef(false);
 useEffect(()=>{let current=true;void api.status().then(x=>{if(current){setState(x);setAction(x.released_actions[0]??'');setMessage('');}}).catch(()=>{if(current)setMessage('Acceso no disponible: solo el propietario formal puede gestionar concesiones.');});return()=>{current=false;};},[api]);
 async function save(){if(!review||running.current)return;running.current=true;setBusy(true);setReview(null);
  try{const next=review.kind==='enable'?await api.enable(review.value):await api.grant(review.actor,review.action,review.days);setState(next);setMessage('Cambio verificado mediante nueva consulta.');}
  catch{setState(null);setMessage('No se pudo confirmar el cambio. No se repitió. Comprueba el estado antes de continuar.');}
  finally{setBusy(false);running.current=false;}
 }
 return <main className="operator-console"><header><span className="operator-brand">VRIXORA · Propietario</span><h1>Acceso del operador</h1><p>Concesiones específicas, temporales y revocables. No crean usuarios ni conceden roles.</p></header>
 {state?<><section className="operator-panel">
 <h2>Consola {state.enabled?'habilitada':'deshabilitada'}</h2><p>El interruptor bloquea nuevas operaciones en servidor. No sustituye las concesiones individuales.</p>
 <button disabled={busy||(!state.enabled&&state.released_actions.length===0)} onClick={()=>setReview({kind:'enable',value:!state.enabled})}>{state.enabled?'Deshabilitar consola':'Revisar habilitación'}</button></section>
 <section className="operator-panel"><h2>Conceder una acción</h2><p>Solo se pueden conceder acciones liberadas tras revisión. La identidad Auth debe existir, estar verificada y no tener membresía administrativa. No introduzcas claves ni contraseñas.</p>{state.released_actions.length===0&&<p>No hay acciones liberadas. No se pueden conceder permisos.</p>}
 <form onSubmit={e=>{e.preventDefault();setReview({kind:'grant',actor:actor.trim().toLowerCase(),action,days:Number(days)});}}>
 <div className="operator-grid"><label>UUID de la cuenta operativa<input value={actor} onChange={e=>setActor(e.target.value)} required pattern="[0-9a-fA-F-]{36}"/></label><label>Acción<select value={action} onChange={e=>setAction(e.target.value)}>{Object.entries(ACTIONS).filter(([id])=>state.released_actions.includes(id)).map(([id,d])=><option key={id} value={id}>{d.label}</option>)}{Object.entries(TRANSPORT_GRANTS).filter(([id])=>state.released_actions.includes(id)).map(([id,label])=><option key={id} value={id}>{label}</option>)}</select></label><label>Vigencia (días, máximo 29)<input type="number" min="1" max="29" step="1" required value={days} onChange={e=>setDays(e.target.value)}/></label></div><button disabled={busy||!state.released_actions.includes(action)}>Revisar concesión</button></form></section>
 <section className="operator-panel"><h2>Concesiones registradas</h2>{state.grants.length===0?<p>Ninguna concesión.</p>:state.grants.map(g=><div className="operator-session" key={g.actor_id+g.action}><div><strong>{ACTIONS[g.action]?.label??TRANSPORT_GRANTS[g.action]??g.action}</strong><small>{g.actor_id} · {g.revoked_at?'Revocada':g.expires_at}</small></div>{!g.revoked_at&&<button disabled={busy} onClick={()=>setReview({kind:'grant',actor:g.actor_id,action:g.action,days:null})}>Revocar</button>}</div>)}</section>
 <section className="operator-panel"><h2>Auditoría reciente</h2><pre>{JSON.stringify(state.recent_audit,null,2)}</pre></section></>:<button onClick={()=>window.location.reload()}>Comprobar estado</button>}
 {review&&<section className="operator-panel operator-review" aria-label="Confirmar cambio"><h2>Confirma el cambio</h2><p>{review.kind==='enable'?(review.value?'Habilitar la consola para las acciones concedidas.':'Bloquear nuevas operaciones.'):review.days===null?'Revocar '+review.action+' para '+review.actor:'Conceder '+review.action+' a '+review.actor+' durante '+review.days+' días.'}</p><div className="operator-buttons"><button disabled={busy} onClick={()=>void save()}>Confirmar cambio</button><button disabled={busy} onClick={()=>setReview(null)}>Cancelar</button></div></section>}
 {message&&<p role="status" className="operator-status">{message}</p>}</main>;
}
