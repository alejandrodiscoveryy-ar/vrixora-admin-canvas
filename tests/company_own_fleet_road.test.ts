import {test,expect} from "bun:test";
import {readFileSync} from "node:fs";
import {gunzipSync} from "node:zlib";
import {HavanaOpenIndex} from "../src/features/admin/havana-open-geocoder";
import {HavanaRoadGraph} from "../src/features/admin/havana-road-graph";
import {fleetAddresses,fleetPickup} from "../src/features/admin/company-fleet-example";
import {previewLoad,planOwnFleet,estimateOwnFleet} from "../src/features/empresas-candidate/own-fleet-road-plan";
import type {FleetParcel,FleetVehicle} from "../src/features/empresas-candidate/own-fleet-api";
import type {FleetMatrix} from "../src/features/admin/company-distribution-planner";
const parcel=(key:string,change:Partial<FleetParcel>={}):FleetParcel=>({parcel_key:key,recipient_name:"Ficticia "+key,address:"Calle ficticia",reference:"Portal",phone:"50000000",alternate_phone:null,weight_g:1000,length_mm:100,width_mm:100,height_mm:100,window_from:null,window_until:null,...change});
const vehicle=(id:string,change:Partial<FleetVehicle>={}):FleetVehicle=>({id,vehicle_code:id,category:"triciclo",max_weight_g:5000,cargo_length_mm:1500,cargo_width_mm:1000,cargo_height_mm:1000,...change});
const matrix=(n:number):FleetMatrix=>Array.from({length:n+1},(_,a)=>Array.from({length:n+1},(_,b)=>a===b?null:{meters:(a+b+1)*100,seconds:60*(a+b+1)}));
test("known weights, volume, orientable dimensions and partial loads never misreported",()=>{
 const v=vehicle("A",{max_weight_g:2000,cargo_length_mm:300,cargo_width_mm:200,cargo_height_mm:100});
 expect(previewLoad([parcel("1",{length_mm:100,width_mm:300,height_mm:200})],v)?.fit).toBe("known");
 expect(previewLoad([parcel("1",{length_mm:400,width_mm:null,height_mm:null})],v)).toBeNull();
 expect(previewLoad([parcel("1",{weight_g:3000})],v)).toBeNull();
 expect(previewLoad([parcel("1",{length_mm:250,width_mm:180,height_mm:100}),parcel("2",{length_mm:250,width_mm:180,height_mm:100})],v)).toBeNull();
 expect(previewLoad([parcel("1",{weight_g:null})],v)).toMatchObject({fit:"incomplete",unknownParcels:1});
 expect(previewLoad([parcel("1")],vehicle("B",{max_weight_g:null}))).toMatchObject({fit:"incomplete",unknownCapacity:true});
 expect(previewLoad([parcel("1",{length_mm:300,width_mm:300,height_mm:300})],vehicle("C",{cargo_height_mm:200,cargo_length_mm:null,cargo_width_mm:null}))).toBeNull();
});
test("capacity distributes exactly once, excludes known overload, missing road and deadline",()=>{
 const p=[parcel("1"),parcel("2"),parcel("3")],v=[vehicle("A",{max_weight_g:2000}),vehicle("B",{max_weight_g:1000})];
 const m=matrix(3),r=planOwnFleet(m,p,v,null,5,2);
 expect(r.routes.flatMap(x=>x.stops).sort()).toEqual([1,2,3]);
 expect(r.routes.every(x=>x.load.knownWeightG<=x.vehicle.max_weight_g!)).toBe(true);
 expect(r.routes.every(x=>x.stops.length<=2)).toBe(true);
 expect(()=>planOwnFleet(m,p,[v[1]],null,5,3)).toThrow("FLEET_UNRESOLVED");
 m[0][2]=null;expect(()=>planOwnFleet(m,p,v,null,5,2)).toThrow("FLEET_UNRESOLVED");
});
test("windows require local departure, wait service and reject impossible delivery",()=>{
 const p=[parcel("one",{window_from:"09:00:00",window_until:"09:15:00"})],v=[vehicle("A")],m=matrix(1);
 expect(()=>planOwnFleet(m,p,v,null,5,1)).toThrow("FLEET_DEPARTURE");
 const r=planOwnFleet(m,p,v,8*60,5,1).routes[0];
 expect(r.legs[0].arrivalSeconds).toBe(9*3600);
 expect(r.legs[0].waitSeconds).toBe(58*60);
 expect(r.legs[0].departureSeconds).toBe(9*3600+5*60);
 expect(()=>planOwnFleet(m,p,v,9*60+13,5,1)).toThrow("FLEET_UNRESOLVED");
});
test("directed legs, unknown remains provisional, selected vehicles can be unused",()=>{
 const p=[parcel("1",{weight_g:null}),parcel("2")],v=[vehicle("A"),vehicle("B"),vehicle("C")],m=matrix(2);m[1][2]=null;
 const r=planOwnFleet(m,p,v,null,0,2);expect(r.routes.flatMap(x=>x.stops).sort()).toEqual([1,2]);
 expect(r.unusedVehicles.length+r.routes.length).toBe(3);
 expect(r.routes.some(x=>x.load.fit==="incomplete")).toBe(true);
 expect(r.routes.every(x=>x.legs.every((l,i)=>l.leg===m[i?x.stops[i-1]:0][l.index]))).toBe(true);
});
test("15 fictional public Havana blocks: actual road legs and aggregate capacity",async()=>{
 const base=new URL("../public/assets/empresas/",import.meta.url);
 const graph=new HavanaRoadGraph(gunzipSync(Buffer.concat([0,1,2].map(i=>readFileSync(new URL("havana-road-v1.part"+i+".bin",base))))));
 const index=new HavanaOpenIndex(JSON.parse(gunzipSync(readFileSync(new URL("havana-open-v1.json.gz",base))).toString("utf8")));
 const pickup=index.locate(fleetPickup)!.point,ps=fleetAddresses.map((address,i)=>({...parcel(String(i+1),{address,weight_g:i===14?null:1000}),point:index.locate(address)!.point}));
 const v=[vehicle("A",{max_weight_g:6000}),vehicle("B",{max_weight_g:6000}),vehicle("C",{max_weight_g:6000})];
 const r=await estimateOwnFleet(graph,pickup,ps,v,8*60,5,6,{deadlineMs:35000});
 expect(r.plan.routes.flatMap(x=>x.stops).sort((a,b)=>a-b)).toEqual(Array.from({length:15},(_,i)=>i+1));
 expect(r.plan.routes.length).toBe(3);expect(r.plan.routes.every(x=>x.load.knownWeightG<=6000&&x.stops.length<=6)).toBe(true);
 expect(r.plan.incompleteRoutes).toBe(1);expect(r.geometry.length).toBe(3);
 for(const route of r.plan.routes){let prev=pickup;for(const l of route.legs){const to=ps[l.index-1].point,leg=graph.solve(prev,to);expect(l.leg).toEqual({meters:leg.distanceM,seconds:leg.seconds});prev=to}}
 console.log("15 fictional stops:",r.plan.meters,"m",r.plan.driveSeconds,"sec",r.plan.routes.map(x=>x.stops.length));
 await expect(estimateOwnFleet(graph,pickup,ps,v,480,5,6,{deadlineMs:-1})).rejects.toThrow("FLEET_DEADLINE");
},60000);
