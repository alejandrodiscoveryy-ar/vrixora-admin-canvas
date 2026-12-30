import {test,expect} from "bun:test";
import {readFileSync} from "node:fs";
import {gunzipSync} from "node:zlib";
import {createHash} from "node:crypto";
import {HavanaOpenIndex,distanceM,groupByProximity} from "../src/features/admin/havana-open-geocoder";
const bytes=readFileSync(new URL("../public/assets/empresas/havana-open-v1.json.gz",import.meta.url));
const index=new HavanaOpenIndex(JSON.parse(gunzipSync(bytes).toString("utf8")));
test("actual open Havana index is exact, public, and fails closed for unknown addresses",()=>{
 expect(createHash("sha256").update(bytes).digest("hex")).toBe("6d69c4a1b23f974cd94600b1373745eccaebee418659d8a7d6016394964ba40d");
 const block=index.locate("Calle I e/ 15 y 17, Vedado")!;
 expect(block.precision).toBe("block");expect(distanceM(block.point,{lat:23.14072,lon:-82.38874})).toBeLessThan(100);
 expect(index.locate("Infanta entre San Lázaro y Jovellar, Centro Habana")?.precision).toBe("block");
 expect(index.locate("Calle 23 # 100, Vedado")).toBeNull();
 expect(index.locate("Calle Inventada #9999, Havana")).toBeNull();
});
test("automatic clustering preserves exact keys, local span and stop count; no driving distance claims",()=>{
 const addresses=["Calle I e/ 15 y 17, Vedado","Calle 15 entre I y J, Vedado","Infanta entre San Lázaro y Jovellar, Centro Habana","Calle San Lázaro entre Infanta y Espada, Centro Habana"];
 const items=addresses.map((address,i)=>({key:"P"+i,location:index.locate(address)!}));
 const g=groupByProximity(items,null,2,850);
 expect(g.length).toBe(2);expect(g.flat().sort()).toEqual(["P0","P1","P2","P3"]);expect(g.every(x=>x.length<=2)).toBe(true);
 expect(g.some(x=>x.includes("P0")&&x.includes("P1"))).toBe(true);expect(g.some(x=>x.includes("P2")&&x.includes("P3"))).toBe(true);expect(groupByProximity([...items].reverse(),null,2,850)).toEqual(g);
 expect(()=>groupByProximity([items[0],items[0]],null)).toThrow();
});

import {planFleet,estimateFleetRoads,type FleetMatrix} from "../src/features/admin/company-distribution-planner";
import {HavanaRoadGraph,type RoadPoint} from "../src/features/admin/havana-road-graph";
function syntheticMatrix(n:number):FleetMatrix{
 return Array.from({length:n+1},(_,a)=>Array.from({length:n+1},(_,b)=>{
  if(a===b||b===0)return null;
  const group=(k:number)=>Math.floor((k-1)/5);
  const distance=a===0?3000+group(b)*500:group(a)===group(b)?100+Math.abs(a-b)*15:3500+Math.abs(a-b)*50;
  return {meters:distance+(a>b?19:0),seconds:Math.ceil(distance/8)+(a>b?17:0)};
 }));
}
test("15 orders split into available vehicles, exact stops, no phantom legs and improved whole route",()=>{
 const matrix=syntheticMatrix(15),p=planFleet(matrix,3,5);
 expect(p.routes.length).toBe(3);expect(p.routes.every(r=>r.stops.length===5)).toBe(true);
 expect(p.routes.flatMap(r=>r.stops).sort((a,b)=>a-b)).toEqual(Array.from({length:15},(_,i)=>i+1));
 for(const r of p.routes){expect(r.legs).toEqual(r.stops.map((to,i)=>matrix[i?r.stops[i-1]:0][to]));expect(r.seconds).toBe(r.legs.reduce((sum,l)=>sum+l.seconds,0))}
 const naive=Array.from({length:3},(_,i)=>Array.from({length:5},(_,j)=>i+1+3*j));
 const naiveCost=naive.reduce((a,route)=>a+route.reduce((s,b,i)=>s+matrix[i?route[i-1]:0][b]!.seconds,0),0);
 expect(p.seconds).toBeLessThan(naiveCost);
 expect(planFleet(matrix,3,5)).toEqual(p);
});
test("directed one-way costs and explicit missing legs, capacity and deadline failure",async()=>{
 const m:FleetMatrix=[[null,{meters:100,seconds:10},{meters:100,seconds:10}],[null,null,{meters:100,seconds:10}],[null,{meters:1000,seconds:100},null]];
 expect(planFleet(m,1,2).routes[0].stops).toEqual([1,2]);
 expect(()=>planFleet(m,1,1)).toThrow("FLEET_LIMIT");
 expect(()=>planFleet([[null,null],[null,null]],1,1)).toThrow("FLEET_UNMAPPED");
 const never={solve(){throw Error("should not be called")}};
 await expect(estimateFleetRoads(never,[{lat:23.1,lon:-82.4},{lat:23.11,lon:-82.4}],1,1,{cancelled:()=>true})).rejects.toThrow("FLEET_CANCELLED");
});
test("real open road graph provides each directed section with its own kilometres and minutes",async()=>{
 const pieces=[0,1,2].map(i=>readFileSync(new URL("../public/assets/empresas/havana-road-v1.part"+i+".bin",import.meta.url)));
 const graph=new HavanaRoadGraph(new Uint8Array(gunzipSync(Buffer.concat(pieces))));
 const points:RoadPoint[]=["Calle I e/ 15 y 17, Vedado","Calle 15 entre I y J, Vedado","Infanta entre San Lázaro y Jovellar, Centro Habana","Calle San Lázaro entre Infanta y Espada, Centro Habana"].map(a=>index.locate(a)!.point);
 const result=await estimateFleetRoads(graph,points,2,2,{deadlineMs:30000});
 expect(result.plan.routes.length).toBe(2);expect(result.plan.routes.flatMap(r=>r.stops).sort()).toEqual([1,2,3]);
 for(const route of result.routes){expect(route.geometry.length).toBeGreaterThan(2);expect(route.seconds).toBeGreaterThan(0);expect(route.legs.length).toBe(route.stops.length-1)}
},35000);
