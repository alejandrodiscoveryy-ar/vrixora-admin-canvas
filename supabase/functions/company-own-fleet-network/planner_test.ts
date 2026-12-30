import {test,expect} from "bun:test";
import {readFileSync} from "node:fs";
import {gunzipSync} from "node:zlib";
import {HavanaOpenIndex} from "../company-osm-proof/geocoder.ts";
import {HavanaRoadGraph} from "../company-osm-proof/road.ts";
import {buildNetworkEvidence,type Ports} from "./planner.ts";
const ids={p_project:"00000000-0000-0000-0000-000000000100",p_org:"00000000-0000-0000-0000-000000000301",p_actor:"00000000-0000-0000-0000-000000000202",p_review:"00000000-0000-0000-0000-000000000901"};
const base=new URL("../../../public/assets/empresas/",import.meta.url);
const graph=new HavanaRoadGraph(gunzipSync(Buffer.concat([0,1,2].map(i=>readFileSync(new URL("havana-road-v1.part"+i+".bin",base))))));
const index=new HavanaOpenIndex(JSON.parse(gunzipSync(readFileSync(new URL("havana-open-v1.json.gz",base))).toString("utf8")));
const pickup="Calle I e/ 15 y 17, Vedado",address="Infanta entre San Lázaro y Jovellar, Centro Habana",address2="Calle San Lázaro entre Infanta y Espada, Centro Habana";
const point=(a:string)=>({...index.locate(a)!.point,source:"mapped_block" as const});
const proofId="00000000-0000-0000-0000-000000000999";
function fixture(){
 let records=0;const input:Awaited<ReturnType<Ports["input"]>>={draft_id:"00000000-0000-0000-0000-000000000701",review_id:ids.p_review,review_digest:"a".repeat(64),pickup,depart_local:"2026-12-30T08:30:00",existing_proof:null,points:{pickup:point(pickup),parcels:{one:point(address),two:{...point(address2),source:"operator_point"}},service_minutes:5},routes:[{ordinal:1,stops:[{parcel_key:"one",address,reference:"",window_from:"09:00:00",window_until:"12:00:00"},{parcel_key:"two",address:address2,reference:"",window_from:null,window_until:null}]}]};
 const ports:Ports={input:async()=>input,index:async()=>index,graph:async()=>graph,record:async(i,d,ih,gh,routes)=>{records++;expect(i).toEqual(ids);expect(d).toBe("a".repeat(64));expect(ih).toBe("6d69c4a1b23f974cd94600b1373745eccaebee418659d8a7d6016394964ba40d");expect(gh).toBe("44d6a9eca010ea655c257243ed04360050f688bb51f384abadff8a578c8eab4d");const a=graph.solve(point(pickup),point(address)),b=graph.solve(point(address),point(address2));expect(routes).toEqual([{ordinal:1,legs:[{parcel_key:"one",distance_m:a.distanceM,duration_seconds:a.seconds},{parcel_key:"two",distance_m:b.distanceM,duration_seconds:b.seconds}]}]);return proofId}};
 return {ports,input,records:()=>records};
}
test("rechecks mapped-block and manual operator point; exact directed server graph legs",async()=>{const f=fixture();expect(await buildNetworkEvidence(f.ports,ids)).toBe(proofId);expect(f.records()).toBe(1)});
test("mapped coordinate mismatch, duplicate coverage and impossible time produce no proof",async()=>{
 let f=fixture();f.input.points.parcels.one.lat+=.01;await expect(buildNetworkEvidence(f.ports,ids)).rejects.toThrow("LOCATION_CHANGED");expect(f.records()).toBe(0);
 f=fixture();f.input.routes[0].stops[1].parcel_key="one";await expect(buildNetworkEvidence(f.ports,ids)).rejects.toThrow("INVALID_INPUT");expect(f.records()).toBe(0);
 f=fixture();f.input.routes[0].stops[0].window_until="09:01:00";await expect(buildNetworkEvidence(f.ports,ids)).rejects.toThrow("WINDOW");expect(f.records()).toBe(0);
 f=fixture();f.input.depart_local=null;await expect(buildNetworkEvidence(f.ports,ids)).rejects.toThrow("WINDOW");expect(f.records()).toBe(0);
});
test("existing proof is returned only after scope input checked, without recomputation",async()=>{let f=fixture();f.input.existing_proof=proofId;expect(await buildNetworkEvidence(f.ports,ids)).toBe(proofId);expect(f.records()).toBe(0);await expect(buildNetworkEvidence(f.ports,{...ids,p_review:"bad"})).rejects.toThrow("INVALID_REQUEST")});
