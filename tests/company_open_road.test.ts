import {test,expect} from "bun:test";
import {readFileSync} from "node:fs";
import {gunzipSync} from "node:zlib";
import {createHash} from "node:crypto";
import {HavanaOpenIndex} from "../src/features/admin/havana-open-geocoder";
import {HavanaRoadGraph,estimateRoadPlan,roadDistance} from "../src/features/admin/havana-road-graph";
const base=new URL("../public/assets/empresas/",import.meta.url);
const blob=Buffer.concat([0,1,2].map(i=>readFileSync(new URL("havana-road-v1.part"+i+".bin",base))));
const raw=gunzipSync(blob),graph=new HavanaRoadGraph(raw);
const index=new HavanaOpenIndex(JSON.parse(gunzipSync(readFileSync(new URL("havana-open-v1.json.gz",base))).toString("utf8")));
test("exact open road assets and reproducible validated road estimates",()=>{
 expect(createHash("sha256").update(blob).digest("hex")).toBe("44d6a9eca010ea655c257243ed04360050f688bb51f384abadff8a578c8eab4d");
 expect(createHash("sha256").update(raw).digest("hex")).toBe("a3dced28844f3243a336be625a3a2f34895d23f8bde9141de51dab82eaff3af1");
 const a=index.locate("Calle I e/ 15 y 17, Vedado")!.point,b=index.locate("Infanta entre San Lázaro y Jovellar, Centro Habana")!.point;
 const result=graph.solve(a,b);expect(result.distanceM).toBeGreaterThan(roadDistance(a,b)*.9);
 expect(result.distanceM).toBeLessThan(3000);expect(result.startSnapM).toBeLessThan(100);
 expect(graph.validate(a,b,result.edges)).toEqual(result);
 expect(()=>graph.validate(a,b,[...result.edges].reverse())).toThrow();
 const plan=estimateRoadPlan(graph,a,[b]);expect(plan.distanceM).toBe(result.distanceM);
 expect(()=>graph.solve(a,{lat:23.3,lon:-82.7})).toThrow();
});

import {estimateFleetRoads} from "../src/features/admin/company-distribution-planner";
import {fleetAddresses,fleetPickup} from "./company_open_road_fleet_addresses";
test("seven-municipality fictional field exercise: real graph, exact order coverage and verified legs",async()=>{
 const points=[fleetPickup,...fleetAddresses].map(a=>{const loc=index.locate(a);expect(loc).not.toBeNull();return loc!.point});
 expect(new Set(points.map(p=>p.lat+":"+p.lon)).size).toBe(16);
 const t=performance.now();
 const result=await estimateFleetRoads(graph,points,2,10);
 expect(result.plan.routes.length).toBe(2);
 expect(result.plan.routes.flatMap(r=>r.stops).sort((a,b)=>a-b)).toEqual(Array.from({length:15},(_,i)=>i+1));
 for(const r of result.plan.routes){
  expect(r.stops.length).toBeLessThanOrEqual(10);
  let from=0;
  for(const [i,to] of r.stops.entries()){
   const leg=graph.solve(points[from],points[to]);
   expect(r.legs[i]).toEqual({meters:leg.distanceM,seconds:leg.seconds});
   expect(graph.validate(points[from],points[to],leg.edges)).toEqual(leg);
   from=to;
  }
  expect(r.meters).toBe(r.legs.reduce((s,l)=>s+l.meters,0));
  expect(r.seconds).toBe(r.legs.reduce((s,l)=>s+l.seconds,0));
 }
 console.log("15 real-graph fictional stops, two vehicles",Math.round(performance.now()-t),"ms",result.plan.meters,"m",result.plan.seconds,"s");
 await expect(estimateFleetRoads(graph,points,2,10,{deadlineMs:-1})).rejects.toThrow("FLEET_DEADLINE");
},60000);
