import { useEffect, useMemo, useRef, useState } from "react";
import { MarketplaceDispatchReference, useDispatchReferenceReady } from "@/features/admin/MarketplaceDispatchReference";
import MarketplaceServiceShareButton from "@/features/admin/MarketplaceServiceShareButton";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { CalendarClock, CheckCircle2, Plus, Route, ShieldCheck, Trash2 } from "lucide-react";
import { toast } from "sonner";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import { getSupabaseClient } from "@/lib/supabase";
import { scheduledPickupIso, scheduledPriceCUP, scheduledDurationMinutes } from "@/lib/marketplace-scheduled-assignment";
import { useMarketplaceServerClock } from "@/lib/use-marketplace-server-clock";
import { formatHavanaLocalInput } from "@/lib/havana-official-time";

type Point = { lat:number; lon:number; label:string };
type Stop = { id: string; text: string; point: Point | null };
type Endpoint = { lat:number; lon:number; text:string };
type Customer = { id:string; display_name:string; whatsapp_phone:string };
type Proof = { route_proof_id:string; official_price:number; distance_km:number; duration_seconds:number; expires_at:string };
type Offer = {
 id:string; status:string; customer_name:string; origin_text:string; destination_text:string; waypoints:Point[];
 pickup_at:string; pickup_local:string; deadline_local:string; claim_deadline:string; quote_expires_at:string;
 price_cup:number; official_price:number; price_mode:"platform"|"manual"; passenger_count:number; vehicle_code:string;
 duration_minutes:number; distance_km:number; job_id:string|null; origin_area:string; destination_area:string;
};
const AREAS=["La Habana Vieja","Centro Habana","Plaza de la Revolución","Cerro","Diez de Octubre","Boyeros","Arroyo Naranjo",
 "La Lisa","Playa","Marianao","Regla","Guanabacoa","San Miguel del Padrón","Cotorro","Habana del Este"];
const VEHICLES:Record<string,string>={motorcycle:"Moto",bicitaxi:"Bicitaxi",tricycle:"Triciclo",light_car:"Auto"};
const statusLabels:Record<string,string>={draft:"Cotización pendiente",open:"Disponible a compatibles",claimed:"Asignada",cancelled:"Cancelada",expired:"Vencida"};
const formatCUP=(value:number)=>Number(value).toLocaleString("es-CU")+" CUP";
async function rpc<T>(name:string,args:Record<string,unknown>):Promise<T>{
 const {data,error}=await getSupabaseClient().rpc(name,args);
 if(error)throw error;return data as T;
}
function errorMessage(error:unknown){
 const raw=typeof error==="object"&&error!==null&&"message"in error?String(error.message):String(error);
 const labels:Record<string,string>={
  OPEN_SCHEDULED_DISABLED:"La oferta abierta aún no está habilitada para tu cuenta.",
  OPEN_SCHEDULED_ROUTE_OR_PRICE_CHANGED:"La ruta o tarifa oficial cambió. Verifica de nuevo y prepara otra cotización.",
  OPEN_SCHEDULED_QUOTE_EXPIRED:"Esta cotización venció. Prepara otra.",
  OPEN_SCHEDULED_CUSTOMER_OVERLAP:"El cliente ya tiene una reserva u oferta que coincide en el horario.",
  OPEN_SCHEDULED_FIELDS_INVALID:"Comprueba los datos, horario y duración.",
  SCHEDULED_USE_LINKED_JOB_CANCELLATION:"Cancela desde la carrera asignada, no desde la oferta abierta.",
 };
 return Object.entries(labels).find(([key])=>raw.includes(key))?.[1]??raw;
}
function pointFrom(value:unknown):Point|null{
 if(!value||typeof value!=="object")return null;
 const p=value as Record<string,unknown>,lat=Number(p.lat),lon=Number(p.lon),label=typeof p.label==="string"?p.label.trim():"";
 return Number.isFinite(lat)&&Number.isFinite(lon)&&lat>=18&&lat<=24.5&&lon>=-85.5&&lon<=-73&&label
   ? {lat,lon,label}:null;
}
function WaypointField({stop,index,onChange,onRemove}:{stop:Stop;index:number;onChange:(text:string,point:Point|null)=>void;onRemove:()=>void}){
 const [matches,setMatches]=useState<Point[]>([]);
 const lookup=useMutation({
  mutationFn:async(text:string)=>{
   const {data,error}=await getSupabaseClient().functions.invoke("marketplace-map-gateway",{body:{operation:"geocode",query:text}});
   if(error||data?.error)throw error??new Error("No se pudo localizar la parada");
   return {text,rows:(Array.isArray(data?.data)?data.data:[]).map(pointFrom).filter((p:Point|null):p is Point=>p!==null).slice(0,5)};
  },
  onSuccess:({text,rows})=>{if(text===stop.text.trim())setMatches(rows);},
  onError:(error)=>toast.error(errorMessage(error)),
 });
 return <div className="space-y-2 rounded-lg border border-border/60 p-2">
  <div className="flex items-center justify-between gap-2">
   <Label htmlFor={"open-stop-"+stop.id}>Parada {index+1}</Label>
   <Button size="sm" type="button" variant="ghost" onClick={onRemove} aria-label={"Eliminar parada "+(index+1)}><Trash2 className="h-4 w-4"/></Button>
  </div>
  <Input id={"open-stop-"+stop.id} maxLength={240} value={stop.text} placeholder="Dirección exacta"
   onChange={e=>{setMatches([]);onChange(e.target.value,null);}}/>
  {!stop.point ? <Button type="button" variant="outline" size="sm" disabled={stop.text.trim().length<3||lookup.isPending}
    onClick={()=>lookup.mutate(stop.text.trim())}>Buscar ubicación</Button>
    : <p className="text-xs text-emerald-200">Ubicación seleccionada</p>}
  {matches.length>0&&!stop.point?<div className="space-y-1">{matches.map((point,i)=><button type="button" key={i}
   className="block w-full rounded border border-border/60 p-2 text-left text-xs" onClick={()=>{onChange(point.label,point);setMatches([]);}}>{point.label}</button>)}</div>:null}
 </div>;
}
export default function MarketplaceOpenScheduledOffersPanel({active,projectId,customer,origin,destination,vehicleCode,notes,onOpenJob,onNextSegment,focusOfferId}:{
 active:boolean;projectId:string;customer:Customer|null;origin:Endpoint|null;destination:Endpoint|null;vehicleCode:string;notes:string;
 onOpenJob:(id:string)=>void;onNextSegment:()=>void;focusOfferId?:string;
}){
 const client=useQueryClient();
 const clock=useMarketplaceServerClock(active);
 const referencesReady=useDispatchReferenceReady(projectId,active);
 const focusedOffer=useRef<string|null>(null);
 const [pickup,setPickup]=useState("");
 const [passengers,setPassengers]=useState("1");
 const [stops,setStops]=useState<Stop[]>([]);
 const [originArea,setOriginArea]=useState("");
 const [destinationArea,setDestinationArea]=useState("");
 const [duration,setDuration]=useState("30");
 const [lead,setLead]=useState("15");
 const [mode,setMode]=useState<"platform"|"manual">("platform");
 const [manualPrice,setManualPrice]=useState("");
 const [reason,setReason]=useState("");
 const [proofState,setProofState]=useState<{key:string;proof:Proof}|null>(null);
 const [request,setRequest]=useState<{key:string;fingerprint:string}|null>(null);
 const [selectedDraft,setSelectedDraft]=useState<{row:Offer;fingerprint:string|null}|null>(null);
 const [excerpt,setExcerpt]=useState("");
 const [channel,setChannel]=useState("whatsapp");
 const [reviewed,setReviewed]=useState(false);
 const iso=scheduledPickupIso(pickup,clock.now);
 const passengerCount=/^[1-8]$/.test(passengers)?Number(passengers):null;
 const durationNumber=scheduledDurationMinutes(duration);
 const leadMinutes=/^\d{1,4}$/.test(lead)&&Number(lead)>=1&&Number(lead)<=1440?Number(lead):null;
 const deadline=iso&&leadMinutes!==null?new Date(Date.parse(iso)-leadMinutes*60_000).toISOString():null;
 const routeInput=useMemo(()=>origin&&destination&&iso&&passengerCount!==null&&stops.every(s=>s.point!==null)?{
 pickup_at:iso,vehicle_code:vehicleCode,passenger_count:passengerCount,
 origin:{lat:origin.lat,lon:origin.lon,label:origin.text.trim()},
 destination:{lat:destination.lat,lon:destination.lon,label:destination.text.trim()},
 waypoints:stops.map(s=>s.point!),
 }:null,[origin,destination,iso,passengerCount,vehicleCode,stops]);
 const routeFingerprint=routeInput?JSON.stringify(routeInput):"";
 const proofForForm=proofState?.key===routeFingerprint?proofState.proof:null;
 const proof=proofForForm&&clock.now!==null&&Date.parse(proofForForm.expires_at)>clock.now?proofForForm:null;
 const effective=mode==="manual"?scheduledPriceCUP(manualPrice):proofForForm?.official_price??null;
 const fingerprint=JSON.stringify({customer:customer?.id,routeFingerprint,proof:proofForForm?.route_proof_id,originArea,destinationArea,durationNumber,deadline,mode,effective,reason:reason.trim(),notes:notes.trim()});
 const eligible=active&&!!customer&&!!proof&&!!originArea&&!!destinationArea&&durationNumber!==null
  &&durationNumber*60>=proof.duration_seconds&&effective!==null&&!!deadline&&clock.now!==null&&Date.parse(deadline)>clock.now+60_000
  &&(mode==="platform"||reason.trim().length>=3);
 const listKey=["care-open-scheduled-offers",projectId];
 const offers=useQuery({queryKey:listKey,queryFn:()=>rpc<Offer[]>("admin_list_marketplace_open_scheduled_offers",{p_project_id:projectId}),
 enabled:active,refetchInterval:active?30_000:false,refetchIntervalInBackground:false});
 useEffect(()=>{
  if(!active||!focusOfferId){focusedOffer.current=null;return;}
  if(focusedOffer.current===focusOfferId||!offers.data?.some(row=>row.id===focusOfferId))return;
  focusedOffer.current=focusOfferId;
  document.getElementById("dispatch-open-offer-"+focusOfferId)?.scrollIntoView({block:"center"});
 },[active,focusOfferId,offers.data]);
 const verify=useMutation({
  mutationFn:async()=>{
   if(!routeInput||!routeFingerprint||scheduledPickupIso(pickup,clock.current())!==iso)throw new Error("Completa ruta, hora y pasajeros; verifica la hora del servidor.");
   const {data,error}=await getSupabaseClient().functions.invoke("marketplace-map-admin-gateway",{
    body:{operation:"care_open_scheduled_route_verify_v1",project_id:projectId,...routeInput}});
   if(error||data?.error||!data?.data?.route_proof_id)throw error??new Error("No se pudo verificar la ruta.");
   return {key:routeFingerprint,proof:data.data as Proof};
  },
  onSuccess:result=>{setProofState(result);toast.success("Recorrido y tarifa oficial verificados.");},
  onError:error=>toast.error(errorMessage(error)),
 });
 const prepare=useMutation({
  mutationFn:async({key,currentFingerprint}:{key:string;currentFingerprint:string})=>{
   const now=clock.current();
   if(!eligible||!customer||!proof||!deadline||durationNumber===null||effective===null||now===null||scheduledPickupIso(pickup,now)!==iso||Date.parse(proof.expires_at)<=now||Date.parse(deadline)<=now+60_000)throw new Error("Completa la cotización y verifica la hora del servidor.");
   const row=await rpc<Offer>("admin_prepare_marketplace_open_scheduled_offer",{
    p_project_id:projectId,p_customer_id:customer.id,p_request_key:key,p_route_proof_id:proof.route_proof_id,
    p_origin_area:originArea,p_destination_area:destinationArea,p_duration_minutes:durationNumber,p_claim_deadline:deadline,
    p_price_mode:mode,p_expected_official_price:proof.official_price,p_manual_price:mode==="manual"?effective:null,
    p_manual_reason:mode==="manual"?reason.trim():null,p_notes:notes.trim()||null,
   });
   return {row,fingerprint:currentFingerprint};
  },
  onSuccess:result=>{setSelectedDraft(result);setReviewed(false);setExcerpt("");void client.invalidateQueries({queryKey:listKey});
   toast.success("Cotización guardada; todavía no se ofreció a conductores.");},
  onError:error=>toast.error(errorMessage(error)),
 });
 const publish=useMutation({
  mutationFn:(row:Offer)=>{
   const now=clock.current();
   if(now===null||Date.parse(row.quote_expires_at)<=now||Date.parse(row.claim_deadline)<=now)throw new Error("La cotización venció o no se pudo comprobar la hora del servidor.");
   return rpc<Offer>("admin_publish_marketplace_open_scheduled_offer",{
    p_project_id:projectId,p_offer_id:row.id,p_accepted_price:row.price_cup,p_accepted_pickup:row.pickup_at,
    p_channel:channel,p_acceptance_excerpt:excerpt.trim(),
   });
  },
  onSuccess:()=>{setSelectedDraft(null);setRequest(null);setExcerpt("");setReviewed(false);setProofState(null);
   void client.invalidateQueries({queryKey:listKey});toast.success("Oferta programada publicada para conductores compatibles. Aún no asignada.");},
  onError:error=>toast.error(errorMessage(error)),
 });
 const cancel=useMutation({
  mutationFn:(id:string)=>rpc<Offer>("admin_cancel_marketplace_open_scheduled_offer",{p_project_id:projectId,p_offer_id:id}),
  onSuccess:row=>{if(selectedDraft?.row.id===row.id)setSelectedDraft(null);
   void client.invalidateQueries({queryKey:listKey});toast.success("Oferta cancelada.");},
  onError:error=>toast.error(errorMessage(error)),
 });
 const draft=selectedDraft?.row??null;
 const draftCurrent=!!selectedDraft&&(selectedDraft.fingerprint===null||selectedDraft.fingerprint===fingerprint);
 const quoteText=draft?[
  "TUKTUK | Cotización de reserva",
  "Recogida: "+draft.pickup_local+" (hora de Cuba)",
  "Origen: "+draft.origin_text,
  ...((draft.waypoints??[]).map((p,i)=>"Parada "+(i+1)+": "+p.label)),
  "Destino: "+draft.destination_text,
  "Pasajeros: "+draft.passenger_count,
  "Vehículo: "+(VEHICLES[draft.vehicle_code]??draft.vehicle_code),
  "Precio total: "+formatCUP(draft.price_cup),
  "Referencia: "+draft.id.slice(0,8).toUpperCase(),
  "Confirma este importe, recorrido y horario. La reserva todavía no está asignada.",
 ].join("\n"):"";
 const canPublish=!!draft&&draft.status==="draft"&&clock.now!==null&&Date.parse(draft.quote_expires_at)>clock.now&&Date.parse(draft.claim_deadline)>clock.now&&draftCurrent&&reviewed&&excerpt.trim().length>=2;
 useEffect(()=>{if(!active){setSelectedDraft(null);setProofState(null);setRequest(null);setReviewed(false);setExcerpt("");}},[active,projectId]);
 if(!active)return null;
 const reset=()=>{setSelectedDraft(null);setProofState(null);setRequest(null);setReviewed(false);setExcerpt("");setStops([]);
  setManualPrice("");setReason("");setMode("platform");setPickup("");setPassengers("1");setOriginArea("");setDestinationArea("");setDuration("30");setLead("15");onNextSegment();};
 return <section aria-label="Oferta abierta programada" className="min-w-0 space-y-3 rounded-[22px] border border-cyan-400/30 bg-background/85 p-4 admin-graphite-panel">
  <header><h3 className="flex items-center gap-2 text-lg font-semibold"><CalendarClock className="h-5 w-5 text-cyan-300"/>03 · Programar y ofrecer</h3>
   <p className="text-xs text-muted-foreground">Todos los conductores compatibles podrán verla y solo el primero que confirme recibirá la reserva. No es una carrera inmediata.</p></header>
  {clock.now===null?<div role={clock.syncing?"status":"alert"} className="flex flex-wrap items-center gap-2 text-xs text-muted-foreground"><span>{clock.syncing?"Comprobando la hora de Cuba con el servidor…":"No se pudo comprobar la hora del servidor. Actualízala para programar."}</span><Button type="button" size="sm" variant="ghost" onClick={clock.refresh}>Actualizar hora</Button></div>:<p className="text-xs text-muted-foreground">Hora de Cuba verificada: {formatHavanaLocalInput(new Date(clock.now)).replace("T"," · ")}</p>}
  <div className="grid gap-3 sm:grid-cols-2">
   <div><Label htmlFor="open-pickup">Recogida (hora de Cuba)</Label><Input id="open-pickup" type="datetime-local" value={pickup} onChange={e=>setPickup(e.target.value)}/></div>
   <div><Label htmlFor="open-passengers">Pasajeros</Label><Input id="open-passengers" type="number" min={1} max={8} step={1} value={passengers} onChange={e=>setPassengers(e.target.value)}/></div>
   <div><Label htmlFor="open-origin-area">Municipio de origen (visible en oferta)</Label><select id="open-origin-area" value={originArea} onChange={e=>setOriginArea(e.target.value)}
    className="h-10 w-full rounded-md border border-border bg-background px-2 text-sm"><option value="">Selecciona</option>{AREAS.map(a=><option key={a}>{a}</option>)}</select></div>
   <div><Label htmlFor="open-destination-area">Municipio de destino (visible en oferta)</Label><select id="open-destination-area" value={destinationArea} onChange={e=>setDestinationArea(e.target.value)}
    className="h-10 w-full rounded-md border border-border bg-background px-2 text-sm"><option value="">Selecciona</option>{AREAS.map(a=><option key={a}>{a}</option>)}</select></div>
   <div><Label htmlFor="open-duration">Duración prevista (min, incluye espera)</Label><Input id="open-duration" type="number" min={5} max={720} value={duration} onChange={e=>setDuration(e.target.value)}/></div>
   <div><Label htmlFor="open-deadline">Cerrar oferta antes de recogida (min)</Label><Input id="open-deadline" type="number" min={1} max={1440} value={lead} onChange={e=>setLead(e.target.value)}/></div>
  </div>
  <div className="space-y-2"><p className="text-sm font-semibold">Paradas intermedias en el orden del recorrido</p>
   {stops.map((stop,index)=><WaypointField key={stop.id} stop={stop} index={index}
      onChange={(text,point)=>setStops(items=>items.map(item=>item.id===stop.id?{...item,text,point}:item))}
      onRemove={()=>setStops(items=>items.filter(item=>item.id!==stop.id))}/>)}
   <Button type="button" size="sm" variant="outline" disabled={stops.length>=20}
    onClick={()=>setStops(items=>[...items,{id:crypto.randomUUID(),text:"",point:null}])}><Plus className="mr-1 h-4 w-4"/>Añadir parada</Button></div>
  <Button type="button" variant="outline" className="w-full" disabled={!routeInput||verify.isPending} onClick={()=>verify.mutate()}>
   <Route className="mr-1 h-4 w-4"/>{verify.isPending?"Verificando recorrido…":"Verificar ruta y calcular tarifa para la hora programada"}</Button>
  {proof?<div className="rounded-xl border border-cyan-400/20 p-3 space-y-2"><p className="text-sm">Ruta: {proof.distance_km.toFixed(2)} km · {Math.ceil(proof.duration_seconds/60)} min</p>
    <p className="text-sm font-semibold">Tarifa oficial: {formatCUP(proof.official_price)}</p></div>:null}
  <fieldset className="space-y-2 rounded-xl border border-border p-3"><legend className="px-1 text-sm font-semibold">Importe de la reserva</legend>
   <label className="flex gap-2 items-center text-sm"><input type="radio" name="open-price-mode" checked={mode==="platform"} onChange={()=>setMode("platform")}/>Precio de plataforma</label>
   <label className="flex gap-2 items-center text-sm"><input type="radio" name="open-price-mode" checked={mode==="manual"} onChange={()=>setMode("manual")}/>Precio manual autorizado</label>
   {mode==="manual"?<><Label htmlFor="open-manual-price">Importe (CUP sin centavos)</Label><Input id="open-manual-price" inputMode="numeric" maxLength={6} value={manualPrice} onChange={e=>setManualPrice(e.target.value)}/>
     <Label htmlFor="open-manual-reason">Motivo privado del importe manual</Label><Textarea id="open-manual-reason" maxLength={240} rows={2} value={reason} onChange={e=>setReason(e.target.value)}/></>:null}
   {effective!==null?<p className="font-semibold text-emerald-200">Importe a confirmar: {formatCUP(effective)}</p>:null}
  </fieldset>
  {!customer?<p className="text-xs text-amber-200">Identifica la ficha del cliente previamente.</p>:null}
  <Button type="button" className="w-full" disabled={!eligible||prepare.isPending||!!draft} onClick={()=>{
    const key=request?.fingerprint===fingerprint?request.key:crypto.randomUUID();setRequest({key,fingerprint});prepare.mutate({key,currentFingerprint:fingerprint});
  }}>{prepare.isPending?"Guardando…":"Preparar cotización programada"}</Button>
  {draft?<div className="space-y-2 rounded-xl border border-emerald-400/30 p-3">
    <p className="text-sm font-semibold">Referencia de cotización {draft.id.slice(0,8).toUpperCase()} · {formatCUP(draft.price_cup)}</p>
    <MarketplaceDispatchReference projectId={projectId} kind="open_offer" id={draft.id} />
    {!draftCurrent?<p role="alert" className="text-xs text-amber-200">El formulario cambió. Recupera esta cotización guardada desde la lista o cancélala antes de preparar otra.</p>:null}
    <Textarea aria-label="Cotización programada para el cliente" readOnly rows={8} value={quoteText}/>
    <Button type="button" variant="outline" size="sm" onClick={async()=>{try{await navigator.clipboard.writeText(quoteText);toast.success("Cotización copiada.");}catch{toast.error("Selecciona el texto para copiarlo.");}}}>Copiar cotización</Button>
    <Label htmlFor="open-confirm-channel">Canal de aceptación</Label><select id="open-confirm-channel" value={channel} onChange={e=>{setChannel(e.target.value);setReviewed(false);}}
     className="h-10 w-full rounded-md border border-border bg-background px-2 text-sm"><option value="whatsapp">WhatsApp</option><option value="phone">Llamada</option><option value="sms">SMS</option><option value="in_person">En persona</option></select>
    <Label htmlFor="open-acceptance">Evidencia de aceptación del precio, ruta y hora</Label><Textarea id="open-acceptance" maxLength={240} rows={2} value={excerpt}
     onChange={e=>{setExcerpt(e.target.value);setReviewed(false);}}/>
    <label className="flex items-start gap-2 text-xs"><input type="checkbox" checked={reviewed} onChange={e=>setReviewed(e.target.checked)}/>Confirmé personalmente que el cliente aceptó esta ruta, recogida e importe.</label>
    <Button type="button" className="w-full" disabled={!canPublish||publish.isPending} onClick={()=>{
      if(window.confirm("¿Publicar oferta programada de "+formatCUP(draft.price_cup)+" para "+draft.pickup_local+"? Solo la tomará el primer conductor compatible que acepte; aún no se asigna."))publish.mutate(draft);
    }}><ShieldCheck className="mr-1 h-4 w-4"/>{publish.isPending?"Publicando…":"Publicar oferta a compatibles"}</Button>
    <Button type="button" variant="ghost" onClick={()=>{if(window.confirm("¿Cancelar esta cotización guardada?"))cancel.mutate(draft.id);}}>Cancelar cotización</Button>
   </div>:null}
  <div className="space-y-2 border-t border-border pt-3"><h4 className="font-semibold">Ofertas programadas</h4>
   <Button type="button" variant="outline" size="sm" onClick={()=>void offers.refetch()}>Actualizar ofertas</Button>
   {offers.isError?<p role="alert" className="text-xs text-amber-200">No se pudieron cargar las ofertas.</p>:null}
   {(offers.data??[]).map((row,index)=><article key={row.id} id={"dispatch-open-offer-"+row.id} className={"space-y-1 rounded-lg border p-2 text-xs "+(row.id===focusOfferId?"border-cyan-400 ring-2 ring-cyan-400/40":"border-border/60")}>
    <p className="font-semibold">{row.pickup_local} · {formatCUP(row.price_cup)} · {statusLabels[row.status]??row.status}</p>
    <p>{row.customer_name} · {row.origin_text} → {row.destination_text} ({row.passenger_count} pasajeros)</p>
    {(index<12 || row.id===focusOfferId) ? <MarketplaceDispatchReference projectId={projectId} kind="open_offer" id={row.id} /> : null}
    {row.status==="open" && referencesReady ? <MarketplaceServiceShareButton projectId={projectId} offerId={row.id} /> : null}
    {row.status==="draft"?<Button type="button" variant="outline" size="sm" onClick={()=>{setSelectedDraft({row,fingerprint:null});setExcerpt("");setReviewed(false);}}>Recuperar cotización</Button>:null}
    {row.status==="open"?<Button type="button" variant="ghost" size="sm" disabled={cancel.isPending} onClick={()=>{if(window.confirm("¿Retirar esta oferta antes de asignar?"))cancel.mutate(row.id);}}>Retirar oferta</Button>:null}
    {row.job_id?<Button type="button" variant="outline" size="sm" onClick={()=>onOpenJob(row.job_id!)}><CheckCircle2 className="mr-1 h-4 w-4"/>Ver carrera asignada</Button>:null}
   </article>)}
  </div>
  <Button type="button" variant="outline" size="sm" onClick={reset}>Preparar otro tramo</Button>
 </section>;
}
