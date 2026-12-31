import {useEffect,useRef,useState} from "react";
import type {FleetDataAPI,FleetContext,FleetDraft,FleetPreselectionInput} from "./own-fleet-api";
const button="rounded-lg border border-border px-3 py-2 text-sm font-semibold disabled:opacity-40";
const states={departure_pending:"Falta salida prevista",journey_pending:"Faltan los bloques de jornada",load_pending:"Falta validar carga y red",segment_evidence_pending:"Verifica los bloques actuales",physical_identity_pending:"Falta identidad física activa",drivers_pending:"Faltan conductores propios activos",preselection_ready:"Lista para preseleccionar",preselected_only:"Preselección guardada · no asignada"};
export function OwnFleetPreselection({api,context,draft,disabled}:{api:FleetDataAPI;context:FleetContext;draft:FleetDraft;disabled:boolean}){
 const [snapshot,setSnapshot]=useState<FleetPreselectionInput|null>(null),[selected,setSelected]=useState<string[]>([]),[confirmed,setConfirmed]=useState(false),[busy,setBusy]=useState(false),[error,setError]=useState("");
 const lock=useRef(false),alive=useRef(true),request=useRef<{payload:string;key:string}|null>(null);
 useEffect(()=>{alive.current=true;return()=>{alive.current=false}},[]);
 const ready=!!snapshot&&["preselection_ready","preselected_only"].includes(snapshot.state);
 const complete=ready&&selected.length===snapshot!.routes.length&&selected.every(Boolean)&&new Set(selected).size===selected.length;
 function apply(next:FleetPreselectionInput){setSnapshot(next);setSelected(next.selection?.map(r=>r.driver_id)??next.routes.map(()=>""));setConfirmed(false)}
 async function perform(save:boolean){
  if(lock.current||disabled||save&&(!complete||!confirmed||!snapshot))return;lock.current=true;setBusy(true);setError("");
  try{
   if(!save){const r=await api.preselectionInput(context,draft);if(alive.current)apply(r)}
   else{const assignments=selected.map((driver_id,i)=>({route_ordinal:i+1,driver_id}));const payload=JSON.stringify([draft.id,snapshot!.source_digest,assignments]);if(request.current?.payload!==payload)request.current={payload,key:crypto.randomUUID()};const r=await api.preparePreselection(context,draft,request.current.key,snapshot!,assignments,true);if(alive.current)apply(r)}
  }catch{if(alive.current){setSnapshot(null);setSelected([]);setConfirmed(false);setError("No se pudo comprobar la preselección. Actualiza antes de continuar.")}}
  finally{lock.current=false;if(alive.current)setBusy(false)}
 }
 return <section className="space-y-2 rounded border p-2" aria-label="Preselección de flota propia">
  <div className="flex flex-wrap items-center justify-between gap-2"><h4 className="font-semibold">Conductor por jornada</h4><button type="button" className={button} disabled={disabled||busy} onClick={()=>void perform(false)}>{snapshot?"Actualizar preselección":"Comprobar preselección"}</button></div>
  {error&&<p role="alert" className="text-sm">{error}</p>}
  {snapshot&&<><p role="status" className={snapshot.state==="preselected_only"?"text-emerald-500 font-medium":"text-sm font-medium"}>{states[snapshot.state]}</p>{snapshot.routes.map((r,i)=><div key={r.route_ordinal} className="rounded bg-muted p-2 space-y-1"><div className="text-sm font-medium">Jornada {r.route_ordinal} · {r.vehicle_code??"Vehículo pendiente"} · {r.physical_ready?"Identidad confirmada":"Sin identidad activa"}</div>{ready&&<label className="block text-sm">Conductor de jornada {r.route_ordinal}<select className="mt-1 w-full min-w-0 rounded border border-input bg-background p-2" value={selected[i]??""} disabled={disabled||busy} onChange={e=>{setSelected(prev=>prev.map((x,j)=>i===j?e.target.value:x));setConfirmed(false);request.current=null}}><option value="">Seleccionar conductor propio</option>{snapshot.drivers.filter(d=>d.driver_id===selected[i]||!selected.includes(d.driver_id)).map(d=><option key={d.driver_id} value={d.driver_id}>{d.label}</option>)}</select></label>}</div>)}
  {ready&&<><label className="flex items-start gap-2 text-sm"><input type="checkbox" checked={confirmed} disabled={busy||disabled||!complete} onChange={e=>setConfirmed(e.target.checked)}/>Confirmo la preselección; no reserva ni asigna trabajo.</label><button type="button" className={button+" bg-[#e5a84e] text-neutral-950"} disabled={disabled||busy||!complete||!confirmed} onClick={()=>void perform(true)}>Guardar preselección</button></>}</>}
 </section>
}
