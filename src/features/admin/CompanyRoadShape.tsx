import type {RoadEstimate} from "./havana-road-graph";

export function CompanyRoadShape({route,startLabel="R",endLabel}:{route:RoadEstimate;startLabel?:string;endLabel?:string}){
 const xs=route.geometry.map(x=>x[0]),ys=route.geometry.map(x=>x[1]),left=Math.min(...xs),right=Math.max(...xs),bottom=Math.min(...ys),top=Math.max(...ys),span=Math.max(right-left,top-bottom,.0001);
 const x=(lon:number)=>16+(lon-left)/span*168,y=(lat:number)=>184-(lat-bottom)/span*168;
 return <svg role="img" aria-label="Trazado estimado de la red vial" viewBox="0 0 200 200" className="mt-2 w-full max-h-48 bg-muted rounded"><polyline points={route.geometry.map(([lon,lat])=>x(lon)+","+y(lat)).join(" ")} fill="none" stroke="#2887bd" strokeWidth="2.5"/>{route.stops.map((s,i)=><g key={i}><circle cx={x(s.lon)} cy={y(s.lat)} r="7" fill={i===0?"#222":"#047857"}/><text x={x(s.lon)} y={y(s.lat)+3} fill="white" textAnchor="middle" fontSize="8">{i===0?startLabel:i===route.stops.length-1&&endLabel?endLabel:i}</text></g>)}</svg>
}
