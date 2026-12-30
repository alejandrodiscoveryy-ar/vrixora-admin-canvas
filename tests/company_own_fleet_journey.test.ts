import {describe,expect,it} from "bun:test";
import {prepareOwnFleetJourneys as plan} from "../src/features/empresas-candidate/own-fleet-journey";
const build=(sizes:number[],vehicles:string[])=>{
 let n=0;
 return sizes.map((count,i)=>({ordinal:i+1,vehicleId:vehicles[i],startSeconds:8*3600+i*3600,endSeconds:9*3600+i*3600,stops:Array.from({length:count},()=>({key:"F"+(++n),weightG:5000,volumeMm3:2500000}))}))
};
const v=(id:string,driverId:string,maxWeightG:number|null=120000)=>({id,driverId,maxWeightG,maxVolumeMm3:150000000});
const keys=(routes:ReturnType<typeof build>)=>routes.flatMap(r=>r.stops.map(s=>s.key));
describe("own fleet journeys",()=>{
 it("fifteen deliveries, one triciclo, four sequential routes",()=>{
  const rs=build([4,4,4,3],["V1","V1","V1","V1"]);
  const result=plan(rs,[v("V1","D1")],keys(rs));
  expect(result.length).toBe(1);expect(result[0].routes.map(r=>r.stops.length)).toEqual([4,4,4,3]);expect(result[0].deliveries).toBe(15);expect(result[0].knownWeightG).toBe(75000);expect(result[0].measurementsComplete).toBe(true);
 });
 it("forty stops shared by two vehicles; each has several routes",()=>{
  const rs=build([5,5,5,5,5,5,5,5],["V1","V2","V1","V2","V1","V2","V1","V2"]);
  const result=plan(rs,[v("V1","D1"),v("V2","D2")],keys(rs));
  expect(result.map(j=>[j.deliveries,j.routes.length,j.knownWeightG])).toEqual([[20,4,100000],[20,4,100000]]);
 });
 it("rejects repeated stop, a missing stop, overlapping segments and shared driver",()=>{
  const rs=build([4,4],["V1","V1"]);const ks=keys(rs);
  expect(()=>plan(rs,[v("V1","D1")],[...ks,"missing"])).toThrow("JOURNEY_INCOMPLETE");
  expect(()=>plan([{...rs[0]},{...rs[1],stops:[rs[0].stops[0],...rs[1].stops.slice(1)]}],[v("V1","D1")],ks)).toThrow("JOURNEY_STOP");
  expect(()=>plan([rs[0],{...rs[1],startSeconds:rs[0].startSeconds}],[v("V1","D1")],ks)).toThrow("JOURNEY_OVERLAP");
  expect(()=>plan([rs[0],{...rs[1],vehicleId:"V2"}],[v("V1","D1"),v("V2","D1")],ks)).toThrow("JOURNEY_IDENTITY");
 });
 it("does not treat a later route as a fresh vehicle load or invent measurements",()=>{
  const rs=build([4,4],["V1","V1"]);const ks=keys(rs);
  expect(()=>plan(rs,[v("V1","D1",30000)],ks)).toThrow("JOURNEY_CAPACITY");
  const unknown=[rs[0],{...rs[1],stops:rs[1].stops.map(s=>({...s,weightG:null}))}];
  const j=plan(unknown,[v("V1","D1",null)],ks)[0];
  expect(j.knownWeightG).toBe(20000);expect(j.measurementsComplete).toBe(false);
 });
});
