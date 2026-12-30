import { useRef,useState } from "react";
export type RequestState="access_unavailable"|"selection_candidate"|"proof_time_expired"|"pending_review"|"pending_revision"|"pending_revision_acceptance"|"ready_for_selection_recheck";
export type VerifiedRequest={order_id:string;company_id:string;company_name:string;submitted_at:string;departure_at:string;delivery_count:number;route_count:number;v1_total_cup_cents:number;revision_id:string|null;revision_number:number|null;revision_total_cup_cents:number|null;revision_accepted_at:string|null;approved_routes:number;selected_routes:number;proof_time_current:boolean;requires_native_recheck:true;state:RequestState};
export type RouteSummary={route_id:string;ordinal:number;category:string;delivery_count:number;distance_m:number;load_weight_g:number;load_volume_mm3:number;completion_at:string;approval_id:string|null;proposed_driver_id:string|null;proposed_vehicle_id:string|null;selected_driver_id:string|null;selected_vehicle_id:string|null;net_cup_cents:number|null;helper_cup_cents:number|null;selected_driver_name?:string|null;offer_id?:string|null;offer_status?:string|null};
export type DriverChoice={driver_id:string;display_name:string;vehicle_id:string;category_code:string};
type Cursor={before:string;beforeOrder:string};
type Selection={approval_id:string;driver_id:string;vehicle_id:string};
export interface CompanyRealInboxAPI {
 requests(cursor?:Cursor):Promise<{candidate_only:true;more:boolean;requests:VerifiedRequest[]}>;
 routes(order:string):Promise<{candidate_only:true;order_id:string;routes:RouteSummary[]}>;
 approve(order:string,route:string,key:string):Promise<string>;
 roster(approval:string,prefix:string):Promise<{candidates:DriverChoice[];truncated:boolean}>;
 propose(order:string,inputs:Selection[],key:string):Promise<unknown>;
 select(revision:string,key:string):Promise<string>;
 issue?(approval:string,key:string):Promise<string>;
}
const labels:Record<RequestState,string>={access_unavailable:"Acceso no disponible",selection_candidate:"Selección registrada",proof_time_expired:"Revalidar recorrido",pending_review:"Por revisar",pending_revision:"Elegir conductores",pending_revision_acceptance:"Esperando aceptación de Empresa",ready_for_selection_recheck:"Aceptada · confirmar selección"};
const cup=(v:number|null)=>v===null?"—":new Intl.NumberFormat("es-CU",{minimumFractionDigits:2,maximumFractionDigits:2}).format(v/100)+" CUP";
const date=(s:string)=>new Intl.DateTimeFormat("es-CU",{timeZone:"America/Havana",dateStyle:"short",timeStyle:"short"}).format(new Date(s));
const actionClass="rounded-md border px-3 py-2 text-sm disabled:opacity-50";
export function CompanyRealInbox({api}:{api:CompanyRealInboxAPI}){
 const [rows,setRows]=useState<VerifiedRequest[]>([]),[more,setMore]=useState(false),[loaded,setLoaded]=useState(false),[active,setActive]=useState<VerifiedRequest|null>(null),[routes,setRoutes]=useState<RouteSummary[]>([]);
 const [busy,setBusy]=useState(false),[error,setError]=useState(""),[choices,setChoices]=useState<Record<string,DriverChoice>>({}),[candidates,setCandidates]=useState<Record<string,DriverChoice[]>>({}),[prefix,setPrefix]=useState<Record<string,string>>({}),[truncated,setTruncated]=useState<Record<string,boolean>>({});
 const keys=useRef(new Map<string,string>());
 const key=(name:string)=>{const old=keys.current.get(name);if(old)return old;const k=crypto.randomUUID();keys.current.set(name,k);return k;};
 async function run(fn:()=>Promise<void>){if(busy)return;setBusy(true);setError("");try{await fn();}catch{setError("No se pudo verificar la operación. Actualiza la bandeja antes de reintentar.");}finally{setBusy(false);}}
 async function refresh(keep?:string){const next=await api.requests();if(next.candidate_only!==true)throw Error("INBOX");setRows(next.requests);setMore(next.more);setLoaded(true);
 if(keep){const row=next.requests.find(x=>x.order_id===keep);if(row){setActive(row);await detail(row);}else{setActive(null);setRoutes([]);}}}
 async function detail(row:VerifiedRequest){const d=await api.routes(row.order_id);if(d.candidate_only!==true||d.order_id!==row.order_id||d.routes.some(r=>!r.route_id))throw Error("ROUTES");setRoutes(d.routes);}
 const current=active;
 const canReview=!!current&&current.proof_time_current&&["pending_review","pending_revision"].includes(current.state);
 const complete=routes.length>0&&routes.length===current?.route_count&&routes.every(r=>r.approval_id&&choices[r.route_id]);
 return <section aria-label="Bandeja real de solicitudes" className="min-w-0 space-y-3 rounded-xl border p-3">
 <header className="flex flex-wrap items-center justify-between gap-2"><h2 className="font-semibold">Solicitudes de empresas</h2><button className={actionClass} disabled={busy} onClick={()=>void run(()=>refresh(current?.order_id))}>Actualizar bandeja</button></header>
 <p className="text-xs text-muted-foreground">Ofertas privadas para conductores verificados con saldo real disponible. Nunca se publican en el radar.</p>
 {error&&<p role="alert">{error}</p>}
 {!loaded?<button className={actionClass} disabled={busy} onClick={()=>void run(()=>refresh())}>Consultar solicitudes</button>:rows.length===0?<p>No hay solicitudes verificadas.</p>:<ul className="space-y-1">{rows.map(r=><li key={r.order_id}><button className="flex w-full flex-wrap items-center justify-between gap-2 rounded-lg border p-2 text-left" disabled={busy} aria-pressed={current?.order_id===r.order_id} onClick={()=>void run(async()=>{setActive(null);setRoutes([]);setCandidates({});setChoices({});setPrefix({});setTruncated({});await detail(r);setActive(r);})}><span><strong>{r.company_name}</strong> · {r.delivery_count} entregas · {r.route_count} recorridos</span><small>{labels[r.state]} · {date(r.submitted_at)}</small></button></li>)}</ul>}
 {more&&<button className={actionClass} disabled={busy} onClick={()=>void run(async()=>{const last=rows.at(-1);if(!last)return;const next=await api.requests({before:last.submitted_at,beforeOrder:last.order_id});if(next.candidate_only!==true)throw Error("INBOX");setRows([...rows,...next.requests.filter(r=>!rows.some(x=>x.order_id===r.order_id))]);setMore(next.more);})}>Más solicitudes</button>}
 {current&&<article className="space-y-3 rounded-xl border p-3"><h3 className="font-semibold">{current.company_name} · {labels[current.state]}</h3>
 <p className="text-sm">Salida: {date(current.departure_at)} · Importe de la última revisión: {cup(current.revision_total_cup_cents??current.v1_total_cup_cents)}</p>
 {!current.proof_time_current&&routes.some(r=>!r.offer_id)&&<p role="status">El recorrido debe revalidarse antes de continuar.</p>}
 {routes.map(r=><div className="space-y-2 rounded-md border p-2" key={r.route_id}>
 <div className="flex flex-wrap items-center justify-between gap-2 text-sm"><strong>Recorrido {r.ordinal}</strong><span>{r.category} · {r.delivery_count} entregas · {(r.distance_m/1000).toFixed(1)} km</span></div>
 {r.selected_driver_id?<div className="text-sm space-y-2"><p>Conductor elegido: {r.selected_driver_name||"Selección registrada"}</p><p>{r.offer_status?({pending:"Oferta privada disponible",assigned:"Aceptada · conductor asignado",in_service:"En reparto",completed:"Recorrido completado",declined:"Rechazada · requiere revisión",expired:"Vencida · requiere revisión",cancelled:"Cancelada",accepted_pending_native:"Interés registrado; falta asignación"} as Record<string,string>)[r.offer_status]||"Estado pendiente":"Aún no se ha ofertado."}</p>{!r.offer_id&&r.approval_id&&current.proof_time_current&&api.issue&&<button className={actionClass} disabled={busy} onClick={()=>void run(async()=>{const offer=await api.issue!(r.approval_id!,key("offer:"+r.approval_id));await refresh(current.order_id);const check=await api.routes(current.order_id);if(!check.routes.some(x=>x.route_id===r.route_id&&x.offer_id===offer))throw Error("OFFER_VERIFY");})}>Ofertar solo a este conductor</button>}</div>:!r.approval_id&&canReview?<button className={actionClass} disabled={busy} onClick={()=>void run(async()=>{await api.approve(current.order_id,r.route_id,key("review:"+r.route_id));await refresh(current.order_id);})}>Aprobar recorrido {r.ordinal}</button>:r.approval_id&&canReview?<div className="space-y-2">
 <div className="flex flex-wrap gap-2"><input aria-label={"Buscar conductor del recorrido "+r.ordinal} className="min-w-0 flex-1 rounded-md border p-2" value={prefix[r.route_id]??""} maxLength={80} placeholder="Nombre" onChange={e=>setPrefix({...prefix,[r.route_id]:e.target.value})}/><button className={actionClass} disabled={busy||(prefix[r.route_id]??"").trim().length===1} onClick={()=>void run(async()=>{const result=await api.roster(r.approval_id!,prefix[r.route_id]??"");setCandidates({...candidates,[r.route_id]:result.candidates});setTruncated({...truncated,[r.route_id]:result.truncated});})}>Buscar verificados</button></div>
 {truncated[r.route_id]&&<p className="text-xs">Acota la búsqueda por nombre; no se muestra toda la flota.</p>}
 {(candidates[r.route_id]??[]).map(c=><button key={c.driver_id+":"+c.vehicle_id} className="mr-2 mb-1 rounded-md border p-2 text-sm" aria-pressed={choices[r.route_id]?.driver_id===c.driver_id&&choices[r.route_id]?.vehicle_id===c.vehicle_id} disabled={busy||Object.entries(choices).some(([id,x])=>id!==r.route_id&&(x.driver_id===c.driver_id||x.vehicle_id===c.vehicle_id))} onClick={()=>setChoices({...choices,[r.route_id]:c})}>{c.display_name} · {c.category_code}</button>)}
 {choices[r.route_id]&&<p className="text-sm">Elegido: {choices[r.route_id].display_name}</p>}
 </div>:<p className="text-sm">{r.proposed_driver_id?"Conductor propuesto; pendiente de aceptación/revalidación.":"Sin selección."}</p>}
 </div>)}
 {canReview&&complete&&<button className={actionClass} disabled={busy} onClick={()=>void run(async()=>{const inputs=routes.map(r=>({approval_id:r.approval_id!,driver_id:choices[r.route_id].driver_id,vehicle_id:choices[r.route_id].vehicle_id}));await api.propose(current.order_id,inputs,key("proposal:"+current.order_id+":"+JSON.stringify(inputs)));setChoices({});setCandidates({});await refresh(current.order_id);})}>Proponer revisión a Empresa</button>}
 {current.state==="ready_for_selection_recheck"&&current.proof_time_current&&current.revision_id&&<button className={actionClass} disabled={busy} onClick={()=>void run(async()=>{await api.select(current.revision_id!,key("select:"+current.revision_id));await refresh(current.order_id);})}>Confirmar selección privada</button>}
 {current.state==="selection_candidate"&&<p role="status">Solo los recorridos ofertados aparecen en el buzón privado del conductor elegido.</p>}
 </article>}
 </section>;
}
