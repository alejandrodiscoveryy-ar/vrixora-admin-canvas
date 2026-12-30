import {buildSegmentEvidence,type SegmentIds,type SegmentPorts} from "./planner-segment.ts";
import {test,expect} from "bun:test";
const ids:SegmentIds={p_project:"00000000-0000-0000-0000-000000000100",p_org:"00000000-0000-0000-0000-000000000301",p_actor:"00000000-0000-0000-0000-000000000202",p_review:"00000000-0000-0000-0000-000000000901",p_journey:"00000000-0000-0000-0000-000000000902",p_route:1,p_segment:2};
const point=(lat:number)=>({lat,lon:-82.4,source:"operator_point" as const});
const origin={address:"Parada anterior ficticia",reference:"Esquina",point:point(23.1)};
function fixture(){let calls=0;const input={review_id:ids.p_review,journey_id:ids.p_journey,route_ordinal:1,segment_ordinal:2,source_digest:"a".repeat(64),origin,stops:[{parcel_key:"six",address:"Ficticia 6",reference:"",point:point(23.11)},{parcel_key:"seven",address:"Ficticia 7",reference:"",point:point(23.12)}],already_verified:false};
 const p:SegmentPorts={input:async()=>input,index:async()=>({locate:()=>null}),graph:async()=>({solve:(a,b)=>{calls++;expect(a.lat).toBe(calls===1?23.1:23.11);expect(b.lat).toBe(calls===1?23.11:23.12);return {distanceM:1000,seconds:120,start:0,end:0,edges:[],startSnapM:0,endSnapM:0,geometry:[]}}}),record:async(i,d,ih,gh,legs)=>{expect(i).toEqual(ids);expect(d).toBe(input.source_digest);expect(ih.length).toBe(64);expect(gh.length).toBe(64);expect(legs).toEqual([{parcel_key:"six",distance_m:1000,duration_seconds:120},{parcel_key:"seven",distance_m:1000,duration_seconds:120}]);return true}};
 return {p,input,count:()=>calls};
}
test("segment begins at prior canonical stop, never returns to original depot",async()=>{const f=fixture();expect(await buildSegmentEvidence(f.p,ids)).toBe(true);expect(f.count()).toBe(2)});
test("segment scope, bounds and reviewed location fail closed; retries use checked result",async()=>{const f=fixture();await expect(buildSegmentEvidence(f.p,{...ids,p_segment:1})).rejects.toThrow();f.input.already_verified=true;expect(await buildSegmentEvidence(f.p,ids)).toBe(true);expect(f.count()).toBe(0);f.input.already_verified=false;f.input.stops=Array.from({length:9},(_,i)=>({...f.input.stops[0],parcel_key:String(i)}));await expect(buildSegmentEvidence(f.p,ids)).rejects.toThrow();expect(f.count()).toBe(0)});
import {readFileSync} from "node:fs";
import {gunzipSync} from "node:zlib";
import {HavanaOpenIndex} from "../company-osm-proof/geocoder.ts";
import {HavanaRoadGraph} from "../company-osm-proof/road.ts";
test("forty synthetic deliveries: eight bounded real-graph segments preserve continuous legs",async()=>{
 const base=new URL("../../../public/assets/empresas/",import.meta.url);
 const graph=new HavanaRoadGraph(gunzipSync(Buffer.concat([0,1,2].map(i=>readFileSync(new URL("havana-road-v1.part"+i+".bin",base))))));
 const index=new HavanaOpenIndex(JSON.parse(gunzipSync(readFileSync(new URL("havana-open-v1.json.gz",base))).toString("utf8")));
 const labels=["Calle I e/ 15 y 17, Vedado","11 entre avenida de los presidentes y calle f, vedado","animas entre aramburu y oquendo, centro habana","albear entre a y san quintin, cerro","10 entre a y b, lawton","animas entre campanario y escobar, centro habana","buenos aires entre angel y paz, cerro","calle h entre 11 y 13, vedado","10 entre c y d, lawton"];
 const reviewed=labels.map(address=>({address,reference:"",point:{...index.locate(address)!.point,source:"mapped_block" as const}}));
 let records=0,legsTotal=0;
 for(let route=1;route<=2;route++)for(let segment=1;segment<=4;segment++){
  const offset=(segment-1)*5;const positions=Array.from({length:5},(_,j)=>(offset+j+route)%reviewed.length);
  const start=segment===1?reviewed[0]:reviewed[(offset-1+route)%reviewed.length];
  const stopRows=positions.map((pos,j)=>({...reviewed[pos],parcel_key:"F"+((route-1)*20+offset+j+1)}));
  const identity={...ids,p_route:route,p_segment:segment};
  const p:SegmentPorts={input:async()=>({review_id:ids.p_review,journey_id:ids.p_journey,route_ordinal:route,segment_ordinal:segment,source_digest:"a".repeat(64),origin:start,stops:stopRows,already_verified:false}),index:async()=>index,graph:async()=>graph,record:async(i,_d,_ih,_gh,legs)=>{
   expect(i).toEqual(identity);expect(legs.length).toBe(5);expect(legs[0].distance_m).toBe(graph.solve(start.point,stopRows[0].point).distanceM);records++;legsTotal+=legs.length;return true
  }};
  expect(await buildSegmentEvidence(p,identity)).toBe(true);
 }
 expect(records).toBe(8);expect(legsTotal).toBe(40);
});
