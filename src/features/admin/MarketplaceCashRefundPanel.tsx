import { useRef, useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Button } from "@/components/ui/button";
import { getSupabaseClient } from "@/lib/supabase";

type Topup = { id:string; user_id:string; display_name:string|null; amount:number|string; eligible:number|string; confirmed_at:string };
type Event = { id:number; action:string; from_status:string|null; to_status:string; note:string; created_at:string };
type Refund = { id:string; display_name:string|null; topup_id:string; amount:number|string; status:string; version:number; reason:string; evidence_note:string; created_at:string; paid_at:string|null; payment_reference:string|null; ledger_transaction_id:string|null; events:Event[] };
type Data = { topups:Topup[]; refunds:Refund[] };
type Action = "approve"|"start_payment"|"cancel"|"confirm_paid"|"reconcile_not_sent";
const statusNames:Record<string,string>={requested:"Solicitada",reserved:"Aprobada / reservada",paying:"En conciliación",paid:"Pagada",cancelled:"Cancelada"};
const labels:Record<Action,string>={approve:"Aprobar y reservar",start_payment:"Iniciar transferencia manual",cancel:"Cancelar solicitud",confirm_paid:"Registrar transferencia realizada",reconcile_not_sent:"Confirmar que no se transfirió"};
const cup=(n:number|string)=>new Intl.NumberFormat("es-CU",{maximumFractionDigits:2}).format(Number(n))+" CUP";
const date=(v:string)=>new Date(v).toLocaleString("es-CU");
function downloadReceipt(r:Refund){
 if(r.status!=="paid"||!r.payment_reference||!r.paid_at||!r.ledger_transaction_id)return;
 const content=["TUKTUK — CONSTANCIA INTERNA DE DEVOLUCIÓN","No sustituye el comprobante emitido por el banco.","Conductor: "+(r.display_name||"Conductor"),"Importe: "+cup(r.amount),"Fecha de registro: "+date(r.paid_at),"Referencia bancaria: "+r.payment_reference,"Recarga original: "+r.topup_id,"Expediente: "+r.id,"Asiento de billetera: "+r.ledger_transaction_id,"Motivo: "+r.reason].join("\n");
 const url=URL.createObjectURL(new Blob([content],{type:"text/plain;charset=utf-8"}));
 const link=document.createElement("a");link.href=url;link.download="TukTuk-devolucion-"+r.id+".txt";document.body.appendChild(link);link.click();link.remove();setTimeout(()=>URL.revokeObjectURL(url),1000);
}
const fieldClass="w-full rounded-md border border-border-default bg-background px-3 py-2 text-sm text-foreground";
function errorMessage(e:unknown):string {
 const msg=e instanceof Error?e.message:String(e);
 if(msg.includes("CASH_REFUND_INSUFFICIENT_AVAILABLE"))return "El saldo disponible cambió o existe otra reserva. Actualiza y revisa el importe.";
 if(msg.includes("CASH_REFUND_CHANGED")||msg.includes("CASH_REFUND_INVALID_TRANSITION"))return "El estado cambió. Actualiza antes de continuar. No repitas una transferencia bancaria.";
 if(msg.includes("CASH_REFUND_DUPLICATE_REFERENCE")||msg.includes("marketplace_cash_refund_payment_reference"))return "La referencia de transferencia ya fue registrada. Verifica la conciliación bancaria.";
 if(msg.includes("PERMISSION_DENIED")||msg.includes("42501"))return "No tienes permiso para esta operación.";
 return "No se pudo confirmar la operación. Revisa el estado antes de reintentar; no repitas ninguna transferencia.";
}
export default function MarketplaceCashRefundPanel({projectId,canManage}:{projectId:string;canManage:boolean}){
 const qc=useQueryClient();
 const [opened,setOpened]=useState(false),[searchInput,setSearchInput]=useState(""),[search,setSearch]=useState("");
 const [topupOffset,setTopupOffset]=useState(0),[refundOffset,setRefundOffset]=useState(0);
 const [selected,setSelected]=useState<Topup|null>(null),[amount,setAmount]=useState(""),[reason,setReason]=useState(""),[evidence,setEvidence]=useState(""),[verified,setVerified]=useState(false);
 const [pending,setPending]=useState<{refund:Refund;action:Action}|null>(null),[note,setNote]=useState(""),[reference,setReference]=useState(""),[confirmed,setConfirmed]=useState(false);
 const [message,setMessage]=useState("");
 const attempt=useRef<{signature:string;key:string}|null>(null);
 const data=useQuery({queryKey:["marketplace-cash-refunds",projectId,search,topupOffset,refundOffset],enabled:opened,staleTime:30_000,refetchOnWindowFocus:false,refetchOnReconnect:false,retry:false,queryFn:async()=>{
  const {data,error}=await getSupabaseClient().rpc("admin_list_cash_refunds_v1",{target_project_id:projectId,target_search:search,target_topup_offset:topupOffset,target_refund_offset:refundOffset});
  if(error||!data)throw new Error(error?.message||"No disponible");return data as Data;
 }});
 const refresh=async()=>{await Promise.all([
  qc.invalidateQueries({queryKey:["marketplace-cash-refunds",projectId]}),
  qc.invalidateQueries({queryKey:["marketplace-wallets",projectId]}),
  qc.invalidateQueries({queryKey:["marketplace-topups",projectId]}),
 ]);};
 const create=useMutation({mutationFn:async()=>{
  if(!canManage||!selected||!verified||!reason.trim()||!evidence.trim()||!Number.isFinite(Number(amount))||Number(amount)<=0||Number(amount)>Number(selected.eligible))throw new Error("INVALID_REQUEST");
  const signature=JSON.stringify([projectId,selected.id,Number(amount),reason.trim(),evidence.trim()]);
  if(attempt.current?.signature!==signature)attempt.current={signature,key:crypto.randomUUID()};
  const {error}=await getSupabaseClient().rpc("admin_create_cash_refund_v1",{target_project_id:projectId,target_topup_id:selected.id,target_amount:Number(amount),target_reason:reason.trim(),target_evidence:evidence.trim(),target_key:attempt.current.key});
  if(error)throw new Error(error.message);
 },onSuccess:async()=>{attempt.current=null;setSelected(null);setMessage("Solicitud registrada. Aún no se reservó ni transfirió dinero.");await refresh();},onError:async(e)=>{setMessage(errorMessage(e));await refresh();}});
 const act=useMutation({mutationFn:async()=>{
  if(!canManage||!pending||!note.trim()||!confirmed||(pending.action==="confirm_paid"&&!reference.trim()))throw new Error("INVALID_ACTION");
  const {error}=await getSupabaseClient().rpc("admin_act_cash_refund_v1",{target_project_id:projectId,target_id:pending.refund.id,target_version:pending.refund.version,target_action:pending.action,target_note:note.trim(),target_reference:pending.action==="confirm_paid"?reference.trim():null});
  if(error)throw new Error(error.message);
 },onSuccess:async()=>{const action=pending?.action;setPending(null);setMessage(action==="start_payment"?"Estado en conciliación: verifica el estado antes de realizar una única transferencia fuera de TukTuk.":action==="confirm_paid"?"Devolución registrada en la billetera.":"Estado actualizado.");await refresh();},onError:async(e)=>{setPending(null);setMessage(errorMessage(e));await refresh();}});
 const busy=create.isPending||act.isPending;
 const beginAction=(refund:Refund,action:Action)=>{setPending({refund,action});setNote("");setReference("");setConfirmed(false);setMessage("");setSelected(null);};
 return <section aria-label="Devoluciones" className="rounded-[var(--radius-card)] border border-border-default bg-surface-2 p-3 space-y-3 min-w-0">
  <div className="flex flex-wrap items-center justify-between gap-2">
   <div><h2 className="font-semibold text-foreground">Devoluciones</h2><p className="text-xs text-text-secondary">Recargas reales · Transferencia externa · Trazabilidad</p></div>
   <Button size="sm" variant="outline" disabled={busy} onClick={()=>setOpened(v=>!v)} aria-expanded={opened}>{opened?"Cerrar":"Gestionar devoluciones"}</Button>
  </div>
  {opened&&<>
   <div className="flex flex-wrap gap-2 items-end">
    <label className="flex-1 min-w-40 text-sm">Buscar conductor o referencia interna<input className={fieldClass} value={searchInput} maxLength={100} onChange={e=>setSearchInput(e.target.value)}/></label>
    <Button variant="outline" size="sm" disabled={busy} onClick={()=>{setSearch(searchInput.trim());setTopupOffset(0);setRefundOffset(0);setSelected(null);setPending(null);}}>Buscar</Button>
    <Button variant="ghost" size="sm" disabled={busy||data.isFetching} onClick={()=>void data.refetch()}>Actualizar</Button>
   </div>
   {message&&<p role="status" className="text-sm break-words">{message}</p>}
   {data.isError?<p role="alert" className="text-sm">El módulo de devoluciones no está disponible. No realices operaciones desde esta pantalla. {errorMessage(data.error)}</p>:data.isLoading?<p>Consultando recargas…</p>:<>
   <h3 className="font-medium">Recargas confirmadas</h3>
   <p className="text-xs text-text-secondary">El importe disponible es orientativo. Comprueba que el pago fue real; las bonificaciones y las ganancias de Impulsa no se devuelven aquí.</p>
   {(data.data?.topups??[]).slice(0,50).map(t=><article key={t.id} className="flex flex-wrap items-center justify-between gap-2 rounded-lg border border-border-default p-2">
    <div className="min-w-0"><div className="font-medium break-words">{t.display_name||"Conductor"}</div><p className="text-xs text-text-secondary">{date(t.confirmed_at)} · Recarga {cup(t.amount)}</p><p className="text-sm">Disponible estimado: {cup(t.eligible)}</p></div>
    {canManage&&<Button size="sm" variant="outline" disabled={busy||Number(t.eligible)<=0} onClick={()=>{setSelected(t);setAmount(String(t.eligible));setReason("Devolución voluntaria solicitada por el conductor");setEvidence("");setVerified(false);setPending(null);setMessage("");}}>Solicitar</Button>}
   </article>)}
   {data.data?.topups?.length===0&&<p className="text-sm text-text-secondary">No hay recargas coincidentes.</p>}
   <div className="flex gap-2"><Button size="sm" variant="ghost" disabled={busy||topupOffset===0} onClick={()=>setTopupOffset(n=>Math.max(0,n-50))}>Anterior</Button><Button size="sm" variant="ghost" disabled={busy||(data.data?.topups?.length??0)<=50} onClick={()=>setTopupOffset(n=>n+50)}>Siguiente</Button></div>
   {selected&&canManage&&<div className="space-y-2 rounded-lg border border-border-default p-3">
    <h3 className="font-semibold">Solicitud de {selected.display_name||"conductor"}</h3>
    <label className="block text-sm">Importe CUP<input type="number" className={fieldClass} min=".01" step=".01" max={Number(selected.eligible)} value={amount} onChange={e=>setAmount(e.target.value)}/></label>
    <label className="block text-sm">Motivo<input className={fieldClass} maxLength={500} value={reason} onChange={e=>setReason(e.target.value)}/></label>
    <label className="block text-sm">Constancia de pago y solicitud (sin números de tarjeta)<textarea className={fieldClass} maxLength={500} value={evidence} onChange={e=>setEvidence(e.target.value)}/></label>
    <label className="flex gap-2 text-sm items-start"><input type="checkbox" checked={verified} onChange={e=>setVerified(e.target.checked)}/> Confirmo que el pago original fue real y que el conductor solicitó la devolución.</label>
    <div className="flex gap-2"><Button size="sm" disabled={busy||!verified||!reason.trim()||!evidence.trim()||!Number.isFinite(Number(amount))||Number(amount)<=0||Number(amount)>Number(selected.eligible)} onClick={()=>create.mutate()}>Registrar solicitud</Button><Button size="sm" variant="ghost" disabled={busy} onClick={()=>setSelected(null)}>Cerrar</Button></div>
   </div>}
   <h3 className="font-medium">Historial y seguimiento</h3>
   {(data.data?.refunds??[]).slice(0,50).map(r=><article key={r.id} className="space-y-2 rounded-lg border border-border-default p-3">
    <div className="flex flex-wrap justify-between gap-2"><div><p className="font-medium">{r.display_name||"Conductor"} · {cup(r.amount)}</p><p className="text-xs text-text-secondary">{date(r.created_at)} · {r.reason}</p></div><span className="text-sm font-semibold">{statusNames[r.status]||r.status}</span></div>
    {r.status==="paying"&&<p className="text-sm">Fondos reservados. No repitas una transferencia sin comprobar el resultado en el banco.</p>}
    {r.payment_reference&&<p className="text-sm break-all">Referencia: {r.payment_reference} · {r.paid_at?date(r.paid_at):""}</p>}
    {r.ledger_transaction_id&&<p className="text-xs break-all">Asiento: {r.ledger_transaction_id}</p>}
    {r.status==="paid"&&r.payment_reference&&r.ledger_transaction_id&&<Button size="sm" variant="outline" onClick={()=>downloadReceipt(r)}>Descargar constancia</Button>}
    <details><summary className="text-sm cursor-pointer">Historial y constancia</summary><p className="text-xs break-words">{r.evidence_note}</p>{(r.events??[]).map(e=><p className="text-xs break-words" key={e.id}>{date(e.created_at)} · {statusNames[e.to_status]||e.to_status} · {e.note}</p>)}</details>
    {canManage&&<div className="flex flex-wrap gap-2">
     {r.status==="requested"&&<Button size="sm" disabled={busy} onClick={()=>beginAction(r,"approve")}>Aprobar y reservar</Button>}
     {r.status==="reserved"&&<Button size="sm" disabled={busy} onClick={()=>beginAction(r,"start_payment")}>Iniciar transferencia manual</Button>}
     {["requested","reserved"].includes(r.status)&&<Button size="sm" variant="outline" disabled={busy} onClick={()=>beginAction(r,"cancel")}>Cancelar</Button>}
     {r.status==="paying"&&<><Button size="sm" disabled={busy} onClick={()=>beginAction(r,"confirm_paid")}>Registrar transferencia realizada</Button><Button size="sm" variant="outline" disabled={busy} onClick={()=>beginAction(r,"reconcile_not_sent")}>No se transfirió</Button></>}
    </div>}
    {pending?.refund.id===r.id&&canManage&&<div className="space-y-2 border-t border-border-default pt-2">
     <h4 className="font-medium">{labels[pending.action]} · {cup(r.amount)}</h4>
     <p className="text-xs">{pending.action==="confirm_paid"?"Solo confirmar si el banco acredita una transferencia realizada. Se descontará el saldo real.":pending.action==="reconcile_not_sent"?"Solo cancelar después de comprobar en el banco que no se realizó ningún pago. Se liberará la reserva.":pending.action==="start_payment"?"No ejecuta una transferencia: marca el expediente para conciliación manual.":pending.action==="approve"?"Reserva el importe; no lo transfiere.":"Cancela la solicitud y libera la reserva si existe."}</p>
     <label className="block text-sm">Constancia de la operación<textarea className={fieldClass} maxLength={500} value={note} onChange={e=>setNote(e.target.value)}/></label>
     {pending.action==="confirm_paid"&&<label className="block text-sm">Referencia bancaria (no número de tarjeta)<input className={fieldClass} maxLength={120} value={reference} onChange={e=>setReference(e.target.value)}/></label>}
     <label className="flex gap-2 items-start text-sm"><input type="checkbox" checked={confirmed} onChange={e=>setConfirmed(e.target.checked)}/> Confirmo que revisé esta operación y su estado.</label>
     <div className="flex gap-2"><Button size="sm" disabled={busy||!note.trim()||!confirmed||(pending.action==="confirm_paid"&&!reference.trim())} onClick={()=>act.mutate()}>Confirmar</Button><Button size="sm" variant="ghost" disabled={busy} onClick={()=>setPending(null)}>Cerrar</Button></div>
    </div>}
   </article>)}
   {data.data?.refunds?.length===0&&<p className="text-sm text-text-secondary">No hay solicitudes registradas.</p>}
   <div className="flex gap-2"><Button size="sm" variant="ghost" disabled={busy||refundOffset===0} onClick={()=>setRefundOffset(n=>Math.max(0,n-50))}>Anterior</Button><Button size="sm" variant="ghost" disabled={busy||(data.data?.refunds?.length??0)<=50} onClick={()=>setRefundOffset(n=>n+50)}>Siguiente</Button></div>
   </>}
  </>}
 </section>;
}
