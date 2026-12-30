import {useEffect,useRef,useState} from "react";
import {Button} from "@/components/ui/button";
import {Input} from "@/components/ui/input";
import {loadHavanaOpenIndex} from "./havana-open-geocoder";
import {invitationId} from "@/features/empresas-candidate/portal-model";
type PointReview={id:string;parcel_key:string;lat:number;lon:number;note:string};
type Parcel={parcel_key:string;recipient_name:string;address:string;reference?:string};
function parse(v:unknown):PointReview[]{
 if(!Array.isArray(v)||v.length>501)throw Error("REVIEW");
 return v.map(r=>{if(!r||typeof r!=="object"||!invitationId(r.id)||typeof r.parcel_key!=="string"||typeof r.lat!=="number"||typeof r.lon!=="number"||typeof r.note!=="string")throw Error("REVIEW");return r});
}
export function CompanyLocationReviewPanel({intake,draft,pickup,parcels,rpc}:{intake:string;draft:string;pickup:string;parcels:Parcel[];rpc:(name:string,args:Record<string,unknown>)=>Promise<unknown>}){
 const [open,setOpen]=useState(false),[reviews,setReviews]=useState<PointReview[]>([]),[key,setKey]=useState(""),[lat,setLat]=useState(""),[lon,setLon]=useState(""),[note,setNote]=useState(""),[busy,setBusy]=useState(false),[status,setStatus]=useState("");
 const gen=useRef(0),locked=useRef(false),retry=useRef<{sig:string;id:string}|null>(null);
 useEffect(()=>{return()=>{gen.current++}},[draft]);
 async function load(){const r=parse(await rpc("admin_tuktuk_company_osm_reviews_v5",{p_intake:intake,p_draft:draft}));setReviews(r);return r}
 async function choose(k:string,list=reviews){const g=++gen.current;setKey(k);setLat("");setLon("");setNote("");retry.current=null;setStatus("");const old=list.find(r=>r.parcel_key===k);
   if(old){setLat(String(old.lat));setLon(String(old.lon));setNote(old.note);return}
   try{const p=parcels.find(x=>x.parcel_key===k),ix=await loadHavanaOpenIndex(),candidate=ix.locate(p?.address??pickup,p?.reference??"");if(g!==gen.current)return;
     if(candidate){setLat(String(candidate.point.lat));setLon(String(candidate.point.lon));setStatus(candidate.precision==="address"?"Sugerencia de dirección exacta; confirma solo si la revisaste.":"Tramo aproximado: confirma o corrige el punto real.")}
     else setStatus("Sin ubicación automática. Indica coordenadas solo si están verificadas.");
   }catch{if(g===gen.current)setStatus("Sin sugerencia disponible.")}}
 async function toggle(){if(open){setOpen(false);return}if(locked.current)return;locked.current=true;setBusy(true);try{const r=await load();setOpen(true);await choose("",r)}catch{setStatus("No se pudo consultar ubicaciones revisadas.")}finally{setBusy(false);locked.current=false}}
 async function save(){if(locked.current)return;const x=Number(lat),y=Number(lon);if(!lat.trim()||!lon.trim()||!Number.isFinite(x)||!Number.isFinite(y)||x<22.87||x>23.23||y< -82.60||y> -82.10||note.trim().length<3){setStatus("Comprueba las coordenadas y la referencia de verificación.");return}
  locked.current=true;setBusy(true);try{const args={p_intake:intake,p_draft:draft,p_parcel_key:key,p_lat:x,p_lon:y,p_note:note.trim()},sig=JSON.stringify(args);if(retry.current?.sig!==sig)retry.current={sig,id:crypto.randomUUID()};const id=await rpc("admin_tuktuk_company_review_osm_point_v4",{...args,p_request:retry.current.id});if(!invitationId(id))throw Error("REVIEW");const r=(await load()).find(v=>v.parcel_key===key);if(!r||r.id!==id||r.lat!==x||r.lon!==y)throw Error("REVIEW");setStatus("Ubicación revisada guardada para este recorrido.");retry.current=null}
  catch{setStatus("No se pudo guardar. Actualiza y comprueba que el recorrido no esté confirmado.")}finally{setBusy(false);locked.current=false}}
 return <section className="rounded border p-2 space-y-2" aria-label="Revisar ubicaciones"><Button variant="outline" size="sm" disabled={busy} onClick={()=>void toggle()}>{open?"Cerrar revisión de puntos":"Revisar ubicaciones pendientes"}</Button>{status&&<p role="status" className="text-xs">{status}</p>}{open&&<>
 <p className="text-xs text-muted-foreground">Solo corrige o confirma puntos que conozcas. No es necesario revisar direcciones exactas que resuelve el sistema.</p>
 <label>Ubicación<select className="block w-full rounded border p-2" disabled={busy} value={key} onChange={e=>void choose(e.target.value)}><option value="">Recogida · {pickup}</option>{parcels.map(p=><option value={p.parcel_key} key={p.parcel_key}>{p.recipient_name} · {p.address}</option>)}</select></label>
 <div className="grid gap-2 sm:grid-cols-2"><label>Latitud<Input value={lat} disabled={busy} onChange={e=>setLat(e.target.value)} inputMode="decimal"/></label><label>Longitud<Input value={lon} disabled={busy} onChange={e=>setLon(e.target.value)} inputMode="decimal"/></label></div>
 <label>Cómo se verificó<Input value={note} disabled={busy} maxLength={160} placeholder="Referencia comprobada" onChange={e=>setNote(e.target.value)}/></label><Button size="sm" disabled={busy} onClick={()=>void save()}>Confirmar ubicación revisada</Button></>}</section>
}
