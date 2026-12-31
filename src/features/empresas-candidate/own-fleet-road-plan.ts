import {collectDirectedRoadCosts,type FleetMatrix,type FleetLeg,type RoadSolveOptions,type RoadSolver} from "../admin/company-distribution-planner";
import {roadDistance,type RoadPoint} from "../admin/havana-road-graph";
import type {FleetParcel,FleetVehicle} from "./own-fleet-api";
export type DatedParcel=FleetParcel&{point:RoadPoint};
type Fit="known"|"incomplete";
export type CapacityPreview={fit:Fit;knownWeightG:number;knownVolumeMm3:number;unknownParcels:number;unknownCapacity:boolean};
export type PlannedStop={index:number;leg:FleetLeg;arrivalSeconds:number;waitSeconds:number;departureSeconds:number};
export type CapacityRoute={vehicle:FleetVehicle;stops:number[];legs:PlannedStop[];meters:number;driveSeconds:number;elapsedSeconds:number;load:CapacityPreview};
export type CapacityPlan={routes:CapacityRoute[];unusedVehicles:string[];meters:number;driveSeconds:number;elapsedSeconds:number;incompleteRoutes:number};
const integer=(n:number,min:number,max:number)=>Number.isSafeInteger(n)&&n>=min&&n<=max;
function clock(value:string|null):number|null {
 if(value===null)return null;const m=/^([01]\d|2[0-3]):([0-5]\d)(?::00(?:\.0+)?)?$/.exec(value);
 if(!m)throw Error("FLEET_WINDOW");return Number(m[1])*3600+Number(m[2])*60;
}
const dimensions=(x:(number|null)[])=>{if(x.some(n=>n!==null&&!integer(n,1,30000)))throw Error("CAPACITY");return x.every(n=>n!==null)?x as number[]:null};
export function previewLoad(parcels:FleetParcel[],v:FleetVehicle):CapacityPreview|null{
 const capacity=dimensions([v.cargo_length_mm,v.cargo_width_mm,v.cargo_height_mm]),maxWeight=v.max_weight_g;
 if(maxWeight!==null&&!integer(maxWeight,1,100000000))throw Error("CAPACITY");
 let knownWeightG=0,knownVolumeMm3=0,unknownParcels=0;
 for(const p of parcels){
  const d=dimensions([p.length_mm,p.width_mm,p.height_mm]);
  if(p.weight_g!==null){if(!integer(p.weight_g,1,100000000))throw Error("CAPACITY");knownWeightG+=p.weight_g}
  if(d)knownVolumeMm3+=d.reduce((a,b)=>a*b,1);
  const parcelDims=[p.length_mm,p.width_mm,p.height_mm],cargoDims=[v.cargo_length_mm,v.cargo_width_mm,v.cargo_height_mm];
  const orientations=[[0,1,2],[0,2,1],[1,0,2],[1,2,0],[2,0,1],[2,1,0]];
  if(!orientations.some(order=>order.every((axis,i)=>parcelDims[axis]===null||cargoDims[i]===null||parcelDims[axis]!<=cargoDims[i]!)))return null;
  if(!d||p.weight_g===null)unknownParcels++;
 }
 if(maxWeight!==null&&knownWeightG>maxWeight||capacity&&knownVolumeMm3>capacity.reduce((a,b)=>a*b,1))return null;
 const unknownCapacity=maxWeight===null||capacity===null;
 return {fit:unknownCapacity||unknownParcels?"incomplete":"known",knownWeightG,knownVolumeMm3,unknownParcels,unknownCapacity};
}
function evaluate(indices:number[],vehicle:FleetVehicle,parcels:FleetParcel[],matrix:FleetMatrix,start:number|null,service:number):CapacityRoute|null{
 if(!indices.length)return null;const load=previewLoad(indices.map(i=>parcels[i-1]),vehicle);if(!load)return null;
 let from=0,time=start??0,meters=0,driveSeconds=0;const legs:PlannedStop[]=[];
 for(const index of indices){const leg=matrix[from][index];if(!leg)return null;const p=parcels[index-1],a=clock(p.window_from),b=clock(p.window_until);if((a===null)!==(b===null)||a!==null&&b!==null&&b<=a)throw Error("FLEET_WINDOW");
  let arrival=time+leg.seconds;const wait=a===null?0:Math.max(0,a-arrival);arrival+=wait;
  if(b!==null&&(start===null||arrival+service>b))return null;
  time=arrival+service;meters+=leg.meters;driveSeconds+=leg.seconds;
  if(start!==null&&time>86400)return null;
  legs.push({index,leg,arrivalSeconds:arrival,waitSeconds:wait,departureSeconds:time});from=index;
 }
 return {vehicle,stops:[...indices],legs,meters,driveSeconds,elapsedSeconds:time-(start??0),load};
}
function assemble(routes:number[][],vehicles:FleetVehicle[],parcels:FleetParcel[],matrix:FleetMatrix,start:number|null,service:number):CapacityPlan|null{
 const evaluated:CapacityRoute[]=[];const unusedVehicles:string[]=[];
 for(let i=0;i<routes.length;i++){if(!routes[i].length){unusedVehicles.push(vehicles[i].id);continue}const r=evaluate(routes[i],vehicles[i],parcels,matrix,start,service);if(!r)return null;evaluated.push(r)}
 return {routes:evaluated,unusedVehicles,meters:evaluated.reduce((s,r)=>s+r.meters,0),driveSeconds:evaluated.reduce((s,r)=>s+r.driveSeconds,0),elapsedSeconds:evaluated.reduce((s,r)=>s+r.elapsedSeconds,0),incompleteRoutes:evaluated.filter(r=>r.load.fit==="incomplete").length};
}
function score(p:CapacityPlan){return p.elapsedSeconds+Math.max(0,...p.routes.map(r=>r.elapsedSeconds))}
function better(a:CapacityPlan,b:CapacityPlan){return score(a)<score(b)||score(a)===score(b)&&(a.incompleteRoutes<b.incompleteRoutes||a.incompleteRoutes===b.incompleteRoutes&&a.meters<b.meters)}
// Bounded multi-order insertion and local improvement on an asymmetric road matrix.
// Never mirrors missing paths, exceeds a known capacity or accepts late stops.
// Unknown dimensions/weights/capacity stay unverified: volume sums are a screen, not a packing proof.
export function planOwnFleet(matrix:FleetMatrix,parcels:FleetParcel[],vehicles:FleetVehicle[],departureMinute:number|null,serviceMinutes:number,maxStops:number):CapacityPlan{
 const n=parcels.length;if(!integer(n,1,15)||!integer(vehicles.length,1,15)||!integer(maxStops,1,15)||vehicles.length*maxStops<n||!integer(serviceMinutes,0,120)||departureMinute!==null&&!integer(departureMinute,0,1439)||new Set(vehicles.map(v=>v.id)).size!==vehicles.length||new Set(parcels.map(p=>p.parcel_key)).size!==n)throw Error("FLEET_LIMIT");
 if(matrix.length!==n+1||matrix.some(row=>row.length!==n+1||row.some(x=>x!==null&&(!integer(x.meters,0,500000)||!integer(x.seconds,0,360000)))))throw Error("FLEET_MATRIX");
 const keys=parcels.map((_,i)=>i+1),start=departureMinute===null?null:departureMinute*60,service=serviceMinutes*60;
 if(start===null&&parcels.some(p=>p.window_from!==null||p.window_until!==null))throw Error("FLEET_DEPARTURE");
 const fits=new Map(keys.map(i=>[i,vehicles.filter(v=>previewLoad([parcels[i-1]],v)!==null).length]));
 if(keys.some(i=>fits.get(i)===0||!matrix[0][i]))throw Error("FLEET_UNRESOLVED");
 const deadline=(i:number)=>clock(parcels[i-1].window_until)??86400;
 const orders=[
  [...keys].sort((a,b)=>fits.get(a)!-fits.get(b)!||deadline(a)-deadline(b)||a-b),
  [...keys].sort((a,b)=>deadline(a)-deadline(b)||fits.get(a)!-fits.get(b)!||a-b),
  [...keys].sort((a,b)=>(matrix[0][b]?.seconds??0)-(matrix[0][a]?.seconds??0)||a-b),
  [...keys].sort((a,b)=>(parcels[b-1].weight_g??0)-(parcels[a-1].weight_g??0)||a-b)
 ];
 let best:CapacityPlan|null=null,bestRoutes:number[][]|null=null;
 for(const order of orders){let routes=vehicles.map(()=>[] as number[]),failed=false;
  for(const i of order){let choice:number[][]|null=null,next:CapacityPlan|null=null;
   for(let r=0;r<routes.length;r++){if(routes[r].length>=maxStops)continue;for(let k=0;k<=routes[r].length;k++){
     const trial=routes.map(x=>[...x]);trial[r].splice(k,0,i);
     const candidate=assemble(trial,vehicles,parcels,matrix,start,service);if(candidate&&(!next||better(candidate,next))){choice=trial;next=candidate}
   }}
   if(!choice){failed=true;break}routes=choice;
  }
  if(!failed){const x=assemble(routes,vehicles,parcels,matrix,start,service);if(x&&(!best||better(x,best))){best=x;bestRoutes=routes}}
 }
 if(!best||!bestRoutes)throw Error("FLEET_UNRESOLVED");
 let routes=bestRoutes,current=best;
 for(let pass=0;pass<3;pass++){
  let chosen=routes,next=current;const consider=(trial:number[][])=>{const p=assemble(trial,vehicles,parcels,matrix,start,service);if(p&&better(p,next)){next=p;chosen=trial}};
  for(let r=0;r<routes.length;r++)for(let i=0;i<routes[r].length;i++)for(let j=i+1;j<routes[r].length;j++){const trial=routes.map(x=>[...x]);trial[r].splice(i,j-i+1,...trial[r].slice(i,j+1).reverse());consider(trial)}
  for(let r=0;r<routes.length;r++)for(let t=0;t<routes.length;t++){if(r===t)continue;for(let i=0;i<routes[r].length;i++){
   if(routes[t].length<maxStops)for(let j=0;j<=routes[t].length;j++){const trial=routes.map(x=>[...x]);const [k]=trial[r].splice(i,1);trial[t].splice(j,0,k);consider(trial)}
   if(r<t)for(let j=0;j<routes[t].length;j++){const trial=routes.map(x=>[...x]);[trial[r][i],trial[t][j]]=[trial[t][j],trial[r][i]];consider(trial)}
  }}
  if(chosen===routes)break;routes=chosen;current=next;
 }
 const coverage=current.routes.flatMap(x=>x.stops);if(coverage.length!==n||new Set(coverage).size!==n)throw Error("FLEET_UNRESOLVED");return current;
}
// Larger batches use geodesic proximity ONLY to rank candidate insertion
// positions. All displayed legs, times, feasibility and scores use verified
// directed roads. The budget is linear in order count, not an all-pairs matrix.
export async function estimateLargeOwnFleet(graph:RoadSolver,pickup:RoadPoint,parcels:DatedParcel[],vehicles:FleetVehicle[],departureMinute:number|null,serviceMinutes:number,maxStops:number,options:RoadSolveOptions={}){
 const n=parcels.length;
 if(!integer(n,16,50)||!integer(vehicles.length,1,15)||!integer(maxStops,1,50)||vehicles.length*maxStops<n||!integer(serviceMinutes,0,120)||departureMinute!==null&&!integer(departureMinute,0,1439)||new Set(vehicles.map(v=>v.id)).size!==vehicles.length||new Set(parcels.map(p=>p.parcel_key)).size!==n)throw Error("FLEET_LIMIT");
 const start=departureMinute===null?null:departureMinute*60,service=serviceMinutes*60,points=[pickup,...parcels.map(p=>p.point)];
 if(points.some(p=>!Number.isFinite(p.lat)||!Number.isFinite(p.lon)||p.lat<22.87||p.lat>23.23||p.lon< -82.60||p.lon> -82.10))throw Error("FLEET_POINT");
 if(start===null&&parcels.some(p=>p.window_from!==null||p.window_until!==null))throw Error("FLEET_DEPARTURE");
 for(const p of parcels){const from=clock(p.window_from),until=clock(p.window_until);if((from===null)!==(until===null)||from!==null&&until!==null&&until<=from)throw Error("FLEET_WINDOW")}
 const keys=parcels.map((_,i)=>i+1),fits=new Map(keys.map(i=>[i,vehicles.filter(v=>previewLoad([parcels[i-1]],v)!==null).length]));
 if(keys.some(i=>fits.get(i)===0))throw Error("FLEET_UNRESOLVED");
 const began=Date.now(),deadline=options.deadlineMs??35000,limit=10*n+60,total=limit+n;
 const check=()=>{if(options.cancelled?.())throw Error("FLEET_CANCELLED");if(Date.now()-began>deadline)throw Error("FLEET_DEADLINE")};
 const matrix:FleetMatrix=Array.from({length:n+1},()=>Array<FleetLeg|null>(n+1).fill(null));
 const cache=new Map<string,FleetLeg|null>();let calls=0;
 const pair=(a:number,b:number)=>points[a].lat+":"+points[a].lon+">"+points[b].lat+":"+points[b].lon;
 async function directed(a:number,b:number){
  check();const k=pair(a,b);
  if(!cache.has(k)){
   if(calls>=limit)throw Error("FLEET_BUDGET");
   let result:FleetLeg|null=null;calls++;
   try{const leg=graph.solve(points[a],points[b]);if(integer(leg.distanceM,0,500000)&&integer(leg.seconds,0,360000))result={meters:leg.distanceM,seconds:leg.seconds}}catch{/* missing path stays unavailable */}
   cache.set(k,result);check();options.progress?.(calls,total);
   if(calls%3===0){await new Promise<void>(resolve=>setTimeout(resolve,0));check()}
  }
  return matrix[a][b]=cache.get(k)!;
 }
 const due=(i:number)=>clock(parcels[i-1].window_until)??86400;
 const proximity=(a:number,b:number)=>roadDistance(points[a],points[b]);
 const orderings=[
  [...keys].sort((a,b)=>fits.get(a)!-fits.get(b)!||due(a)-due(b)||proximity(0,b)-proximity(0,a)||a-b),
  [...keys].sort((a,b)=>due(a)-due(b)||fits.get(a)!-fits.get(b)!||proximity(0,b)-proximity(0,a)||a-b),
 ];
 let completed:CapacityPlan|null=null;
 for(const ordering of orderings){
  let routes=vehicles.map(()=>[] as number[]),failed=false;
  for(const index of ordering){
   check();
   const candidates:{r:number;at:number;rank:number}[]=[];
   const current=routes.map((stops,r)=>stops.length?evaluate(stops,vehicles[r],parcels,matrix,start,service):null);
   const maxElapsed=Math.max(0,...current.map(x=>x?.elapsedSeconds??0));
   for(let r=0;r<routes.length;r++){
    const stops=routes[r];if(stops.length>=maxStops||!previewLoad([...stops,index].map(i=>parcels[i-1]),vehicles[r]))continue;
    for(let at=0;at<=stops.length;at++){
     const before=at?stops[at-1]:0,after=at<stops.length?stops[at]:null;
     const extra=proximity(before,index)+(after===null?0:proximity(index,after)-proximity(before,after));
     // Approximate only for shortlist ordering; evaluate every chosen insertion against actual road/time/load.
     const guessed=Math.max(0,extra)/6+service,existing=current[r]?.elapsedSeconds??0;
     candidates.push({r,at,rank:guessed+Math.max(0,existing+guessed-maxElapsed)});
    }
   }
   candidates.sort((a,b)=>a.rank-b.rank||a.r-b.r||a.at-b.at);
   let chosen:number[][]|null=null,next:CapacityPlan|null=null,attempts=0;
   for(const c of candidates){
    if(attempts>=8||attempts>=4&&next)break;attempts++;
    const stops=routes[c.r],before=c.at?stops[c.at-1]:0,after=c.at<stops.length?stops[c.at]:null;
    if(!await directed(before,index)||after!==null&&!await directed(index,after))continue;
    const trial=routes.map(x=>[...x]);trial[c.r].splice(c.at,0,index);
    const actual=assemble(trial,vehicles,parcels,matrix,start,service);
    if(actual&&(!next||better(actual,next))){chosen=trial;next=actual}
   }
   if(!chosen){failed=true;break}routes=chosen;
  }
  if(!failed){const result=assemble(routes,vehicles,parcels,matrix,start,service);if(result){completed=result;break}}
 }
 if(!completed)throw Error("FLEET_UNRESOLVED");
 const coverage=completed.routes.flatMap(r=>r.stops);
 if(coverage.length!==n||new Set(coverage).size!==n)throw Error("FLEET_UNRESOLVED");
 const geometry:[number,number][][]=[];
 let finished=0;
 for(const r of completed.routes){
  let from=0;const path:[number,number][]=[];
  for(const l of r.legs){
   check();const leg=graph.solve(points[from],points[l.index]);check();
   if(leg.distanceM!==l.leg.meters||leg.seconds!==l.leg.seconds||!leg.geometry.length)throw Error("FLEET_ROAD_CHANGED");
   path.push(...leg.geometry);if(path.length>24000||r.meters>500000)throw Error("FLEET_GEOMETRY");
   from=l.index;options.progress?.(Math.min(total,calls+(++finished)),total);
   if(finished%3===0){await new Promise<void>(resolve=>setTimeout(resolve,0));check()}
  }
  geometry.push(path);
 }
 check();
 return {plan:completed,geometry,points};
}

export async function estimateOwnFleet(graph:RoadSolver,pickup:RoadPoint,parcels:DatedParcel[],vehicles:FleetVehicle[],departureMinute:number|null,serviceMinutes:number,maxStops:number,options:RoadSolveOptions={}){
 if(parcels.length>15)return estimateLargeOwnFleet(graph,pickup,parcels,vehicles,departureMinute,serviceMinutes,maxStops,options);
 if(!integer(maxStops,1,50))throw Error("FLEET_LIMIT");
 const points=[pickup,...parcels.map(p=>p.point)],{matrix,check}=await collectDirectedRoadCosts(graph,points,options);
 check();const plan=planOwnFleet(matrix,parcels,vehicles,departureMinute,serviceMinutes,Math.min(maxStops,15));check();
 const geometry=plan.routes.map(r=>{let from=0;const path:[number,number][]=[];for(const to of r.stops){check();const leg=graph.solve(points[from],points[to]);path.push(...leg.geometry);if(path.length>16000)throw Error("FLEET_GEOMETRY");from=to}return path});
 return {plan,geometry,points};
}
