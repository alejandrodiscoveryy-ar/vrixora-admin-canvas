import type {HavanaOpenIndex,Point} from "../company-osm-proof/geocoder.ts";
import type {HavanaRoadGraph} from "../company-osm-proof/road.ts";
import type {Ids} from "./planner.ts";
const INDEX_SHA="6d69c4a1b23f974cd94600b1373745eccaebee418659d8a7d6016394964ba40d",GRAPH_SHA="44d6a9eca010ea655c257243ed04360050f688bb51f384abadff8a578c8eab4d";
const uuid=(x:unknown):x is string=>typeof x==="string"&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(x);
type ReviewPoint=Point&{source:"mapped_address"|"mapped_block"|"operator_point"};
type Reviewed={address:string;reference:string;point:ReviewPoint};
type Stop=Reviewed&{parcel_key:string};
export type SegmentIds=Ids&{p_journey:string;p_route:number;p_segment:number};
type SegmentInput={review_id:string;journey_id:string;route_ordinal:number;segment_ordinal:number;source_digest:string;origin:Reviewed;stops:Stop[];already_verified:boolean};
type Leg={parcel_key:string;distance_m:number;duration_seconds:number};
export interface SegmentPorts{
 input(ids:SegmentIds):Promise<SegmentInput>;
 record(ids:SegmentIds,digest:string,indexHash:string,graphHash:string,legs:Leg[]):Promise<boolean>;
 index():Promise<Pick<HavanaOpenIndex,"locate">>;
 graph():Promise<Pick<HavanaRoadGraph,"solve">>;
}
function locate(index:Pick<HavanaOpenIndex,"locate">,s:Reviewed):Point{
 const p=s?.point;
 if(!p||typeof s.address!=="string"||typeof s.reference!=="string"||!Number.isFinite(p.lat)||!Number.isFinite(p.lon)||p.lat<22.87||p.lat>23.23||p.lon< -82.60||p.lon> -82.10||!["mapped_address","mapped_block","operator_point"].includes(p.source))throw Error("LOCATION_PENDING");
 if(p.source!=="operator_point"){const l=index.locate(s.address,s.reference);if(!l||("mapped_"+l.precision)!==p.source||Math.abs(l.point.lat-p.lat)>0.000001||Math.abs(l.point.lon-p.lon)>0.000001)throw Error("LOCATION_CHANGED")}
 return {lat:p.lat,lon:p.lon};
}
export function assertSegmentIdentity(ids:SegmentIds){
 if(![ids.p_project,ids.p_org,ids.p_actor,ids.p_review,ids.p_journey].every(uuid)||!Number.isInteger(ids.p_route)||ids.p_route<1||ids.p_route>50||!Number.isInteger(ids.p_segment)||ids.p_segment<1||ids.p_segment>50)throw Error("INVALID_REQUEST");
}
export async function buildSegmentEvidence(ports:SegmentPorts,ids:SegmentIds):Promise<boolean>{
 assertSegmentIdentity(ids);
 const x=await ports.input(ids);
 if(!x||x.review_id!==ids.p_review||x.journey_id!==ids.p_journey||x.route_ordinal!==ids.p_route||x.segment_ordinal!==ids.p_segment||!/^[0-9a-f]{64}$/.test(x.source_digest)||typeof x.already_verified!=="boolean"||!Array.isArray(x.stops)||x.stops.length<1||x.stops.length>8)throw Error("INVALID_INPUT");
 if(x.already_verified)return true;
 const [index,graph]=await Promise.all([ports.index(),ports.graph()]);
 let prev=locate(index,x.origin);const legs:Leg[]=[],seen=new Set<string>(),started=Date.now();
 for(const stop of x.stops){
  if(Date.now()-started>15000)throw Error("ROUTE_BOUND");
  if(typeof stop.parcel_key!=="string"||stop.parcel_key.length<1||stop.parcel_key.length>80||seen.has(stop.parcel_key))throw Error("INVALID_INPUT");
  seen.add(stop.parcel_key);const next=locate(index,stop);const path=graph.solve(prev,next,120000);
  if(!Number.isSafeInteger(path.distanceM)||path.distanceM<0||path.distanceM>500000||!Number.isSafeInteger(path.seconds)||path.seconds<0||path.seconds>360000)throw Error("INVALID_ROUTE");
  legs.push({parcel_key:stop.parcel_key,distance_m:path.distanceM,duration_seconds:path.seconds});prev=next;
 }
 if(Date.now()-started>15000||legs.length!==x.stops.length)throw Error("ROUTE_BOUND");
 // SQL finalizer reconstructs windows and elapsed service time across segments.
 if(await ports.record(ids,x.source_digest,INDEX_SHA,GRAPH_SHA,legs)!==true)throw Error("INVALID_ROUTE");
 return true;
}
