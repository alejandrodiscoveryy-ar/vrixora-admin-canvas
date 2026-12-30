import {collectDirectedRoadCosts,type FleetLeg,type FleetMatrix,type RoadSolveOptions,type RoadSolver} from "./company-distribution-planner";
import type {RoadPath,RoadPoint} from "./havana-road-graph";

type State="pending"|"delivered"|"postponed"|"incident";
type ConfirmedPoint={point:RoadPoint;confirmed:true};
export type ReplanStop={id:string;state:State;location:ConfirmedPoint|null};
export type RouteSnapshot={routeId:string;revision:number;stops:readonly ReplanStop[]};
export type ReplanOrigin=(ConfirmedPoint&{source:"operator_confirmed"})|(ConfirmedPoint&{source:"gps";observedAtMs:number;accuracyM:number});
export type ReplanRequest={expectedRevision:number;origin:ReplanOrigin;terminal?:ConfirmedPoint;gpsPolicy?:{nowMs:number;maxAgeMs:number;maxAccuracyM:number}};
type OrderedPlan={indices:number[];meters:number;seconds:number;legs:FleetLeg[];terminalLeg:FleetLeg|null};

function validLeg(leg:FleetLeg|null):boolean{return leg===null||(Number.isSafeInteger(leg.meters)&&leg.meters>=0&&leg.meters<=Number.MAX_SAFE_INTEGER/17&&Number.isSafeInteger(leg.seconds)&&leg.seconds>=0&&leg.seconds<=Number.MAX_SAFE_INTEGER/17)}
const superior=(as:number,am:number,bs:number,bm:number)=>as<bs||as===bs&&am<bm;
// Exact bounded single-route asymmetric open-path optimization, including an explicit
// terminal if supplied. No artificial return-to-depot. A missing leg is unreachable.
export function planPendingOrder(matrix:FleetMatrix,terminalCosts?:readonly(FleetLeg|null)[],check:()=>void=()=>{}):OrderedPlan{
 const n=matrix.length-1;if(n<1||n>15||matrix.some(r=>r.length!==n+1||r.some(l=>!validLeg(l)))||terminalCosts&&(terminalCosts.length!==n+1||terminalCosts.some(l=>!validLeg(l))))throw Error("REPLAN_MATRIX");
 const all=(1<<n)-1,total=(all+1)*n;
 const seconds=new Float64Array(total).fill(Infinity),meters=new Float64Array(total).fill(Infinity),previous=new Int8Array(total).fill(-1);
 for(let i=0;i<n;i++){const leg=matrix[0][i+1];if(!leg)continue;const at=(1<<i)*n+i;seconds[at]=leg.seconds;meters[at]=leg.meters}
 for(let mask=1;mask<=all;mask++){
  if((mask&127)===0)check();
  for(let last=0;last<n;last++){
   if(!(mask&(1<<last)))continue;const at=mask*n+last;
   if(!Number.isFinite(seconds[at]))continue;
   for(let next=0;next<n;next++){
    if(mask&(1<<next))continue;const leg=matrix[last+1][next+1];if(!leg)continue;
    const target=(mask|(1<<next))*n+next,ts=seconds[at]+leg.seconds,tm=meters[at]+leg.meters;
    if(superior(ts,tm,seconds[target],meters[target])){seconds[target]=ts;meters[target]=tm;previous[target]=last}
   }
  }
 }
 check();let endpoint=-1,bestS=Infinity,bestM=Infinity;
 for(let last=0;last<n;last++){
  const endLeg=terminalCosts?terminalCosts[last+1]:null;
  if(terminalCosts&&!endLeg)continue;const at=all*n+last;
  if(!Number.isFinite(seconds[at]))continue;
  const ts=seconds[at]+(endLeg?.seconds??0),tm=meters[at]+(endLeg?.meters??0);
  if(superior(ts,tm,bestS,bestM)){endpoint=last;bestS=ts;bestM=tm}
 }
 if(endpoint<0)throw Error("REPLAN_UNRESOLVED");
 const indices:number[]=[];let mask=all,last=endpoint;
 while(last>=0){indices.unshift(last+1);const at=mask*n+last;mask^=1<<last;last=previous[at]}
 if(mask!==0||indices.length!==n||new Set(indices).size!==n)throw Error("REPLAN_UNRESOLVED");
 const legs=indices.map((to,i)=>matrix[i?indices[i-1]:0][to]!);
 return {indices,meters:bestM,seconds:bestS,legs,terminalLeg:terminalCosts?.[endpoint+1]??null};
}
function point(value:ConfirmedPoint|null|undefined):RoadPoint{
 if(!value||value.confirmed!==true||!Number.isFinite(value.point?.lat)||!Number.isFinite(value.point?.lon)||Math.abs(value.point.lat)>90||Math.abs(value.point.lon)>180)throw Error("REPLAN_LOCATION_UNCONFIRMED");
 return {...value.point};
}
export type PendingRouteProposal={routeId:string;expectedRevision:number;orderedPendingIds:string[];preservedIds:string[];legs:{stopId:string;meters:number;seconds:number;cumulativeSeconds:number}[];terminalLeg:FleetLeg|null;distanceM:number;seconds:number;geometry:[number,number][]};
// Produces an estimate only: it never mutates the source snapshot, writes a revision,
// collects GPS, changes vehicle/driver, reopens an incident or touches historical evidence.
export async function proposePendingRoute(graph:RoadSolver,snapshot:RouteSnapshot,request:ReplanRequest,options:RoadSolveOptions={}):Promise<PendingRouteProposal|null>{
 const routeId=snapshot.routeId,revision=snapshot.revision;
 if(!routeId||!Number.isSafeInteger(revision)||revision<1||request.expectedRevision!==revision||snapshot.stops.length>100)throw Error("REPLAN_VERSION");
 // Copy IDs/states and pending locations before the asynchronous road collection.
 const stops=snapshot.stops.map(s=>({id:s.id,state:s.state,location:s.location?{confirmed:s.location.confirmed,point:{...s.location.point}}:null}));
 if(stops.some(s=>!s.id||!["pending","delivered","postponed","incident"].includes(s.state))||new Set(stops.map(s=>s.id)).size!==stops.length)throw Error("REPLAN_STOPS");
 const pending=stops.filter(s=>s.state==="pending");
 if(pending.length===0)return null; // do not suggest a return, further dispatch or closing action
 if(pending.length>15)throw Error("FLEET_LIMIT");
 const origin=point(request.origin),terminal=request.terminal?point(request.terminal):undefined;
 if(request.origin.source==="gps"){
  const g=request.origin,p=request.gpsPolicy;
  if(!p||![p.nowMs,p.maxAgeMs,p.maxAccuracyM,g.observedAtMs,g.accuracyM].every(Number.isFinite)||p.maxAgeMs<=0||p.maxAccuracyM<=0||g.accuracyM<=0||g.accuracyM>p.maxAccuracyM||g.observedAtMs>p.nowMs||p.nowMs-g.observedAtMs>p.maxAgeMs)throw Error("REPLAN_GPS_UNUSABLE");
 }else if(request.origin.source!=="operator_confirmed")throw Error("REPLAN_LOCATION_UNCONFIRMED");
 const coordinates=[origin,...pending.map(s=>point(s.location))];
 const {matrix,terminalCosts,check}=await collectDirectedRoadCosts(graph,coordinates,options,terminal);
 const selected=planPendingOrder(matrix,terminalCosts,check);
 const paths:RoadPath[]=[];let from=0,elapsed=0;
 const legs=selected.indices.map((to,i)=>{
  check();const road=graph.solve(coordinates[from],coordinates[to]),leg=selected.legs[i];
  if(road.distanceM!==leg.meters||road.seconds!==leg.seconds)throw Error("REPLAN_ROUTE_CHANGED");
  paths.push(road);from=to;elapsed+=leg.seconds;return {stopId:pending[to-1].id,meters:leg.meters,seconds:leg.seconds,cumulativeSeconds:elapsed};
 });
 if(terminal){check();const end=graph.solve(coordinates[from],terminal);if(!selected.terminalLeg||end.distanceM!==selected.terminalLeg.meters||end.seconds!==selected.terminalLeg.seconds)throw Error("REPLAN_ROUTE_CHANGED");paths.push(end)}
 const geometry=paths.flatMap(p=>p.geometry);if(geometry.length>16000)throw Error("FLEET_GEOMETRY");
 check();return {routeId,expectedRevision:revision,orderedPendingIds:legs.map(l=>l.stopId),preservedIds:stops.filter(s=>s.state!=="pending").map(s=>s.id),legs,terminalLeg:selected.terminalLeg,distanceM:selected.meters,seconds:selected.seconds,geometry};
}
