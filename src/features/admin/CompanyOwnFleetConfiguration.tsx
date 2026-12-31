import {useEffect,useMemo,useRef,useState} from "react";
import {z} from "zod";
import {useSupabaseAuth} from "@/lib/supabase-auth";
import {useProjectPermissions} from "@/hooks/useProjects";
import {getSupabaseClient} from "@/lib/supabase";
import {createFleetAdminAPI,fleetEnabled,FLEET_PROJECT,FLEET_CATEGORIES,FLEET_ROLES,type FleetCategory} from "@/features/empresas-candidate/own-fleet-api";
import {TUKTUK_PRODUCTION_REF} from "@/features/empresas-candidate/portal-model";
import {OwnFleetPhysicalIdentity} from "@/features/empresas-candidate/OwnFleetPhysicalIdentity";
const uuid=z.string().uuid();
const revision=z.number().int().nonnegative();
const state=z.enum(["prepared","active","revoked","retired","enabled","disabled"]);
const kind=z.enum(["entitlement","staff","vehicle"]);
const item=z.object({state,revision});
const data=z.object({company_id:uuid,org_id:uuid.nullable(),entitlement:item.nullable(),
 staff:z.array(item.extend({id:uuid,email:z.string().max(254).nullable(),role:z.enum(FLEET_ROLES)})).max(200),
 vehicles:z.array(item.extend({id:uuid,code:z.string().max(40),category:z.enum(FLEET_CATEGORIES),identity_recorded:z.boolean()})).max(200),
 audit:z.array(z.object({id:uuid,kind,entity_id:uuid,revision,previous_state:state,next_state:state,reason:z.string().max(250),actor:uuid,happened_at:z.string()})).max(20)}).strict();
type Config=z.infer<typeof data>;type State=z.infer<typeof state>;type Kind=z.infer<typeof kind>;
type Intent={kind:Kind;entity:string;before:State;after:State;revision:number;label:string;key:string};
const button="rounded-lg border border-border px-3 py-2 text-sm font-medium disabled:opacity-40";
const input="mt-1 w-full rounded border border-input bg-background p-2";
const labels:Record<State,string>={prepared:"Preparado",active:"Activo",revoked:"Revocado",retired:"Retirado",enabled:"Habilitada",disabled:"Deshabilitada"};
type RPC={rpc(name:string,args:Record<string,unknown>):PromiseLike<{data:unknown;error:unknown}>};
export function createOwnFleetConfigAPI(client:RPC,authorize:()=>Promise<void>,projectId:string,companyId:string){
 const company=uuid.parse(companyId),project=uuid.parse(projectId);
 const call=async<T,>(method:string,args:Record<string,unknown>,schema:z.ZodType<T>)=>{await authorize();const r=await client.rpc(method,{p_project:project,p_company:company,...args});if(r.error)throw Error("CONFIG_RPC");await authorize();return schema.parse(r.data)};
 const read=async()=>{const x=await call("tuktuk_fleet_config_read_v1",{},data);if(x.company_id!==company||(!x.org_id&&(x.entitlement||x.staff.length||x.vehicles.length||x.audit.length))||(x.org_id&&!x.entitlement))throw Error("CONFIG_SCOPE");return x};
 return {read,async change(org:string,intent:Intent,reason:string,confirmed:boolean){
  if(!confirmed||reason.trim().length<3||reason.trim().length>250)throw Error("CONFIG_CONFIRM");
  const result=await call("tuktuk_fleet_config_change_v1",{p_org:uuid.parse(org),p_kind:kind.parse(intent.kind),p_entity:uuid.parse(intent.entity),p_expected:revision.parse(intent.revision),p_before:state.parse(intent.before),p_after:state.parse(intent.after),p_reason:reason.trim(),p_key:uuid.parse(intent.key),p_confirmed:true},z.object({event_id:uuid,revision,state}));
  if(result.revision!==intent.revision+1||result.state!==intent.after)throw Error("CONFIG_VERIFY");
  const x=await read();if(x.org_id!==org)throw Error("CONFIG_SCOPE");
  const item=intent.kind==="entitlement"?x.entitlement:(intent.kind==="staff"?x.staff:x.vehicles).find(y=>y.id===intent.entity);
  if(!item||item.revision!==result.revision||item.state!==result.state||!x.audit.some(a=>a.id===result.event_id))throw Error("CONFIG_VERIFY");return x;
 }};
}
// Released only after the exact owner-only configuration DDL/grants were verified.
 // The explicit false (or any unexpected value) remains a kill switch; no fleet/portal flag is changed.
export function ownerConfigurationEnabled(flag:string|undefined,url:string|undefined,ref:string|undefined,origin:string,projectId:string){
 return (flag===undefined||flag==="true")&&projectId===FLEET_PROJECT&&fleetEnabled("true",url,ref??TUKTUK_PRODUCTION_REF,origin);
}
export default function CompanyOwnFleetConfiguration({projectId,companyId}:{projectId:string;companyId:string}){
 const env=import.meta.env;
 const {user}=useSupabaseAuth(),{data:permissions=[]}=useProjectPermissions(projectId);
 if(!user||!permissions.includes("marketplace.manage")||!permissions.includes("members.manage")||typeof window==="undefined"||!ownerConfigurationEnabled(env.VITE_EMPRESAS_OWN_FLEET_CONFIG_ENABLED,env.VITE_SUPABASE_URL,env.VITE_EMPRESAS_OWN_FLEET_PROJECT_REF,window.location.origin,projectId))return null;
 return <Owner projectId={projectId} companyId={companyId} identity={user.id} key={user.id+":"+companyId}/>;
}
function Owner({projectId,companyId,identity}:{projectId:string;companyId:string;identity:string}){
 const apis=useMemo(()=>{const client=getSupabaseClient();const authorize=async()=>{
  const {data,error}=await client.auth.getUser();if(error||data.user?.id!==identity||!data.user.email_confirmed_at||data.user.is_anonymous)throw Error("AUTH");
  const project=await client.from("projects").select("owner_id,slug").eq("id",projectId).single();
  if(project.error||project.data?.owner_id!==identity||project.data.slug!=="tuktuk-control")throw Error("AUTH");
 };return {verify:authorize,config:createOwnFleetConfigAPI(client,authorize,projectId,companyId),prepare:createFleetAdminAPI(client,authorize)}},[projectId,companyId,identity]);
 const [ownerVerified,setOwnerVerified]=useState(false);
 useEffect(()=>{let live=true;setOwnerVerified(false);void apis.verify().then(()=>{if(live)setOwnerVerified(true)}).catch(()=>{});return()=>{live=false}},[apis]);
 if(!ownerVerified)return null;
 return <OwnFleetConfigurationPanel companyId={companyId} apis={apis}/>;
}
type APIs={config:ReturnType<typeof createOwnFleetConfigAPI>;prepare:ReturnType<typeof createFleetAdminAPI>};
export function OwnFleetConfigurationPanel({companyId,apis}:{companyId:string;apis:APIs}){
 const [open,setOpen]=useState(false),[config,setConfig]=useState<Config|null>(null),[busy,setBusy]=useState(false),[message,setMessage]=useState(""),
 [email,setEmail]=useState(""),[role,setRole]=useState<typeof FLEET_ROLES[number]>("manager"),[code,setCode]=useState(""),[category,setCategory]=useState<FleetCategory>("triciclo"),[capacity,setCapacity]=useState(["","","",""]),
 [intent,setIntent]=useState<Intent|null>(null),[reason,setReason]=useState(""),[confirmed,setConfirmed]=useState(false);
 const lock=useRef(false),alive=useRef(true),orgKey=useRef<string|null>(null);
 useEffect(()=>{alive.current=true;return()=>{alive.current=false}},[]);
 async function perform(work:()=>Promise<Config>,success=""){if(lock.current)return;lock.current=true;setBusy(true);setMessage("");try{const next=await work();if(alive.current){setConfig(next);setMessage(success)}}catch{if(alive.current){setConfig(null);setMessage("No se confirmó el cambio o el acceso. Actualiza antes de reintentar.")}}finally{lock.current=false;if(alive.current)setBusy(false)}}
 function select(k:Kind,id:string,before:State,after:State,rev:number,label:string){setIntent({kind:k,entity:id,before,after,revision:rev,label,key:crypto.randomUUID()});setReason("");setConfirmed(false)}
 const org=config?.org_id;
 return <div className="mt-3 rounded-lg border border-border p-3 space-y-3" aria-label="Configuración de flota propia">
 <div className="flex items-center justify-between gap-2"><h4 className="font-medium">Flota propia</h4><button className={button} disabled={busy} onClick={()=>{setOpen(!open);if(!open)void perform(apis.config.read);else{setConfig(null);setIntent(null)}}}>{open?"Cerrar":"Gestionar"}</button></div>
 {open&&<><p className="text-xs text-muted-foreground">Configuración de esta empresa. No activa la billetera, el portal de cliente ni el despacho de carreras.</p>{message&&<p role="status" className="text-sm">{message}</p>}
 <button className={button} disabled={busy} onClick={()=>void perform(apis.config.read)}>Actualizar</button>
 {config&&(!org?<button className={button} disabled={busy} onClick={()=>void perform(async()=>{orgKey.current??=crypto.randomUUID();const saved=await apis.prepare.prepareOrg(companyId,null,orgKey.current);const x=await apis.config.read();if(x.org_id!==saved||x.entitlement?.state!=="disabled")throw Error("CONFIG_VERIFY");return x},"Organización preparada sin acceso activo.")}>Preparar flota de esta empresa</button>:<>
 <div className="flex items-center justify-between gap-2"><span>Servicio de flota propia: <strong>{labels[config.entitlement!.state]}</strong></span><button className={button} disabled={busy||!!intent} onClick={()=>select("entitlement",org,config.entitlement!.state,config.entitlement!.state==="enabled"?"disabled":"enabled",config.entitlement!.revision,"Servicio de flota propia")}>{config.entitlement!.state==="enabled"?"Deshabilitar":"Habilitar servicio"}</button></div>
 <h5 className="font-medium">Responsables y conductores propios</h5>{config.staff.map(s=><div key={s.id} className="flex flex-wrap items-center justify-between gap-2 rounded border p-2 text-sm"><span>{s.email??"Cuenta existente"} · {s.role==="manager"?"Responsable":s.role==="dispatcher"?"Despachador":"Conductor"} · {labels[s.state]}</span><div className="flex gap-1">{s.state==="prepared"&&<button disabled={busy||!!intent} className={button} onClick={()=>select("staff",s.id,s.state,"active",s.revision,s.email??"Identidad")}>Activar</button>}{s.state!=="revoked"&&<button disabled={busy||!!intent} className={button} onClick={()=>select("staff",s.id,s.state,"revoked",s.revision,s.email??"Identidad")}>Revocar</button>}</div></div>)}
 <form className="grid gap-2 sm:grid-cols-2" onSubmit={e=>{e.preventDefault();void perform(async()=>{await apis.prepare.prepareStaff(org,email,role);setEmail("");return apis.config.read()},"Identidad preparada; sin acceso activo.")}}><label>Correo Google existente<input className={input} type="email" maxLength={254} required value={email} onChange={e=>setEmail(e.target.value)}/></label><label>Rol<select className={input} value={role} onChange={e=>setRole(e.target.value as typeof role)}><option value="manager">Responsable</option><option value="dispatcher">Despachador</option><option value="driver">Conductor propio</option></select></label><button className={button} disabled={busy||!!intent||!email}>Preparar identidad</button></form>
 <h5 className="font-medium">Vehículos de la empresa</h5>{config.vehicles.map(v=><div key={v.id} className="rounded border p-2 space-y-2"><div className="flex flex-wrap items-center justify-between gap-2 text-sm"><span>{v.code} · {v.category} · {labels[v.state]}</span><div className="flex gap-1">{v.state==="prepared"&&<button className={button} disabled={busy||!!intent||!v.identity_recorded} onClick={()=>select("vehicle",v.id,v.state,"active",v.revision,v.code)}>Activar</button>}{v.state!=="retired"&&<button className={button} disabled={busy||!!intent} onClick={()=>select("vehicle",v.id,v.state,"retired",v.revision,v.code)}>Retirar</button>}</div></div>{v.state!=="retired"&&<OwnFleetPhysicalIdentity api={apis.prepare} orgId={org} vehicleId={v.id} disabled={busy||!!intent}/>}</div>)}
 <form className="grid gap-2 sm:grid-cols-2" onSubmit={e=>{e.preventDefault();void perform(async()=>{const x=capacity.map((v,i)=>v===""?null:Math.round(Number(v)*(i===0?1000:10)));await apis.prepare.prepareVehicle(org,code,category,x[0],x[1],x[2],x[3]);setCode("");setCapacity(["","","",""]);return apis.config.read()},"Vehículo preparado; registra su matrícula antes de activarlo.")}}><label>Código de vehículo<input className={input} required maxLength={40} value={code} onChange={e=>setCode(e.target.value)}/></label><label>Modalidad<select className={input} value={category} onChange={e=>setCategory(e.target.value as FleetCategory)}>{FLEET_CATEGORIES.map(c=><option key={c}>{c}</option>)}</select></label>{["Carga máxima (kg)","Largo útil (cm)","Ancho útil (cm)","Alto útil (cm)"].map((label,i)=><label key={label}>{label}<input className={input} type="number" placeholder="Desconocido" min={i===0?".001":".1"} max={i===0?"100000":"3000"} step={i===0?".001":".1"} value={capacity[i]} onChange={e=>setCapacity(old=>old.map((v,j)=>i===j?e.target.value:v))}/></label>)}<button className={button} disabled={busy||!!intent||!code.trim()}>Preparar vehículo</button></form>
 {intent&&<section className="rounded border border-border p-3 space-y-2" aria-label="Confirmar cambio de configuración"><strong>{intent.label}: {labels[intent.before]} → {labels[intent.after]}</strong><label className="block">Motivo<input className={input} value={reason} minLength={3} maxLength={250} onChange={e=>setReason(e.target.value)}/></label><label className="flex gap-2"><input type="checkbox" checked={confirmed} onChange={e=>setConfirmed(e.target.checked)}/>Confirmo este cambio de configuración, sin asignar servicios.</label><div className="flex gap-2"><button className={button} disabled={busy||!confirmed||reason.trim().length<3} onClick={()=>void perform(async()=>{const next=await apis.config.change(org,intent,reason,confirmed);setIntent(null);return next},"Cambio registrado con auditoría.")}>Confirmar cambio</button><button className={button} disabled={busy} onClick={()=>setIntent(null)}>Cancelar</button></div></section>}
 {config.audit.length>0&&<details className="text-sm"><summary>Historial de configuración</summary>{config.audit.map(a=><div key={a.id} className="border-b py-1">{labels[a.previous_state]} → {labels[a.next_state]} · {a.reason} · {new Date(a.happened_at).toLocaleString("es-CU",{timeZone:"America/Havana"})}</div>)}</details>}
 </>)}</>}</div>;
}
