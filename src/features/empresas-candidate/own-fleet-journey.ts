// Source-only day plan model. An ordered day can contain multiple consecutive
// route segments. This function neither assigns drivers nor proves availability.
type DayStop={key:string;weightG:number|null;volumeMm3:number|null};
type DayVehicle={id:string;driverId:string;maxWeightG:number|null;maxVolumeMm3:number|null};
type DayRoute={ordinal:number;vehicleId:string;stops:DayStop[];startSeconds:number;endSeconds:number};
export type OwnFleetJourney={vehicleId:string;driverId:string;routes:DayRoute[];startSeconds:number;endSeconds:number;deliveries:number;knownWeightG:number;knownVolumeMm3:number;measurementsComplete:boolean};
const bounded=(v:number,min:number,max:number)=>Number.isSafeInteger(v)&&v>=min&&v<=max;
function sumChecked(n:number,v:number|null,max:number){
 if(v===null)return n;
 if(!bounded(v,1,max)||!Number.isSafeInteger(n+v))throw Error("JOURNEY_MEASURE");
 return n+v;
}
/** Full-day load, not per-segment capacity: no assumed reload between routes.
 *  Times belong to one local day; no implicit return to the warehouse.
 *  Unmeasured weight/volume remain unresolved, not inferred from product count.
 */
export function prepareOwnFleetJourneys(routes:DayRoute[],vehicles:DayVehicle[],expectedStopKeys:string[]):OwnFleetJourney[]{
 if(!bounded(routes.length,1,50)||!bounded(vehicles.length,1,50)||!bounded(expectedStopKeys.length,1,500))throw Error("JOURNEY_LIMIT");
 if(expectedStopKeys.some(k=>typeof k!=="string"||!k.trim())||new Set(expectedStopKeys).size!==expectedStopKeys.length)throw Error("JOURNEY_EXPECTED");
 const vehicleMap=new Map(vehicles.map(v=>[v.id,v]));
 if(vehicleMap.size!==vehicles.length||new Set(vehicles.map(v=>v.driverId)).size!==vehicles.length||vehicles.some(v=>!v.id||!v.driverId||v.maxWeightG!==null&&!bounded(v.maxWeightG,1,100000000)||v.maxVolumeMm3!==null&&!bounded(v.maxVolumeMm3,1,27000000000000)))throw Error("JOURNEY_IDENTITY");
 const keys=new Set<string>(),expect=new Set(expectedStopKeys),groups=new Map<string,OwnFleetJourney>();
 for(let i=0;i<routes.length;i++){
  const r=routes[i],v=vehicleMap.get(r.vehicleId);
  if(!v||r.ordinal!==i+1||!bounded(r.startSeconds,0,86399)||!bounded(r.endSeconds,1,86400)||r.endSeconds<=r.startSeconds||!r.stops.length)throw Error("JOURNEY_ROUTE");
  let j=groups.get(v.id);
  if(!j){j={vehicleId:v.id,driverId:v.driverId,routes:[],startSeconds:r.startSeconds,endSeconds:r.endSeconds,deliveries:0,knownWeightG:0,knownVolumeMm3:0,measurementsComplete:v.maxWeightG!==null&&v.maxVolumeMm3!==null};groups.set(v.id,j)}
  else if(r.startSeconds<j.endSeconds)throw Error("JOURNEY_OVERLAP");
  j.routes.push({...r,stops:r.stops.map(s=>({...s}))});j.endSeconds=r.endSeconds;
  for(const s of r.stops){
   if(!expect.has(s.key)||keys.has(s.key))throw Error("JOURNEY_STOP");
   keys.add(s.key);j.deliveries++;
   j.knownWeightG=sumChecked(j.knownWeightG,s.weightG,100000000);
   j.knownVolumeMm3=sumChecked(j.knownVolumeMm3,s.volumeMm3,8000000000000);
   if(s.weightG===null||s.volumeMm3===null)j.measurementsComplete=false;
  }
  if(v.maxWeightG!==null&&j.knownWeightG>v.maxWeightG||v.maxVolumeMm3!==null&&j.knownVolumeMm3>v.maxVolumeMm3)throw Error("JOURNEY_CAPACITY");
 }
 if(keys.size!==expectedStopKeys.length||groups.size!==vehicles.length)throw Error("JOURNEY_INCOMPLETE");
 return [...groups.values()];
}
