import {createContext,useContext,useEffect,useRef,useState,type ReactNode,type FormEvent} from "react";
import {ChevronDown,Pencil,ShieldCheck} from "lucide-react";
import {Button} from "@/components/ui/button";
import {Input} from "@/components/ui/input";
import {invitationId} from "@/features/empresas-candidate/portal-model";

type RPC=(name:string,args:Record<string,unknown>)=>Promise<unknown>;
type Contact={company_id:string;version:number;email:string;whatsapp:string};
type Access={prepared:true;enabled:boolean;manager_email:string;member_active:boolean};
type ManualTerms={version:number;driver_usd_cents:number;agency_usd_cents:number;helper_cup_cents:number};
type Profile={company_id:string;name:string;contract_version:number;contact:Contact|null;manual_terms:ManualTerms|null;access:Access|null};
type Company={id:string;name:string;manual:boolean};
type Agreement={usd_cents:number;commission_bps:number;helper_cup_cents:number;version:number|null;name:string};
type Props={projectId:string;company:Company;rpc:RPC;onUpdated?:()=>Promise<void>};
const rec=(x:unknown):x is Record<string,unknown>=>!!x&&typeof x==="object"&&!Array.isArray(x);
const int=(x:unknown):x is number=>typeof x==="number"&&Number.isSafeInteger(x)&&x>=0;
const emailOK=(s:string)=>s.length<=320&&/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(s);
const phoneOK=(s:string)=>/^\+[0-9]{8,15}$/.test(s);
const cents=(s:string)=>/^\d+(?:[.,]\d{1,2})?$/.test(s.trim())?Math.round(Number(s.trim().replace(",","."))*100):NaN;
const money=(v:number,currency:string)=>(v/100).toLocaleString("es-CU",{minimumFractionDigits:2,maximumFractionDigits:2})+" "+currency;
function parseContact(x:unknown,id:string):Contact|null{
 if(x===null)return null;
 if(!rec(x)||x.company_id!==id||!int(x.version)||x.version<1||typeof x.email!=="string"||!emailOK(x.email)||typeof x.whatsapp!=="string"||!phoneOK(x.whatsapp))throw Error("CONTACT");
 return {company_id:id,version:x.version,email:x.email,whatsapp:x.whatsapp};
}
export function parseCompanyProfile(x:unknown,id:string):Profile{
 if(!rec(x)||x.company_id!==id||!invitationId(id)||typeof x.name!=="string"||!x.name.trim()||!int(x.contract_version)||x.contract_version<1)throw Error("PROFILE");
 let access:Access|null=null,manual:ManualTerms|null=null;
 if(x.access!==null){const a=x.access;if(!rec(a)||a.prepared!==true||typeof a.enabled!=="boolean"||typeof a.member_active!=="boolean"||typeof a.manager_email!=="string"||!emailOK(a.manager_email))throw Error("ACCESS");access={prepared:true,enabled:a.enabled,manager_email:a.manager_email,member_active:a.member_active}}
 if(x.manual_terms!==null){const m=x.manual_terms;if(!rec(m)||!int(m.version)||m.version<1||!int(m.driver_usd_cents)||m.driver_usd_cents<1||!int(m.agency_usd_cents)||!int(m.helper_cup_cents))throw Error("TERMS");manual={version:m.version,driver_usd_cents:m.driver_usd_cents,agency_usd_cents:m.agency_usd_cents,helper_cup_cents:m.helper_cup_cents}}
 return {company_id:id,name:x.name,contract_version:x.contract_version,contact:parseContact(x.contact,id),manual_terms:manual,access};
}
function missing(e:unknown){return e instanceof Error&&["PGRST202","42883"].includes(e.message)}
function useProfile({projectId,company,rpc}:Props,skip=false){
 const [profile,setProfile]=useState<Profile|null>(null),[contact,setContact]=useState<Contact|null>(null),[ready,setReady]=useState(false),[error,setError]=useState("");
 const generation=useRef(0),rpcRef=useRef(rpc);rpcRef.current=rpc;
 async function read(){const raw=await rpcRef.current("admin_tuktuk_company_profile_v2",{p_project:projectId,p_company:company.id});return parseCompanyProfile(raw,company.id)}
 async function refresh(g=generation.current){
  try{const p=await read();if(g!==generation.current)return null;setProfile(p);setContact(p.contact);setReady(true);setError("");return p}
  catch(e){
   if(!missing(e)){if(g===generation.current){setProfile(null);setContact(null);setReady(false);setError("No se pudo consultar la ficha privada.")}throw e}
   // Existing authenticated generic contact API, even before the profile migration.
   try{const c=parseContact(await rpcRef.current("tuktuk_company_contact_get",{p_company:company.id}),company.id);
    if(g===generation.current){setProfile(null);setContact(c);setReady(true);setError("")}return null
   }catch(err){if(g===generation.current){setReady(false);setContact(null);setError("No se pudo consultar el contacto privado.")}throw err}
  }
 }
 useEffect(()=>{if(skip)return;const g=++generation.current;setProfile(null);setContact(null);setReady(false);void refresh(g).catch(()=>{});return()=>{++generation.current}},[projectId,company.id,skip]);
 return {profile,contact,ready,error,refresh,generation};
}
const ProfileContext=createContext<ReturnType<typeof useProfile>|null>(null);
export function CompanyProfileProvider(props:Props&{children:ReactNode}){
 const state=useProfile(props);
 return <ProfileContext.Provider value={state}>{props.children}</ProfileContext.Provider>;
}
function useSharedProfile(props:Props){
 const shared=useContext(ProfileContext),local=useProfile(props,!!shared);
 return shared??local;
}
export function CompanyProfileAccessSummary(props:Props&{expanded:boolean;onToggle:()=>void}){
 const {profile,ready,error}=useSharedProfile(props),access=profile?.access;
 const tone=access?.enabled&&access.member_active?"enabled":access?.enabled||access?"prepared":undefined;
 const state=error?"No disponible":!ready?"Consultando…":!profile?"Consultar acceso":access?.enabled?access.member_active?"Habilitado":"Habilitado · sin miembro activo":access?"Preparado · deshabilitado":"Deshabilitado";
 return <section className="company-card company-summary-access" aria-label="Acceso empresarial"><h3>Acceso empresarial</h3><div className="company-access-status"><span className="company-muted">Estado</span><strong data-access-tone={tone}>{state}</strong></div>{access?.manager_email&&<div className="company-access-manager"><small className="company-muted">Responsable autorizado</small><b>{access.manager_email}</b></div>}<Button type="button" size="sm" variant="outline" className="company-access-toggle" aria-expanded={props.expanded} aria-controls="company-summary-access-detail" onClick={props.onToggle}><ShieldCheck/>{props.expanded?"Ocultar acceso":"Gestionar acceso"}<ChevronDown className={props.expanded?"rotate-180":""}/></Button></section>;
}
export function CompanyProfileData({projectId,company,rpc,onUpdated,agreement,agreementCards,legacyEditor,fxRate,accessSummary}:{agreement:Agreement|null;agreementCards:ReactNode;legacyEditor?:ReactNode;fxRate?:number|null;accessSummary?:ReactNode}&Props){
 const {profile,contact,ready,error,refresh,generation}=useSharedProfile({projectId,company,rpc});
 const [edit,setEdit]=useState<"name"|"contact"|"terms"|null>(null),[busy,setBusy]=useState(false),[status,setStatus]=useState(""),[name,setName]=useState(""),[email,setEmail]=useState(""),[phone,setPhone]=useState(""),[gross,setGross]=useState(""),[bps,setBps]=useState(""),[helper,setHelper]=useState(""),[reason,setReason]=useState(""),[confirm,setConfirm]=useState(false);
 const key=useRef<string|null>(null);
 const currentName=profile?.name??company.name;
 const direct=profile?.manual_terms??null;
 const manualMode=!!direct||!!profile&&!profile.access?.enabled;
 const amounts=direct?{gross:direct.driver_usd_cents+direct.agency_usd_cents,bps:Math.round(direct.agency_usd_cents*10000/(direct.driver_usd_cents+direct.agency_usd_cents)),helper:direct.helper_cup_cents}:agreement?{gross:agreement.usd_cents,bps:agreement.commission_bps,helper:agreement.helper_cup_cents}:null;
 const g=cents(gross),b=cents(bps),h=cents(helper),agency=Math.round(g*b/10000),driver=g-agency;
 const valid=Number.isSafeInteger(g)&&g>0&&g<=1000000&&Number.isSafeInteger(b)&&b>=0&&b<=10000&&Number.isSafeInteger(h)&&h>=0&&h<=100000000&&(!direct||driver>0);
 function open(which:typeof edit){setEdit(which);setStatus("");setConfirm(false);key.current=null;setName(currentName);setEmail(contact?.email??"");setPhone(contact?.whatsapp??"");setGross(String((amounts?.gross??0)/100));setBps(String((amounts?.bps??0)/100));setHelper(String((amounts?.helper??0)/100));setReason("")}
 async function save(e:FormEvent){
  e.preventDefault();if(!edit||busy||!ready)return;const n=generation.current;setBusy(true);setStatus("");
  try{
   if(edit==="name"){
    if(!profile||!name.trim()||name.trim().length>70)throw Error("FORM");
    const result=await rpc("admin_tuktuk_company_profile_rename_v2",{p_project:projectId,p_company:company.id,p_expected:profile.contract_version,p_name:name.trim()});
    if(!rec(result)||result.company_id!==company.id)throw Error("VERIFY");const next=await refresh(n);
    if(!next||next.name!==name.trim()||next.contract_version!==result.version)throw Error("VERIFY");
   }else if(edit==="contact"){
    if(!emailOK(email.trim())||!phoneOK(phone.trim()))throw Error("FORM");
    const v=profile?await rpc("admin_tuktuk_company_profile_contact_v2",{p_project:projectId,p_company:company.id,p_expected:contact?.version??0,p_email:email.trim(),p_phone:phone.trim()}):await rpc("tuktuk_company_contact_save",{p_company:company.id,p_email:email.trim(),p_whatsapp:phone.trim()});
    const saved=parseContact(v,company.id);if(!saved||saved.email!==email.trim().toLowerCase()||saved.whatsapp!==phone.trim())throw Error("VERIFY");
    await refresh(n);
    const checked=parseContact(await rpc("tuktuk_company_contact_get",{p_company:company.id}),company.id);
    if(!checked||checked.version!==saved.version||checked.email!==saved.email||checked.whatsapp!==saved.whatsapp)throw Error("VERIFY");
   }else{
    if(!profile||!amounts||!valid||!confirm||(direct&&reason.trim().length<8))throw Error("FORM");
    key.current??=crypto.randomUUID();
    if(direct){
     const result=await rpc("admin_tuktuk_company_manual_terms_v2",{p_project:projectId,p_company:company.id,p_expected:direct.version,p_key:key.current,p_driver:driver,p_agency:agency,p_helper:h,p_reason:reason.trim()});
     const next=await refresh(n);if(!rec(result)||result.company_id!==company.id||!next?.manual_terms||next.manual_terms.version!==result.version||next.manual_terms.driver_usd_cents!==driver||next.manual_terms.agency_usd_cents!==agency||next.manual_terms.helper_cup_cents!==h)throw Error("VERIFY");
    }else{
     const result=await rpc("admin_tuktuk_company_contract_terms_v2",{p_project:projectId,p_company:company.id,p_expected:profile.contract_version,p_gross:g,p_commission:b,p_helper:h});
     const next=await refresh(n);const hist=await rpc("tuktuk_company_contract_history",{p_company:company.id});
     if(!rec(result)||result.company_id!==company.id||next?.contract_version!==result.version||!Array.isArray(hist)||!rec(hist[0])||hist[0].version!==result.version||hist[0].usd_cents!==g||hist[0].commission_bps!==b||hist[0].helper_cup_cents!==h)throw Error("VERIFY");
    }
   }
   if(n===generation.current){setEdit(null);setConfirm(false);key.current=null;setStatus("Cambio guardado y comprobado.");await onUpdated?.()}
  }catch{if(n===generation.current)setStatus("No se confirmó el cambio. Revisa la ficha antes de reintentar.")}
  finally{if(n===generation.current)setBusy(false)}
 }
 const value=(label:string,text:string,editor?:"name"|"contact",tone?:"primary")=><div className="company-360-kpi" data-kpi-tone={tone}><small>{label}</small><div className="flex min-w-0 items-center justify-between gap-2"><b>{text}</b>{editor&&<Button size="icon" variant="ghost" aria-label={editor==="name"?"Editar nombre":"Editar contacto"} disabled={busy||!ready} onClick={()=>open(editor)}><Pencil/></Button>}</div></div>;
 return <><div className="company-summary-left"><section className="company-card company-summary-identity" aria-label="Datos de empresa"><h3>Datos de empresa</h3><div className="company-360-grid company-summary-contact">
 {value("Empresa",currentName,profile?"name":undefined)}{value("Correo comercial",ready?contact?.email??"Sin registrar":"Consultando…",ready?"contact":undefined)}{value("Teléfono comercial",ready?contact?.whatsapp??"Sin registrar":"Consultando…")}
 </div>{(error||status)&&<p role="status" className="company-muted mt-2">{status||error}</p>}
 {(edit==="name"||edit==="contact")&&<form onSubmit={save} className="company-360-kpi mt-2 space-y-2">
 {edit==="name"?<label>Nombre de empresa<Input aria-label="Nombre de empresa" value={name} maxLength={70} required onChange={e=>setName(e.target.value)}/></label>:<div className="grid gap-2 sm:grid-cols-2"><label>Correo comercial<Input type="email" aria-label="Correo comercial" value={email} required maxLength={320} onChange={e=>setEmail(e.target.value)}/></label><label>Teléfono comercial internacional<Input type="tel" aria-label="Teléfono comercial" value={phone} required maxLength={16} onChange={e=>setPhone(e.target.value)}/></label></div>}
 <div className="flex gap-2"><Button type="button" variant="outline" disabled={busy} onClick={()=>setEdit(null)}>Cancelar</Button><Button type="submit" className="gold-action" disabled={busy}>Guardar datos</Button></div></form>}
 </section>{accessSummary}</div><section className="company-card company-summary-commercial" aria-label="Acuerdo comercial vigente"><h3>Acuerdo comercial vigente</h3>{profile&&amounts&&manualMode?<><div className="company-360-grid company-summary-terms"><div className="company-terms-group"><h4>Tarifa acordada</h4>{value("Tarifa por entrega",money(amounts.gross,"USD"))}{value("Equivalente por entrega",fxRate?money(Math.round(amounts.gross*fxRate),"CUP"):"—")}</div><div className="company-terms-group"><h4>Distribución por entrega</h4>{value("Conductor por entrega",money(direct?.driver_usd_cents??amounts.gross-Math.round(amounts.gross*amounts.bps/10000),"USD"))}{value("Agencia por entrega",money(direct?.agency_usd_cents??Math.round(amounts.gross*amounts.bps/10000),"USD"))}{value("Comisión agencia (incluida)",new Intl.NumberFormat("es-CU",{maximumFractionDigits:2}).format(amounts.bps/100)+"%")}</div><div className="company-terms-group"><h4>Liquidación</h4>{value("Ayudante íntegro/jornada",money(amounts.helper,"CUP"))}{value("Descuento automático","0%")}</div></div><span className="company-tag mt-2">Liquidación manual</span></>:agreementCards}
 {profile&&amounts&&manualMode?<><Button size="sm" variant="outline" className="mt-2" disabled={busy} onClick={()=>open("terms")}><Pencil/>Editar acuerdo</Button>
 {edit==="terms"&&<form className="company-360-kpi mt-2 space-y-2" onSubmit={save} onChange={()=>{setConfirm(false);key.current=null}}>
 <div className="grid gap-2 sm:grid-cols-3"><label>Tarifa por entrega USD<Input value={gross} inputMode="decimal" disabled={confirm} onChange={e=>setGross(e.target.value)}/></label><label>Comisión incluida (%)<Input value={bps} inputMode="decimal" disabled={confirm} onChange={e=>setBps(e.target.value)}/></label><label>Ayudante íntegro CUP/jornada<Input value={helper} inputMode="decimal" disabled={confirm} onChange={e=>setHelper(e.target.value)}/></label></div>
 {valid&&<p className="company-muted">Conductor {money(driver,"USD")} · Agencia {money(agency,"USD")} · Ayudante {money(h,"CUP")}</p>}{direct&&<label>Motivo del cambio<Input required minLength={8} maxLength={300} value={reason} disabled={confirm} onChange={e=>setReason(e.target.value)}/></label>}
 {confirm&&<span className="company-muted">Nueva revisión para contrataciones futuras. No modifica lo ya registrado ni genera cobros.</span>}
 <div className="flex gap-2"><Button type="button" variant="outline" disabled={busy} onClick={()=>setEdit(null)}>Cancelar</Button>{confirm?<Button key="confirm-terms" className="gold-action" type="submit" disabled={busy||!valid}>Confirmar acuerdo</Button>:<Button key="review-terms" className="gold-action" type="button" disabled={!valid||!!direct&&reason.trim().length<8||busy} onClick={e=>{e.preventDefault();setConfirm(true)}}>Revisar cambio</Button>}</div></form>}</>:!profile?legacyEditor:null}
 </section></>;
}
export function CompanyProfileAccess(props:Props&{legacyAccess?:(onUpdated:()=>Promise<unknown>)=>ReactNode}){
 const {projectId,company,rpc,legacyAccess}=props,{profile,ready,error,refresh}=useSharedProfile(props);
 const [email,setEmail]=useState(""),[confirm,setConfirm]=useState(false),[busy,setBusy]=useState(false),[status,setStatus]=useState("");
 async function prepare(e:FormEvent){e.preventDefault();if(busy||!profile||profile.access||!confirm||!emailOK(email.trim()))return;setBusy(true);setStatus("");
  try{const r=await rpc("admin_tuktuk_company_prepare_access_v2",{p_project:projectId,p_company:company.id,p_manager_email:email.trim()});if(r!==company.id)throw Error("VERIFY");const next=await refresh();if(!next?.access||next.access.enabled||next.access.manager_email.toLowerCase()!==email.trim().toLowerCase())throw Error("VERIFY");setConfirm(false);setEmail("");setStatus("Responsable verificado. Acceso preparado, todavía deshabilitado.");}
  catch{setStatus("No se confirmó la preparación. La cuenta debe existir, estar verificada y no tener permisos internos.");}finally{setBusy(false)}
 }
 return <div className="space-y-2">{error&&<p className="company-muted" role="status">{error}</p>}{status&&<p className="company-muted" role="status">{status}</p>}
 {!ready?<p className="company-muted">Consultando acceso…</p>:!profile?legacyAccess?.(refresh)??<p className="company-muted">Preparación por empresa pendiente de actualización.</p>:<>
 <div className="company-360-grid"><div className="company-360-kpi"><small>Responsable autorizado</small><b className="!text-sm break-all">{profile.access?.manager_email??"Sin preparar"}</b></div><div className="company-360-kpi"><small>Acceso</small><b className="!text-sm">{profile.access?.enabled?"Habilitado":profile.access?"Preparado · deshabilitado":"Deshabilitado"}</b></div><div className="company-360-kpi"><small>Permiso</small><b className="!text-sm">Solo esta empresa</b></div></div>
 {!profile.access&&<form onSubmit={prepare} className="company-360-kpi space-y-2"><label>Correo Google del propietario o responsable<Input type="email" value={email} autoComplete="off" required maxLength={320} onChange={e=>{setEmail(e.target.value);setConfirm(false)}}/></label><label className="flex gap-2 items-center"><input type="checkbox" checked={confirm} onChange={e=>setConfirm(e.target.checked)}/> Confirmo preparar exclusivamente el acceso de {company.name} para este responsable.</label><Button className="gold-action" disabled={!confirm||busy||!emailOK(email.trim())}><ShieldCheck/>Preparar acceso</Button></form>}
 <p className="company-muted">Preparar no envía invitaciones ni habilita la cuenta. La activación requiere portal autorizado, identidad confirmada e invitación aprobada.</p>
 {profile.access&&legacyAccess?.(refresh)}
 </>}</div>
}
