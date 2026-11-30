import { useRef, useState } from "react";
import { Wallet, History } from "lucide-react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle, DialogTrigger } from "@/components/ui/dialog";
import { getSupabaseClient } from "@/lib/supabase";

type Topup = { id:string; user_id:string; display_name:string|null; amount:number|string; eligible:number|string; confirmed_at:string };
type Event = { id:number; action:string; from_status:string|null; to_status:string; note:string; created_at:string };
type Refund = { id:string; display_name:string|null; topup_id:string; amount:number|string; status:string; version:number; reason:string; evidence_note:string; created_at:string; paid_at:string|null; payment_reference:string|null; ledger_transaction_id:string|null; real_before?:number|string|null; real_after?:number|string|null; promotional_after?:number|string|null; net_after?:number|string|null; events:Event[] };
type Data = { topups:Topup[]; refunds:Refund[] };
type Action = "approve"|"start_payment"|"cancel"|"confirm_paid"|"reconcile_not_sent";
const statusNames:Record<string,string>={requested:"Solicitada",reserved:"Aprobada / reservada",paying:"En conciliación",paid:"Pagada",cancelled:"Cancelada"};
const cup=(n:number|string)=>new Intl.NumberFormat("es-CU",{maximumFractionDigits:2}).format(Number(n))+" CUP";
const date=(v:string)=>new Date(v).toLocaleString("es-CU");
type RefundReceipt=Pick<Refund,"id"|"display_name"|"topup_id"|"amount"|"status"|"reason"|"paid_at"|"payment_reference"|"ledger_transaction_id"|"real_before"|"real_after"|"promotional_after"|"net_after">;
export function RefundHistoryAmounts({realBefore,realAfter,promotionalAfter,netAfter,amount,format=cup}:{realBefore?:number|string|null;realAfter?:number|string|null;promotionalAfter?:number|string|null;netAfter?:number|string|null;amount:number|string;format?:(n:number)=>string}){
 const value=(n:number|string|null|undefined)=>n==null?"No disponible":format(Number(n));
 return <div className="space-y-2 text-xs"><div className="grid grid-cols-2 sm:grid-cols-3 gap-2">
  <div><p className="text-text-secondary">Saldo real anterior</p><strong>{value(realBefore)}</strong></div>
  <div><p className="text-text-secondary">Importe devuelto</p><strong className="text-red-400">−{value(amount)}</strong></div>
  <div><p className="text-text-secondary">Saldo real restante</p><strong>{value(realAfter)}</strong></div>
  <div><p className="text-text-secondary">Saldo promocional</p><strong>{value(promotionalAfter)}</strong></div>
  <div><p className="text-text-secondary">Saldo neto tras devolución</p><strong>{value(netAfter)}</strong></div>
 </div><p className="text-text-secondary">Importes históricos al registrar la devolución, no saldo disponible actual.</p></div>;
}
export function downloadReceipt(r:RefundReceipt){
 if(r.status!=="paid"||!r.payment_reference||!r.paid_at||!r.ledger_transaction_id)return;
 const historical=[r.real_before==null?null:"Saldo real anterior: "+cup(r.real_before),r.real_after==null?null:"Saldo real restante: "+cup(r.real_after),r.promotional_after==null?null:"Saldo promocional: "+cup(r.promotional_after),r.net_after==null?null:"Saldo neto tras devolución: "+cup(r.net_after)].filter(Boolean);
 const content=["TUKTUK — CONSTANCIA INTERNA DE DEVOLUCIÓN","No sustituye el comprobante emitido por el banco.","Conductor: "+(r.display_name||"Conductor"),"Importe: "+cup(r.amount),"Fecha de registro: "+date(r.paid_at),"Referencia bancaria: "+r.payment_reference,"Recarga original: "+r.topup_id,"Expediente: "+r.id,"Asiento de billetera: "+r.ledger_transaction_id,"Motivo: "+r.reason,...historical].join("\n");
 const url=URL.createObjectURL(new Blob([content],{type:"text/plain;charset=utf-8"}));
 const link=document.createElement("a");link.href=url;link.download="TukTuk-devolucion-"+r.id+".txt";document.body.appendChild(link);link.click();link.remove();setTimeout(()=>URL.revokeObjectURL(url),1000);
}
const fieldClass="w-full rounded-md border border-border-default bg-surface-3 px-3 py-2 text-sm text-foreground";
function errorMessage(e:unknown):string {
 const msg=e instanceof Error?e.message:String(e);
 if(msg.includes("CASH_REFUND_INSUFFICIENT_AVAILABLE"))return "El saldo disponible cambió o existe otra reserva. Actualiza y revisa el importe.";
 if(msg.includes("CASH_REFUND_CHANGED")||msg.includes("CASH_REFUND_INVALID_TRANSITION"))return "El estado cambió. Actualiza antes de continuar. No repitas una transferencia bancaria.";
 if(msg.includes("CASH_REFUND_DUPLICATE_REFERENCE")||msg.includes("marketplace_cash_refund_payment_reference"))return "La referencia de transferencia ya fue registrada. Verifica la conciliación bancaria.";
 if(msg.includes("PERMISSION_DENIED")||msg.includes("42501"))return "No tienes permiso para esta operación.";
 return "No se pudo confirmar la operación. Revisa el estado antes de reintentar; no repitas ninguna transferencia.";
}
// The UI is intentionally a single compact form. Existing RPCs retain their
// version checks, permissions, wallet locks, and idempotent ledger semantics.
const DEFAULT_REASON="Devolución voluntaria al conductor";
type ActiveRefund=Omit<Refund,"events"|"display_name"> & {display_name?:string|null};
const validAmount=(value:string,limit:number)=>{const n=Number(value);return value.trim()!==""&&Number.isFinite(n)&&n>0&&n<=limit&&Math.abs(n*100-Math.round(n*100))<1e-6;};
const statusText=(status:string)=>status==="paying"?"Pendiente de confirmar transferencia":status==="reserved"?"Fondos reservados":statusNames[status]||status;
export default function MarketplaceCashRefundPanel({projectId,canManage}:{projectId:string;canManage:boolean}){
 const qc=useQueryClient();
 const [opened,setOpened]=useState(false),[search,setSearch]=useState(""),[searchInput,setSearchInput]=useState("");
 const [topupOffset,setTopupOffset]=useState(0),[refundOffset,setRefundOffset]=useState(0);
 const [selected,setSelected]=useState<Topup|null>(null),[amount,setAmount]=useState(""),[reason,setReason]=useState(DEFAULT_REASON);
 const [active,setActive]=useState<ActiveRefund|null>(null),[reference,setReference]=useState("");
 const [historyOpen,setHistoryOpen]=useState(false),[message,setMessage]=useState(""),[warning,setWarning]=useState(false);
 const attempt=useRef<{signature:string;key:string}|null>(null);
 const data=useQuery({queryKey:["marketplace-cash-refunds",projectId,search,topupOffset,refundOffset],enabled:opened,staleTime:30_000,refetchOnWindowFocus:false,refetchOnReconnect:false,retry:false,queryFn:async()=>{
  const {data,error}=await getSupabaseClient().rpc("admin_list_cash_refunds_v1",{target_project_id:projectId,target_search:search,target_topup_offset:topupOffset,target_refund_offset:refundOffset});
  if(error||!data)throw new Error(error?.message||"No disponible");return data as Data;
 }});
 const refresh=async()=>{await Promise.all([
  qc.invalidateQueries({queryKey:["marketplace-cash-refunds",projectId]}),
  qc.invalidateQueries({queryKey:["marketplace-wallets",projectId]}),
  qc.invalidateQueries({queryKey:["marketplace-topups",projectId]}),
  qc.invalidateQueries({queryKey:["marketplace-driver-financial-360",projectId]}),
 ]);};
 const reset=()=>{setSelected(null);setActive(null);setAmount("");setReason(DEFAULT_REASON);setReference("");attempt.current=null;setWarning(false);};
 const callAction=async(r:ActiveRefund,action:Action,note:string,ref:string|null=null):Promise<ActiveRefund>=>{
  if(!canManage)throw new Error("PERMISSION_DENIED");
  const {data,error}=await getSupabaseClient().rpc("admin_act_cash_refund_v1",{target_project_id:projectId,target_id:r.id,target_version:r.version,target_action:action,target_note:note,target_reference:ref});
  if(error||!data)throw new Error(error?.message||"No disponible");
  if(!data.id||!data.status||typeof data.version!=="number")throw new Error("INVALID_RESPONSE");
  return {...data,display_name:r.display_name} as ActiveRefund;
 };
 const prepare=useMutation({mutationFn:async()=>{
  if(!canManage||warning||!reason.trim())throw new Error("INVALID_REQUEST");
  let r=active;
  if(!r){
   if(!selected||!validAmount(amount,Number(selected.eligible)))throw new Error("INVALID_REQUEST");
   const signature=JSON.stringify([projectId,selected.id,Number(amount),reason.trim()]);
   if(attempt.current?.signature!==signature)attempt.current={signature,key:crypto.randomUUID()};
   const {data,error}=await getSupabaseClient().rpc("admin_create_cash_refund_v1",{target_project_id:projectId,target_topup_id:selected.id,target_amount:Number(amount),target_reason:reason.trim(),target_evidence:"Administrador confirma solicitud del conductor y comprobación del pago original al preparar devolución.",target_key:attempt.current.key});
   if(error||!data)throw new Error(error?.message||"No disponible");
   if(!data.id||!data.status||typeof data.version!=="number")throw new Error("INVALID_RESPONSE");
   r={...data,display_name:selected.display_name} as ActiveRefund;
   setActive(r);
  }
  if(r.status==="requested"){r=await callAction(r,"approve","Importe reservado para la devolución solicitada.");setActive(r);}
  if(r.status==="reserved"){r=await callAction(r,"start_payment","Administrador prepara la transferencia externa; verificar el banco antes de registrar el pago.");setActive(r);}
  if(r.status!=="paying")throw new Error("CASH_REFUND_INVALID_TRANSITION");
  return r;
 },onSuccess:async(r)=>{setActive(r);setWarning(false);setMessage("Fondos reservados. Realiza la transferencia una sola vez y registra su referencia bancaria.");await refresh();},onError:async(e)=>{setWarning(true);setMessage(errorMessage(e)+" Abre el historial para recuperar la solicitud antes de continuar.");setHistoryOpen(true);await refresh();}});
 const finish=useMutation({mutationFn:async(action:"confirm_paid"|"cancel"|"reconcile_not_sent")=>{
  if(!canManage||!active||warning)throw new Error("INVALID_ACTION");
  if(action==="confirm_paid"){
   if(active.status!=="paying"||!reference.trim())throw new Error("INVALID_ACTION");
   return callAction(active,action,"Administrador confirma transferencia realizada y referencia bancaria verificada.",reference.trim());
  }
  return callAction(active,action,action==="reconcile_not_sent"?"Administrador confirma, tras consultar el banco, que no se realizó ninguna transferencia.":"Administrador cancela la solicitud antes de transferir.");
 },onSuccess:async(r)=>{reset();setHistoryOpen(true);setMessage(r.status==="paid"?"Devolución registrada correctamente. La constancia está en el historial.":"Devolución cancelada.");await refresh();},onError:async(e)=>{setWarning(true);setMessage(errorMessage(e)+" Revisa el historial y el banco antes de continuar.");setHistoryOpen(true);await refresh();}});
 const busy=prepare.isPending||finish.isPending;
 const locked=busy||!!active||warning;
 const selectTopup=(id:string)=>{
  if(locked)return;
  const t=data.data?.topups.find(x=>x.id===id)??null;
  setSelected(t);setAmount(t?String(t.eligible):"");setReason(DEFAULT_REASON);setReference("");setMessage("");attempt.current=null;
 };
 const resume=(r:Refund)=>{
  if(busy||!canManage||!["requested","reserved","paying"].includes(r.status))return;
  setActive(r);setSelected(null);setAmount(String(r.amount));setReason(r.reason);setReference("");setWarning(false);setMessage(r.status==="paying"?"Verifica en el banco si ya se realizó la transferencia. No repitas un pago pendiente de confirmación.":"Continúa con la solicitud existente.");
 };
 const searchNow=()=>{if(locked)return;setSearch(searchInput.trim());setTopupOffset(0);setRefundOffset(0);setSelected(null);setAmount("");setMessage("");};
 const preparing=!!active&&["requested","reserved"].includes(active.status);
 const paying=active?.status==="paying";
 const rows=data.data?.topups??[];
 const eligibleRows=rows.slice(0,50).filter(t=>Number(t.eligible)>0);
 const history=data.data?.refunds??[];
 const pendingCount=history.slice(0,50).filter(r=>["requested","reserved","paying"].includes(r.status)).length;
 const duplicatePending=!!selected&&history.some(r=>r.topup_id===selected.id&&["requested","reserved","paying"].includes(r.status));
 return <Dialog open={opened} onOpenChange={next=>{if(!busy)setOpened(next);}}>
  <DialogTrigger asChild>
   <Button size="sm" variant="outline" className="marketplace-record-filter min-h-11 sm:min-h-8 gap-2 whitespace-nowrap" disabled={busy}><Wallet aria-hidden="true" className="h-4 w-4"/>Devoluciones</Button>
  </DialogTrigger>
  <DialogContent className="admin-graphite-dialog sm:max-w-xl" onEscapeKeyDown={e=>{if(busy)e.preventDefault();}} onInteractOutside={e=>{if(busy)e.preventDefault();}}>
   <DialogHeader className="pr-7"><DialogTitle className="flex items-center gap-2"><Wallet aria-hidden="true" className="h-5 w-5 text-primary"/>Devoluciones</DialogTitle><DialogDescription className="sr-only">Gestión de devoluciones voluntarias de saldo real y registro de transferencias.</DialogDescription></DialogHeader>
   {opened&&<div className="space-y-4 border-t border-border-default pt-3">
   {message&&<p role="status" className="text-sm break-words">{message}</p>}
   {data.isError?<div role="alert" className="space-y-2 text-sm"><p>No se pudo consultar las devoluciones. No realices ninguna transferencia.</p><Button size="sm" variant="outline" onClick={()=>void data.refetch()}>Reintentar consulta</Button></div>:data.isLoading?<p className="text-sm text-text-secondary">Consultando conductores…</p>:<>
    {canManage&&<div className="space-y-3">
     <label className="block space-y-1 text-sm"><span className="text-text-secondary">Conductor</span>
      {active?<div className={fieldClass}>{active.display_name||"Conductor"}</div>:<select aria-label="Seleccionar conductor" className={fieldClass} value={selected?.id??""} disabled={locked} onChange={e=>selectTopup(e.target.value)}>
       <option value="">Seleccionar conductor</option>
       {eligibleRows.map(t=><option key={t.id} value={t.id}>{t.display_name||"Conductor"} · {cup(t.eligible)} · {new Date(t.confirmed_at).toLocaleDateString("es-CU")}{eligibleRows.some(other=>other.id!==t.id&&other.user_id===t.user_id&&Number(other.eligible)===Number(t.eligible)&&new Date(other.confirmed_at).toLocaleDateString("es-CU")===new Date(t.confirmed_at).toLocaleDateString("es-CU"))?" · "+t.id.slice(-6):""}</option>)}
      </select>}
     </label>
     {!active&&(rows.length>50||topupOffset>0||search!=="")&&<div className="flex flex-wrap gap-2 items-center">
      <input aria-label="Filtrar conductores" placeholder="Buscar por nombre" className="min-w-0 flex-1 rounded-md border border-border-default bg-surface-3 px-3 py-2 text-sm" maxLength={100} disabled={locked} value={searchInput} onChange={e=>setSearchInput(e.target.value)} onKeyDown={e=>{if(e.key==="Enter"){e.preventDefault();searchNow();}}}/>
      <Button size="sm" variant="outline" disabled={locked} onClick={searchNow}>Buscar</Button>
      {topupOffset>0&&<Button size="sm" variant="ghost" disabled={locked} onClick={()=>{reset();setTopupOffset(n=>Math.max(0,n-50));}}>Anterior</Button>}
      {rows.length>50&&<Button size="sm" variant="ghost" disabled={locked} onClick={()=>{reset();setTopupOffset(n=>n+50);}}>Más conductores</Button>}
     </div>}
     <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
      <div className="space-y-1"><p className="text-sm text-text-secondary">{active?(active.status==="requested"?"Importe solicitado":"Importe reservado"):"Saldo disponible para devolución"}</p><p className="text-xl font-semibold tabular-nums">{active?cup(active.amount):selected?cup(selected.eligible):"—"}</p></div>
      <label className="block space-y-1 text-sm"><span className="text-text-secondary">Importe a devolver (CUP)</span><input className={fieldClass} type="number" min=".01" step=".01" value={amount} disabled={locked||!selected} max={selected?Number(selected.eligible):undefined} onChange={e=>setAmount(e.target.value)}/></label>
     </div>
     <label className="block space-y-1 text-sm"><span className="text-text-secondary">Motivo</span><input className={fieldClass} maxLength={500} disabled={locked} value={reason} onChange={e=>setReason(e.target.value)}/></label>
     <label className="block space-y-1 text-sm"><span className="text-text-secondary">Referencia de transferencia</span><input className={fieldClass} placeholder="Número de operación bancaria" maxLength={120} disabled={!paying||busy||warning} value={reference} onChange={e=>setReference(e.target.value)}/></label>
     {duplicatePending&&<p className="text-xs text-text-secondary">Ya existe una solicitud para esta recarga. Retómala desde el historial.</p>}
     {warning?<Button className="w-full min-h-11" variant="outline" disabled={busy||data.isFetching} onClick={()=>{setHistoryOpen(true);void data.refetch();}}>Consultar historial</Button>:paying?<Button className="w-full min-h-11" disabled={busy||!reference.trim()} onClick={()=>{if(window.confirm("¿Confirmas que ya realizaste la transferencia bancaria por "+cup(active!.amount)+"?"))finish.mutate("confirm_paid");}}>Registrar devolución</Button>:<Button className="w-full min-h-11" disabled={busy||!reason.trim()||(!preparing&&(!selected||duplicatePending||!validAmount(amount,Number(selected.eligible))))} onClick={()=>{if(window.confirm("¿Confirmas que el conductor solicitó la devolución y que comprobaste el pago original? Se reservarán los fondos, sin transferir dinero."))prepare.mutate();}}> {busy?"Procesando…":"Preparar devolución"}</Button>}
     {!paying&&!warning&&<p className="text-xs text-text-secondary">Primero reserva el saldo. Luego realiza la transferencia e introduce su referencia.</p>}
     {paying&&<p className="text-xs text-text-secondary">Registra el pago únicamente después de verificar la transferencia en el banco.</p>}
     {active&&!warning&&<Button variant="ghost" size="sm" disabled={busy} onClick={()=>{if(window.confirm(paying?"¿Confirmas, después de consultar el banco, que NO se realizó ninguna transferencia?":"¿Cancelar esta solicitud y liberar los fondos reservados?"))finish.mutate(paying?"reconcile_not_sent":"cancel");}}>{paying?"No se realizó la transferencia":"Cancelar devolución"}</Button>}
     {warning&&<Button variant="ghost" size="sm" disabled={busy||data.isFetching} onClick={()=>{if(window.confirm("¿Revisaste el historial? Si existe una solicitud pendiente, retómala desde allí. No repitas una transferencia.")){reset();setMessage("");}}}>Cerrar formulario</Button>}
    </div>}
    <div className="border-t border-border-default pt-3">
     <Button variant="ghost" size="sm" className="w-full justify-start gap-2" aria-expanded={historyOpen} onClick={()=>setHistoryOpen(v=>!v)}><History aria-hidden="true" className="h-4 w-4"/> Historial de devoluciones{pendingCount>0?" · "+pendingCount+" pendientes":""}</Button>
     {historyOpen&&<div className="space-y-2 pt-2">
      <div className="flex justify-end"><Button variant="ghost" size="sm" disabled={busy||data.isFetching} onClick={()=>void data.refetch()}>Actualizar historial</Button></div>
      {history.slice(0,50).map(r=><article key={r.id} className="rounded-lg border border-border-default p-3 space-y-2 text-sm">
       <div className="flex flex-wrap justify-between gap-2"><span className="font-medium">{r.display_name||"Conductor"} · {cup(r.amount)}</span><span>{statusText(r.status)}</span></div>
       <p className="text-xs text-text-secondary">{date(r.created_at)} · {r.reason}</p>
       {r.status==="paid"&&<RefundHistoryAmounts realBefore={r.real_before} realAfter={r.real_after} promotionalAfter={r.promotional_after} netAfter={r.net_after} amount={r.amount}/>}
       {r.payment_reference&&<p className="break-all">Referencia: {r.payment_reference}</p>}
       {canManage&&["requested","reserved","paying"].includes(r.status)&&<Button size="sm" variant="outline" disabled={busy||!!active&&!warning&&active.id!==r.id} onClick={()=>resume(r)}>Continuar devolución</Button>}
       {r.status==="paid"&&r.payment_reference&&r.ledger_transaction_id&&<Button size="sm" variant="outline" onClick={()=>downloadReceipt(r)}>Descargar constancia</Button>}
       <details><summary className="cursor-pointer text-xs text-text-secondary">Detalles de auditoría</summary><p className="text-xs break-words">{r.evidence_note}</p>{(r.events??[]).map(e=><p key={e.id} className="text-xs break-words">{date(e.created_at)} · {statusText(e.to_status)} · {e.note}</p>)}</details>
      </article>)}
      {history.length===0&&<p className="text-sm text-text-secondary">No hay devoluciones registradas.</p>}
      <div className="flex gap-2">{refundOffset>0&&<Button size="sm" variant="ghost" disabled={busy} onClick={()=>setRefundOffset(n=>Math.max(0,n-50))}>Anterior</Button>}{history.length>50&&<Button size="sm" variant="ghost" disabled={busy} onClick={()=>setRefundOffset(n=>n+50)}>Siguiente</Button>}</div>
     </div>}
    </div>
   </>}
  </div>}
  </DialogContent>
 </Dialog>;
}
