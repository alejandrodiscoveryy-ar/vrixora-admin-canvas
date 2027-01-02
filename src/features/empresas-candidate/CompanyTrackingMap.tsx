import {useCallback,useEffect,useMemo,useRef,useState,type KeyboardEvent,type ReactNode} from "react";
import "./company-tracking-layout.css";
import {CompanyApprovedBasemap,type CompanyApprovedMapConfig,type CompanyMapProjector} from "./CompanyApprovedBasemap";
import {RefreshCw,Navigation,MapPin,X} from "lucide-react";
import {Button} from "@/components/ui/button";
import {loadHavanaRoadGraph} from "../admin/havana-road-graph";
import {loadHavanaOpenIndex} from "../admin/havana-open-geocoder";
import {marketplaceRouteStyle} from "@/lib/marketplace-route-style";
import {gpsCurrentlyVisible,activeFocusedRoute,TRACKING_LIST_MS,TRACKING_FOCUSED_MS,type TrackingGPS,type TrackingSnapshot,type TrackingRoute,type TrackingPoint,type TrackingState,type StopState} from "./company-tracking-model";
const W=640,H=420,PAD=30;
type MapFrame={width:number;height:number};
const NORMAL_FRAME:MapFrame={width:W,height:H};
// Expanded geometry must use the actual viewport proportions, not a scaled
// landscape image. Keep the ordinary frame stable and observe only expansion.
function useMapFrame(expanded:boolean){
 const node=useRef<HTMLDivElement|null>(null),[measured,setMeasured]=useState<MapFrame>(NORMAL_FRAME);
 useEffect(()=>{
  const el=node.current;if(!expanded||!el)return;
  const measure=()=>{
   const width=el.clientWidth,height=el.clientHeight;
   if(width>=64&&height>=64)setMeasured(old=>old.width===width&&old.height===height?old:{width,height});
  };
  measure();const observer=typeof ResizeObserver==="undefined"?null:new ResizeObserver(measure);
  observer?.observe(el);window.addEventListener("resize",measure);
  return()=>{observer?.disconnect();window.removeEventListener("resize",measure)};
 },[expanded]);
 return {ref:node,frame:expanded?measured:NORMAL_FRAME};
}
const routeText:Record<TrackingState,string>={assigned:"Asignado",in_service:"En reparto",completed:"Completado",cancelled:"Cancelado",interrupted:"Interrumpido"};
const stopText:Record<StopState,string>={pending:"Pendiente",delivered:"Entregado",incident:"Incidencia",cancelled:"Cancelado",not_performed:"No realizada"};
const colors={pending:"#2563eb",delivered:"#16a34a",incident:"#ea580c",cancelled:"#737373",not_performed:"#737373",assigned:"#2563eb",in_service:"#0891b2",completed:"#16a34a",interrupted:"#ea580c"};
type Load=()=>Promise<TrackingSnapshot>;
type LoadPosition=(route:TrackingRoute)=>Promise<TrackingGPS|null>;
export type MapStopDetail={ordinal:number;recipient:string;address:string;phone:string|null;state?:StopState};
export type LoadMapStop=(route:TrackingRoute,ordinal:number)=>Promise<MapStopDetail|null>;
export type LoadOwnerMapStop=(ordinal:number)=>Promise<MapStopDetail|null>;
function projection(routes:TrackingRoute[],zoom=1,frame:MapFrame=NORMAL_FRAME){
 return projectionPoints(routes.flatMap(r=>[...(r.pickup?[r.pickup]:[]),...r.geometry,...r.stops,...(r.gps?[r.gps]:[])]),zoom,frame);
}
function projectionPoints(points:TrackingPoint[],zoom=1,frame:MapFrame=NORMAL_FRAME){
 const {width:W,height:H}=frame;
 if(!points.length)return null;
 let minX=Infinity,maxX=-Infinity,minY=Infinity,maxY=-Infinity;
 for(const p of points){minX=Math.min(minX,p.lon);maxX=Math.max(maxX,p.lon);minY=Math.min(minY,p.lat);maxY=Math.max(maxY,p.lat)}
 const midX=(minX+maxX)/2,midY=(minY+maxY)/2,cos=Math.cos(midY*Math.PI/180),scale=Math.min((W-2*PAD)/Math.max(.002,(maxX-minX)*cos),(H-2*PAD)/Math.max(.002,maxY-minY))*zoom;
 return {width:W,height:H,xy:(p:TrackingPoint)=>[W/2+(p.lon-midX)*cos*scale,H/2-(p.lat-midY)*scale],minX:midX-W/2/scale/cos,maxX:midX+W/2/scale/cos,minY:midY-H/2/scale,maxY:midY+H/2/scale};
}
function Basemap({project}:{project:NonNullable<ReturnType<typeof projection>>}){
 const {width:W,height:H}=project;
 const canvas=useRef<HTMLCanvasElement>(null),[ready,setReady]=useState(false),[dark,setDark]=useState(()=>typeof document!=="undefined"&&(document.documentElement.classList.contains("dark")||document.documentElement.dataset.theme==="dark"));
 useEffect(()=>{const root=document.documentElement;const watch=new MutationObserver(()=>setDark(root.classList.contains("dark")||root.dataset.theme==="dark"));watch.observe(root,{attributes:true,attributeFilter:["class","data-theme"]});return()=>watch.disconnect()},[]);
 useEffect(()=>{let cancelled=false;setReady(false);
 void Promise.all([loadHavanaRoadGraph(),loadHavanaOpenIndex().catch(()=>null)]).then(([g,index])=>{const c=canvas.current,ctx=c?.getContext("2d");if(cancelled||!c||!ctx)return;
 ctx.fillStyle=dark?"#1d2933":"#eef1ed";ctx.fillRect(0,0,W,H);
 ctx.beginPath();
 // Public local network and labels, not external tile/route requests.
 for(let i=0;i<g.to.length;i++){const a=g.from[i],b=g.to[i];if(a>b)continue;
 const p=g.point(a),q=g.point(b);if((p.lon<project.minX&&q.lon<project.minX)||(p.lon>project.maxX&&q.lon>project.maxX)||(p.lat<project.minY&&q.lat<project.minY)||(p.lat>project.maxY&&q.lat>project.maxY))continue;
 const [x,y]=project.xy(p),[u,v]=project.xy(q);ctx.moveTo(x,y);ctx.lineTo(u,v)}
 ctx.strokeStyle=dark?"#354550":"#c5cdd1";ctx.lineWidth=1.1;ctx.stroke();
 ctx.strokeStyle=dark?"#536574":"#ffffff";ctx.lineWidth=.5;ctx.stroke();
 // Actual mapped locality names; skip colliding labels instead of fabricating street names.
 const placed:{x:number;y:number;width:number}[]=[];ctx.textAlign="center";ctx.textBaseline="middle";ctx.lineJoin="round";
 for(const label of index?.mapLabels(project)??[]){let [x,y]=project.xy(label.point);if(x<28||x>W-28||y<18||y>H-18)continue;ctx.font=(label.kind==="city"||label.kind==="town"?"bold 11px ":"10px ")+"system-ui, sans-serif";const name=label.name.toLocaleUpperCase("es-CU"),width=ctx.measureText(name).width+10;
 if(x-width/2<3||x+width/2>W-3||placed.some(p=>Math.abs(p.y-y)<16&&Math.abs(p.x-x)<(p.width+width)/2))continue;placed.push({x,y,width});ctx.strokeStyle=dark?"#1d2933":"#eef1ed";ctx.lineWidth=3;ctx.strokeText(name,x,y);ctx.fillStyle=dark?"#c5d0d8":"#485866";ctx.fillText(name,x,y);if(placed.length>=22)break}
 setReady(true);
 }).catch(()=>{/* explicit fallback label */});return()=>{cancelled=true};
 },[project.minX,project.maxX,project.minY,project.maxY,W,H,dark]);
 return <><canvas ref={canvas} width={W} height={H} className="absolute inset-0 w-full h-full" style={{width:"100%",maxWidth:"100%"}} aria-hidden="true"/><span className="company-tracking-attribution absolute bottom-1 right-2 bg-background/90 px-1 text-[10px] text-muted-foreground">{ready?"Mapa local · © OpenStreetMap contributors":"Trazado sin fondo vial"}</span></>;
}
function CompanyMapSurface({project,config,children}:{project:NonNullable<ReturnType<typeof projection>>;config:CompanyApprovedMapConfig|null|undefined;children?:(xy:(p:TrackingPoint)=>number[])=>ReactNode}){
 const {width:W,height:H}=project;
 const configKey=config?config.mapStyle+"|"+config.accessToken:"",frameKey=JSON.stringify([configKey,W,H,project.minX,project.maxX,project.minY,project.maxY]), [remote,setRemote]=useState<{key:string;projector:CompanyMapProjector}|null>(null),[failedKey,setFailedKey]=useState<string|null>(null);
 const onProjection=useCallback((p:CompanyMapProjector|null)=>setRemote(p?{key:frameKey,projector:p}:null),[frameKey]);
 // Do not reset a synchronous constructor/WebGL failure in a parent effect.
 const onUnavailable=useCallback(()=>{setRemote(null);setFailedKey(configKey)},[configKey]);
 const fallback=config===null||!!config&&failedKey===configKey;
 const readyProjector=remote?.key===frameKey?remote.projector:null;
 const xy=(p:TrackingPoint)=>!fallback&&readyProjector?readyProjector(p):project.xy(p);
 return <>{fallback?<Basemap project={project}/>:config?<CompanyApprovedBasemap config={config} bounds={project} width={W} height={H} onProjection={onProjection} onUnavailable={onUnavailable}/>:<div className="absolute inset-0 bg-muted/60" aria-label="Cargando mapa base"/>}{!fallback&&!readyProjector&&<span className="company-tracking-attribution absolute bottom-1 right-2 bg-background/90 px-1 text-[10px] text-muted-foreground">Cargando mapa base…</span>}{children?.(xy)}</>;
}
function useMapExpansion(){
 const [expanded,setExpanded]=useState(false);
 useEffect(()=>{if(!expanded)return;const onKey=(event:globalThis.KeyboardEvent)=>{if(event.key==="Escape")setExpanded(false)};window.addEventListener("keydown",onKey);return()=>window.removeEventListener("keydown",onKey)},[expanded]);
 return [expanded,setExpanded] as const;
}
function MapZoom({zoom,onChange,expanded,onExpand}:{zoom:number;onChange:(n:number)=>void;expanded:boolean;onExpand:()=>void}){
 return <div className="company-tracking-zoom" aria-label="Controles del mapa"><Button variant="outline" size="sm" aria-label="Acercar mapa" disabled={zoom>=2.5} onClick={()=>onChange(Math.min(2.5,zoom*1.25))}>+</Button><Button variant="outline" size="sm" aria-label="Alejar mapa" disabled={zoom<=.75} onClick={()=>onChange(Math.max(.75,zoom/1.25))}>−</Button><Button variant="outline" size="sm" aria-label="Ajustar mapa" onClick={()=>onChange(1)}>⤢</Button><Button variant="outline" size="sm" aria-label={expanded?"Cerrar mapa ampliado":"Ampliar mapa"} aria-expanded={expanded} onClick={onExpand}>{expanded?"×":"⛶"}</Button></div>;
}
function StopPopup({ordinal,state,reference=false,load,onClose}:{ordinal:number;state:StopState;reference?:boolean;load?:()=>Promise<MapStopDetail|null>;onClose:()=>void}){
 const [detail,setDetail]=useState<MapStopDetail|null>(null),[pending,setPending]=useState(!!load),[failed,setFailed]=useState(false);
 useEffect(()=>{let mounted=true;setDetail(null);setPending(!!load);setFailed(false);const timer=window.setTimeout(()=>{if(!load)return;void load().then(d=>{if(mounted)setDetail(d)}).catch(()=>{if(mounted)setFailed(true)}).finally(()=>{if(mounted)setPending(false)})},140);return()=>{mounted=false;clearTimeout(timer)}},[load,ordinal]);
 return <section className="company-tracking-stop-popup" aria-label={`Entrega ${ordinal}`}><div className="company-tracking-stop-head"><strong>Entrega {ordinal}</strong><Button variant="ghost" size="icon" aria-label="Cerrar ficha de entrega" onClick={onClose}><X size={14}/></Button></div><span className="company-tracking-stop-state" style={{color:colors[detail?.state??state]}}>{stopText[detail?.state??state]}</span>
 {pending?<p role="status">Consultando ficha…</p>:detail?<><strong>{detail.recipient}</strong><p>{detail.address}</p>{detail.phone?(/^\+?[0-9() -]{4,32}$/.test(detail.phone)?<a href={`tel:${detail.phone}`}>{detail.phone}</a>:<span>{detail.phone}</span>):<small>Teléfono sin registrar</small>}{reference&&<small>Dirección registrada · punto aproximado · estado referencial.</small>}</>:<p>{failed?"Ficha privada no disponible.":"Sin ficha asociada accesible."}</p>}</section>;
}
function activateMarker(event:KeyboardEvent,run:()=>void){if(event.key==="Enter"||event.key===" "){event.preventDefault();run()}}
export function TrackingMapView({snapshot,selected,onSelect,history=false,loadStop,loadOwnerStop,visualConfig=null,visualLoading=false}:{snapshot:TrackingSnapshot;selected:string|null;onSelect:(id:string|null)=>void;history?:boolean;loadStop?:LoadMapStop;loadOwnerStop?:LoadOwnerMapStop;visualConfig?:CompanyApprovedMapConfig|null;visualLoading?:boolean}){
 const mapConfig=visualLoading?undefined:visualConfig;
 const visible=selected?snapshot.routes.filter(r=>r.id===selected):snapshot.routes;
 const [expanded,setExpanded]=useMapExpansion();
 const {ref:mapRef,frame}=useMapFrame(expanded),{width:W,height:H}=frame;
 const [zoom,setZoom]=useState(1),[stop,setStop]=useState<{routeId:string;ordinal:number}|null>(null);useEffect(()=>{setZoom(1);setStop(null);setExpanded(false)},[selected]);
 const stopRoute=stop?snapshot.routes.find(r=>r.id===stop.routeId):undefined;
 const stopState=stopRoute?.stops.find(p=>p.ordinal===stop?.ordinal)?.status;
 const stopRef=useRef(stopRoute);stopRef.current=stopRoute;
 const readStop=useCallback(async()=>stopRef.current&&stop&&loadStop?loadStop(stopRef.current,stop.ordinal):null,[stop?.routeId,stop?.ordinal,loadStop]);
 const project=useMemo(()=>projection(visible,zoom,frame),[snapshot,selected,zoom,frame]);
 // Fixed public Havana viewport; no synthetic vehicle or delivery markers.
 const emptyProject=useMemo(()=>projectionPoints([{lat:22.985,lon:-82.51},{lat:23.17,lon:-82.27}],zoom,frame)!,[zoom,frame]);
 const referenceCandidates=history&&snapshot.owner_reference_available?snapshot.routes.filter(r=>r.manual&&r.state==="completed"&&r.assigned===15&&r.delivered===11&&r.not_performed===4):[];
 const showReference=!!snapshot.owner_reference_available&&history&&!project&&(!selected||referenceCandidates.length===1&&referenceCandidates[0].id===selected);
 return <div className="company-tracking-shell"><div className="company-tracking-layout">
 <section className="company-tracking-map-pane" aria-label="Mapa de jornadas">
 {project&&<div ref={mapRef} data-expanded={expanded?"true":undefined} className="company-tracking-canvas relative overflow-hidden rounded-xl border border-border bg-muted/50">
 <CompanyMapSurface project={project} config={mapConfig}>{xy=><svg viewBox={`0 0 ${W} ${H}`} className="absolute inset-0 h-full w-full" style={{width:"100%",maxWidth:"100%"}} role="group" aria-label="Mapa de rutas previstas y entregas confirmadas; GPS solo cuando se comparte durante el servicio">
 {visible.map((r,i)=>{
 const p=r.pickup?xy(r.pickup):null,color=colors[r.state];
 return <g key={r.id}><polyline points={r.geometry.map(v=>xy(v).join(",")).join(" ")} stroke={marketplaceRouteStyle.trip} fill="none" strokeWidth={marketplaceRouteStyle.activeWidth} strokeLinejoin="round" opacity=".95" strokeDasharray={i%3===1?"12 5":i%3===2?"3 5":undefined}/>{!r.geometry.length&&r.pickup&&r.stops.length>0&&<path aria-label="Secuencia de paradas, no trazado vial" d={[r.pickup,...r.stops].map((v,n)=>`${n===0?"M":"L"}${xy(v).join(" ")}`).join(" ")} stroke={color} strokeWidth="3" strokeDasharray="4 6" fill="none"/>}
 {p&&<g><circle cx={p[0]} cy={p[1]} r="10" fill="#334155" stroke="white"/><text x={p[0]} y={p[1]+4} textAnchor="middle" fontSize="12" fill="white">A</text></g>}
 {r.stops.map(s=>{const [x,y]=xy(s);const open=()=>setStop({routeId:r.id,ordinal:s.ordinal});return <g key={s.ordinal} className="company-tracking-stop-marker" role="button" tabIndex={0} aria-label={`Entrega ${s.ordinal} de ${r.driver_name}`} onMouseEnter={open} onClick={open} onKeyDown={e=>activateMarker(e,open)}><circle cx={x} cy={y} r="10" fill={colors[s.status]} stroke="white" strokeWidth="1.5"/><text x={x} y={y+3.8} textAnchor="middle" fontSize="11" fill="white">{snapshot.routes.indexOf(r)+1}.{s.ordinal}</text><title>{r.driver_name} · parada {s.ordinal} · {stopText[s.status]}</title></g>})}
 {gpsCurrentlyVisible(r.gps)&&(()=>{const [x,y]=xy(r.gps);return <g pointerEvents="none"><circle cx={x} cy={y} r="15" fill="#0f172a" stroke="white" strokeWidth="2.4"/><path d={`M${x} ${y-9} L${x-7} ${y+7} L${x} ${y+3} L${x+7} ${y+7} Z`} fill="#38bdf8"/><title>{r.driver_name} · GPS ±{Math.round(r.gps.accuracy_m)} m</title></g>})()}
 </g>})}
 <g transform="translate(19 20)"><path d="M0 13 L0 -6 M-5 1 L0 -6 L5 1" stroke="#64748b" strokeWidth="2" fill="none"/><text x="0" y="-9" textAnchor="middle" fill="#64748b" fontSize="10">N</text></g>
 </svg>}</CompanyMapSurface><MapZoom zoom={zoom} onChange={setZoom} expanded={expanded} onExpand={()=>setExpanded(v=>!v)}/>{stop&&stopRoute&&stopState&&<StopPopup key={stop.routeId+":"+stop.ordinal} ordinal={stop.ordinal} state={stopState} load={loadStop?readStop:undefined} onClose={()=>setStop(null)}/>}</div>}
 {project&&<div className="flex flex-wrap gap-3 text-xs text-muted-foreground"><span>🔵 Pendiente</span><span>🟢 Entregado</span><span>🟠 Incidencia</span><span>⚪ No realizada</span>{!history&&<span>↗ GPS compartido</span>}</div>}
 {showReference&&<OwnerReferenceMap key={selected??"all"} loadStop={loadOwnerStop} visualConfig={mapConfig}/>}
 {!project&&!showReference&&<><div ref={mapRef} data-expanded={expanded?"true":undefined} className="company-tracking-canvas relative overflow-hidden rounded-xl border border-border bg-muted/50" role="region" aria-label="Mapa base de La Habana, sin recorridos dibujados"><CompanyMapSurface project={emptyProject} config={mapConfig}/><MapZoom zoom={zoom} onChange={setZoom} expanded={expanded} onExpand={()=>setExpanded(v=>!v)}/></div><div className="company-tracking-empty-note"><h3 className="font-semibold">{snapshot.routes.length?"Recorrido sin puntos guardados":"Sin recorridos registrados"}</h3><p className="text-sm text-muted-foreground">{!snapshot.routes.length?"Sin actividad para esta fecha.":history?"Sin paradas geolocalizadas asociadas.":"Sin paradas ni GPS compartido."}</p></div></>}
 </section><aside className="company-tracking-sidebar rounded-xl border border-border bg-card" aria-label="Conductores y servicios del día"><div className="company-tracking-sidebar-head"><div><h3 className="font-semibold">Conductores y servicios del día</h3><p className="text-xs text-muted-foreground">{snapshot.routes.length} {snapshot.routes.length===1?"registro":"registros"} · Selecciona una jornada</p></div>{selected&&<Button variant="outline" size="sm" onClick={()=>onSelect(null)}>Ver todos</Button>}</div>
 <div className="company-tracking-driver-list">{!snapshot.routes.length&&<p className="text-sm text-muted-foreground">Sin servicios para esta fecha.</p>}{snapshot.routes.map(r=><button key={r.id} onClick={()=>onSelect(r.id)} className="company-tracking-driver rounded-lg border border-border bg-card p-3 text-left focus-visible:outline focus-visible:outline-2 focus-visible:outline-primary" aria-pressed={selected===r.id}>
 <div className="flex flex-wrap items-center justify-between gap-1"><strong className="text-sm">{r.driver_name}</strong><span className="text-xs font-semibold" style={{color:colors[r.state]}}>{routeText[r.state]}</span></div>
 <p className="text-xs text-muted-foreground">{snapshot.routes.indexOf(r)+1} · {r.company_name} · {r.mode==="own"?"Flota propia":"TukTuk"} · {r.manual?"Jornada manual":`Ruta ${r.route_ordinal}`}</p>{r.mode==="own"&&r.vehicle_name&&<p className="text-xs text-muted-foreground">Vehículo: {r.vehicle_name}</p>}
 {r.manual?<div className="mt-1 text-xs text-muted-foreground">{r.service_date} · {r.vehicle_name??"Vehículo por confirmar"} · Sin puntos vinculados{history&&r.assigned!==undefined&&<p className="mt-1">{r.assigned} asignadas · {r.delivered??"—"} realizadas · {r.not_performed??"—"} no realizadas</p>}</div>:<div className="mt-1 flex items-center gap-2 text-xs"><MapPin size={13}/>{r.stops.filter(s=>s.status==="delivered").length}/{r.stops.length} entregadas · {((r.distance_m??0)/1000).toLocaleString("es-CU",{maximumFractionDigits:1})} km · {Math.round((r.duration_s??0)/60)} min previstos</div>}
 <div className="mt-1 flex items-center gap-2 text-xs text-muted-foreground"><Navigation size={13}/>{gpsCurrentlyVisible(r.gps)?`GPS ${new Date(r.gps.captured_at).toLocaleTimeString("es-CU",{hour:"2-digit",minute:"2-digit",timeZone:"America/Havana"})} · ±${Math.round(r.gps.accuracy_m)} m`:history?"GPS no registrado":"GPS no disponible"}</div>
 {!r.manual&&!r.geometry.length&&<p className="text-xs text-muted-foreground">Paradas confirmadas · trazado vial aún no guardado · línea discontinua = secuencia</p>}<div className="mt-2 flex flex-wrap gap-1">{r.stops.map(s=><span key={s.ordinal} title={stopText[s.status]} aria-label={`Parada ${s.ordinal}: ${stopText[s.status]}`} className="rounded px-1.5 py-1 text-[11px] text-white" style={{background:colors[s.status]}}>{s.ordinal}</span>)}</div>
 </button>)}</div></aside>
 </div></div>;
}

// Public intersection reference already shipped in the owner Conductor preview.
// No private delivery entrances, recipient records, or reconstructed GPS.
const ownerReferencePoints:TrackingPoint[]=[[23.122526,-82.4057],[23.139854,-82.396049],[23.133564,-82.376429],[23.131634,-82.372084],[23.127183,-82.371172],[23.122994,-82.367695],[23.129171,-82.350534],[23.105003,-82.355451],[23.102179,-82.371916],[23.097989,-82.354805],[23.077945,-82.330562],[23.058146,-82.350761],[23.056766,-82.375266],[23.055749,-82.379287],[23.079702,-82.382279],[23.066643,-82.38851]].map(([lat,lon])=>({lat,lon}));
function OwnerReferenceMap({loadStop,visualConfig}:{loadStop?:LoadOwnerMapStop;visualConfig?:CompanyApprovedMapConfig|null}){
 const [expanded,setExpanded]=useMapExpansion();
 const {ref:mapRef,frame}=useMapFrame(expanded),{width:W,height:H}=frame;
 const [block,setBlock]=useState<number|null>(null),[zoom,setZoom]=useState(1),[stop,setStop]=useState<number|null>(null);
 const readStop=useCallback(async()=>stop&&loadStop?loadStop(stop):null,[stop,loadStop]);
 const ranges=[[0,4],[4,8],[8,12],[12,15]],blockColors=["#0284c7","#7c3aed","#b45309","#64748b"];
 const from=block===null?0:ranges[block][0],to=block===null?15:ranges[block][1];
 const shown=ownerReferencePoints.slice(from,to+1);
 const project=useMemo(()=>projectionPoints(ownerReferencePoints.slice(from,to+1),zoom,frame)!,[from,to,zoom,frame]);
 return <section className="company-tracking-reference space-y-2 rounded-xl border border-border bg-card p-3" aria-label="Referencia privada del recorrido">
  <div className="company-tracking-reference-head"><div><h3 className="font-semibold">Itinerario previsto · 30/12/2026</h3><small className="text-muted-foreground">Referencia histórica · sin GPS</small></div><details className="text-xs text-muted-foreground"><summary>Fuente y alcance</summary><p>Cruces públicos aproximados del plan privado. Sin vínculo formal a la jornada ni comprobantes individuales.</p></details></div>
  <div className="company-tracking-reference-metrics"><strong>15 paradas · 4 rutas</strong><span className="text-sm"><b className="text-green-600 dark:text-green-400">11 realizadas</b> · 4 no realizadas</span></div>
  <div className="flex flex-wrap gap-1"><Button size="sm" variant={block===null?"default":"outline"} onClick={()=>{setBlock(null);setZoom(1);setStop(null)}}>Jornada</Button>{ranges.map((_,i)=><Button key={i} size="sm" variant={block===i?"default":"outline"} onClick={()=>{setBlock(i);setZoom(1);setStop(null)}}><span className="size-2 rounded-full" style={{background:blockColors[i]}}/>Ruta {i+1}</Button>)}</div>
  {block!==null&&<p className="text-xs font-semibold">Ruta {block+1} · desde {from===0?"almacén A":`parada ${from}`} hasta parada {to}</p>}
  <div ref={mapRef} data-expanded={expanded?"true":undefined} className="company-tracking-canvas relative overflow-hidden rounded-xl border border-border bg-muted/50">
  <CompanyMapSurface project={project} config={visualConfig}>{xy=><svg viewBox={`0 0 ${W} ${H}`} className="absolute inset-0 h-full w-full" role="group" aria-label="Secuencia referencial de 15 paradas, almacén A, 4 rutas">
  {shown.slice(1).map((pt,i)=>{const [x,y]=xy(shown[i]),[u,v]=xy(pt),ordinal=from+i+1;return <path key={ordinal} d={`M${x} ${y} L${u} ${v}`} stroke={blockColors[ranges.findIndex(([a,b])=>ordinal>a&&ordinal<=b)]} strokeWidth="3.5" strokeDasharray="5 3" fill="none"/>})}
  {shown.map((pt,i)=>{const ordinal=from+i,[x,y]=xy(pt);const open=()=>{if(ordinal>0)setStop(ordinal)};return <g key={ordinal} className={ordinal?"company-tracking-stop-marker":undefined} role={ordinal?"button":undefined} tabIndex={ordinal?0:undefined} aria-label={ordinal?`Entrega ${ordinal}`:undefined} onMouseEnter={open} onClick={open} onKeyDown={e=>activateMarker(e,open)}><circle cx={x} cy={y} r="10" fill={ordinal===0?"#334155":ordinal<=11?"#16a34a":"#737373"} stroke="white" strokeWidth="1.5"/><text x={x} y={y+4} textAnchor="middle" fontSize="11" fill="white">{ordinal===0?"A":ordinal}</text></g>})}
  </svg>}</CompanyMapSurface><MapZoom zoom={zoom} onChange={setZoom} expanded={expanded} onExpand={()=>setExpanded(v=>!v)}/>{stop!==null&&<StopPopup key={stop} ordinal={stop} state={stop<=11?"delivered":"not_performed"} reference load={loadStop?readStop:undefined} onClose={()=>setStop(null)}/>}</div><div className="company-tracking-reference-legend text-xs text-muted-foreground"><span>A · Almacén</span><span>🟢 Realizada</span><span>⚪ No realizada</span><span>Línea · orden previsto</span></div>
 </section>
}

export function CompanyTrackingMap({load,loadPosition,historyDay,initialSelected,loadStop,loadOwnerStop,loadVisualConfig}:{load:Load;loadPosition?:LoadPosition;historyDay?:string;initialSelected?:string;loadStop?:LoadMapStop;loadOwnerStop?:LoadOwnerMapStop;loadVisualConfig?:()=>Promise<CompanyApprovedMapConfig>}){
 const [snapshot,setSnapshot]=useState<TrackingSnapshot|null>(null),[error,setError]=useState(false),[loading,setLoading]=useState(false),[selected,setSelected]=useState<string|null>(initialSelected??null);
 const [visualConfig,setVisualConfig]=useState<CompanyApprovedMapConfig|null|undefined>(loadVisualConfig?undefined:null);
 useEffect(()=>{let cancelled=false;setVisualConfig(loadVisualConfig?undefined:null);if(loadVisualConfig)void loadVisualConfig().then(c=>{if(!cancelled)setVisualConfig(c)}).catch(()=>{if(!cancelled)setVisualConfig(null)});return()=>{cancelled=true}},[loadVisualConfig]);
 const [refresh,setRefresh]=useState(0),[focused,setFocused]=useState<{id:string;gps:TrackingGPS|null}|null>(null);
 const focusRoute=activeFocusedRoute(snapshot,selected);
 useEffect(()=>{let stopped=false,pending=false,serial=0,timer:number|undefined;
 const clear=()=>{serial++;pending=false;setSnapshot(null);setLoading(false)};
 async function read(){if(stopped||pending||document.visibilityState!=="visible")return;pending=true;const n=++serial;setLoading(true);try{const s=await load();if(!stopped&&serial===n&&document.visibilityState==="visible"){setSnapshot(s);setError(false);setSelected(old=>s.routes.some(r=>r.id===old)?old:null)}}catch{if(!stopped&&serial===n){setSnapshot(null);setError(true)}}finally{if(!stopped&&serial===n){pending=false;setLoading(false)}}}
 const visible=()=>{clear();if(document.visibilityState==="visible")void read()};
 void read();if(!historyDay)timer=window.setInterval(()=>void read(),TRACKING_LIST_MS);
 const expiry=window.setInterval(()=>setSnapshot(old=>old&&old.routes.some(r=>r.gps&&!gpsCurrentlyVisible(r.gps))?{...old,routes:old.routes.map(r=>r.gps&&!gpsCurrentlyVisible(r.gps)?{...r,gps:null}:r)}:old),10000);
 document.addEventListener("visibilitychange",visible);
 return()=>{stopped=true;window.clearInterval(timer);window.clearInterval(expiry);document.removeEventListener("visibilitychange",visible)};
 },[load,refresh,historyDay]);
 // Use a route ID only in the focused effect dependency, not entire refreshed lists.
 // Global snapshots may refresh independently without resetting the 8-second cadence.
 const focusRef=useRef<TrackingRoute|null>(null);focusRef.current=focusRoute;
 const focusId=focusRoute?.id??null;
 useEffect(()=>{
   setFocused(null);
   if(!loadPosition||!focusId)return;
   let stopped=false,pending=false,serial=0;
   async function read(){
    const route=focusRef.current;
    if(stopped||pending||!route||route.id!==focusId||document.visibilityState!=="visible")return;
    const n=++serial;pending=true;
    try{const gps=await loadPosition!(route);if(!stopped&&serial===n&&focusRef.current?.id===route.id&&document.visibilityState==="visible")setFocused({id:route.id,gps});}
    catch{if(!stopped&&serial===n)setFocused({id:route.id,gps:null});}
    finally{if(!stopped&&serial===n)pending=false;}
   }
   const onVisibility=()=>{++serial;pending=false;setFocused(null);if(document.visibilityState==="visible")void read()};
   void read();
   const timer=window.setInterval(()=>void read(),TRACKING_FOCUSED_MS);
   const expiry=window.setInterval(()=>setFocused(old=>old?.gps&&!gpsCurrentlyVisible(old.gps)?{...old,gps:null}:old),2000);
   document.addEventListener("visibilitychange",onVisibility);
   return()=>{stopped=true;window.clearInterval(timer);window.clearInterval(expiry);document.removeEventListener("visibilitychange",onVisibility)};
 },[focusId,loadPosition,refresh]);
 const rendered=useMemo(()=>snapshot&&selected&&loadPosition?{...snapshot,routes:snapshot.routes.map(r=>r.id===selected?{...r,gps:r.state==="in_service"&&focused?.id===selected&&gpsCurrentlyVisible(focused.gps)?focused.gps:null}:r)}:snapshot,[snapshot,selected,focused,loadPosition]);
 return <section className="space-y-3" aria-label="Seguimiento de entregas">
 <div className="flex justify-between items-center"><h2 className="font-semibold">{historyDay?`Recorridos del ${historyDay}`:"Seguimiento de hoy"}</h2><Button variant="outline" size="sm" disabled={loading} onClick={()=>setRefresh(n=>n+1)}><RefreshCw size={14}/>Actualizar</Button></div>
 {error?<p role="alert" className="text-sm text-destructive">No se pudo comprobar el acceso o actualizar el seguimiento.</p>:!snapshot?<p role="status" className="text-sm text-muted-foreground">Cargando seguimiento…</p>:<>
 <TrackingMapView snapshot={rendered!} selected={selected} onSelect={setSelected} history={!!historyDay} loadStop={loadStop} loadOwnerStop={loadOwnerStop} visualConfig={visualConfig??null} visualLoading={visualConfig===undefined}/>
 {!snapshot.own_fleet_enabled&&<p className="text-xs text-muted-foreground">Seguimiento de flota propia aún no habilitado.</p>}{snapshot.truncated&&<p className="text-xs text-muted-foreground">Se muestran hasta 100 rutas.</p>}</>}
 </section>;
}
