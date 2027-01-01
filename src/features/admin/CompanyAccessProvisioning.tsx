import { useState } from "react";
import { Eye, Link2, ShieldCheck } from "lucide-react";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { useProjectPermissions } from "@/hooks/useProjects";
import { getSupabaseClient } from "@/lib/supabase";
import { useSupabaseAuth } from "@/lib/supabase-auth";
import { portalAccessReady, invitationId, TUKTUK_PRODUCTION_REF } from "@/features/empresas-candidate/portal-model";

type Status = {company_id:string; prepared:boolean; enabled:boolean; manager_email:string|null; member_active:boolean};
export function companyProvisioningEnabled(env:Record<string,unknown>,origin:string) {
 const ref=env.VITE_EMPRESAS_ACCESS_PILOT_PROJECT_REF;
 return env.VITE_EMPRESAS_ACCESS_PROVISIONING_ENABLED==="true" && origin==="https://admin.vrixora.com" &&
 ref===TUKTUK_PRODUCTION_REF && env.VITE_SUPABASE_URL==="https://"+ref+".supabase.co";
}
const emailOK=(email:string)=>email.length<=320 && /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email);
const statusOK=(s:unknown):s is Status=>{
 if(!s||typeof s!=="object")return false;
 const v=s as Partial<Status>;
 return typeof v.company_id==="string"&&!!invitationId(v.company_id)&&typeof v.prepared==="boolean"&&typeof v.enabled==="boolean"&&typeof v.member_active==="boolean"&&(v.manager_email===null||typeof v.manager_email==="string");
};
export default function CompanyAccessProvisioning({projectId,companyId,onUpdated}:{projectId:string;companyId:string;onUpdated?:()=>Promise<unknown>}){
 if(typeof window==="undefined"||!invitationId(companyId)||!companyProvisioningEnabled(import.meta.env,window.location.origin))return null;
 return <AuthorizedProvisioning key={projectId+":"+companyId} projectId={projectId} companyId={companyId} onUpdated={onUpdated}/>;
}
function AuthorizedProvisioning({projectId,companyId,onUpdated}:{projectId:string;companyId:string;onUpdated?:()=>Promise<unknown>}){
 const {user}=useSupabaseAuth();
 const {data:permissions=[]}=useProjectPermissions(projectId);
 if(!user||!permissions.includes("members.manage"))return null;
 return <ProvisioningPanel key={projectId+":"+companyId+":"+user.id} projectId={projectId} companyId={companyId} actorId={user.id} onUpdated={onUpdated}/>;
}
function ProvisioningPanel({projectId,companyId,actorId,onUpdated}:{projectId:string;companyId:string;actorId:string;onUpdated?:()=>Promise<unknown>}){
 const [open,setOpen]=useState(false),[checked,setChecked]=useState(false),[status,setStatus]=useState<Status|null>(null);
 const [email,setEmail]=useState(""),[link,setLink]=useState(""),[busy,setBusy]=useState(false),[error,setError]=useState(""),[confirm,setConfirm]=useState(false);
 const env=import.meta.env;
 const portalReady=!!status&&portalAccessReady(env,window.location.origin,status.company_id);
 async function rpc(name:string,args:Record<string,unknown>){
  const client=getSupabaseClient(),{data,error}=await client.auth.getUser();
  if(error||data.user?.id!==actorId||!data.user.email_confirmed_at||data.user.is_anonymous)throw new Error("AUTH");
  const result=await client.rpc(name,args);if(result.error)throw new Error(String(result.error.message||"RPC"));
  return result.data as unknown;
 }
 async function refresh(){
  const result=await rpc("tuktuk_company_print_market_pilot_status",{p_project:projectId});
  if(!statusOK(result)||result.company_id!==companyId)throw new Error("PILOT_CONTRACT_CONFLICT");
  setStatus(result);setChecked(true);
 }
 async function perform(action:()=>Promise<void>){
  if(busy)return;
  setBusy(true);setError("");
  try{await action()}catch(e){setChecked(false);setStatus(null);setLink("");
   const message=e instanceof Error?e.message:"";
   setError(message.includes("PILOT_MANAGER_IDENTITY_INVALID")?"El correo debe corresponder a una cuenta existente, confirmada y sin permisos internos.":message.includes("PILOT_CONTRACT_CONFLICT")?"Hay un contrato distinto o duplicado. No se modificó.":"No se pudo verificar la operación. Comprueba permisos y disponibilidad.")}
  finally{setBusy(false)}
 }
 function clear(){setOpen(false);setChecked(false);setStatus(null);setEmail("");setLink("");setConfirm(false);setError("");}
 return <section className="mb-2 rounded-xl border bg-card p-3 sm:p-4" aria-label="Acceso privado empresarial">
  <div className="flex items-center justify-between gap-2"><div className="flex items-center gap-2"><ShieldCheck className="size-5 text-muted-foreground"/><strong className="text-sm">Print Market · Acceso privado</strong></div><Button variant="outline" size="sm" disabled={busy} onClick={()=>{if(open){clear();return}setOpen(true);void perform(refresh)}}><Eye className="size-4"/>{open?"Cerrar":"Gestionar acceso"}</Button></div>
  {open&&<div className="mt-3 space-y-3 border-t pt-3 text-sm">
   {error&&<p role="alert" className="text-destructive">{error}</p>}
   {!checked?<Button variant="outline" size="sm" disabled={busy} onClick={()=>void perform(refresh)}>Comprobar acceso</Button>:<>
    <p className="font-medium">{status?.enabled?"Piloto habilitado":status?.prepared?"Preparado · acceso deshabilitado":"Sin acceso preparado"}</p>
    {!status?.prepared&&<form className="space-y-2" onSubmit={e=>{e.preventDefault();void perform(async()=>{if(!emailOK(email.trim()))throw new Error("PILOT_MANAGER_IDENTITY_INVALID");const r=await rpc("tuktuk_company_prepare_print_market",{p_project:projectId,p_manager_email:email.trim()});if(r!==companyId)throw new Error("PREPARE");setEmail("");await refresh();await onUpdated?.()})}}>
     <label htmlFor="empresa-manager-email" className="block text-muted-foreground">Correo del gestor existente (contrato Print Market: 2,50 USD/entrega, 15 %, apoyo diario 3.000 CUP)</label>
     <div className="flex flex-wrap items-center gap-2"><Input id="empresa-manager-email" type="email" required maxLength={320} autoComplete="off" value={email} onChange={e=>setEmail(e.target.value)} className="max-w-md" disabled={busy}/><Button type="submit" disabled={busy||!emailOK(email.trim())}>Preparar acceso</Button></div>
    </form>}
    {status?.prepared&&<><p>Gestor: <span className="font-medium">{status.manager_email||"No disponible"}</span></p><p>{status.member_active?"Acceso reclamado":"Pendiente de reclamación"}</p>
     <div className="flex flex-wrap gap-2">
      {!status.member_active&&<Button variant="outline" disabled={busy} onClick={()=>void perform(async()=>{setLink("");const r=await rpc("tuktuk_company_issue_print_market_invite",{p_company:status.company_id});if(typeof r!=="string"||!invitationId(r))throw new Error("INVITE");setLink("https://admin.vrixora.com/empresas#invitacion="+encodeURIComponent(r));await refresh()})}><Link2 className="size-4"/>Generar enlace privado (48 h)</Button>}
      {status.enabled&&<Button variant="outline" disabled={busy} onClick={()=>void perform(async()=>{setLink("");const r=await rpc("tuktuk_company_set_access_pilot_enabled",{p_company:status.company_id,p_enabled:false});if(r!==false)throw new Error("DISABLE");await refresh();await onUpdated?.()})}>Deshabilitar acceso</Button>}
     </div>
     {link&&<div className="space-y-1"><label htmlFor="empresa-private-link">Enlace privado de un solo uso. No se ha enviado.</label><Input id="empresa-private-link" readOnly value={link} className="max-w-2xl" onFocus={e=>e.target.select()}/></div>}
     {!status.enabled&&(portalReady?<div className="space-y-2"><label className="flex items-center gap-2"><input type="checkbox" checked={confirm} onChange={e=>setConfirm(e.target.checked)}/> Confirmo habilitar solo el acceso visual privado</label><Button disabled={busy||!confirm} onClick={()=>void perform(async()=>{const r=await rpc("tuktuk_company_set_access_pilot_enabled",{p_company:status.company_id,p_enabled:true});if(r!==true)throw new Error("ENABLE");setConfirm(false);await refresh();await onUpdated?.()})}>Habilitar acceso</Button></div>:<p className="text-muted-foreground">El acceso permanece deshabilitado hasta configurar y comprobar el portal de esta empresa.</p>)}
    </>}
   </>}
   <p className="text-xs text-muted-foreground">No envía correos, no publica carreras ni cobra. El enlace reemplaza cualquier enlace pendiente anterior; compártelo únicamente con el gestor autorizado.</p>
  </div>}
 </section>
}
