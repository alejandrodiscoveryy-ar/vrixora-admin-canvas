import { useState } from "react";
import { ClipboardList } from "lucide-react";
import { Button } from "@/components/ui/button";
import { getSupabaseClient } from "@/lib/supabase";
import { useSupabaseAuth } from "@/lib/supabase-auth";
import { useProjectPermissions } from "@/hooks/useProjects";
import { TUKTUK_PRODUCTION_REF, reviewSummary, reviewLabels, reviewReasons, type ReviewSummary, type ReviewReason } from "@/features/empresas-candidate/portal-model";
export default function CompanyReviewInbox({projectId}:{projectId:string}){
 const env=import.meta.env;
 if(typeof window==="undefined"||window.location.origin!=="https://admin.vrixora.com"||env.VITE_EMPRESAS_REVIEW_PILOT_ENABLED!=="true"||env.VITE_EMPRESAS_ACCESS_PILOT_PROJECT_REF!==TUKTUK_PRODUCTION_REF||env.VITE_SUPABASE_URL!=="https://"+TUKTUK_PRODUCTION_REF+".supabase.co")return null;
 return <AuthorizedInbox key={projectId} projectId={projectId}/>;
}
function AuthorizedInbox({projectId}:{projectId:string}){
 const {user}=useSupabaseAuth();const {data:permissions=[]}=useProjectPermissions(projectId);
 if(!user||!permissions.includes("members.manage"))return null;
 return <Inbox key={projectId+":"+user.id} projectId={projectId} actorId={user.id}/>;
}
function Inbox({projectId,actorId}:{projectId:string;actorId:string}){
 const [open,setOpen]=useState(false),[loading,setLoading]=useState(false),[rows,setRows]=useState<ReviewSummary[]>([]),[checked,setChecked]=useState(false),[error,setError]=useState("");
 const [reasons,setReasons]=useState<Record<string,ReviewReason|undefined>>({});
 const [slots,setSlots]=useState<Record<string,string>>({});
 async function rpc(name:string,args:Record<string,unknown>){
  const client=getSupabaseClient(),{data,error}=await client.auth.getUser();
  if(error||data.user?.id!==actorId||!data.user.email_confirmed_at||data.user.is_anonymous)throw new Error("AUTH");
  const result=await client.rpc(name,args);if(result.error)throw new Error("RPC");return result.data as unknown;
 }
 async function refresh(){const data=await rpc("tuktuk_company_review_admin_list",{p_project:projectId});if(!Array.isArray(data))throw Error("LIST");setRows(data.map(r=>reviewSummary(r,undefined,true)));setChecked(true)}
 async function run(action:()=>Promise<void>){if(loading)return;setLoading(true);setError("");try{await action()}catch{setRows([]);setChecked(false);setError("No se pudo verificar la bandeja de solicitudes. Reintenta.")}finally{setLoading(false)}}
 async function decide(row:ReviewSummary,state:"reviewed"|"returned"){
  const reason=state==="returned"?reasons[row.id]:null;
  if(row.state!=="pending"||(state==="returned"&&!reason))return;
  await run(async()=>{const r=reviewSummary(await rpc("tuktuk_company_review_decide",{p_project:projectId,p_request:row.id,p_state:state,p_reason:reason}),row.company_id);if(r.state!==state||r.id!==row.id)throw Error("DECISION");await refresh()})
 }
 async function assignSynthetic(row:ReviewSummary,ordinal:number){
  const key=row.id+":"+ordinal,slot=Number(slots[key]);if(row.state!=="reviewed"||!Number.isInteger(slot)||slot<1||slot>20)return;
  await run(async()=>{const r=await rpc("tuktuk_company_review_route_intent",{p_project:projectId,p_request:row.id,p_ordinal:ordinal,p_slot:slot}) as {request_id:string;route_ordinal:number;synthetic_slot:number};if(r.request_id!==row.id||r.route_ordinal!==ordinal||r.synthetic_slot!==slot)throw Error("INTENT");setSlots(x=>({...x,[key]:""}));await refresh()})
 }
 const pending=rows.filter(r=>r.state==="pending");
 return <section className="mb-3 rounded-xl border bg-card p-3 sm:p-4" aria-label="Solicitudes empresariales de prueba">
 <div className="flex flex-wrap items-center justify-between gap-2"><div className="flex items-center gap-2"><ClipboardList className="size-5 text-muted-foreground"/><strong>Solicitudes pendientes{checked?" · "+pending.length:""}</strong><span className="rounded border px-1.5 py-0.5 text-xs text-muted-foreground">Piloto</span></div><Button size="sm" variant="outline" disabled={loading} onClick={()=>{if(open){setOpen(false);setRows([]);setChecked(false);setReasons({});setSlots({});return}setOpen(true);void run(refresh)}}>{open?"Cerrar":"Ver solicitudes"}</Button></div>
 {open&&<div className="mt-3 space-y-3 border-t pt-3"><p className="text-sm text-muted-foreground">Revisión de resúmenes de prueba. No publica, asigna conductores reales, fija precios ni cobra.</p>{error&&<p role="alert" className="text-destructive">{error}</p>}<Button size="sm" variant="outline" disabled={loading} onClick={()=>void run(refresh)}>Actualizar</Button>{checked&&!pending.length&&<p className="text-sm">No hay pruebas pendientes.</p>}
 {rows.map(r=><article key={r.id} className="rounded-lg border p-3"><div className="flex flex-wrap items-center justify-between gap-2"><strong>{r.company_name}</strong><span className="text-xs text-muted-foreground">{reviewLabels[r.state]} · {new Date(r.created_at).toLocaleDateString("es-CU")}</span></div><p className="text-sm">{r.delivery_count} entregas · {r.route_counts.length} recorridos · {r.vehicle}</p><ul className="my-2 space-y-1 text-sm">{r.route_counts.map((n,i)=><li key={i} className="rounded border p-2">Recorrido {i+1}: {n} paquetes{r.state==="reviewed"&&<div className="mt-2 flex flex-wrap items-center gap-2"><span className="text-xs text-muted-foreground">Selección sintética · {r.vehicle}</span><label className="sr-only" htmlFor={"slot-"+r.id+"-"+i}>Conductor ficticio del recorrido {i+1}</label><select id={"slot-"+r.id+"-"+i} className="rounded border bg-background px-2 py-1" value={slots[r.id+":"+(i+1)]||""} onChange={e=>setSlots(x=>({...x,[r.id+":"+(i+1)]:e.target.value}))}><option value="">{r.pilot_assignments?.find(a=>a.route_ordinal===i+1)?"Cambiar selección":"Elegir conductor de prueba"}</option>{Array.from({length:20},(_,j)=>j+1).filter(j=>!r.pilot_assignments?.some(a=>a.route_ordinal!==i+1&&a.synthetic_slot===j)).map(j=><option value={j} key={j}>Prueba {String(j).padStart(2,"0")} · {r.vehicle}</option>)}</select><Button size="sm" variant="outline" disabled={loading||!slots[r.id+":"+(i+1)]} onClick={()=>void assignSynthetic(r,i+1)}>Guardar intención</Button>{r.pilot_assignments?.find(a=>a.route_ordinal===i+1)&&<span className="text-xs">Prueba {r.pilot_assignments.find(a=>a.route_ordinal===i+1)?.synthetic_slot} seleccionada, no asignada</span>}</div>}</li>)}</ul><p className="text-xs text-muted-foreground">Mapa y capacidad no verificados · importe pendiente</p>{r.reason&&<p className="text-sm">{reviewReasons[r.reason]}</p>}{r.state==="pending"&&<div className="mt-3 flex flex-wrap items-center gap-2"><Button size="sm" disabled={loading} onClick={()=>void decide(r,"reviewed")}>Aprobar prueba</Button><label className="sr-only" htmlFor={"reason-"+r.id}>Motivo de devolución</label><select id={"reason-"+r.id} className="rounded border bg-background px-2 py-1 text-sm" value={reasons[r.id]||""} onChange={e=>setReasons(x=>({...x,[r.id]:e.target.value as ReviewReason}))}><option value="">Motivo de devolución</option>{Object.entries(reviewReasons).map(([k,v])=><option key={k} value={k}>{v}</option>)}</select><Button size="sm" variant="outline" disabled={loading||!reasons[r.id]} onClick={()=>void decide(r,"returned")}>Devolver</Button></div>}</article>)} </div>}
 </section>;
}
