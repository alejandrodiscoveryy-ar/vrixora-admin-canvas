import { ArrowLeftRight } from "lucide-react";
import { useEffect, useRef, useState } from "react";
import { useQuery } from "@tanstack/react-query";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle, DialogTrigger } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { getSupabaseClient } from "@/lib/supabase";

type Wallet = { userId: string; driverDisplayName: string };
type Preview = { source_driver_id: string; destination_driver_id: string; source_label: string; destination_label: string; transferable_paid_cup: number; destination_active: boolean };
type Stage = "lookup" | "record" | "transfer";
const refPattern = /^[A-Z0-9][A-Z0-9_-]{7,63}$/;
const cup = (value:number) => new Intl.NumberFormat("es-CU").format(value) + " CUP";
const empty = { source: "", destination: "", sourceSearch: "", destinationSearch: "", proof: "", reason: "", amount: "" };
type Form = typeof empty;
async function rpc(name:string, args:Record<string, string|number>) {
 const {data,error} = await getSupabaseClient().rpc(name,args);
 if(error) throw error;
 return data;
}
function Picker({label, query, selected, excluded, wallets, search, choose}:{
 label:string; query:string; selected:string; excluded:string; wallets:Wallet[]; search:(q:string)=>void; choose:(id:string)=>void;
}) {
 const key=query.trim().toLocaleLowerCase();
 const value=wallets.find((wallet)=>wallet.userId===selected);
 const hits=key ? wallets.filter((wallet)=>wallet.userId!==excluded && (wallet.driverDisplayName?.toLocaleLowerCase().includes(key)||wallet.userId.toLowerCase().includes(key))).slice(0,12):[];
 return <fieldset className="min-w-0 space-y-2"><legend>{label}</legend>
 {value ? <div className="break-all"><strong>{value.driverDisplayName || "Sin nombre"}</strong><div>ID: {value.userId}</div><Button variant="ghost" type="button" onClick={()=>choose("")}>Cambiar {label.toLowerCase()}</Button></div>
 : <><Input className="admin-compact-search" placeholder="Buscar nombre o ID" aria-label={`Buscar ${label.toLowerCase()} por nombre o ID`} value={query} onChange={(e)=>search(e.target.value)}/>
 <ul>{hits.map((wallet)=><li key={wallet.userId}><button className="w-full break-all rounded border p-2 text-left" type="button" onClick={()=>choose(wallet.userId)}>{wallet.driverDisplayName || "Sin nombre"} · {wallet.userId}</button></li>)}</ul>
 {key && !hits.length && <div>No hay coincidencias.</div>}</>}
 </fieldset>;
}
export default function MarketplaceBalanceTransferPanel({projectId, canManage, wallets, onTransferred, compact=false}:{
 projectId:string; canManage:boolean; wallets:Wallet[]; onTransferred:()=>void; compact?:boolean;
}) {
 const readiness=useQuery({
  queryKey:["marketplace-real-balance-transfer-ready",projectId], enabled:canManage,
  retry:false, queryFn:()=>rpc("admin_marketplace_real_balance_transfer_ready",{p_project_id:projectId}),
 });
 const [open,setOpen]=useState(false), [form,setForm]=useState<Form>(empty), [preview,setPreview]=useState<Preview|null>(null);
 const [stage,setStage]=useState<Stage|null>(null), [review,setReview]=useState(false), [sameOwner,setSameOwner]=useState(false);
 const [notice,setNotice]=useState(""), [folio,setFolio]=useState(""), [uncertain,setUncertain]=useState(false), [conflict,setConflict]=useState(false);
 const lock=useRef(false);
 const active=canManage && readiness.isSuccess && !readiness.isError && readiness.data===true;
 useEffect(()=>{ if(!active) setOpen(false); },[active]);
 const pair={p_project_id:projectId,p_source_driver_id:form.source,p_destination_driver_id:form.destination};
 const pairValid=!!form.source && !!form.destination && form.source!==form.destination;
 const ref=form.proof.trim().toUpperCase(), reason=form.reason.trim();
 const amount=Number(form.amount.replace(",","."));
 const validAmount=/^\d+(?:[.,]\d{1,2})?$/.test(form.amount) && Number.isFinite(amount) && amount>0 && amount<=1_000_000 && !!preview && amount<=preview.transferable_paid_cup;
 const proofValid=refPattern.test(ref);
 const validTransfer=preview?.destination_active && validAmount && proofValid && reason.length>=8 && reason.length<=300;
 const patch=(next:Partial<Form>)=>{
  setForm((f)=>({...f,...next})); setReview(false); setNotice("");
  if("source" in next || "destination" in next){setPreview(null);setSameOwner(false);}
 };
 async function run(action:Stage) {
  if(!active||lock.current||!pairValid||folio) return;
  if(action==="record"&&(!preview?.destination_active||!proofValid||!sameOwner)) return;
  if(action==="transfer"&&(!validTransfer||!review)) return;
  lock.current=true; setStage(action); setNotice("");
  let sent=false;
  try {
   if(action==="lookup"){
    const p=await rpc("admin_preview_marketplace_real_balance_transfer",pair) as Preview;
    if(p?.source_driver_id!==form.source || p?.destination_driver_id!==form.destination || !Number.isFinite(Number(p.transferable_paid_cup)) || p.transferable_paid_cup<0 || typeof p.destination_active!=="boolean") throw new Error("preview");
    setPreview({...p,transferable_paid_cup:Number(p.transferable_paid_cup)});
   } else if(action==="record"){
    await rpc("admin_record_marketplace_wallet_identity_verification",{...pair,p_identity_verification_ref:ref});
    setNotice("Verificación registrada. Si eres propietario del proyecto, puedes completar el traslado. Otro administrador autorizado debe ejecutarlo si no eres propietario.");
   } else {
    // No personal data or amounts are stored. A retry reuses this operation key.
    const storageKey=`marketplace-wallet-transfer:${projectId}:${ref}`;
    const old=localStorage.getItem(storageKey);
    const key=old||crypto.randomUUID();
    if(!old) localStorage.setItem(storageKey,key);
    sent=true;
    const result=await rpc("admin_transfer_marketplace_real_balance",{
     ...pair,p_amount_cup:amount,p_identity_verification_ref:ref,p_reason:reason,p_idempotency_key:key,
    });
    if(result?.status!=="completed"||typeof result?.id!=="string"||result.source_driver_id!==form.source||result.destination_driver_id!==form.destination||Number(result.amount_cup)!==amount) throw new Error("receipt");
    setFolio(result.id); setUncertain(false); onTransferred();
   }
  } catch (error) {
   const msg=(error as {message?:string})?.message||"";
   if(action==="lookup"){setPreview(null);setNotice("No se pudieron verificar estas cuentas. No se movió saldo.");}
   else if(action==="record")setNotice("No pude confirmar el registro. Comprueba la referencia antes de volver a registrarla.");
   else if(sent && /^WALLET_TRANSFER_(VERIFICATION_CONSUMED|IDEMPOTENCY_CONFLICT)$/.test(msg)){setUncertain(false);setConflict(true);setNotice("Esta referencia ya está vinculada a otro resultado. Concilia por la referencia o el folio. No crees otra operación.");}
   else if(sent && /^WALLET_TRANSFER_(INSUFFICIENT_PAID_FUNDS|VERIFICATION_REQUIRED|DESTINATION_INACTIVE|INVALID_REQUEST|DISABLED|ACCOUNT_NOT_FOUND)$/.test(msg)){setUncertain(false);setReview(false);setNotice("El servidor rechazó el traslado. Comprueba el saldo y la referencia de verificación registrada; los administradores que no son propietarios necesitan una segunda persona.");}
   else if(sent){setUncertain(true);setNotice("El resultado no está confirmado. Reintenta esta misma solicitud sin cambiar datos ni abrir otra.");}
   else setNotice("No se pudo conservar la referencia del intento. No se envió el traslado.");
  } finally { lock.current=false;setStage(null); }
 }
 if(!active) return null;
 return <Dialog open={open} onOpenChange={(next)=>{if(!next&&(stage||uncertain))return;setOpen(next);if(!next){setConflict(false);setForm(empty);setPreview(null);setNotice("");setFolio("");setReview(false);setSameOwner(false);}}}>
 <DialogTrigger asChild><Button type="button" size="sm" variant="outline" aria-label="Trasladar saldo por cambio de cuenta" title="Trasladar saldo por cambio de cuenta" className={compact ? "min-h-11 min-w-11 gap-1.5 px-2 sm:min-h-9" : undefined}>{compact && <ArrowLeftRight className="size-4" aria-hidden="true"/>}<span className={compact ? "admin-compact-control-label" : undefined}>Trasladar saldo por cambio de cuenta</span></Button></DialogTrigger>
 <DialogContent className="max-h-[90vh] max-w-2xl overflow-y-auto">
 <DialogHeader><DialogTitle>Trasladar saldo por cambio de cuenta</DialogTitle><DialogDescription>Solo entre cuentas verificadas de la misma persona. No incluye saldo promocional, crédito ni fondos reservados.</DialogDescription></DialogHeader>
 {folio?<p role="status" className="break-all">Traslado confirmado: {cup(amount)}. Folio común: <strong>{folio}</strong></p>:conflict?null:<>
 <fieldset disabled={!!stage || uncertain || review} className="space-y-3">
 <div className="grid gap-3 sm:grid-cols-2">
 <Picker label="Cuenta anterior" wallets={wallets} query={form.sourceSearch} selected={form.source} excluded={form.destination} search={(sourceSearch)=>patch({sourceSearch})} choose={(source)=>patch({source})}/>
 <Picker label="Cuenta nueva" wallets={wallets} query={form.destinationSearch} selected={form.destination} excluded={form.source} search={(destinationSearch)=>patch({destinationSearch})} choose={(destination)=>patch({destination})}/>
 </div>
 <Button type="button" variant="outline" disabled={!pairValid} onClick={()=>void run("lookup")}>Revisar cuentas y saldo</Button>
 {preview&&<div className="space-y-2 rounded border p-3">
 <div className="break-all">Origen: {preview.source_label} · {preview.source_driver_id}</div>
 <div className="break-all">Destino: {preview.destination_label} · {preview.destination_driver_id}</div>
 <div>Saldo pagado transferible: <strong>{cup(preview.transferable_paid_cup)}</strong></div>
 {!preview.destination_active?<p>La cuenta nueva no está activa. No se puede trasladar saldo.</p>:<>
 <label className="block">Referencia interna de verificación<Input value={form.proof} maxLength={64} autoComplete="off" onChange={(e)=>patch({proof:e.target.value})}/></label>
 <p>No ingreses documentos ni otros datos personales. Guarda la evidencia por el canal interno autorizado.</p>
 <label className="flex gap-2"><input type="checkbox" checked={sameOwner} onChange={(e)=>setSameOwner(e.target.checked)}/>Verifiqué que las dos cuentas pertenecen al mismo conductor.</label>
 <Button type="button" variant="outline" disabled={!proofValid||!sameOwner} onClick={()=>void run("record")}>Registrar verificación</Button>
 <label className="block">Importe (CUP)<Input inputMode="decimal" value={form.amount} onChange={(e)=>patch({amount:e.target.value})}/></label>
 <label className="block">Motivo del cambio<Input value={form.reason} maxLength={300} onChange={(e)=>patch({reason:e.target.value})}/></label>
 <Button type="button" disabled={!validTransfer} onClick={()=>setReview(true)}>Revisar traslado</Button>
 </>}
 </div>}
 </fieldset>
 {review&&preview&&<section className="space-y-2 rounded border p-3" aria-label="Confirmación de traslado">
 <p className="break-all">Trasladar <strong>{cup(amount)}</strong> de {preview.source_label} ({preview.source_driver_id}) a {preview.destination_label} ({preview.destination_driver_id}).</p>
 <p className="break-all">Referencia: {ref}. Motivo: {reason}.</p>
 <Button type="button" disabled={!!stage} onClick={()=>void run("transfer")}>{uncertain?"Reintentar el mismo traslado":"Confirmar traslado"}</Button>
 {!uncertain&&<Button type="button" variant="ghost" disabled={!!stage} onClick={()=>setReview(false)}>Volver a revisar</Button>}
 </section>}
 </>}
 {stage&&<p role="status">Consultando el servidor…</p>}
 {notice&&<p role="status">{notice}</p>}
 </DialogContent></Dialog>;
}
