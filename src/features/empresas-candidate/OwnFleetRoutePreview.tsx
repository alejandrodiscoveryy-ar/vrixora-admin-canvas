import {useEffect,useRef,useState} from "react";
import {loadHavanaOpenIndex,type Located} from "../admin/havana-open-geocoder";
import {loadHavanaRoadGraph,type RoadPoint} from "../admin/havana-road-graph";
import {estimateOwnFleet,type DatedParcel} from "./own-fleet-road-plan";
import type {FleetParcel,FleetRoute,FleetVehicle,FleetLocationReview} from "./own-fleet-api";
type Candidate={id:string;label:string;address:string;reference:string;location:Located|null;lat:string;lon:string;approved:boolean};
type Estimate=Awaited<ReturnType<typeof estimateOwnFleet>>;
const button="rounded border px-3 py-2 text-sm font-semibold disabled:opacity-40";
const input="rounded border bg-background p-2 min-w-0";
const km=(m:number)=>(m/1000).toLocaleString("es-CU",{maximumFractionDigits:2})+" km";
const min=(s:number)=>Math.round(s/60)+" min";
const clock=(s:number)=>String(Math.floor(s/3600)).padStart(2,"0")+":"+String(Math.floor(s/60)%60).padStart(2,"0");
function point(c:Candidate):RoadPoint|null{
 if(!c.lat.trim()||!c.lon.trim())return null;const lat=Number(c.lat),lon=Number(c.lon);return Number.isFinite(lat)&&Number.isFinite(lon)&&lat>=22.87&&lat<=23.23&&lon>=-82.60&&lon<=-82.10?{lat,lon}:null;
}
function locateRow(id:string,label:string,address:string,reference:string):Candidate{return {id,label,address,reference,location:null,lat:"",lon:"",approved:false}}
export function OwnFleetRoutePreview({parcels,vehicles,pickup,depart,onApply,disabled=false,example=false}:{parcels:FleetParcel[];vehicles:FleetVehicle[];pickup:string;depart:string;onApply:(routes:FleetRoute[],review:FleetLocationReview)=>void;disabled?:boolean;example?:boolean}){
 const [open,setOpen]=useState(false),[places,setPlaces]=useState<Candidate[]>([]),[selected,setSelected]=useState<string[]>([]),[service,setService]=useState("5"),[maxStops,setMaxStops]=useState("15"),[busy,setBusy]=useState(false),[status,setStatus]=useState(""),[estimate,setEstimate]=useState<Estimate|null>(null),[ack,setAck]=useState(false);
 const generation=useRef(0),lock=useRef(false);
 const validSize=parcels.length>0&&parcels.length<=15;
 useEffect(()=>{generation.current++;lock.current=false;setBusy(false);setPlaces([]);setEstimate(null);setAck(false);setStatus("");return()=>{generation.current++}},[parcels,pickup,depart]);
 useEffect(()=>{const ids=new Set(vehicles.map(v=>v.id));setSelected(old=>old.filter(id=>ids.has(id)));setEstimate(null)},[vehicles]);
 function clear(){setEstimate(null);setAck(false);setStatus("")}
 async function locate(){
  if(lock.current||!pickup.trim()||!validSize)return;lock.current=true;setBusy(true);clear();const g=++generation.current;
  const initial=[locateRow("origin","Origen",pickup,""),...parcels.map(p=>locateRow("parcel:"+p.parcel_key,p.recipient_name,p.address,p.reference))];
  try{const index=await loadHavanaOpenIndex();if(g!==generation.current)return;
   setPlaces(initial.map(c=>{const loc=index.locate(c.address,c.reference);return {...c,location:loc,lat:loc?String(loc.point.lat):"",lon:loc?String(loc.point.lon):""}}));setStatus("Comprueba cada ubicación. Los tramos aproximados no equivalen a una dirección exacta.");
  }catch{if(g===generation.current){setPlaces(initial);setStatus("No se pudo cargar el índice local. Puedes indicar coordenadas comprobadas manualmente.")}}
  finally{if(g===generation.current){lock.current=false;setBusy(false)}}
 }
 function edit(id:string,field:"lat"|"lon",value:string){setPlaces(rows=>rows.map(c=>c.id===id?{...c,[field]:value,location:null,approved:false}:c));clear()}
 function confirm(id:string,checked:boolean){setPlaces(rows=>rows.map(c=>c.id===id?{...c,approved:checked&&!!point(c)}:c));clear()}
 async function solve(){
  if(disabled||lock.current||!validSize||places.length!==parcels.length+1||places.some(c=>!c.approved||!point(c))||!selected.length||selected.length>15||!service.trim()||!maxStops.trim())return;
  const svc=Number(service),max=Number(maxStops);
  if(!Number.isInteger(svc)||svc<0||svc>120||!Number.isInteger(max)||max<1||max>15){setStatus("Comprueba duración por entrega y límite de paradas.");return}
  if(parcels.some(p=>p.window_from||p.window_until)&&!depart){setStatus("Indica salida para comprobar las ventanas horarias.");return}
  const departure=depart?Number(depart.slice(11,13))*60+Number(depart.slice(14,16)):null;
  const roster=vehicles.filter(v=>selected.includes(v.id));if(roster.length!==selected.length)return;
  const origin=point(places[0])!,inputs:DatedParcel[]=parcels.map(p=>({...p,point:point(places.find(c=>c.id==="parcel:"+p.parcel_key)!)!}));
  const g=++generation.current;lock.current=true;setBusy(true);clear();setStatus("Calculando carretera con datos locales…");
  try{const graph=await loadHavanaRoadGraph();if(g!==generation.current)return;
   const out=await estimateOwnFleet(graph,origin,inputs,roster,departure,svc,max,{cancelled:()=>g!==generation.current,progress:(done,total)=>{if(g===generation.current)setStatus("Tramos comprobados: "+done+" de "+total)}});
   if(g===generation.current){setEstimate(out);setStatus("Propuesta orientativa, aún sin asignación ni validación de capacidad real.")}}
  catch{if(g===generation.current)setStatus("No se encontró una propuesta comprobable con estos datos y límites. Corrige ubicación, capacidad, vehículos o ventanas. No se alteró el borrador.")}
  finally{if(g===generation.current){lock.current=false;setBusy(false)}}
 }
 function apply(){if(!estimate||!ack||disabled||busy)return;const reviewed=(c:Candidate)=>({...point(c)!,source:c.location?("mapped_"+c.location.precision) as "mapped_address"|"mapped_block":"operator_point" as const});onApply(estimate.plan.routes.map(r=>({category:r.vehicle.category,vehicle_id:r.vehicle.id,parcel_keys:r.stops.map(i=>parcels[i-1].parcel_key)})),{pickup:reviewed(places[0]),parcels:Object.fromEntries(parcels.map(p=>[p.parcel_key,reviewed(places.find(c=>c.id==="parcel:"+p.parcel_key)!)])),service_minutes:Number(service)});setStatus(example?"Propuesta copiada al ejercicio; no se guarda ningún dato.":"Propuesta copiada al borrador. Guarda el borrador solo si lo deseas.");setEstimate(null);setAck(false)}
 return <section className="rounded border p-3 space-y-2" aria-label="Proponer distribución por carretera"><button type="button" className={button} aria-expanded={open} onClick={()=>{if(open){generation.current++;lock.current=false;setBusy(false);setEstimate(null);setAck(false);setPlaces([]);setStatus("")}setOpen(!open)}}>{open?"Cerrar propuesta":example?"Propuesta con capacidad y horarios · ejemplo":"Proponer distribución por carretera"}</button>{open&&<><p className="text-sm">Usa el mapa de calles local de La Habana y los vehículos propios seleccionados. Sin tráfico actual, verificación de vehículo, prueba de carga ni restricciones específicas por modalidad. Los datos de los paquetes no se envían a un geocodificador externo.</p>{!validSize?<p>La propuesta automática actual se limita a 15 entregas por lote. Conserva tu borrador manual si tienes más.</p>:<>
 <button className={button} disabled={busy||disabled||!pickup.trim()} onClick={()=>void locate()}>Buscar ubicaciones</button>{example&&places.length>0&&<button className={button} disabled={busy||disabled||places.some(c=>!c.location||!point(c))} onClick={()=>{setPlaces(rows=>rows.map(c=>({...c,approved:!!c.location&&!!point(c)})));clear()}}>Confirmar puntos ficticios localizados</button>}{places.map(c=><div key={c.id} className="rounded border p-2 space-y-1 text-sm"><p>{c.label} · {c.address}</p><p>{c.location?.label??"Ubicación sin verificar; indica coordenadas comprobadas"}</p><div className="grid gap-2 sm:grid-cols-2"><label>Latitud<input className={input+" block w-full"} aria-label={"Latitud "+c.label} value={c.lat} disabled={busy||disabled} onChange={e=>edit(c.id,"lat",e.target.value)}/></label><label>Longitud<input className={input+" block w-full"} aria-label={"Longitud "+c.label} value={c.lon} disabled={busy||disabled} onChange={e=>edit(c.id,"lon",e.target.value)}/></label></div><label className="flex gap-2"><input type="checkbox" aria-label={"Confirmar ubicación "+c.label} checked={c.approved} disabled={!point(c)||busy||disabled} onChange={e=>confirm(c.id,e.target.checked)}/>Confirmo este punto para planificar</label></div>)}
 <h4 className="font-semibold">Vehículos que deseas considerar</h4>{!vehicles.length&&<p>No hay vehículos propios activos para planificar.</p>}{vehicles.map(v=><label key={v.id} className="flex gap-2 text-sm"><input type="checkbox" checked={selected.includes(v.id)} disabled={busy||disabled||selected.length>=15&&!selected.includes(v.id)} onChange={e=>{setSelected(old=>e.target.checked?[...old,v.id]:old.filter(x=>x!==v.id));clear()}}/>{v.vehicle_code} · {v.category} · {v.max_weight_g===null?"peso desconocido":v.max_weight_g/1000+" kg"} · {v.cargo_length_mm===null||v.cargo_width_mm===null||v.cargo_height_mm===null?"dimensiones pendientes":[v.cargo_length_mm,v.cargo_width_mm,v.cargo_height_mm].map(x=>x/10).join(" × ")+" cm"}</label>)}
 <div className="grid gap-2 sm:grid-cols-2"><label>Minutos previstos por entrega<input className={input+" block w-full"} type="number" min="0" max="120" step="1" value={service} disabled={busy||disabled} onChange={e=>{setService(e.target.value);clear()}}/></label><label>Máximo de paradas por vehículo<input className={input+" block w-full"} type="number" min="1" max="15" step="1" value={maxStops} disabled={busy||disabled} onChange={e=>{setMaxStops(e.target.value);clear()}}/></label></div>
 <button className={button} disabled={busy||disabled||!selected.length||places.length!==parcels.length+1||places.some(c=>!c.approved)} onClick={()=>void solve()}>Calcular propuesta</button>{status&&<p role="status">{status}</p>}
 {estimate&&<div className="space-y-3"><p>{estimate.plan.routes.length} recorrido(s) · {km(estimate.plan.meters)} · {min(estimate.plan.driveSeconds)} de conducción total · {estimate.plan.unusedVehicles.length} vehículo(s) no utilizados</p>{estimate.plan.routes.map((r,ri)=><article key={r.vehicle.id} className="rounded border p-2 space-y-2"><h4 className="font-semibold">{r.vehicle.vehicle_code} · {r.stops.length} paradas · {km(r.meters)} · {min(r.elapsedSeconds)} con entrega/espera</h4><p className="text-sm">{r.load.fit==="known"?"Medidas conocidas sin exceso de peso/volumen calculado; aún no verifica embalaje.":"Carga o capacidad incompleta: revisar antes de ejecutar."}</p><RouteSketch geometry={estimate.geometry[ri]} points={[estimate.points[0],...r.stops.map(i=>estimate.points[i])]}/>{r.legs.map((l,i)=><div className="rounded border p-2 text-sm" key={l.index}>{i+1}. {parcels[l.index-1].recipient_name} · {parcels[l.index-1].address}<br/>{km(l.leg.meters)} · {min(l.leg.seconds)} desde parada anterior{depart?" · entrega estimada "+clock(l.arrivalSeconds):""}{l.waitSeconds>0?" · espera "+min(l.waitSeconds):""}</div>)}</article>)}<label className="flex gap-2"><input type="checkbox" checked={ack} onChange={e=>setAck(e.target.checked)}/>Entiendo que es una propuesta sin asignación ni prueba de carga o ruta del servidor.</label><button className={button} disabled={!ack||disabled} onClick={apply}>{example?"Copiar propuesta al ejercicio":"Copiar propuesta al borrador"}</button></div>}
 </>}</>}</section>
}
function RouteSketch({geometry,points}:{geometry:[number,number][];points:RoadPoint[]}){
 if(!geometry.length)return null;const lons=geometry.map(p=>p[0]),lats=geometry.map(p=>p[1]),left=Math.min(...lons),right=Math.max(...lons),bottom=Math.min(...lats),top=Math.max(...lats),scale=Math.max(right-left,top-bottom,.0001),xy=(lon:number,lat:number)=>[18+(lon-left)/scale*254,18+(top-lat)/scale*254];
 return <svg role="img" aria-label="Esquema de recorrido por carretera" viewBox="0 0 290 290" className="max-w-[320px] w-full rounded bg-muted"><polyline points={geometry.map(p=>xy(p[0],p[1]).join(",")).join(" ")} fill="none" stroke="#b77924" strokeWidth="2"/>{points.map((p,i)=>{const [x,y]=xy(p.lon,p.lat);return <g key={i}><circle cx={x} cy={y} r="8" fill={i===0?"#2563eb":"#e5a84e"} stroke="#423018"/><text x={x} y={y+3} fontSize="9" textAnchor="middle" fill={i===0?"white":"black"}>{i}</text></g>})}</svg>
}
