import type {HavanaOpenIndex,Point} from "../company-osm-proof/geocoder.ts";
import type {HavanaRoadGraph} from "../company-osm-proof/road.ts";
const INDEX_SHA="6d69c4a1b23f974cd94600b1373745eccaebee418659d8a7d6016394964ba40d",GRAPH_SHA="44d6a9eca010ea655c257243ed04360050f688bb51f384abadff8a578c8eab4d";
const uuid=(x:unknown):x is string=>typeof x==="string"&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(x);
type ReviewPoint=Point&{source:"mapped_address"|"mapped_block"|"operator_point"};
type Stop={parcel_key:string;address:string;reference:string;window_from:string|null;window_until:string|null};
type Input={draft_id:string;review_id:string;review_digest:string;pickup:string;depart_local:string|null;points:{pickup:ReviewPoint;parcels:Record<string,ReviewPoint>;service_minutes:number};existing_proof:string|null;routes:{ordinal:number;stops:Stop[]}[]};
export type Ids={p_project:string;p_org:string;p_actor:string;p_review:string};
type Result={ordinal:number;legs:{parcel_key:string;distance_m:number;duration_seconds:number}[]};
export interface Ports {input(ids:Ids):Promise<Input>;record(ids:Ids,digest:string,indexHash:string,graphHash:string,routes:Result[]):Promise<string>;index():Promise<Pick<HavanaOpenIndex,"locate">>;graph():Promise<Pick<HavanaRoadGraph,"solve">>}
function locate(index:Pick<HavanaOpenIndex,"locate">,address:string,reference:string,p:ReviewPoint):Point {
 if(!p||!Number.isFinite(p.lat)||!Number.isFinite(p.lon)||p.lat<22.87||p.lat>23.23||p.lon< -82.60||p.lon> -82.10||!["mapped_address","mapped_block","operator_point"].includes(p.source))throw Error("LOCATION_PENDING");
 if(p.source!=="operator_point"){
  const loc=index.locate(address,reference);
  if(!loc||("mapped_"+loc.precision)!==p.source||Math.abs(loc.point.lat-p.lat)>0.000001||Math.abs(loc.point.lon-p.lon)>0.000001)throw Error("LOCATION_CHANGED");
 }
 return {lat:p.lat,lon:p.lon};
}
function clock(value:string|null):number|null{if(value===null)return null;const m=/^([01]\d|2[0-3]):([0-5]\d)(?::00(?:\.0+)?)?$/.exec(value);if(!m)throw Error("WINDOW");return Number(m[1])*3600+Number(m[2])*60}
export async function buildNetworkEvidence(ports:Ports,ids:Ids):Promise<string>{
 if(!Object.values(ids).every(uuid))throw Error("INVALID_REQUEST");
 const input=await ports.input(ids);
 if(!input||!uuid(input.draft_id)||input.review_id!==ids.p_review||!/^[0-9a-f]{64}$/.test(input.review_digest)||!Array.isArray(input.routes)||input.routes.length<1||input.routes.length>15||!input.points||!Number.isInteger(input.points.service_minutes)||input.points.service_minutes<0||input.points.service_minutes>120)throw Error("INVALID_INPUT");
 if(input.existing_proof!==null){if(!uuid(input.existing_proof))throw Error("INVALID_INPUT");return input.existing_proof}
 const count=input.routes.reduce((s,r)=>s+(Array.isArray(r.stops)?r.stops.length:0),0);
 if(count<1||count>15||Object.keys(input.points.parcels??{}).length!==count)throw Error("INVALID_INPUT");
 let start:number|null=null;if(input.depart_local!==null){const m=/^\d{4}-\d{2}-\d{2}T([01]\d|2[0-3]):([0-5]\d)(?::00(?:\.0+)?)?$/.exec(input.depart_local);if(!m)throw Error("WINDOW");start=Number(m[1])*3600+Number(m[2])*60}
 const [index,graph]=await Promise.all([ports.index(),ports.graph()]);const pickup=locate(index,input.pickup,"",input.points.pickup),seen=new Set<string>(),results:Result[]=[];
 const started=Date.now();
 for(const [i,r] of input.routes.entries()){
  if(r.ordinal!==i+1||!Array.isArray(r.stops)||!r.stops.length)throw Error("INVALID_INPUT");
  let prev=pickup,time=start??0,totalM=0,totalS=0;const legs:Result["legs"]=[];
  for(const s of r.stops){
   if(Date.now()-started>20000)throw Error("ROUTE_BOUND");
   if(typeof s.parcel_key!=="string"||s.parcel_key.length<1||s.parcel_key.length>80||seen.has(s.parcel_key)||!Object.hasOwn(input.points.parcels,s.parcel_key))throw Error("INVALID_INPUT");
   seen.add(s.parcel_key);const to=locate(index,s.address,s.reference,input.points.parcels[s.parcel_key]),path=graph.solve(prev,to,120000);
   if(!Number.isSafeInteger(path.distanceM)||path.distanceM<0||path.distanceM>500000||!Number.isSafeInteger(path.seconds)||path.seconds<0||path.seconds>360000)throw Error("INVALID_ROUTE");
   const a=clock(s.window_from),b=clock(s.window_until),service=input.points.service_minutes*60;
   if((a===null)!==(b===null)||a!==null&&b!==null&&b<=a||a!==null&&start===null)throw Error("WINDOW");
   time+=path.seconds;if(a!==null)time=Math.max(a,time);
   time+=service;if(b!==null&&time>b||start!==null&&time>86400)throw Error("WINDOW");
   totalM+=path.distanceM;totalS+=path.seconds;if(totalM>500000||totalS>360000)throw Error("ROUTE_BOUND");
   legs.push({parcel_key:s.parcel_key,distance_m:path.distanceM,duration_seconds:path.seconds});prev=to;
  }
  results.push({ordinal:r.ordinal,legs});
 }
 if(seen.size!==count||Date.now()-started>20000)throw Error("ROUTE_BOUND");
 const proof=await ports.record(ids,input.review_digest,INDEX_SHA,GRAPH_SHA,results);if(!uuid(proof))throw Error("INVALID_ROUTE");return proof;
}
