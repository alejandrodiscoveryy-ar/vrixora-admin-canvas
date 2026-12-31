import { useState } from "react";
import { Building2, Pencil } from "lucide-react";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { invitationId } from "@/features/empresas-candidate/portal-model";
const EMAIL=(v:string)=>v.length<=320&&/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(v);
const PHONE=(v:string)=>/^\+[0-9]{8,15}$/.test(v);
type Contact={company_id:string;version:number;email:string;whatsapp:string};
export function parseCompanyContact(value:unknown):Contact|null{
 if(value===null)return null;
 if(typeof value!=="object"||!value)throw Error("CONTACT");
 const c=value as Partial<Contact>;
 if(typeof c.company_id!=="string"||!invitationId(c.company_id)||typeof c.version!=="number"||!Number.isInteger(c.version)||c.version<1||
 typeof c.email!=="string"||!EMAIL(c.email)||typeof c.whatsapp!=="string"||!PHONE(c.whatsapp))throw Error("CONTACT");
 return {company_id:c.company_id,version:c.version,email:c.email,whatsapp:c.whatsapp};
}
export function CompanyContactPanel({projectId,rpc}:{projectId:string;rpc:(name:string,args:Record<string,unknown>)=>Promise<unknown>}){
 const [open,setOpen]=useState(false),[loaded,setLoaded]=useState(false),[busy,setBusy]=useState(false);
 const [email,setEmail]=useState(""),[whatsapp,setWhatsapp]=useState(""),[saved,setSaved]=useState<Contact|null>(null),[status,setStatus]=useState("");
 function apply(value:unknown){const c=parseCompanyContact(value);setSaved(c);setEmail(c?.email??"");setWhatsapp(c?.whatsapp??"");setLoaded(true);return c;}
 async function load(){setBusy(true);setStatus("");try{apply(await rpc("admin_tuktuk_company_print_market_contact_get",{p_project:projectId}));}catch{setLoaded(false);setStatus("No se pudo consultar la ficha privada. Verifica conexión y permisos.");}finally{setBusy(false)}}
 async function submit(){if(!EMAIL(email.trim())||!PHONE(whatsapp.trim())||busy)return;setBusy(true);setStatus("");try{
  const e=email.trim().toLowerCase(),w=whatsapp.trim();
  const response=parseCompanyContact(await rpc("admin_tuktuk_company_print_market_contact_save",{p_project:projectId,p_email:e,p_whatsapp:w}));
  const readback=parseCompanyContact(await rpc("admin_tuktuk_company_print_market_contact_get",{p_project:projectId}));
  if(!response||!readback||response.company_id!==readback.company_id||response.version!==readback.version||readback.email!==e||readback.whatsapp!==w)throw Error("VERIFY");
  apply(readback);setStatus("Datos guardados y comprobados. No se ha cambiado el acceso.");
 }catch{setStatus("No se pudo confirmar el guardado. Consulta de nuevo antes de reintentar.");setLoaded(false)}finally{setBusy(false)}}
 return <section aria-label="Ficha comercial privada" className="mb-2 rounded-xl border bg-card p-3">
 <div className="flex flex-wrap items-center justify-between gap-2"><div className="flex items-center gap-2"><Building2 className="size-5 text-muted-foreground"/><strong className="text-sm">Print Market</strong></div>
 <Button variant="outline" size="sm" disabled={busy} onClick={()=>{if(open){setOpen(false);setLoaded(false);setSaved(null);setEmail("");setWhatsapp("");setStatus("");return}setOpen(true);void load()}}>{open?"Cerrar":<><Pencil className="size-4"/>Editar datos</>}</Button></div>
 {open&&<div className="mt-3 space-y-2 border-t pt-3 text-sm">
 {status&&<p role="status">{status}</p>}
 {!loaded?<Button size="sm" variant="outline" disabled={busy} onClick={()=>void load()}>Consultar ficha</Button>:<form className="grid gap-2 sm:grid-cols-2" onSubmit={e=>{e.preventDefault();void submit()}}>
 <p className="text-muted-foreground sm:col-span-2">{saved?"Contacto comercial registrado.":"Sin contacto registrado. Al guardar se crea la ficha comercial si no existe."}</p>
 <label>Correo comercial<Input type="email" required autoComplete="off" value={email} maxLength={320} disabled={busy} onChange={e=>setEmail(e.target.value)}/></label>
 <label>WhatsApp comercial (internacional)<Input type="tel" required autoComplete="off" value={whatsapp} maxLength={16} disabled={busy} onChange={e=>setWhatsapp(e.target.value)}/></label>
 <Button type="submit" size="sm" className="sm:col-span-2 sm:justify-self-end" disabled={busy||!EMAIL(email.trim())||!PHONE(whatsapp.trim())}>Guardar datos privados</Button>
 </form>}
 <p className="text-xs text-muted-foreground">No requiere habilitar Google, crear un usuario, enviar una invitación, publicar servicios ni realizar cobros.</p>
 </div>}
 </section>;
}
