import {useEffect,useRef,useState} from "react";
import {Button} from "@/components/ui/button";
import {CompanyRoadShape} from "./CompanyRoadShape";
import {loadHavanaOpenIndex} from "./havana-open-geocoder";
import {loadHavanaRoadGraph,type RoadEstimate} from "./havana-road-graph";
import {proposePendingRoute,type ReplanStop,type PendingRouteProposal} from "./company-pending-route-replan";

type Parcel={parcel_key:string;recipient_name:string;address:string;reference?:string};
type StopState=ReplanStop["state"];
type Outcome={proposal:PendingRouteProposal;estimate:RoadEstimate};
const labels:Record<StopState,string>={pending:"Pendiente",delivered:"Entregada",postponed:"Pospuesta",incident:"Incidencia"};
const km=(m:number)=>(m/1000).toFixed(2);
const mins=(seconds:number)=>Math.ceil(seconds/60);

/** Pure owner-only exercise. Only reachable from example-mode planned routes; no service,
 * real GPS, network write, storage, proof or operational status change. */
export function CompanyPendingRouteExample({pickup,routes,parcels}:{pickup:string;routes:readonly {parcel_keys:readonly string[]}[];parcels:readonly Parcel[]}){
 const [routeIndex,setRouteIndex]=useState(0);
 return <details className="rounded-lg border bg-muted/20 p-3">
  <summary className="cursor-pointer text-sm font-semibold focus-visible:outline-primary">Recalcular entregas pendientes · prueba</summary>
  <p className="mt-2 text-xs text-muted-foreground">Simula una entrega fuera de orden, una incidencia o una parada pospuesta. Solo los pendientes cambian en la propuesta; no se altera el recorrido original ni se usa GPS real.</p>
  <label className="mt-2 block text-sm">Recorrido a simular
   <select className="mt-1 min-h-11 w-full min-w-0 max-w-full rounded-md border bg-background px-2 text-sm" value={routeIndex} onChange={e=>setRouteIndex(Number(e.target.value))}>
    {routes.map((route,i)=><option key={i} value={i}>Recorrido {i+1} · {route.parcel_keys.length} entregas</option>)}
   </select>
  </label>
  <PendingRouteScenario key={routeIndex} routeIndex={routeIndex} pickup={pickup} stops={routes[routeIndex].parcel_keys.map(k=>parcels.find(p=>p.parcel_key===k)!)}/>
 </details>;
}

function PendingRouteScenario({routeIndex,pickup,stops}:{routeIndex:number;pickup:string;stops:Parcel[]}){
 const [states,setStates]=useState<Record<string,StopState>>({}),[origin,setOrigin]=useState(""),[returnToPickup,setReturnToPickup]=useState(false),[revision,setRevision]=useState(1);
 const [busy,setBusy]=useState(false),[progress,setProgress]=useState(""),[status,setStatus]=useState(""),[result,setResult]=useState<Outcome|null>(null);
 const run=useRef(0),lock=useRef(false);
 useEffect(()=>()=>{++run.current},[]);
 const state=(p:Parcel):StopState=>states[p.parcel_key]??"pending";
 const count=stops.filter(p=>state(p)==="pending").length;
 const preserved=stops.filter(p=>state(p)!=="pending");
 function change(){++run.current;setResult(null);setStatus("");setRevision(x=>x+1)}
 async function recalculate(){
  if(lock.current||!origin||!count)return;
  lock.current=true;setBusy(true);setStatus("");setProgress("Ubicando puntos del ejemplo…");setResult(null);
  const current=++run.current;
  try{
   const index=await loadHavanaOpenIndex();
   // These are known approximate public example blocks, never live addresses or collected GPS.
   const locate=(address:string,reference?:string)=>{const p=index.locate(address,reference??"");if(!p)throw Error("MISSING_EXAMPLE_POINT");return {point:p.point,confirmed:true as const}};
   const start=origin==="pickup"?locate(pickup):(()=>{const p=stops.find(p=>p.parcel_key===origin);if(!p)throw Error("MISSING_EXAMPLE_POINT");return locate(p.address,p.reference)})();
   const routeStops:ReplanStop[]=stops.map(p=>({id:p.parcel_key,state:state(p),location:state(p)==="pending"?locate(p.address,p.reference):null}));
   const terminal=returnToPickup?locate(pickup):undefined;
   const graph=await loadHavanaRoadGraph();if(current!==run.current)return;
   const proposal=await proposePendingRoute(graph,{routeId:"example-"+routeIndex,revision,stops:routeStops},{expectedRevision:revision,origin:{...start,source:"operator_confirmed"},terminal},{cancelled:()=>current!==run.current,progress:(done,total)=>{if(current===run.current)setProgress("Calculando tramos pendientes "+done+"/"+total+"…")}});
   if(current!==run.current)return;
   if(!proposal){setStatus("No quedan entregas pendientes; no se propone otro recorrido.");return}
   const points=[start.point,...proposal.orderedPendingIds.map(id=>routeStops.find(s=>s.id===id)!.location!.point),...(terminal?[terminal.point]:[])];
   setResult({proposal,estimate:{distanceM:proposal.distanceM,seconds:proposal.seconds,geometry:proposal.geometry,stops:points}});
   setStatus("Propuesta calculada. Las entregas anteriores permanecen sin cambios.");
  }catch{if(current===run.current)setStatus("No se pudo calcular una propuesta segura. El recorrido original permanece sin cambios.")}
  finally{lock.current=false;if(current===run.current){setBusy(false);setProgress("")}}
 }
 return <div className="mt-3 space-y-3">
  <div className="flex flex-wrap gap-2 text-xs" aria-label="Resumen de estados simulados">
   <span className="rounded-md border px-2 py-1">{count} pendientes</span>
   <span className="rounded-md border px-2 py-1">{preserved.length} conservadas</span>
  </div>
  <ul aria-label="Estados del recorrido original" className="space-y-1">
   {stops.map((p,i)=><li key={p.parcel_key} className="grid min-h-11 grid-cols-[minmax(0,1fr)_minmax(7rem,auto)] items-center gap-2 border-b py-1 text-sm">
    <span className="min-w-0 break-words"><strong>{i+1}. {p.recipient_name}</strong><span className="block text-xs text-muted-foreground">{p.address}</span></span>
    <select aria-label={"Estado "+p.recipient_name} className="min-h-11 min-w-0 rounded-md border bg-background px-1 text-xs" disabled={busy} value={state(p)} onChange={e=>{change();setStates(old=>({...old,[p.parcel_key]:e.target.value as StopState}))}}>
      {(Object.keys(labels) as StopState[]).map(s=><option key={s} value={s}>{labels[s]}</option>)}
    </select>
   </li>)}
  </ul>
  <label className="block text-sm">Ubicación actual simulada
   <select className="mt-1 min-h-11 w-full min-w-0 max-w-full rounded-md border bg-background px-2 text-sm" disabled={busy} value={origin} onChange={e=>{change();setOrigin(e.target.value)}}>
    <option value="">Selecciona un punto</option><option value="pickup">Punto de recogida</option>
    {stops.map(p=><option key={p.parcel_key} value={p.parcel_key}>{p.recipient_name}</option>)}
   </select>
  </label>
  {origin&&<p className="break-words text-xs text-muted-foreground">Punto de partida: {origin==="pickup"?pickup:stops.find(p=>p.parcel_key===origin)?.address}</p>}
  <Button variant={returnToPickup?"secondary":"outline"} size="sm" className="w-full whitespace-normal" aria-pressed={returnToPickup} disabled={busy} onClick={()=>{change();setReturnToPickup(x=>!x)}}>Regresar al punto de recogida (opcional)</Button>
  <Button variant="outline" size="sm" disabled={busy||!origin||!count} onClick={()=>void recalculate()}>Recalcular pendientes</Button>
  {!count&&<p className="text-sm">No hay entregas pendientes en este recorrido.</p>}
  {progress&&<p role="status" className="text-sm">{progress}</p>}
  {status&&<p role="status" className="text-sm">{status}</p>}
  {result&&<section className="space-y-2 rounded-md border p-2" aria-label="Propuesta de pendientes">
   <div className="text-sm"><strong>{km(result.proposal.distanceM)} km · {mins(result.proposal.seconds)} min estimados</strong><p className="text-xs text-muted-foreground">{result.proposal.orderedPendingIds.length} pendientes · {result.proposal.preservedIds.length} conservadas. Sin tiempo de atención ni tráfico actual.</p></div>
   <CompanyRoadShape route={result.estimate} startLabel="A" endLabel={result.proposal.terminalLeg?"R":undefined}/>
   <p className="text-xs text-muted-foreground">A: ubicación actual simulada{result.proposal.terminalLeg?" · R: punto de recogida":""}.</p>
   <ol className="space-y-1 text-sm" aria-label="Nuevo orden de pendientes">
    {result.proposal.legs.map((leg,i)=>{const p=stops.find(s=>s.parcel_key===leg.stopId)!;return <li key={leg.stopId} className="border-b pb-1"><strong>{i+1}. {p.recipient_name}</strong><span className="block text-xs text-muted-foreground">{p.address} · {km(leg.meters)} km · {mins(leg.seconds)} min · acumulado {mins(leg.cumulativeSeconds)} min</span></li>})}
   </ol>
   {result.proposal.terminalLeg&&<p className="text-sm">Regreso a recogida · {km(result.proposal.terminalLeg.meters)} km · {mins(result.proposal.terminalLeg.seconds)} min</p>}
   {preserved.length>0&&<div className="text-xs"><strong>Sin cambios:</strong><ul aria-label="Entregas conservadas">{preserved.map(p=><li key={p.parcel_key}>{p.recipient_name} · {labels[state(p)]}</li>)}</ul></div>}
   <p className="text-xs text-muted-foreground">Solo ejercicio, sin guardar ni actualizar un servicio. Red de OpenStreetMap (ODbL).</p>
  </section>}
 </div>;
}
