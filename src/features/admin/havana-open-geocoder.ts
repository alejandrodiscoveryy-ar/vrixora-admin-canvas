// Independent open-data address index. No Mapbox/API calls and no customer data in this file.
// Coordinates are suggestions for proximity grouping only; never route proof or driving distance.
export type Point={lat:number;lon:number};
export type Located={point:Point;precision:"address"|"block";label:string};
export type ParcelLocation={key:string;address:string;reference?:string};
type Dataset={source:string;license:string;names:string[];addresses:[number,string,number,number,string,string][];crossings:[number,number,number,number][];places:[string,number,number,string][]};
const clean=(s:string)=>s.normalize("NFD").replace(/[\u0300-\u036f]/g,"").toLowerCase().replace(/[^a-z0-9]+/g," ").trim();
function aliases(value:string):string[]{const n=clean(value),out=new Set([n]);for(const pre of ["calle ","avenida ","av ","calzada de ","calzada ","paseo de ","paseo "])if(n.startsWith(pre)&&n.length>pre.length)out.add(n.slice(pre.length));return [...out].filter(Boolean)}
export const distanceM=(a:Point,b:Point)=>{const rad=Math.PI/180,dl=(a.lat-b.lat)*rad,dn=(a.lon-b.lon)*rad,h=Math.sin(dl/2)**2+Math.cos(a.lat*rad)*Math.cos(b.lat*rad)*Math.sin(dn/2)**2;return 12742000*Math.asin(Math.min(1,Math.sqrt(h)))};
const point=(lat:number,lon:number):Point=>({lat:lat/1e6,lon:lon/1e6});
const valid=(p:Point)=>Number.isFinite(p.lat)&&Number.isFinite(p.lon)&&p.lat>=22.87&&p.lat<=23.23&&p.lon>=-82.60&&p.lon<=-82.10;
const key=(a:number,b:number)=>a<b?a+":"+b:b+":"+a;
const mean=(a:Point,b:Point):Point=>({lat:(a.lat+b.lat)/2,lon:(a.lon+b.lon)/2});
function unique(ps:Point[]):Point|null{const sorted=ps.filter(valid).sort((a,b)=>a.lat-b.lat||a.lon-b.lon);if(!sorted.length)return null;const first=sorted[0];return sorted.every(p=>distanceM(first,p)<=65)?first:null}
export class HavanaOpenIndex{
 private byName=new Map<string,number>();
 private address=new Map<string,{point:Point;local:string}[]>();
 private crossing=new Map<string,Point[]>();
 private places:{name:string;point:Point;kind:string}[]=[];
 constructor(raw:unknown){
  if(!raw||typeof raw!=="object")throw Error("OPEN_INDEX");const d=raw as Dataset;
  if(d.license!=="ODbL-1.0"||!Array.isArray(d.names)||!Array.isArray(d.addresses)||!Array.isArray(d.crossings)||!Array.isArray(d.places)||d.names.length>30000||d.addresses.length>150000||d.crossings.length>200000||d.places.length>10000)throw Error("OPEN_INDEX");
  d.names.forEach((n,i)=>{if(typeof n!=="string"||!n||n.length>100)throw Error("OPEN_INDEX");this.byName.set(n,i)});
  for(const [a,n,lat,lon,local] of d.addresses){const p=point(lat,lon);if(!valid(p)||!d.names[a]||typeof n!=="string"||typeof local!=="string")continue;const k=a+":"+n;const list=this.address.get(k)||[];list.push({point:p,local});this.address.set(k,list)}
  for(const [a,b,lat,lon] of d.crossings){const p=point(lat,lon);if(!valid(p)||!d.names[a]||!d.names[b]||a===b)continue;const k=key(a,b),list=this.crossing.get(k)||[];list.push(p);this.crossing.set(k,list)}
  for(const [name,lat,lon,kind] of d.places){const p=point(lat,lon);if(valid(p)&&typeof name==="string"&&name.length>=3)this.places.push({name,point:p,kind})}
 }
 /** Public place labels for the local map. Never resolves a delivery or sends coordinates outside the client. */
 mapLabels(bounds:{minX:number;maxX:number;minY:number;maxY:number}){
  const weights:Record<string,number>={city:5,town:4,borough:3,suburb:2,quarter:1,neighbourhood:0};
  return this.places.filter(p=>p.point.lon>=bounds.minX&&p.point.lon<=bounds.maxX&&p.point.lat>=bounds.minY&&p.point.lat<=bounds.maxY)
   .sort((a,b)=>(weights[b.kind]??0)-(weights[a.kind]??0)||a.name.localeCompare(b.name)).slice(0,100)
   .map(p=>({name:p.name,point:{...p.point},kind:p.kind}));
 }
 private ids(name:string):number[]{const normal=aliases(name),out=new Set<number>();for(const n of normal){const i=this.byName.get(n);if(i!==undefined)out.add(i);if(n.length>=4)for(const [k,v] of this.byName)if(k.length<=n.length+28&&k.endsWith(" "+n))out.add(v)}return [...out]}
 private placeHints(raw:string){const context=" "+clean(raw)+" ";const hits=this.places.filter(p=>context.includes(" "+p.name+" ")&&p.kind!=="city");const len=Math.max(0,...hits.map(x=>x.name.length));return hits.filter(x=>x.name.length===len)}
 private narrow(ps:Point[],hints:ReturnType<HavanaOpenIndex["placeHints"]>):Point[]{if(!hints.length)return ps;const hint=unique(hints.map(x=>x.point));if(!hint)return ps;const range=hints.some(x=>["borough","town"].includes(x.kind))?5000:2600;const candidates=ps.filter(p=>distanceM(hint,p)<=range).sort((a,b)=>distanceM(hint,a)-distanceM(hint,b));if(candidates.length<2)return candidates;const first=candidates[0],d=distanceM(hint,first),separate=candidates.find(p=>distanceM(first,p)>150);if(separate&&distanceM(hint,separate)>d+850&&distanceM(hint,separate)>d*2.0)return candidates.filter(p=>distanceM(first,p)<=120);return candidates}
 private intersections(a:string,b:string):Point[]{const out:Point[]=[];for(const x of this.ids(a))for(const y of this.ids(b))if(x!==y)out.push(...(this.crossing.get(key(x,y))||[]));return out}
 locate(address:string,reference=""):Located|null{
  if(!address.trim()||address.length>300)return null;
  const first=address.split(/[,;\n]/)[0].trim(),hint=this.placeHints(address+" "+reference),between=first.match(/^(.*?)\s+(?:entre|e\s*\/)\s*(.+)$/i);
  const base=between?between[1]:first;
  const number=base.match(/^(.*?)\s*(?:#|\b(?:numero|número|no\.?|n[º°])\s*)\s*([0-9]+[a-z]?(?:-[0-9]+)?)/i);
  const street=(number?number[1]:base).trim();
  let exact:Point|null=null,block:Point|null=null;
  if(number){const rows=this.ids(street).flatMap(id=>this.address.get(id+":"+clean(number[2]))||[]);const exactLocal=hint.length?rows.filter(r=>hint.some(h=>r.local.includes(h.name))):[];exact=unique(this.narrow((exactLocal.length?exactLocal:rows).map(r=>r.point),hint))}
  if(between){const crosses=between[2].split(/\s+(?:y|and|&)\s+|\s*\/\s*/i).filter(Boolean);
   if(crosses.length===2){const a=this.intersections(street,crosses[0]),b=this.intersections(street,crosses[1]),mid:Point[]=[];for(const p of a)for(const q of b){const d=distanceM(p,q);if(d>=8&&d<=650)mid.push(mean(p,q))}block=unique(this.narrow(mid,hint))}
  }
  if(exact&&block&&distanceM(exact,block)>400)return null;
  if(exact)return {point:exact,precision:"address",label:"Dirección localizada en OpenStreetMap"};
  if(block)return {point:block,precision:"block",label:"Tramo aproximado entre calles"};
  return null;
 }
}
let pending:Promise<HavanaOpenIndex>|null=null;
export function loadHavanaOpenIndex(){
 if(!pending)pending=(async()=>{
  const r=await fetch("/assets/empresas/havana-open-v1.json.gz",{credentials:"same-origin"});if(!r.ok)throw Error("OPEN_INDEX");
  const bytes=new Uint8Array(await r.arrayBuffer());if(bytes.byteLength>3000000||bytes.byteLength<100)throw Error("OPEN_INDEX");
  const zipped=bytes[0]===31&&bytes[1]===139;const digest=Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",bytes))).map(x=>x.toString(16).padStart(2,"0")).join("");
  if(digest!==(zipped?"6d69c4a1b23f974cd94600b1373745eccaebee418659d8a7d6016394964ba40d":"bb298b5dcb90827bd05db24288d3be94349f7ad6192663337949c7d20470fef3"))throw Error("OPEN_INDEX");
  const payload=zipped?await new Response(new Blob([bytes]).stream().pipeThrough(new DecompressionStream("gzip"))).text():new TextDecoder().decode(bytes);
  if(payload.length>5000000)throw Error("OPEN_INDEX");return new HavanaOpenIndex(JSON.parse(payload));
 })().catch(e=>{pending=null;throw e});
 return pending;
}
export type LocalizedParcel={key:string;location:Located};
export function groupByProximity(items:LocalizedParcel[],pickup:Point|null,maxStops=10,maxSpanM=2500):string[][]{
 if(!Number.isInteger(maxStops)||maxStops<1||maxStops>50||!Number.isFinite(maxSpanM)||maxSpanM<100||maxSpanM>15000||items.length>500||new Set(items.map(x=>x.key)).size!==items.length||items.some(x=>!valid(x.location.point)))throw Error("PROXIMITY");
 const remaining=[...items].sort((a,b)=>a.key.localeCompare(b.key)),routes:string[][]=[];
 const metric=(x:LocalizedParcel,y:LocalizedParcel)=>distanceM(x.location.point,y.location.point);
 while(remaining.length){const start=pickup?remaining.reduce((a,b)=>distanceM(b.location.point,pickup)<distanceM(a.location.point,pickup)?b:a):remaining.reduce((a,b)=>b.location.point.lon<a.location.point.lon?b:a);
  const group=[start];remaining.splice(remaining.indexOf(start),1);
  while(group.length<maxStops&&remaining.length){const candidates=remaining.filter(x=>group.every(p=>metric(x,p)<=maxSpanM));if(!candidates.length)break;
   const last=group[group.length-1],next=candidates.reduce((a,b)=>metric(last,b)<metric(last,a)?b:a);group.push(next);remaining.splice(remaining.indexOf(next),1)
  }
  // Improve open path with bounded 2-opt; warehouse leg, if present, is retained.
  for(let pass=0;pass<3;pass++){let changed=false;for(let i=0;i<group.length-1;i++)for(let j=i+1;j<group.length;j++){
   const before=(i?metric(group[i-1],group[i]):pickup?distanceM(pickup,group[i].location.point):0)+(j+1<group.length?metric(group[j],group[j+1]):0);
   const after=(i?metric(group[i-1],group[j]):pickup?distanceM(pickup,group[j].location.point):0)+(j+1<group.length?metric(group[i],group[j+1]):0);
   if(after+1<before){group.splice(i,j-i+1,...group.slice(i,j+1).reverse());changed=true}
  }if(!changed)break}
  routes.push(group.map(x=>x.key))
 }
 return routes;
}
