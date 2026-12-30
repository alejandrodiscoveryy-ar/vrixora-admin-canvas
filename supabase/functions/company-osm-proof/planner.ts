import type {HavanaOpenIndex,Point} from "./geocoder.ts";
import type {HavanaRoadGraph} from "./road.ts";
const INDEX_SHA="6d69c4a1b23f974cd94600b1373745eccaebee418659d8a7d6016394964ba40d",GRAPH_SHA="44d6a9eca010ea655c257243ed04360050f688bb51f384abadff8a578c8eab4d";
export type Ids={p_actor:string;p_company:string;p_order:string;p_plan:string};
type Review={lat:number;lon:number}|null;
type Parcel={parcel_id:string;address:string;reference?:string;review:Review};
type Route={route_id:string;vehicle_type:string};
export type Input={pickup_address:string;depart_at:string;pickup_review:Review;parcels:Parcel[];routes:Route[]};
type PointRecord=Point&{source:"openstreetmap"|"operator_confirmed";label:string};
type GeoParcel=PointRecord&{parcel_id:string};
type Capacity={route_id:string;capacity_reference_vehicle_id:string|null};
type Bundle={pickup:Point;routes:(Route&{stops:(Point&{parcel_id:string})[]})[]};
type Result={route_id:string;capacity_reference_vehicle_id:string;legs:{parcel_id:string;distance_m:number;duration_seconds:number}[];geometry:Point[]};
export interface Ports{
 input(ids:Ids):Promise<Input>;
 capacity(ids:Ids):Promise<Capacity[]>;
 existing(ids:Ids):Promise<string|null>;
 recordGeocodes(ids:Ids,pickup:PointRecord,parcels:GeoParcel[],indexHash:string,graphHash:string):Promise<string>;
 bundle(ids:Ids,batch:string):Promise<Bundle>;
 recordProof(ids:Ids,batch:string,results:Result[]):Promise<string>;
 index():Promise<Pick<HavanaOpenIndex,"locate">>;
 graph():Promise<Pick<HavanaRoadGraph,"solve">>;
}
const uuid=(x:unknown):x is string=>typeof x==="string"&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(x);
const point=(x:Point|null):x is Point=>!!x&&Number.isFinite(x.lat)&&Number.isFinite(x.lon)&&x.lat>=22.87&&x.lat<=23.23&&x.lon>=-82.60&&x.lon<=-82.10;
function checkIds(ids:string[]){if(!ids.length||ids.some(x=>!uuid(x))||new Set(ids).size!==ids.length)throw Error("INVALID_PLAN")}
function mapped(index:Pick<HavanaOpenIndex,"locate">,address:string,reference:string,review:Review):PointRecord{
 if(review){if(!point(review))throw Error("LOCATION_PENDING");return {lat:review.lat,lon:review.lon,source:"operator_confirmed",label:"Ubicación confirmada por Operaciones"}}
 const x=index.locate(address,reference);
 if(!x||x.precision!=="address"||!point(x.point))throw Error("LOCATION_PENDING");
 return {...x.point,source:"openstreetmap",label:"Dirección localizada en OpenStreetMap"};
}
export async function buildProof(ports:Ports,ids:Ids){
 if(!Object.values(ids).every(uuid))throw Error("INVALID_REQUEST");
 const existing=await ports.existing(ids);if(existing){if(!uuid(existing))throw Error("INVALID_PLAN");return existing}
 const input=await ports.input(ids);
 if(!Array.isArray(input.parcels)||input.parcels.length>100||!Array.isArray(input.routes)||input.routes.length>20)throw Error("PLAN_LIMIT");
 checkIds(input.parcels.map(x=>x.parcel_id));checkIds(input.routes.map(x=>x.route_id));
 const dep=Date.parse(input.depart_at),now=Date.now();if(!Number.isFinite(dep)||dep<=now||dep-now>86400000)throw Error("DEPARTURE_PENDING");
 const caps=await ports.capacity(ids),capacity=new Map(caps.map(x=>[x.route_id,x.capacity_reference_vehicle_id]));
 if(caps.length!==input.routes.length||capacity.size!==caps.length||input.routes.some(r=>!capacity.get(r.route_id)))throw Error("CAPACITY_PENDING");
 const [index,graph]=await Promise.all([ports.index(),ports.graph()]);
 const pickup=mapped(index,input.pickup_address,"",input.pickup_review),parcels=input.parcels.map(x=>({...mapped(index,x.address,x.reference||"",x.review),parcel_id:x.parcel_id}));
 // Only IDs and server-generated coordinates go to DB; no customer data to external geocoders.
 const batch=await ports.recordGeocodes(ids,pickup,parcels,INDEX_SHA,GRAPH_SHA);if(!uuid(batch))throw Error("INVALID_PLAN");
 const bundle=await ports.bundle(ids,batch);
 if(!point(bundle.pickup)||bundle.pickup.lat!==pickup.lat||bundle.pickup.lon!==pickup.lon||bundle.routes.length!==input.routes.length)throw Error("INVALID_PLAN");
 checkIds(bundle.routes.map(r=>r.route_id));
 const byId=new Map(parcels.map(p=>[p.parcel_id,p])),seen=new Set<string>(),results:Result[]=[];
 for(const r of bundle.routes){
   const cap=capacity.get(r.route_id);if(!cap||!Array.isArray(r.stops)||!r.stops.length||r.stops.length>21)throw Error("INVALID_PLAN");
   let prev=bundle.pickup;const geometry:Point[]=[],legs:Result["legs"]=[];
   for(const p of r.stops){
     const located=byId.get(p.parcel_id);if(!located||seen.has(p.parcel_id)||!point(p)||p.lat!==located.lat||p.lon!==located.lon)throw Error("INVALID_PLAN");seen.add(p.parcel_id);
     const path=graph.solve(prev,p,120000);
     if(!Number.isSafeInteger(path.distanceM)||!Number.isSafeInteger(path.seconds)||path.distanceM<0||path.seconds<0)throw Error("INVALID_ROUTE");
     legs.push({parcel_id:p.parcel_id,distance_m:path.distanceM,duration_seconds:path.seconds});
     geometry.push(...path.geometry.map(([lon,lat])=>({lat,lon})));
     if(geometry.length>5000)throw Error("PLAN_LIMIT");
     prev=p;
   }
   results.push({route_id:r.route_id,capacity_reference_vehicle_id:cap,legs,geometry});
 }
 if(seen.size!==parcels.length)throw Error("INVALID_PLAN");
 const proof=await ports.recordProof(ids,batch,results);if(!uuid(proof))throw Error("INVALID_PLAN");return proof;
}
