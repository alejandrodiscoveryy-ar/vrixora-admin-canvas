import {test,expect} from "bun:test";
import {readFileSync} from "node:fs";
import {gunzipSync} from "node:zlib";
import {HavanaRoadGraph,estimateRoadPlan,type RoadPoint} from "../src/features/admin/havana-road-graph";
import {HavanaOpenIndex} from "../src/features/admin/havana-open-geocoder";
import {planPendingOrder,proposePendingRoute,type RouteSnapshot,type ReplanRequest} from "../src/features/admin/company-pending-route-replan";
import type {FleetMatrix} from "../src/features/admin/company-distribution-planner";
import {fleetAddresses,fleetPickup} from "./company_open_road_fleet_addresses";
const leg=(meters:number,seconds=meters)=>({meters,seconds});
test("optimize only a directed pending path; explicit endpoint changes optimal order",()=>{
 const m:FleetMatrix=[[null,leg(1),leg(2)],[null,null,leg(1)],[null,leg(3),null]];
 expect(planPendingOrder(m).indices).toEqual([1,2]);
 const end=[null,leg(1),leg(100)];
 expect(planPendingOrder(m,end)).toEqual({indices:[2,1],meters:6,seconds:6,legs:[leg(2),leg(3)],terminalLeg:leg(1)});
 expect(()=>planPendingOrder(m,[null,null,null])).toThrow("REPLAN_UNRESOLVED");
 const missing:FleetMatrix=[[null,null,leg(2)],[null,null,leg(1)],[null,leg(3),null]];
 expect(planPendingOrder(missing).indices).toEqual([2,1]); // direct origin→first order may be missing; indirect valid sequence is allowed
});
test("exact pending path agrees with brute force over six directed orders",()=>{
 const n=6,m:FleetMatrix=Array.from({length:n+1},(_,a)=>Array.from({length:n+1},(_,b)=>a===b||b===0?null:leg((a*17+b*31)%29+1,(a*13+b*41)%31+1)));
 const terminal=Array.from({length:n+1},(_,i)=>i===0?null:leg((i*23)%13+1,(i*7)%37+1));
 let bestS=Infinity,bestM=Infinity;
 const visit=(path:number[],left:number[])=>{
  if(left.length){for(const x of left)visit([...path,x],left.filter(k=>k!==x));return}
  let s=0,meter=0;for(const [i,to] of path.entries()){const l=m[i?path[i-1]:0][to]!;s+=l.seconds;meter+=l.meters}
  s+=terminal[path.at(-1)!]!.seconds;meter+=terminal[path.at(-1)!]!.meters;
  if(s<bestS||s===bestS&&meter<bestM){bestS=s;bestM=meter}
 };
 visit([],Array.from({length:n},(_,i)=>i+1));
 const result=planPendingOrder(m,terminal);
 expect(result.seconds).toBe(bestS);expect(result.meters).toBe(bestM);expect(result.indices.length).toBe(n);expect(planPendingOrder(m,terminal)).toEqual(result);
});
const point=(lat:number,lon:number)=>({lat,lon});
const confirmed=(p:RoadPoint)=>({point:p,confirmed:true as const});
const sample:RouteSnapshot={routeId:"fictional-route",revision:4,stops:[
 {id:"done",state:"delivered",location:null},
 {id:"waiting",state:"postponed",location:null},
 {id:"P1",state:"pending",location:confirmed(point(23.13,-82.36))},
 {id:"issue",state:"incident",location:null},
 {id:"P2",state:"pending",location:confirmed(point(23.13,-82.36))},
]};
const origin={...confirmed(point(23.12,-82.37)),source:"operator_confirmed" as const};
const noGraph={solve(){throw Error("unexpected solve")}};
test("reject stale versions or unconfirmed locations and GPS; no pending means no proposal",async()=>{
 await expect(proposePendingRoute(noGraph,sample,{expectedRevision:3,origin})).rejects.toThrow("REPLAN_VERSION");
 await expect(proposePendingRoute(noGraph,{...sample,stops:[...sample.stops,sample.stops[2]]},{expectedRevision:4,origin})).rejects.toThrow("REPLAN_STOPS");
 await expect(proposePendingRoute(noGraph,{...sample,stops:[{id:"P1",state:"pending",location:null}]},{expectedRevision:4,origin})).rejects.toThrow("REPLAN_LOCATION_UNCONFIRMED");
 const gps:ReplanRequest={expectedRevision:4,origin:{...confirmed(origin.point),source:"gps",observedAtMs:1000,accuracyM:15},gpsPolicy:{nowMs:100000,maxAgeMs:60000,maxAccuracyM:50}};
 await expect(proposePendingRoute(noGraph,sample,gps)).rejects.toThrow("REPLAN_GPS_UNUSABLE");
 await expect(proposePendingRoute(noGraph,sample,{...gps,gpsPolicy:{nowMs:2000,maxAgeMs:60000,maxAccuracyM:10}})).rejects.toThrow("REPLAN_GPS_UNUSABLE");
 expect(await proposePendingRoute(noGraph,{...sample,stops:sample.stops.filter(s=>s.state!=="pending")},{expectedRevision:4,origin})).toBeNull();
 await expect(proposePendingRoute(noGraph,sample,{expectedRevision:4,origin},{cancelled:()=>true})).rejects.toThrow("FLEET_CANCELLED");
});
test("same location is not the same order; preserve terminal/incident/postponed IDs and no mutation",async()=>{
 const graph={solve(a:RoadPoint,b:RoadPoint){const amount=a.lat===b.lat&&a.lon===b.lon?0:100;return {start:0,end:0,edges:[],distanceM:amount,seconds:amount,startSnapM:0,endSnapM:0,geometry:[[a.lon,a.lat],[b.lon,b.lat]] as [number,number][]}}};
 const original=JSON.stringify(sample);
 const result=await proposePendingRoute(graph,sample,{expectedRevision:4,origin,terminal:confirmed(point(23.12,-82.37))});
 expect(result?.orderedPendingIds.sort()).toEqual(["P1","P2"]);
 expect(result?.preservedIds).toEqual(["done","waiting","issue"]);
 expect(result?.terminalLeg).toEqual(leg(100));
 expect(result?.distanceM).toBe(200);expect(JSON.stringify(sample)).toBe(original);
});
test("real seven-municipality fixture: immutable history, pending only from a new origin and chosen end",async()=>{
 const raw=gunzipSync(Buffer.concat([0,1,2].map(i=>readFileSync(new URL("../public/assets/empresas/havana-road-v1.part"+i+".bin",import.meta.url)))));
 const graph=new HavanaRoadGraph(raw);
 const index=new HavanaOpenIndex(JSON.parse(gunzipSync(readFileSync(new URL("../public/assets/empresas/havana-open-v1.json.gz",import.meta.url))).toString("utf8")));
 const coordinates=fleetAddresses.map(a=>index.locate(a)!.point);
 // Confirmed flags in this test refer only to public fictional fixture points.
 const snapshot:RouteSnapshot={routeId:"fictional-field-run",revision:7,stops:coordinates.map((p,i)=>({id:"F"+(i+1),state:i<3?"delivered":i===3?"postponed":i===4?"incident":"pending",location:confirmed(p)}))};
 const original=JSON.stringify(snapshot),current=coordinates[2],destination=index.locate(fleetPickup)!.point;
 const baseline=estimateRoadPlan(graph,current,[...coordinates.slice(5),destination]);
 const result=await proposePendingRoute(graph,snapshot,{expectedRevision:7,origin:{...confirmed(current),source:"operator_confirmed"},terminal:confirmed(destination)});
 expect(result).not.toBeNull();expect(result!.orderedPendingIds.sort()).toEqual(snapshot.stops.slice(5).map(s=>s.id).sort());
 expect(result!.preservedIds).toEqual(["F1","F2","F3","F4","F5"]);
 expect(result!.seconds).toBeLessThanOrEqual(baseline.seconds);
 expect(result!.seconds).toBe(result!.legs.reduce((s,l)=>s+l.seconds,0)+result!.terminalLeg!.seconds);
 expect(result!.distanceM).toBe(result!.legs.reduce((s,l)=>s+l.meters,0)+result!.terminalLeg!.meters);
 expect(result!.geometry[0]).toEqual([current.lon,current.lat]);
 expect(result!.geometry.at(-1)).toEqual([destination.lon,destination.lat]);
 expect(JSON.stringify(snapshot)).toBe(original);
 console.log("10 pending real-graph fictional stops: input-order",baseline.distanceM,"m /",baseline.seconds,"s; new proposal",result!.distanceM,"m /",result!.seconds,"s, 5 excluded intact");
},60000);
test("a caller changing the source mid-computation cannot change proposal identity or the captured pending set",async()=>{
 const graph={solve(a:RoadPoint,b:RoadPoint){return {start:0,end:0,edges:[],distanceM:20,seconds:2,startSnapM:0,endSnapM:0,geometry:[[a.lon,a.lat],[b.lon,b.lat]] as [number,number][]}}};
 const source={routeId:"revision-source",revision:9,stops:[{id:"one",state:"pending" as const,location:confirmed(point(23.13,-82.36))},{id:"two",state:"pending" as const,location:confirmed(point(23.14,-82.36))}]};
 const result=await proposePendingRoute(graph,source,{expectedRevision:9,origin},{progress:()=>{source.routeId="changed";source.revision=10;source.stops[0].id="changed"}});
 expect(result?.routeId).toBe("revision-source");expect(result?.expectedRevision).toBe(9);
 expect(result?.orderedPendingIds.sort()).toEqual(["one","two"]);
});
test("bounded fifteen-stop dynamic path retains every order and honors cancellation",()=>{
 const n=15,m:FleetMatrix=Array.from({length:n+1},(_,a)=>Array.from({length:n+1},(_,b)=>a===b||b===0?null:leg(Math.abs(a-b)+1,Math.abs(a-b)+1)));
 const p=planPendingOrder(m);
 expect(p.indices).toEqual(Array.from({length:15},(_,i)=>i+1));
 expect(p.seconds).toBe(30);
 let checks=0;expect(()=>planPendingOrder(m,undefined,()=>{if(++checks===1)throw Error("FLEET_CANCELLED")})).toThrow("FLEET_CANCELLED");
},10000);
