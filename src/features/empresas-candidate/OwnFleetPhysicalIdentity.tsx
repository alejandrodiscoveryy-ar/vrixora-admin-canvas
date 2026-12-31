import {useEffect,useRef,useState} from "react";
import type {FleetAdminAPI,FleetPhysicalLookup} from "./own-fleet-api";
import {normalizeFleetRegistration} from "./own-fleet-api";
const button="rounded-lg border border-border px-3 py-2 text-sm font-semibold disabled:opacity-40";
const labels={independent_candidate:"Sin coincidencia nativa",native_match:"Coincidencia exacta con TukTuk",ambiguous:"Matrícula duplicada; revisar",conflict:"Identidad en conflicto; revisar",recorded_current:"Identidad registrada",recorded_stale:"Identidad registrada desactualizada"};
export function OwnFleetPhysicalIdentity({api,orgId,vehicleId,disabled}:{api:FleetAdminAPI;orgId:string;vehicleId:string;disabled:boolean}){
 const [registration,setRegistration]=useState(""),[result,setResult]=useState<FleetPhysicalLookup|null>(null),[confirmed,setConfirmed]=useState(false),[busy,setBusy]=useState(false),[error,setError]=useState("");
 const lock=useRef(false),alive=useRef(true),request=useRef<{payload:string;key:string}|null>(null);
 useEffect(()=>{alive.current=true;return()=>{alive.current=false}},[]);
 const candidate=!!result&&["independent_candidate","native_match"].includes(result.state);
 const normalized=normalizeFleetRegistration(registration);
 async function run(mode:"lookup"|"prepare"){
  if(lock.current||disabled||!normalized||mode==="prepare"&&(!candidate||!confirmed||!result))return;
  lock.current=true;setBusy(true);setError("");
  try{
   let next:FleetPhysicalLookup;
   if(mode==="lookup"){next=await api.physicalLookup(orgId,vehicleId,registration)}
   else{const payload=JSON.stringify([orgId,vehicleId,result]);if(request.current?.payload!==payload)request.current={payload,key:crypto.randomUUID()};next=await api.preparePhysicalIdentity(orgId,vehicleId,request.current.key,result!,true)}
   if(alive.current){setResult(next);setConfirmed(false)}
  }catch{if(alive.current){setResult(null);setConfirmed(false);setError("No se pudo confirmar la identidad. Comprueba nuevamente.")}}
  finally{lock.current=false;if(alive.current)setBusy(false)}
 }
 return <details className="mt-2 rounded border p-2"><summary className="cursor-pointer font-medium">Identidad física</summary><div className="space-y-2 pt-2">
  <label className="block">Matrícula<input className="mt-1 w-full rounded border border-input bg-background p-2 uppercase" value={registration} disabled={busy||disabled} maxLength={32} onChange={e=>{setRegistration(e.target.value);setResult(null);setConfirmed(false);setError("");request.current=null}}/></label>
  <button type="button" className={button} disabled={busy||disabled||!normalized} onClick={()=>void run("lookup")}>Comprobar matrícula</button>
  {result&&<div className="space-y-2"><p role="status" className="font-medium">{labels[result.state]} · {result.registration_key}</p>{candidate&&<><label className="flex items-start gap-2"><input type="checkbox" disabled={busy||disabled} checked={confirmed} onChange={e=>setConfirmed(e.target.checked)}/>Confirmo la matrícula y que corresponde al mismo vehículo físico.</label><button type="button" className={button} onClick={()=>void run("prepare")} disabled={busy||disabled||!confirmed}>Registrar identidad física</button></>}{result.state==="recorded_current"&&<p className="text-xs text-muted-foreground">Registrada; no implica disponibilidad ni asignación.</p>}</div>}
  {error&&<p role="alert" className="text-sm">{error}</p>}
 </div></details>
}
