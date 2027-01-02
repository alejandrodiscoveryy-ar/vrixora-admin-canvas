import "./company-portal-layout.css";
import {loadCompanyApprovedMapConfig} from "./company-approved-map-config";
import {CompanyTrackingMap} from "./CompanyTrackingMap";
import { useEffect, useRef, useState, type FormEvent } from "react";
import { CompanyIntakeRequestPanel } from "./CompanyIntakeRequestPanel";
import { CompanyProcedureManual } from "./CompanyProcedureManual";
import type { PortalAPI } from "./portal-api";
import { cup, invitationId, validDelivery, validPhone, validPlan, hasMeasuredLoad, type Actor, type Company, type Delivery, type OrderDetail, type OrderSummary, type Quote, type RoutePlan, type Vehicle, type ReviewSummary, reviewLabels, reviewReasons } from "./portal-model";
const tabs = ["Pedidos","Rutas","Seguimiento","Entregas","Historial"] as const;
type Tab = typeof tabs[number];
const EMPTY:Omit<Delivery,"key"> = {recipientName:"",address:"",phone:"",alternatePhone:"",reference:"",kg:null,length:null,width:null,height:null,from:"",until:""};
const inviteStorageKey=(pilot:boolean)=>pilot?"vrixora-empresa-invite-access-pilot":"vrixora-empresa-invite-staging";
function readInvite(pilot=false): string {
  const inviteKey=inviteStorageKey(pilot);
  if(typeof window==="undefined") return "";
  try {
    const url=new URL(window.location.href), fragment=new URLSearchParams(url.hash.slice(1));
    const hasFragment=fragment.has("invitacion"),hasQuery=url.searchParams.has("invitacion");
    // Production invitations only use a fragment so the token never reaches HTTP logs.
    // Reject conflicting URL sources; keep legacy query parsing for isolated fixture only.
    const value=invitationId(hasFragment&&!hasQuery?fragment.get("invitacion"):!pilot&&!hasFragment?url.searchParams.get("invitacion"):null);
    if(hasFragment||hasQuery) { if(!value)window.sessionStorage.removeItem(inviteKey);url.searchParams.delete("invitacion");if(hasFragment)url.hash="";window.history.replaceState(window.history.state,"",url.pathname+url.search+url.hash); }
    if(value) window.sessionStorage.setItem(inviteKey,value);
    return value||invitationId(window.sessionStorage.getItem(inviteKey))||"";
  } catch { return ""; }
}
function removeInvite(pilot=false){try{window.sessionStorage.removeItem(inviteStorageKey(pilot))}catch{/* no persistence fallback */}}
const money = (q:Quote) => cup(q.totalCupCents);
const button = "rounded-lg border border-border bg-card px-4 py-2 font-semibold text-card-foreground disabled:opacity-40";
const primary = button+" company-portal-primary border-[#e5a84e] bg-[#e5a84e] text-neutral-950";
const field = "mt-1 w-full rounded-lg border border-input bg-background p-2 text-foreground";
const card = "rounded-xl border border-border bg-card p-4 text-card-foreground";
export function CompanyPortal({api,logoUrl}:{api:PortalAPI;logoUrl?:string}) {
  const [checking,setChecking]=useState(true), [actor,setActor]=useState<Actor|null>(null), [companies,setCompanies]=useState<Company[]>([]), [companyId,setCompanyId]=useState("");
  const [invite,setInvite]=useState(""), [tab,setTab]=useState<Tab>("Pedidos"), [error,setError]=useState(""), [busy,setBusy]=useState(false);
  const [draft,setDraft]=useState(EMPTY), [deliveries,setDeliveries]=useState<Delivery[]>([]), [vehicle,setVehicle]=useState<Vehicle>("triciclo"), [plan,setPlan]=useState<RoutePlan|null>(null), [quote,setQuote]=useState<Quote|null>(null);
  const [manualPreview,setManualPreview]=useState(false);
  const unknownLoads=deliveries.filter(d=>!hasMeasuredLoad(d)).length;
  const [reviews,setReviews]=useState<ReviewSummary[]>([]), [reviewError,setReviewError]=useState(""), [submittedReview,setSubmittedReview]=useState<ReviewSummary|null>(null);
  const reviewKey=useRef<string|null>(null);
  const [orders,setOrders]=useState<OrderSummary[]>([]), [detail,setDetail]=useState<OrderDetail|null>(null), [orderError,setOrderError]=useState("");
  const authGeneration=useRef(0), workspaceGeneration=useRef(0), currentActor=useRef<string|null>(null), currentCompany=useRef("");
  const submitKeys=useRef<{order:string;quote:string}|null>(null), acceptKey=useRef<string|null>(null);
  const company=companies.find(c=>c.id===companyId)||null;
  const localPilot=api.mode==="access-pilot";
  const reviewPilot=localPilot&&!!api.reviewSubmit&&!!api.reviewList;
  function clearWorkspace() {
    ++workspaceGeneration.current; submitKeys.current=null;acceptKey.current=null;reviewKey.current=null;setReviews([]);setReviewError("");setSubmittedReview(null);
    setDraft(EMPTY);setDeliveries([]);setPlan(null);setQuote(null);setManualPreview(false);setOrders([]);setDetail(null);setOrderError("");setBusy(false);setTab("Pedidos");
  }
  async function refreshAuth(){
    const generation=++authGeneration.current; setChecking(true); setError("");
    try {
      const a=await api.currentActor(), list=a?await api.companies(a):[];
      if(generation!==authGeneration.current)return;
      const nextCompany=list.some(c=>c.id===currentCompany.current)?currentCompany.current:(list[0]?.id||"");
      if(a?.id!==currentActor.current || nextCompany!==currentCompany.current)clearWorkspace();
      currentActor.current=a?.id||null; currentCompany.current=nextCompany;
      setActor(a);setCompanies(list);setCompanyId(nextCompany);
    } catch { if(generation===authGeneration.current){currentActor.current=null;currentCompany.current="";clearWorkspace();setActor(null);setCompanies([]);setCompanyId("");setError("No se pudo comprobar el acceso. No se muestran datos. Reintenta.");} }
    finally {if(generation===authGeneration.current)setChecking(false)}
  }
  useEffect(()=>{
    setInvite(readInvite(localPilot)); void refreshAuth();
    const off=api.subscribe(()=>void refreshAuth());
    const focus=()=>void refreshAuth(); window.addEventListener("focus",focus);
    return()=>{++authGeneration.current;++workspaceGeneration.current;off();window.removeEventListener("focus",focus)};
  },[api]);
  useEffect(()=>{
    if(!company||checking)return; let cancelled=false;
    setOrderError("");void api.orders(company).then(x=>{if(!cancelled)setOrders(x)}).catch(()=>{if(!cancelled){setOrders([]);setOrderError("No se pudieron consultar los pedidos.")}});
    return()=>{cancelled=true};
  },[api,companyId,checking]);
  async function refreshReviews(){if(!company||!api.reviewList)return;const g=workspaceGeneration.current;setReviewError("");try{const v=await api.reviewList(company);if(g===workspaceGeneration.current)setReviews(v)}catch{if(g===workspaceGeneration.current){setReviews([]);setReviewError("El historial de revisión de prueba no está disponible.")}}}
  useEffect(()=>{if(company&&!checking&&reviewPilot)void refreshReviews()},[api,companyId,checking,tab]);
  async function sendReview(){if(!company||!api.reviewSubmit||!plan||!validPlan(plan,deliveries,true)||busy||submittedReview)return;const g=workspaceGeneration.current;setBusy(true);setError("");try{reviewKey.current??=crypto.randomUUID();const r=await api.reviewSubmit(company,deliveries,plan,reviewKey.current);if(g===workspaceGeneration.current){setSubmittedReview(r);setReviews(old=>[r,...old.filter(x=>x.id!==r.id)]);setTab("Seguimiento")}}catch{if(g===workspaceGeneration.current)setError("No se pudo guardar la solicitud de prueba. Reintenta sin cambiar el borrador.")}finally{if(g===workspaceGeneration.current)setBusy(false)}}
  function newReview(){if(busy)return;clearWorkspace();void refreshReviews()}
  function selectCompany(id:string){if(!companies.some(c=>c.id===id))return;clearWorkspace();currentCompany.current=id;setCompanyId(id)}
  async function claim(e:FormEvent){e.preventDefault();if(!actor||!invitationId(invite))return;setBusy(true);setError("");try{await api.claim(invite);setInvite("");removeInvite(localPilot);await refreshAuth()}catch{setError("Invitación no válida, vencida, usada o no asociada a esta cuenta.")}finally{setBusy(false)}}
  async function signOut(){++authGeneration.current;currentActor.current=null;currentCompany.current="";clearWorkspace();setActor(null);setCompanies([]);setCompanyId("");setInvite("");removeInvite(localPilot);setChecking(true);try{await api.signOut();await refreshAuth()}catch{setChecking(false);setError("No se pudo cerrar la sesión. El espacio empresarial permanece oculto; vuelve a comprobar el acceso.")}}
  function add(e:FormEvent){e.preventDefault();if(!company||quote||submittedReview||manualPreview||busy||deliveries.length>=(localPilot?20:500))return;const d:Delivery={...draft,key:crypto.randomUUID(),recipientName:draft.recipientName.trim(),address:draft.address.trim(),phone:validPhone(draft.phone)||"",alternatePhone:draft.alternatePhone.trim()?(validPhone(draft.alternatePhone)||draft.alternatePhone.trim()):"",reference:draft.reference.trim()};if(!validDelivery(d)){setError("Completa el nombre, teléfono y dirección de entrega; verifica la referencia y los datos del paquete.");return}setDeliveries(x=>[...x,d]);setDraft(EMPTY);setPlan(null);submitKeys.current=null;reviewKey.current=null;setError("")}
  function remove(key:string){if(quote||submittedReview||manualPreview||busy)return;setDeliveries(x=>x.filter(d=>d.key!==key));setPlan(null);submitKeys.current=null;reviewKey.current=null}
  async function propose(){if(!company||!api.propose||!deliveries.length||unknownLoads||manualPreview||busy||quote||submittedReview)return;const g=workspaceGeneration.current;setBusy(true);setError("");try{const p=await api.propose(company,deliveries,vehicle);if(!validPlan(p,deliveries,localPilot))throw new Error("PLAN_INVALID");if(g===workspaceGeneration.current){setPlan(p);submitKeys.current=null;reviewKey.current=null}}catch{if(g===workspaceGeneration.current){setPlan(null);setError("No hay un recorrido verificado; no se puede enviar.")}}finally{if(g===workspaceGeneration.current)setBusy(false)}}
  async function submit(){if(!company||!api.submit||!plan||!validPlan(plan,deliveries)||busy||quote)return;const g=workspaceGeneration.current;setBusy(true);setError("");try{
    // Stable keys retained across ambiguous transport failures; changed draft resets them.
    submitKeys.current??={order:crypto.randomUUID(),quote:crypto.randomUUID()};
    const q=await api.submit(company,deliveries,plan,submitKeys.current.order,submitKeys.current.quote);
    if(g===workspaceGeneration.current){setQuote(q);acceptKey.current=null}
  }catch{if(g===workspaceGeneration.current)setError("No se pudo obtener la cotización. Reintenta sin modificar el pedido.")}finally{if(g===workspaceGeneration.current)setBusy(false)}}
  async function accept(){if(!company||!api.accept||!quote||quote.acceptedAt||busy)return;const g=workspaceGeneration.current;setBusy(true);setError("");try{acceptKey.current??=crypto.randomUUID();const q=await api.accept(company,quote,acceptKey.current);if(q.id!==quote.id||q.orderId!==quote.orderId||q.totalCupCents!==quote.totalCupCents||!q.acceptedAt)throw new Error("QUOTE_CHANGED");if(g===workspaceGeneration.current){setQuote(q);setTab("Seguimiento")}}catch{if(g===workspaceGeneration.current)setError("No se aceptó la cotización. Comprueba si cambió el acuerdo o la tasa.")}finally{if(g===workspaceGeneration.current)setBusy(false)}}
  async function openOrder(o:OrderSummary){if(!company||o.company_id!==company.id||!orders.some(x=>x.id===o.id)||busy)return;const g=workspaceGeneration.current;setDetail(null);setOrderError("");setBusy(true);try{const d=await api.detail(company,o.id);if(d.order.company_id!==company.id||d.order.id!==o.id)throw new Error("ORDER_INVALID");if(g===workspaceGeneration.current)setDetail(d)}catch{if(g===workspaceGeneration.current)setOrderError("No se puede mostrar ese pedido.")}finally{if(g===workspaceGeneration.current)setBusy(false)}}
  const fieldText=(k:"recipientName"|"address"|"phone"|"alternatePhone"|"reference",label:string,type="text",required=true)=><label>{label}<input className={field} type={type} value={draft[k]} required={required} maxLength={k==="phone"||k==="alternatePhone"?40:k==="recipientName"?120:300} onChange={e=>setDraft(d=>({...d,[k]:e.target.value}))}/></label>;
  const fieldNumber=(k:"kg"|"length"|"width"|"height",label:string)=><label>{label}<input className={field} type="number" min={k==="kg"?".001":".1"} max="300" step={k==="kg"?".001":".1"} value={draft[k]??""} placeholder="Si lo conoces" onChange={e=>setDraft(d=>({...d,[k]:e.target.value===""?null:Number(e.target.value)}))}/></label>;
  const mapPreview=<div className="mt-3 rounded-lg border border-border bg-[#14232a] p-3">
          <svg viewBox="0 0 100 100" aria-label="Mapa de planificación de prueba" className="aspect-square w-full max-h-80">
            {[20,40,60,80].map(n=><g key={n} stroke="#344850" strokeWidth=".3"><path d={`M${n},0 V100 M0,${n} H100`}/></g>)}
            {plan&&plan.routes.map((r,i)=><polyline key={i} points={r.keys.map(k=>{const p=plan.points.find(x=>x.key===k)!;return p.x+","+p.y}).join(" ")} fill="none" stroke={["#e5a84e","#70b7f5","#65d6a1"][i%3]} strokeWidth="1"/>)}
            {plan?.points.map((p,i)=><g key={p.key}><circle cx={p.x} cy={p.y} r="4" fill="#e5a84e"/><text x={p.x} y={p.y+1.3} textAnchor="middle" fontSize="3.5" fill="#141414">{i+1}</text></g>)}
          </svg><p className="text-sm text-slate-100">{api.mode==="fixture"||localPilot?"Mapa esquemático: ubicaciones y recorrido no verificados.":"Geocodificación y recorrido real pendientes de validación del servidor."}</p></div>;
  const mapEmpty=deliveries.length===0;
  return <div className="company-portal min-h-screen bg-background text-foreground">
    <header className="company-portal-header mx-auto flex max-w-6xl items-center justify-between gap-4 border-b border-neutral-800 bg-neutral-950 p-4 text-neutral-100">
      {logoUrl?<img src={logoUrl} alt="TukTuk Empresas" className="w-36"/>:<strong>TukTuk Empresas</strong>}
      {actor&&!checking&&<button className={button} onClick={()=>void signOut()}>Cerrar sesión</button>}
    </header>
    <main className="company-portal-main mx-auto max-w-6xl space-y-4 p-4">
      <div className="company-portal-notice rounded-lg border border-amber-300 bg-amber-50 p-2 text-sm text-amber-900 dark:border-amber-800 dark:bg-amber-950 dark:text-amber-200">{api.realIntake?"Solicitudes privadas de empresa. TukTuk revisará cada solicitud antes de confirmar el servicio.":api.mode==="fixture"?"Entorno de prueba, datos ficticios":localPilot?(reviewPilot?"Piloto de revisión · usa solo datos ficticios. Se guarda un resumen sin contactos ni solicitud real.":"Acceso privado · piloto visual. Usa solo datos ficticios: ningún pedido se envía."):"Candidato de acceso aislado · operaciones reales deshabilitadas"}</div>
      {error&&<p role="alert" className="rounded-lg bg-red-950 p-3 text-red-200">{error}</p>}
      {checking?<p>Cotejando acceso…</p>:!actor?<section className={card}><h1 className="text-xl font-bold">Acceso de empresa</h1><p>Inicia sesión con la cuenta de Google invitada.</p><button className={primary} onClick={()=>{setError("");void api.signIn().catch(()=>setError("No se pudo iniciar sesión."))}}>Continuar con Google</button><button className={button} onClick={()=>void refreshAuth()}>Comprobar acceso</button></section>:
      <>
      <div className="company-portal-identity flex flex-wrap items-center justify-between gap-2"><span className="text-sm">{actor.email}</span>{companies.length===1?<strong>{companies[0].name}</strong>:companies.length>0&&<label>Empresa <select aria-label="Empresa" className={field} value={companyId} onChange={e=>selectCompany(e.target.value)}>{companies.map(c=><option key={c.id} value={c.id}>{c.name}</option>)}</select></label>}</div>
      {(!companies.length||invite)&&<form className={card} onSubmit={claim}><h2 className="font-bold">Aceptar invitación empresarial</h2><p>La invitación solo funciona para el correo autorizado.</p><label>Código de invitación<input className={field} value={invite} autoComplete="off" maxLength={36} onChange={e=>setInvite(e.target.value)} required/></label><button className={primary} disabled={busy||!invitationId(invite)}>Aceptar invitación</button></form>}
      {!company?<p>No tienes acceso a una empresa activa. Solicita una invitación a TukTuk.</p>:<>
      {api.realIntake?<><CompanyProcedureManual realIntake operations={!!api.realIntake.prepareQuote} contentsEnabled={!!api.realIntake.submitContents}/><CompanyIntakeRequestPanel key={actor.id+":"+company.id} company={company} actorId={actor.id} api={api.realIntake} tracking={api.tracking} trackingPosition={api.trackingPosition} loadVisualConfig={api.mode==="access-pilot"?loadCompanyApprovedMapConfig:undefined}/></>:<><nav aria-label="Secciones Empresa" className="company-portal-nav flex flex-wrap gap-2">{tabs.map(t=><button aria-pressed={tab===t} className={tab===t?primary:button} key={t} onClick={()=>setTab(t)}>{t}</button>)}</nav>
      <div className="company-portal-manual"><CompanyProcedureManual reviewPilot={reviewPilot}/></div>
      {(tab==="Pedidos"||tab==="Rutas")&&<div className={"company-portal-planner grid gap-4 lg:grid-cols-[1fr_1fr] "+(mapEmpty?"company-portal-planner-empty ":"")+(tab==="Pedidos"?"company-portal-registering":"")}>
        {!mapEmpty&&<section className={card+" company-portal-planning-map"}><h2 className="text-lg font-semibold">Mapa de entregas</h2>{mapPreview}</section>}
        <section className={card+" company-portal-order-form"}>{tab==="Pedidos"?<>
          <div className="flex flex-wrap justify-between gap-2"><h2 className="text-lg font-semibold">Pedidos registrados · {deliveries.length}</h2><button className={primary} disabled={!deliveries.length||busy} onClick={()=>setTab("Rutas")}>Continuar a rutas</button></div>
          {!quote&&!submittedReview&&!manualPreview&&<form onSubmit={add} className="mt-4 grid grid-cols-1 gap-3 sm:grid-cols-2">
          {fieldText("recipientName","Nombre de quien recibe")}{fieldText("phone","Teléfono de contacto","tel")}{fieldText("alternatePhone","Teléfono alternativo (opcional)","tel",false)}{fieldText("address","Dirección de entrega")}{fieldText("reference","Punto de referencia")}<details className="col-span-full rounded-lg border border-border p-2"><summary className="cursor-pointer text-sm">Datos del paquete (opcionales, para calcular capacidad)</summary><div className="mt-2 grid gap-2 sm:grid-cols-2">{fieldNumber("kg","Peso (kg)")}{fieldNumber("length","Largo (cm)")}{fieldNumber("width","Ancho (cm)")}{fieldNumber("height","Alto (cm)")}</div></details>
          {(["from","until"] as const).map(k=><label key={k}>{k==="from"?"Entrega desde":"Entrega hasta"}<input className={field} type="time" value={draft[k]} onChange={e=>setDraft(x=>({...x,[k]:e.target.value}))}/></label>)}
          <button className={primary} disabled={busy||(localPilot&&deliveries.length>=20)}>Agregar paquete</button></form>}
          <ul className="mt-4 space-y-2">{deliveries.map((d,i)=><li className="rounded-lg border border-border p-3" key={d.key}><strong>{i+1}. {d.recipientName}</strong><p>{d.address} · {d.reference}</p><p>{d.phone}{d.alternatePhone?` · Alternativo: ${d.alternatePhone}`:""}</p><p className="text-sm">{hasMeasuredLoad(d)?`${d.kg} kg · ${d.length} × ${d.width} × ${d.height} cm`:"Medidas o peso pendientes de revisión manual"}</p>{!quote&&!submittedReview&&!manualPreview&&<button className={button} disabled={busy} onClick={()=>remove(d.key)}>Quitar</button>}</li>)}</ul>
        </>:<>
          <h2 className="text-lg font-semibold">Organizar recorridos</h2><p>{deliveries.length} paquetes · {deliveries.reduce((n,d)=>n+d.kg,0)} kg</p>
          <label>Tipo de vehículo<select className={field} value={vehicle} disabled={!!quote||!!submittedReview||busy} onChange={e=>{setVehicle(e.target.value as Vehicle);setPlan(null);submitKeys.current=null;reviewKey.current=null}}>{["triciclo","moto","furgoneta","camion"].map(v=><option key={v}>{v}</option>)}</select></label>
          {!api.propose&&<p role="status" className="my-3 text-amber-900 dark:text-amber-200">Planificación real todavía no habilitada: se requieren geocodificación, geometría, capacidad y horarios validados por el servidor.</p>}
          <button className={primary} disabled={!api.propose||!deliveries.length||unknownLoads>0||manualPreview||busy||!!quote||!!submittedReview} onClick={()=>void propose()}>Proponer recorridos</button>
          {unknownLoads>0&&!manualPreview&&<div className="rounded-lg border p-3 text-sm"><p>{unknownLoads} paquete(s) con peso o dimensiones sin informar. TukTuk debe revisar capacidad manualmente antes de cotizar.</p><button className={primary} disabled={busy} onClick={()=>{setManualPreview(true);setTab("Seguimiento")}}>Preparar solicitud para revisión manual (prueba)</button></div>}{manualPreview&&<p>Solicitud de revisión manual preparada localmente; todavía no se ha enviado.</p>}{plan&&<><h3 className="mt-3 font-semibold">{plan.routes.length} recorridos propuestos</h3>{plan.routes.map((r,i)=><div key={i} className="mt-2 border border-border p-2">Recorrido {i+1} · {r.keys.length} entregas · {r.vehicle}</div>)}{reviewPilot?<><p className="mt-2 text-sm text-muted-foreground">Sin precio, conductores ni solicitud real.</p><button className={primary} disabled={busy||!!submittedReview} onClick={()=>void sendReview()}>Solicitar revisión de prueba</button></>:<button className={primary} disabled={!api.submit||busy||!!quote} onClick={()=>void submit()}>{localPilot?"Cotización real no habilitada":"Solicitar cotización"}</button>}</>}
          {quote&&<div className="mt-3 rounded-lg border border-[#e5a84e] p-3"><strong>Total empresa: {money(quote)}</strong><p>{quote.deliveries} entregas · {quote.routes} recorridos</p><button className={primary} disabled={!api.accept||busy||!!quote.acceptedAt} onClick={()=>void accept()}>Aceptar cotización</button></div>}
        </>}</section>{mapEmpty&&<details className={card+" company-portal-empty-map"}><summary>Mapa de entregas · vista esquemática</summary>{mapPreview}</details>}</div>}
      {tab==="Seguimiento"&&api.tracking?<CompanyTrackingMap loadVisualConfig={api.mode==="access-pilot"?loadCompanyApprovedMapConfig:undefined} key={company.id} load={()=>api.tracking!(company)} loadPosition={api.trackingPosition?(route)=>api.trackingPosition!(company,route):undefined}/>:null}
      {(tab==="Historial"||tab==="Seguimiento"&&!api.tracking)&&<section className={card}><h2 className="text-lg font-semibold">{tab==="Seguimiento"?"Seguimiento":"Historial de solicitudes"}</h2>
        {quote&&<p>{quote.acceptedAt?"Cotización aceptada":"Cotización pendiente"} · {money(quote)}. Sin asignación ni GPS operativo.</p>}
        {manualPreview&&<div className="rounded-lg border p-3"><strong>Revisión manual pendiente (vista de prueba)</strong><p>{deliveries.length} paquetes; {unknownLoads} por valorar. No se ha creado una solicitud real.</p><button className={button} onClick={()=>{setManualPreview(false);setTab("Pedidos")}}>Volver al borrador</button></div>}{reviewPilot&&<div className="space-y-3"><div className="flex flex-wrap gap-2"><button className={button} onClick={()=>void refreshReviews()}>Actualizar pruebas</button>{submittedReview&&<button className={primary} onClick={newReview}>Nueva prueba</button>}</div>{reviewError&&<p role="alert">{reviewError}</p>}{reviews.filter(r=>tab==="Historial"?r.state!=="pending":r.state==="pending").map(r=><article className="rounded-lg border p-3" key={r.id}><strong>{reviewLabels[r.state]}</strong><p>{r.delivery_count} entregas · {r.route_counts.length} recorridos · {r.vehicle}</p><p>{r.route_counts.join(" + ")} paquetes por recorrido</p>{r.reason&&<p>{reviewReasons[r.reason]}</p>}<p className="text-sm text-muted-foreground">Prueba sin operación ni cobro · {new Date(r.created_at).toLocaleDateString("es-CU")}</p></article>)}{!reviewError&&!reviews.filter(r=>tab==="Historial"?r.state!=="pending":r.state==="pending").length&&<p>{tab==="Historial"?"No hay pruebas cerradas.":"No hay solicitudes de prueba pendientes."}</p>}</div>}
        {orderError&&<p role="alert">{orderError}</p>}{!reviewPilot&&orders.length===0&&!quote&&<p>{localPilot&&deliveries.length?"Borrador local, no enviado. No hay solicitudes registradas.":"No hay solicitudes registradas."}</p>}
        {orders.map(o=><button key={o.id} className={button} disabled={busy} onClick={()=>void openOrder(o)}>Pedido {o.id.slice(0,8)} · {new Date(o.created_at).toLocaleDateString("es-CU")}</button>)}
        {detail&&<div><h3>Detalle {detail.order.id.slice(0,8)}</h3>{detail.quotes.map(q=><p key={q.id}>{q.acceptedAt?"Aceptada":"Propuesta"}: {money(q)}</p>)}<p>{detail.contacts.length} entregas · {detail.routes.length} recorridos</p><ul>{detail.contacts.map(c=><li className="rounded border border-border p-2" key={c.id}>{c.recipient_name} · {c.address} · {c.phone}{c.alternate_phone?` · Alternativo: ${c.alternate_phone}`:""} · {c.reference}</li>)}</ul></div>}
      </section>}
      {tab==="Entregas"&&<section className={card}><h2 className="text-lg font-semibold">Comprobantes de entrega</h2><p>No hay comprobantes operativos disponibles. Se exigirá nombre del receptor, firma y foto privada asociados a cada parada.</p></section>}</>}
      </>}
      </>}
    </main></div>;
}
