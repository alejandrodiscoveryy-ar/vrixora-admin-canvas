import {fetchAsset} from "./asset.ts";
// OpenStreetMap road network snapshot; approximate offline planning, not live navigation.
// Data is independently licensed ODbL; user addresses never enter the data asset.
export type RoadPoint={lat:number;lon:number};
export type RoadPath={start:number;end:number;edges:number[];distanceM:number;seconds:number;startSnapM:number;endSnapM:number;geometry:[number,number][]};
const rad=Math.PI/180;
export function roadDistance(a:RoadPoint,b:RoadPoint){const y=(a.lat-b.lat)*rad,x=(a.lon-b.lon)*rad,h=Math.sin(y/2)**2+Math.cos(a.lat*rad)*Math.cos(b.lat*rad)*Math.sin(x/2)**2;return 12742000*Math.asin(Math.min(1,Math.sqrt(h)))}
type Rule={only:Set<number>;no:Set<number>};
class Readers{p=4;readonly b:Uint8Array;constructor(b:Uint8Array){this.b=b} u(){let x=0,m=1;for(let i=0;i<8;i++){if(this.p>=this.b.length)throw Error("GRAPH_EOF");const c=this.b[this.p++];x+=(c&127)*m;if(c<128){if(!Number.isSafeInteger(x))throw Error("GRAPH_INT");return x}m*=128}throw Error("GRAPH_INT")}z(){const n=this.u();return n%2?-(n+1)/2:n/2}}
class Heap{private a:{key:number;score:number}[]=[];get size(){return this.a.length}push(v:{key:number;score:number}){let i=this.a.length;this.a.push(v);while(i){const p=(i-1)>>1;if(this.a[p].score<=v.score)break;this.a[i]=this.a[p];i=p}this.a[i]=v}pop(){const a=this.a,top=a[0],last=a.pop()!;if(a.length){let i=0;while(true){let k=i*2+1;if(k>=a.length)break;if(k+1<a.length&&a[k+1].score<a[k].score)k++;if(a[k].score>=last.score)break;a[i]=a[k];i=k}a[i]=last}return top}}
export class HavanaRoadGraph{
 readonly lat:Int32Array;readonly lon:Int32Array;readonly offsets:Uint32Array;readonly from:Uint32Array;readonly to:Uint32Array;readonly meters:Uint32Array;readonly seconds:Uint32Array;readonly way:Uint32Array;readonly connected:Uint8Array;
 readonly rules=new Map<string,Rule>();readonly wayBase:number;
 constructor(bytes:Uint8Array){
  if(bytes.length>12000000||bytes.length<16||new TextDecoder().decode(bytes.slice(0,4))!=="HRG1")throw Error("GRAPH");
  const r=new Readers(bytes),n=r.u(),e=r.u(),nr=r.u();if(n<2||n>250000||e<1||e>700000||nr>30000)throw Error("GRAPH_SIZE");
  this.lat=new Int32Array(n);this.lon=new Int32Array(n);this.offsets=new Uint32Array(n+1);this.from=new Uint32Array(e);this.to=new Uint32Array(e);this.meters=new Uint32Array(e);this.seconds=new Uint32Array(e);this.way=new Uint32Array(e);this.connected=new Uint8Array(n);
  let a=0,b=0;for(let i=0;i<n;i++){a+=r.z();b+=r.z();if(a<22870000||a>23230000||b< -82600000||b> -82100000)throw Error("GRAPH_BBOX");this.lat[i]=a;this.lon[i]=b}
  let f=0,w=0,maxw=0;for(let i=0;i<e;i++){f+=r.u();const t=f+r.z(),m=r.u(),s=r.u();w+=r.z();if(f>=n||t<0||t>=n||w<0||w>700000||m<1||m>500000||s<1||s>360000)throw Error("GRAPH_EDGE");this.from[i]=f;this.to[i]=t;this.meters[i]=m;this.seconds[i]=s;this.way[i]=w;this.offsets[f+1]++;this.connected[f]=this.connected[t]=1;maxw=Math.max(maxw,w)}
  for(let i=1;i<=n;i++)this.offsets[i]+=this.offsets[i-1];this.wayBase=maxw+2;
  for(let i=0;i<nr;i++){const fw=r.u(),via=r.u(),tw=r.u(),only=r.u();if(fw>maxw||tw>maxw||via>=n||only>1)throw Error("GRAPH_RULE");const k=via+":"+fw,rule=this.rules.get(k)||{only:new Set<number>(),no:new Set<number>()};(only?rule.only:rule.no).add(tw);this.rules.set(k,rule)}
  if(r.p!==bytes.length)throw Error("GRAPH_TRAILING");
 }
 point(i:number):RoadPoint{if(!Number.isInteger(i)||i<0||i>=this.lat.length)throw Error("GRAPH_NODE");return {lat:this.lat[i]/1e6,lon:this.lon[i]/1e6}}
 snap(p:RoadPoint){if(!Number.isFinite(p.lat)||!Number.isFinite(p.lon))throw Error("POINT");let best=-1,d=301;for(let i=0;i<this.lat.length;i++){if(!this.connected[i]||Math.abs(this.lat[i]/1e6-p.lat)>.0031||Math.abs(this.lon[i]/1e6-p.lon)>.0031)continue;const x=roadDistance(p,this.point(i));if(x<d){d=x;best=i}}if(best<0||d>300)throw Error("UNMAPPED_ROAD");return {node:best,meters:Math.ceil(d)}}
 allowed(node:number,prev:number,next:number){if(prev<0)return true;const r=this.rules.get(node+":"+prev);return !r||(!r.no.has(next)&&(!r.only.size||r.only.has(next)))}
 validate(a:RoadPoint,b:RoadPoint,path:number[]):RoadPath{
  if(!Array.isArray(path)||path.length>4970||path.some(i=>!Number.isSafeInteger(i)||i<0||i>=this.to.length))throw Error("PATH");
  const start=this.snap(a),end=this.snap(b);let node=start.node,prev=-1,m=start.meters+end.meters,seconds=Math.ceil((start.meters+end.meters)/1.4),geometry:[number,number][]=[[a.lon,a.lat],[this.lon[node]/1e6,this.lat[node]/1e6]];
  for(const i of path){if(this.from[i]!==node||!this.allowed(node,prev,this.way[i]))throw Error("PATH_DISCONTINUITY_OR_TURN");node=this.to[i];prev=this.way[i];m+=this.meters[i];seconds+=this.seconds[i];geometry.push([this.lon[node]/1e6,this.lat[node]/1e6])}
  if(node!==end.node||m>500000)throw Error("PATH_ENDPOINT");
  geometry.push([b.lon,b.lat]);return {start:start.node,end:end.node,edges:path,distanceM:m,seconds, startSnapM:start.meters,endSnapM:end.meters,geometry};
 }
 solve(a:RoadPoint,b:RoadPoint,maxVisited=220000):RoadPath{
  const start=this.snap(a),end=this.snap(b),base=this.wayBase,initial=start.node*base;const heap=new Heap(),dist=new Map<number,number>([[initial,0]]),previous=new Map<number,{key:number;edge:number}>();const target=this.point(end.node);heap.push({key:initial,score:0.6*roadDistance(this.point(start.node),target)});let visited=0,finish=-1;
  while(heap.size){if(++visited>maxVisited)throw Error("ROUTE_BOUND");const h=heap.pop()!,node=Math.floor(h.key/base),prev=h.key%base-1,g=dist.get(h.key)!;if(h.score>g+0.6*roadDistance(this.point(node),target)+.001)continue;if(node===end.node){finish=h.key;break}
   for(let i=this.offsets[node];i<this.offsets[node+1];i++){const w=this.way[i];if(!this.allowed(node,prev,w))continue;const next=this.to[i],k=next*base+w+1,d=g+this.meters[i];if(d>=(dist.get(k)??Infinity))continue;dist.set(k,d);previous.set(k,{key:h.key,edge:i});heap.push({key:k,score:d+0.6*roadDistance(this.point(next),target)})}
  }
  if(finish<0)throw Error("NO_MAPPED_ROUTE");const edges:number[]=[];for(let k=finish;k!==initial;){const p=previous.get(k);if(!p||edges.length>=4970)throw Error("ROUTE_BOUND");edges.push(p.edge);k=p.key}return this.validate(a,b,edges.reverse());
 }
}

let graphLoad:Promise<HavanaRoadGraph>|null=null;
export function loadHavanaRoadGraph():Promise<HavanaRoadGraph>{
 if(!graphLoad)graphLoad=(async()=>{
  const chunks=await Promise.all([0,1,2].map(async i=>{
   const response=await fetchAsset("https://admin.vrixora.com/assets/empresas/havana-road-v1.part"+i+".bin",[450000,450000,377851][i]);if(!response.ok)throw Error("ROAD_ASSET");
   const b=new Uint8Array(await response.arrayBuffer());if(b.byteLength!==[450000,450000,377851][i])throw Error("ROAD_ASSET");return b
  }));
  const zipped=new Uint8Array(1277851);let at=0;for(const c of chunks){zipped.set(c,at);at+=c.byteLength}
  const hex=async(b:Uint8Array)=>Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",Uint8Array.from(b)))).map(n=>n.toString(16).padStart(2,"0")).join("");
  if(await hex(zipped)!=="44d6a9eca010ea655c257243ed04360050f688bb51f384abadff8a578c8eab4d")throw Error("ROAD_INTEGRITY");
  const raw=new Uint8Array(await new Response(new Blob([zipped]).stream().pipeThrough(new DecompressionStream("gzip"))).arrayBuffer());
  if(raw.byteLength!==1860461||await hex(raw)!=="a3dced28844f3243a336be625a3a2f34895d23f8bde9141de51dab82eaff3af1")throw Error("ROAD_INTEGRITY");
  return new HavanaRoadGraph(raw)
 })().catch(e=>{graphLoad=null;throw e});
 return graphLoad;
}
export type RoadEstimate={distanceM:number;seconds:number;geometry:[number,number][];stops:RoadPoint[]};
export function estimateRoadPlan(graph:HavanaRoadGraph,pickup:RoadPoint,stops:RoadPoint[]):RoadEstimate{
 if(!stops.length||stops.length>20)throw Error("ROUTE_LENGTH");
 let distanceM=0,seconds=0,geometry:[number,number][]=[],previous=pickup;
 for(const p of stops){const r=graph.solve(previous,p);distanceM+=r.distanceM;seconds+=r.seconds;geometry.push(...r.geometry);previous=p;if(geometry.length>8000||distanceM>500000)throw Error("ROUTE_BOUND")}
 return {distanceM,seconds,geometry,stops:[pickup,...stops]};
}
