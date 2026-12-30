import {buildProof,type Ports,type Ids} from "./planner.ts";
import {HavanaRoadGraph} from "./road.ts";
import {HavanaOpenIndex} from "./geocoder.ts";
const id=(i:number)=>"10000000-0000-4000-8000-"+String(i).padStart(12,"0");
const ids:Ids={p_actor:id(1),p_company:id(2),p_order:id(3),p_plan:id(4)};
function check(v:unknown,m="assertion"){if(!v)throw Error(m)}
async function rejects(fn:()=>Promise<unknown>,code:string){try{await fn()}catch(e){check(e instanceof Error&&e.message===code,String(e));return}throw Error("expected rejection")}
async function digest(b:Uint8Array){return Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",Uint8Array.from(b)))).map(x=>x.toString(16).padStart(2,"0")).join("")}
Deno.test("exact static road and open index integrity; route path and metrics recomputed",async()=>{
 const chunks=await Promise.all([0,1,2].map(i=>Deno.readFile("public/assets/empresas/havana-road-v1.part"+i+".bin")));
 const zip=new Uint8Array(1277851);let at=0;for(const c of chunks){zip.set(c,at);at+=c.length}
 check(await digest(zip)==="44d6a9eca010ea655c257243ed04360050f688bb51f384abadff8a578c8eab4d");
 const raw=new Uint8Array(await new Response(new Blob([zip]).stream().pipeThrough(new DecompressionStream("gzip"))).arrayBuffer());
 check(await digest(raw)==="a3dced28844f3243a336be625a3a2f34895d23f8bde9141de51dab82eaff3af1");
 const graph=new HavanaRoadGraph(raw);
 const s={lat:23.1354,lon:-82.3570},e={lat:23.1392,lon:-82.3580};
 const path=graph.solve(s,e);check(path.distanceM>0&&path.seconds>0);check(path.edges.length>0);check(graph.validate(s,e,path.edges).distanceM===path.distanceM);
 const indexZip=await Deno.readFile("public/assets/empresas/havana-open-v1.json.gz");
 check(await digest(indexZip)==="6d69c4a1b23f974cd94600b1373745eccaebee418659d8a7d6016394964ba40d");
 const text=await new Response(new Blob([Uint8Array.from(indexZip)]).stream().pipeThrough(new DecompressionStream("gzip"))).text();
 const ix=new HavanaOpenIndex(JSON.parse(text));check(ix.locate("unmapped nonexistent xyz")==null);
});
Deno.test("proof blocks missing capacity or approximate point, uses only exact server metrics",async()=>{
 const start={lat:23.1,lon:-82.37},stop={lat:23.101,lon:-82.371};
 let capacity=true,approximate=true,batches=0,proofs=0,existing:string|null=null;
 const ports:Ports={
  existing:async()=>existing,
  input:async()=>({pickup_address:"Almacén",depart_at:new Date(Date.now()+3600000).toISOString(),pickup_review:start,
    parcels:[{parcel_id:id(5),address:"Destino",review:null}],routes:[{route_id:id(6),vehicle_type:"triciclo"}]}),
  capacity:async()=>[{route_id:id(6),capacity_reference_vehicle_id:capacity?"fixture-vehicle":null}],
  index:async()=>({locate:()=>({point:stop,precision:approximate?"block":"address",label:"test"})}),
  graph:async()=>({solve:()=>({start:0,end:1,distanceM:200,seconds:40,edges:[1],startSnapM:0,endSnapM:0,geometry:[[start.lon,start.lat],[stop.lon,stop.lat]]})}),
  recordGeocodes:async(_,p,parcels,ih,gh)=>{batches++;check(p.source==="operator_confirmed"&&parcels[0].source==="openstreetmap"&&ih.length===64&&gh.length===64);return id(7)},
  bundle:async()=>({pickup:start,routes:[{route_id:id(6),vehicle_type:"triciclo",stops:[{parcel_id:id(5),...stop}]}]}),
  recordProof:async(_,b,r)=>{proofs++;check(b===id(7)&&r[0].legs[0].distance_m===200&&r[0].capacity_reference_vehicle_id==="fixture-vehicle");return id(8)},
 };
 capacity=false;await rejects(()=>buildProof(ports,ids),"CAPACITY_PENDING");check(batches===0);
 capacity=true;await rejects(()=>buildProof(ports,ids),"LOCATION_PENDING");check(batches===0);
 approximate=false;check(await buildProof(ports,ids)===id(8));check(batches===1&&proofs===1);
 existing=id(8);check(await buildProof(ports,ids)===id(8));check(proofs===1);
});
