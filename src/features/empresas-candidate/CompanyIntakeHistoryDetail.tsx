import {useEffect,useRef,useState} from "react";
import type {Company} from "./portal-model";
import type {IntakeAPI,IntakeDetail,IntakeState,IntakeSummary} from "./company-intake-model";
const button="rounded-lg border border-border bg-card px-3 py-2 text-sm font-semibold disabled:opacity-40";
export function CompanyIntakeHistoryDetail({company,row,api,stateLabel}:{company:Company;row:IntakeSummary;api:IntakeAPI;stateLabel:(state:IntakeState)=>string}){
 const [open,setOpen]=useState(false),[detail,setDetail]=useState<IntakeDetail|null>(null),[busy,setBusy]=useState(false),[error,setError]=useState("");
 const generation=useRef(0),lock=useRef(false);
 useEffect(()=>{generation.current++;lock.current=false;setOpen(false);setDetail(null);setBusy(false);setError("");return()=>{generation.current++}},[company.id,company.project_id,row.id,api]);
 function close(){generation.current++;lock.current=false;setOpen(false);setDetail(null);setBusy(false);setError("")}
 async function load(){if(lock.current||!api.intakeDetail)return;const g=++generation.current;lock.current=true;setOpen(true);setDetail(null);setError("");setBusy(true);try{const d=await api.intakeDetail(company,row);if(d.company_id!==company.id||d.intake_id!==row.id||d.deliveries.length!==row.deliveries)throw Error("DETAIL_SCOPE");if(g===generation.current)setDetail(d)}catch{if(g===generation.current)setError("No se pudo verificar el detalle de esta solicitud. Vuelve a intentarlo.")}finally{if(g===generation.current){lock.current=false;setBusy(false)}}}
 return <section className="mt-2 space-y-2" aria-label="Detalle registrado de solicitud">
  {open?<button className={button} onClick={close}>Cerrar detalle</button>:<button className={button} onClick={()=>void load()}>Ver detalle registrado</button>}
  {open&&busy&&<p role="status">Consultando detalle autorizado…</p>}{open&&error&&<div role="status"><p>{error}</p><button className={button} disabled={busy} onClick={()=>void load()}>Reintentar detalle</button></div>}
  {open&&detail&&<div className="space-y-2 rounded-lg border p-2"><p className="font-semibold text-sm">{stateLabel(detail.state)} · {detail.deliveries.length} entrega(s)</p>{detail.preferred_vehicles!==null&&<p className="text-sm">Preferencia registrada: {detail.preferred_vehicles} triciclo(s) · no equivale a asignación</p>}
   {detail.deliveries.map((p,i)=><details className="rounded border p-2" key={p.parcel_key}><summary className="cursor-pointer text-sm font-semibold">{i+1}. {p.recipient_name}{p.supplier?" · "+p.supplier:""}{p.order_ref?" · "+p.order_ref:""}</summary><div className="mt-2 space-y-1 text-sm"><p>{p.address} · {p.reference}</p><p>{p.phone}{p.alternate_phone?" · Alternativo: "+p.alternate_phone:""}</p>{p.window_from&&p.window_until&&<p>Horario: {p.window_from}–{p.window_until}</p>}<p>Peso: {p.weight_g===null?"no registrado":p.weight_g/1000+" kg"} · Dimensiones: {p.length_mm===null||p.width_mm===null||p.height_mm===null?"no registradas":[p.length_mm,p.width_mm,p.height_mm].map(x=>x/10).join(" × ")+" cm"}</p>{p.products===null?<p className="text-muted-foreground">Contenido comercial no registrado en esta solicitud histórica.</p>:<><p>{p.package_count===null?"Bultos por confirmar":p.package_count+" bulto(s)"} · {p.products.length} producto(s)</p>{p.products.map((line,n)=><p key={n}>{line.quantity??"Cantidad por confirmar"} {line.unit??""} · {line.name}</p>)}{p.observations&&<p>Observaciones: {p.observations}</p>}</>}</div></details>)}
  </div>}
 </section>
}
