import {invitationId} from "./portal-model";
export type TrackingPoint={lat:number;lon:number};
export type TrackingState="assigned"|"in_service"|"completed"|"cancelled"|"interrupted";
export type StopState="pending"|"delivered"|"incident"|"cancelled"|"not_performed";
export type TrackingStop=TrackingPoint&{ordinal:number;status:StopState};
export type TrackingGPS=TrackingPoint&{accuracy_m:number;captured_at:string};
export type TrackingRoute={id:string;company_id:string;company_name:string;mode:"own"|"contracted";driver_name:string;route_ordinal:number;state:TrackingState;geometry:TrackingPoint[];pickup:TrackingPoint|null;stops:TrackingStop[];distance_m:number|null;duration_s:number|null;gps:TrackingGPS|null;manual?:boolean;vehicle_name?:string|null;service_date?:string;assigned?:number;delivered?:number|null;not_performed?:number|null};
export type TrackingSnapshot={own_fleet_enabled:boolean;truncated:boolean;routes:TrackingRoute[];owner_reference_available?:boolean};
const states=["assigned","in_service","completed","cancelled","interrupted"] as const;
const stopStates=["pending","delivered","incident","cancelled","not_performed"] as const;
function rec(x:unknown):Record<string,unknown>{if(!x||typeof x!=="object"||Array.isArray(x))throw Error("TRACKING_INVALID");return x as Record<string,unknown>}
function integer(x:unknown,min:number,max:number){if(typeof x!=="number"||!Number.isSafeInteger(x)||x<min||x>max)throw Error("TRACKING_INVALID");return x}
function point(x:unknown):TrackingPoint{
 const v=Array.isArray(x)&&x.length===2?{lon:x[0],lat:x[1]}:rec(x);
 if(typeof v.lat!=="number"||typeof v.lon!=="number"||!(v.lat>=22.7&&v.lat<=23.35&&v.lon>=-82.75&&v.lon<=-81.95))throw Error("TRACKING_POINT");
 return {lat:v.lat,lon:v.lon};
}
function label(x:unknown){if(typeof x!=="string"||!x.trim()||x.length>180)throw Error("TRACKING_INVALID");return x}
export function havanaTrackingDay(now=new Date()):string{
 const parts=new Intl.DateTimeFormat("en-CA",{timeZone:"America/Havana",year:"numeric",month:"2-digit",day:"2-digit"}).formatToParts(now);
 return ["year","month","day"].map(t=>parts.find(x=>x.type===t)?.value).join("-");
}
export function gpsCurrentlyVisible(gps:TrackingGPS|null,now=Date.now()):gps is TrackingGPS{
 if(!gps)return false;const age=now-Date.parse(gps.captured_at);return age>=0&&age<=90000;
}
export function parseTrackingSnapshot(value:unknown,companyId:string|null,now=Date.now(),historyDay?:string):TrackingSnapshot{
 const root=rec(value);
 if(typeof root.own_fleet_enabled!=="boolean"||typeof root.truncated!=="boolean"||!Array.isArray(root.routes)||root.routes.length>100)throw Error("TRACKING_INVALID");
 const ids=new Set<string>();
 const routes=root.routes.map(raw=>{
 const r=rec(raw);
 if(!invitationId(r.id)||!invitationId(r.company_id)||companyId&&r.company_id!==companyId||ids.has(String(r.id)))throw Error("TRACKING_SCOPE");
 ids.add(String(r.id));
 if(r.mode!=="own"&&r.mode!=="contracted"||r.mode==="own"&&!root.own_fleet_enabled)throw Error("TRACKING_INVALID");
 if(!states.includes(r.state as TrackingState)||!Array.isArray(r.geometry)||r.geometry.length>26000||!Array.isArray(r.stops)||r.stops.length>500)throw Error("TRACKING_INVALID");
 const state=r.state as TrackingState;
 let gps:TrackingGPS|null=null;
 if(r.gps!==null){
 if(historyDay)throw Error("TRACKING_HISTORY_GPS");
 const g=rec(r.gps);
 if(state!=="in_service"||typeof g.accuracy_m!=="number"||!(g.accuracy_m>=0&&g.accuracy_m<=300)||typeof g.captured_at!=="string"||!Number.isFinite(Date.parse(g.captured_at)))throw Error("TRACKING_GPS");
 const pos={...point(g),accuracy_m:g.accuracy_m,captured_at:g.captured_at};
 if(gpsCurrentlyVisible(pos,now))gps=pos;
 }
 const ordinals=new Set<number>();
 const stops=r.stops.map(rawStop=>{
 const s=rec(rawStop),ordinal=integer(s.ordinal,1,500);
 if(ordinals.has(ordinal)||!stopStates.includes(s.status as StopState))throw Error("TRACKING_STOP");
 ordinals.add(ordinal);return {...point(s),ordinal,status:s.status as StopState};
 }).sort((a,b)=>a.ordinal-b.ordinal);
 const geometry=r.geometry.map(point);
 if(r.manual===true){
   if(historyDay){const assigned=integer(r.assigned,1,500),delivered=r.delivered===null?0:integer(r.delivered,0,500),missed=r.not_performed===null?0:integer(r.not_performed,0,500);if(delivered+missed>assigned)throw Error("TRACKING_MANUAL_COUNTS");}
   if(r.mode!=="contracted"||geometry.length||stops.length||r.pickup!==null||r.distance_m!==null||r.duration_s!==null||r.service_date!==(historyDay??havanaTrackingDay(new Date(now)))||r.vehicle_name!==null&&typeof r.vehicle_name!=="string")throw Error("TRACKING_MANUAL");
   return {id:String(r.id),company_id:String(r.company_id),company_name:label(r.company_name),mode:"contracted",driver_name:label(r.driver_name),route_ordinal:integer(r.route_ordinal,1,500),state,geometry,pickup:null,stops,distance_m:null,duration_s:null,gps,manual:true,vehicle_name:r.vehicle_name===null?null:label(r.vehicle_name),service_date:String(r.service_date),...(historyDay?{assigned:integer(r.assigned,1,500),delivered:r.delivered===null?null:integer(r.delivered,0,500),not_performed:r.not_performed===null?null:integer(r.not_performed,0,500)}:{})} satisfies TrackingRoute;
 }
 if(!stops.length||(r.mode==="contracted"&&geometry.length<2)||r.pickup===null)throw Error("TRACKING_ROUTE");
 return {id:String(r.id),company_id:String(r.company_id),company_name:label(r.company_name),mode:r.mode,driver_name:label(r.driver_name),route_ordinal:integer(r.route_ordinal,1,500),state,
 geometry,pickup:point(r.pickup),stops,distance_m:integer(r.distance_m,0,500000),duration_s:integer(r.duration_s,0,360000),gps,...(r.vehicle_name==null?{}:{vehicle_name:label(r.vehicle_name)})} satisfies TrackingRoute;
 });
 return {own_fleet_enabled:root.own_fleet_enabled,truncated:root.truncated,routes,...(historyDay&&root.owner_reference_available===true?{owner_reference_available:true}:{})};
}

export const TRACKING_LIST_MS=30000;
export const TRACKING_FOCUSED_MS=8000;
// A focused response contains only one location, never the other fleet or route details.
export function parseTrackingPosition(value:unknown,companyId:string,executionId:string,now=Date.now()):TrackingGPS|null{
 if(value===null)return null;
 const r=rec(value);
 if(r.execution_id!==executionId||r.company_id!==companyId||!invitationId(r.execution_id)||!invitationId(r.company_id))throw Error("TRACKING_SCOPE");
 const g=rec(r.gps);
 if(typeof g.accuracy_m!=="number"||!(g.accuracy_m>=0&&g.accuracy_m<=300)||typeof g.captured_at!=="string"||!Number.isFinite(Date.parse(g.captured_at)))throw Error("TRACKING_GPS");
 const pos={...point(g),accuracy_m:g.accuracy_m,captured_at:g.captured_at};
 return gpsCurrentlyVisible(pos,now)?pos:null;
}
export function activeFocusedRoute(snapshot:TrackingSnapshot|null,selected:string|null):TrackingRoute|null{
 return snapshot?.routes.find(r=>r.id===selected&&r.state==="in_service")??null;
}
