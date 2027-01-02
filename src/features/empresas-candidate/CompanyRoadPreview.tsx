import {useEffect,useMemo,useState} from "react";
import {CompanyApprovedBasemap,type CompanyApprovedMapConfig,type CompanyMapProjector} from "./CompanyApprovedBasemap";
import {coarsenCompanyMapBounds} from "./company-approved-basemap-model";
import {loadCompanyApprovedMapConfig} from "./company-approved-map-config";

type Point={lat:number;lon:number};
type Props={geometry:[number,number][];points:Point[];label:string;startLabel?:string;endLabel?:string;basemap?:boolean};
const W=640,H=420;
/** Only the selected preview mounts the approved provider. Route geometry and
 * numbered stops stay in local SVG; the provider sees only outward public bounds. */
export function CompanyRoadPreview({geometry,points,label,startLabel="A",endLabel,basemap=true}:Props){
 const [config,setConfig]=useState<CompanyApprovedMapConfig|null>(null),[projection,setProjection]=useState<{key:string;projector:CompanyMapProjector}|null>(null),[unavailable,setUnavailable]=useState(false);
 useEffect(()=>{let alive=true;if(!basemap)return;void loadCompanyApprovedMapConfig().then(c=>{if(alive)setConfig(c)}).catch(()=>{if(alive)setUnavailable(true)});return()=>{alive=false}},[basemap]);
 const local=useMemo(()=>{
  const all=[...geometry.map(([lon,lat])=>({lon,lat})),...points];
  if(!all.length||all.some(p=>!Number.isFinite(p.lon)||!Number.isFinite(p.lat)||p.lon< -82.60||p.lon> -82.10||p.lat<22.87||p.lat>23.23))return null;
  const minX=Math.min(...all.map(p=>p.lon)),maxX=Math.max(...all.map(p=>p.lon)),minY=Math.min(...all.map(p=>p.lat)),maxY=Math.max(...all.map(p=>p.lat));
  const extent=Math.max(maxX-minX,maxY-minY,.0001),pad=Math.max(.001,extent*.08);
  const bounds=coarsenCompanyMapBounds({minX:minX-pad,maxX:maxX+pad,minY:minY-pad,maxY:maxY+pad});
  const midX=(minX+maxX)/2,midY=(minY+maxY)/2,scale=Math.min((W-56)/Math.max(maxX-minX,.0001),(H-56)/Math.max(maxY-minY,.0001));
  const fallback:CompanyMapProjector=p=>[W/2+(p.lon-midX)*scale,H/2-(p.lat-midY)*scale];
  return {bounds,fallback};
 },[geometry,points]);
 if(!local||!geometry.length)return null;
 const key=JSON.stringify(local.bounds),ready=!!(basemap&&config&&!unavailable&&projection?.key===key),xy=ready?projection!.projector:local.fallback;
 return <div style={{width:"100%",minWidth:0,...(!basemap?{maxWidth:320}:{})}}>
  <div className="rounded border bg-muted" style={{position:"relative",aspectRatio:`${W}/${H}`,width:"100%",overflow:"hidden"}} aria-label={basemap?"Vista cartográfica del recorrido seleccionado":"Esquema sin mapa base"}>
   {basemap&&config&&!unavailable&&<div style={{position:"absolute",inset:0,opacity:ready?1:0}}><CompanyApprovedBasemap config={config} bounds={local.bounds} width={W} height={H} onProjection={p=>setProjection(p?{key,projector:p}:null)} onUnavailable={()=>setUnavailable(true)}/></div>}
   <svg role="img" aria-label={label} viewBox={`0 0 ${W} ${H}`} style={{position:"absolute",inset:0,width:"100%",height:"100%"}}>
    <polyline points={geometry.map(([lon,lat])=>xy({lon,lat}).join(",")).join(" ")} stroke="#2887bd" strokeWidth="3" strokeLinejoin="round" fill="none"/>
    {points.map((p,i)=>{const [x,y]=xy(p);return <g key={i}><circle cx={x} cy={y} r="10" fill={i===0?"#334155":"#047857"} stroke="white" strokeWidth="1.5"/><text x={x} y={y+4} fill="white" textAnchor="middle" fontSize="11">{i===0?startLabel:i===points.length-1&&endLabel?endLabel:i}</text></g>})}
   </svg>
  </div>
  <small className="text-xs text-muted-foreground">{ready?"Mapa base aprobado · recorrido vial estimado":basemap?"Esquema del recorrido · mapa base no disponible":"Esquema del recorrido · sin mapa base"}</small>
 </div>;
}
