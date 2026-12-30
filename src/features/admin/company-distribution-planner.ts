import type {HavanaRoadGraph,RoadPoint,RoadPath} from "./havana-road-graph";

export type FleetLeg={meters:number;seconds:number};
export type FleetMatrix=(FleetLeg|null)[][];
export type FleetRoute={stops:number[];legs:FleetLeg[];meters:number;seconds:number};
export type FleetPlan={routes:FleetRoute[];meters:number;seconds:number;longestSeconds:number};
// Index 0 is the pickup; all other indices identify distinct orders, even when coordinates coincide.
// Directed road legs: never mirror a one-way road or fabricate an absent leg.
function summarize(routes:number[][],matrix:FleetMatrix):FleetPlan|null{
 const result:FleetRoute[]=[];
 for(const stops of routes){
  let from=0,meters=0,seconds=0;const legs:FleetLeg[]=[];
  for(const to of stops){const leg=matrix[from][to];if(!leg)return null;meters+=leg.meters;seconds+=leg.seconds;legs.push(leg);from=to}
  result.push({stops:[...stops],legs,meters,seconds});
 }
 return {routes:result,meters:result.reduce((s,r)=>s+r.meters,0),seconds:result.reduce((s,r)=>s+r.seconds,0),longestSeconds:Math.max(0,...result.map(r=>r.seconds))};
}
const score=(p:FleetPlan)=>p.seconds+p.longestSeconds;
function better(a:FleetPlan,b:FleetPlan){return score(a)<score(b)||score(a)===score(b)&&(a.meters<b.meters||a.meters===b.meters&&a.longestSeconds<b.longestSeconds)}
// Bounded deterministic heuristic: seed each route, globally compare insertion choices,
// then improve swaps, reversals and relocations using full directed cost, not straight lines.
export function planFleet(matrix:FleetMatrix,vehicles:number,maxStops:number):FleetPlan{
 const n=matrix.length-1;
 if(n<1||n>15||!Number.isInteger(vehicles)||vehicles<1||vehicles>15||!Number.isInteger(maxStops)||maxStops<1||maxStops>50||vehicles*maxStops<n)throw Error("FLEET_LIMIT");
 if(matrix.some(row=>row.length!==n+1||row.some(x=>x!==null&&(!Number.isSafeInteger(x.meters)||x.meters<0||!Number.isSafeInteger(x.seconds)||x.seconds<0))))throw Error("FLEET_MATRIX");
 const count=Math.min(n,vehicles), pending=Array.from({length:n},(_,i)=>i+1);
 const seedOrders=[...pending].sort((a,b)=>(matrix[0][b]?.seconds??-1)-(matrix[0][a]?.seconds??-1)||a-b);
 if(seedOrders.some(i=>!matrix[0][i]))throw Error("FLEET_UNMAPPED");
 let routes=Array.from({length:count},(_,i)=>[seedOrders[i]]);
 let remaining=seedOrders.slice(count);
 while(remaining.length){
  let best:FleetPlan|null=null,chosen:number[][]|null=null,selected=-1;
  for(const stop of remaining)for(let r=0;r<routes.length;r++){if(routes[r].length>=maxStops)continue;
   for(let i=0;i<=routes[r].length;i++){const trial=routes.map(x=>[...x]);trial[r].splice(i,0,stop);const candidate=summarize(trial,matrix);if(candidate&&(!best||better(candidate,best))){best=candidate;chosen=trial;selected=stop}}
  }
  if(!chosen||selected<1)throw Error("FLEET_UNRESOLVED");routes=chosen;remaining=remaining.filter(i=>i!==selected);
 }
 const initial=summarize(routes,matrix);if(!initial)throw Error("FLEET_UNRESOLVED");let current:FleetPlan=initial;
 for(let pass=0;pass<4;pass++){
  let best:FleetPlan=current,chosen=routes;
  const consider=(trial:number[][])=>{const p=summarize(trial,matrix);if(p&&better(p,best)){best=p;chosen=trial}};
  for(let r=0;r<routes.length;r++)for(let a=0;a<routes[r].length;a++)for(let b=a+1;b<routes[r].length;b++){
   const trial=routes.map(x=>[...x]);trial[r].splice(a,b-a+1,...trial[r].slice(a,b+1).reverse());consider(trial);
  }
  for(let r=0;r<routes.length;r++)for(let t=r+1;t<routes.length;t++)for(let a=0;a<routes[r].length;a++)for(let b=0;b<routes[t].length;b++){
   const trial=routes.map(x=>[...x]);[trial[r][a],trial[t][b]]=[trial[t][b],trial[r][a]];consider(trial);
  }
  for(let r=0;r<routes.length;r++){if(routes[r].length<=1)continue;for(let t=0;t<routes.length;t++){if(r===t||routes[t].length>=maxStops)continue;
   for(let a=0;a<routes[r].length;a++)for(let b=0;b<=routes[t].length;b++){const trial=routes.map(x=>[...x]);const [stop]=trial[r].splice(a,1);trial[t].splice(b,0,stop);consider(trial)}
  }}
  if(chosen===routes)break;routes=chosen;current=best;
 }
 return current;
}
export type RoadFleetPlan={plan:FleetPlan;routes:{geometry:[number,number][];stops:RoadPoint[];distanceM:number;seconds:number;legs:FleetLeg[]}[]};
export type RoadSolveOptions={deadlineMs?:number;cancelled?:()=>boolean;progress?:(done:number,total:number)=>void};
export type RoadSolver=Pick<HavanaRoadGraph,"solve">;
// Shared bounded, directed cost collection for initial fleet planning and pending re-planning.
// Index 0 is the explicit origin. Optional terminal is not a delivery stop.
export async function collectDirectedRoadCosts(graph:RoadSolver,points:RoadPoint[],options:RoadSolveOptions={},terminal?:RoadPoint){
 const n=points.length-1;if(n<1||n>15)throw Error("FLEET_LIMIT");
 const start=Date.now(),deadline=options.deadlineMs??35000;
 const check=()=>{if(options.cancelled?.())throw Error("FLEET_CANCELLED");if(Date.now()-start>deadline)throw Error("FLEET_DEADLINE")};
 const matrix:FleetMatrix=Array.from({length:n+1},()=>Array<FleetLeg|null>(n+1).fill(null)),terminalCosts=terminal?Array<FleetLeg|null>(n+1).fill(null):undefined;
 const cache=new Map<string,FleetLeg|null>();let done=0;const total=n*n+(terminal?n:0);
 function solve(a:RoadPoint,b:RoadPoint){
  check();const k=a.lat+":"+a.lon+">"+b.lat+":"+b.lon;
  if(!cache.has(k)){try{const p=graph.solve(a,b);cache.set(k,{meters:p.distanceM,seconds:p.seconds})}catch{cache.set(k,null)}}
  return cache.get(k)!;
 }
 async function progress(){options.progress?.(++done,total);if(done%3===0)await new Promise<void>(resolve=>setTimeout(resolve,0));}
 for(let a=0;a<=n;a++)for(let b=1;b<=n;b++){if(a===b)continue;matrix[a][b]=solve(points[a],points[b]);await progress()}
 if(terminalCosts&&terminal)for(let a=1;a<=n;a++){terminalCosts[a]=solve(points[a],terminal);await progress()}
 check();return {matrix,terminalCosts,check};
}
// The actual graph is a fixed offline OSM snapshot. Bound CPU and yield to the interface
// between solves. A deadline failure is explicit; caller must retain the previous draft.
export async function estimateFleetRoads(graph:RoadSolver,points:RoadPoint[],vehicles:number,maxStops:number,options:RoadSolveOptions={}):Promise<RoadFleetPlan>{
 const n=points.length-1;if(n<1||n>15||!Number.isInteger(vehicles)||vehicles<1||vehicles>15||!Number.isInteger(maxStops)||maxStops<1||maxStops>50||vehicles*maxStops<n)throw Error("FLEET_LIMIT");
 const {matrix,check}=await collectDirectedRoadCosts(graph,points,options);
 const plan=planFleet(matrix,vehicles,maxStops);
 const routes=plan.routes.map(route=>{let from=0;const paths:RoadPath[]=[];for(const to of route.stops){check();paths.push(graph.solve(points[from],points[to]));from=to}
  const geometry=paths.flatMap(x=>x.geometry);if(geometry.length>16000)throw Error("FLEET_GEOMETRY");
  return {geometry,stops:[points[0],...route.stops.map(i=>points[i])],distanceM:route.meters,seconds:route.seconds,legs:route.legs}
 });return {plan,routes};
}
