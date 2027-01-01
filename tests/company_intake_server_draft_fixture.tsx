import React,{StrictMode,useState} from "react";
import {createRoot} from "react-dom/client";
import {DraftAccessError,DraftConflictError,useCompanyIntakeServerDraft,splitDraftItems,type DraftScope,type ServerDraftAPI,type ServerDraftSnapshot} from "../src/features/empresas-candidate/company-intake-server-draft";

const companyA="10000000-0000-4000-8000-000000000001";
const companyB="10000000-0000-4000-8000-000000000002";
const actorA="10000000-0000-4000-8000-000000000003";
const actorB="10000000-0000-4000-8000-000000000004";
type Value = { rows:string[] };
const records=new Map<string,ServerDraftSnapshot<Value>>();
const replays=new Map<string,ServerDraftSnapshot<Value>>();
const opens=new Map<string,string>();
const calls:{action:string,key:string,scope:string}[]=[];
let fault:"ambiguous"|"conflict"|"denied"|"delay"|null=null;
let releaseDelay:()=>void=()=>{};
let count=100;
const id=()=>`10000000-0000-4000-8000-${String(++count).padStart(12,"0")}`;
const key=(s:DraftScope)=>s.companyId+":"+s.actorId;
const clone=<T,>(x:T):T=>structuredClone(x);
function snapshot(s:DraftScope){const x=records.get(key(s));if(!x)throw Error("MISSING");return x}
function mutate(s:DraftScope,request:{draftId:string;expectedRevision:number;key:string},kind:string,change:(old:ServerDraftSnapshot<Value>)=>ServerDraftSnapshot<Value>){
 calls.push({action:kind,key:request.key,scope:key(s)});
 const old=snapshot(s);
 if(replays.has(request.key))return clone(replays.get(request.key)!);
 if(old.draftId!==request.draftId||old.revision!==request.expectedRevision)throw new DraftConflictError();
 const x=change(old);records.set(key(s),x);replays.set(request.key,x);return clone(x);
}
const api:ServerDraftAPI<Value>={
 async open(s,k){
   calls.push({action:"open",key:k,scope:key(s)});
   const existing=records.get(key(s)); if(existing&&(existing.state==="open"||opens.get(k)===existing.draftId))return clone(existing!);
   const x:ServerDraftSnapshot<Value>={draftId:id(),companyId:s.companyId,revision:0,state:"open",value:{rows:[]},submittedIntakeId:null};records.set(key(s),x);opens.set(k,x.draftId);return clone(x);
 },
 async read(s,draftId){const x=snapshot(s);if(x.draftId!==draftId)throw new DraftAccessError();return clone(x)},
 async apply(s,r){
   const f=r.payload==="conflict batch two"?"conflict":fault;fault=null;
   if(f==="conflict"){const old=snapshot(s);records.set(key(s),{...old,revision:old.revision+1,value:{rows:[...old.value.rows,"peer fixture"]}});throw new DraftConflictError()}
   if(f==="denied")throw new DraftAccessError();
   if(f==="delay")await new Promise<void>(resolve=>{releaseDelay=resolve});
   const added=r.action==="upsert_many"?(r.payload as {items:{delivery:string;contents:unknown}[]}).items.map(v=>v.delivery):[String(r.payload)];
   const x=mutate(s,r,r.action,old=>({...old,revision:old.revision+1,value:{rows:r.action==="clear"?[]:[...old.value.rows,...added]}}));
   if(f==="ambiguous")throw Error("NETWORK");
   return x;
 },
 async submit(s,r){return mutate(s,r,"submit",old=>({...old,state:"submitted",revision:old.revision+1,value:{rows:[]},submittedIntakeId:id()}))},
};
function Screen(){
 const [companyId,setCompany]=useState(companyA),[actorId,setActor]=useState(actorA),[enabled,setEnabled]=useState(false);
 const [restored,setRestored]=useState<Value>({rows:[]}),[batch,setBatch]=useState("");
 const draft=useCompanyIntakeServerDraft({enabled,companyId,actorId,api:enabled?api:undefined,restore:setRestored});
 return <main>
  <button onClick={()=>setEnabled(v=>!v)}>Toggle</button><button onClick={()=>{setRestored({rows:[]});setCompany(v=>v===companyA?companyB:companyA)}}>Company</button><button onClick={()=>{setRestored({rows:[]});setActor(v=>v===actorA?actorB:actorA)}}>Actor</button>
  <output data-testid="status">{draft.status}</output><output data-testid="revision">{draft.snapshot?.revision??"-"}</output>
  <output data-testid="rows">{draft.snapshot?restored.rows.join("|"):""}</output>
  <output data-testid="batch">{batch}</output><output data-testid="unsynced">{String(draft.unsynced)}</output>
  <button disabled={!draft.canMutate} onClick={()=>void draft.apply("upsert","item fixture")}>Add</button>
  <button disabled={!draft.canMutate} onClick={()=>void draft.applyMany([{action:"upsert",payload:"batch one"},{action:"upsert",payload:"batch two"}]).then(r=>setBatch(`${r.applied}/${r.total}`))}>Batch</button>
  <button disabled={!draft.canMutate} onClick={()=>void draft.applyItems(Array.from({length:51},(_,i)=>({delivery:"sheet "+i,contents:{}}))).then(r=>setBatch(`${r.applied}/${r.total}`))}>Spreadsheet</button>
  <button disabled={!draft.canMutate} onClick={()=>void draft.applyMany([{action:"upsert",payload:"partial one"},{action:"upsert",payload:"conflict batch two"},{action:"upsert",payload:"unattempted three"}]).then(r=>setBatch(`${r.applied}/${r.total}`))}>Partial batch</button>
  <button disabled={!draft.canMutate} onClick={()=>{fault="ambiguous";void draft.apply("upsert","ambiguous fixture")}}>Ambiguous</button>
  <button disabled={!draft.canMutate} onClick={()=>{fault="conflict";void draft.apply("upsert","conflict fixture")}}>Conflict</button>
  <button disabled={!draft.canMutate} onClick={()=>{fault="denied";void draft.apply("upsert","denied fixture")}}>Denied</button>
  <button disabled={!draft.canMutate} onClick={()=>{fault="delay";void draft.apply("upsert","delayed fixture")}}>Delay</button>
  <button onClick={()=>releaseDelay()}>Resolve</button>
  <button onClick={()=>void draft.retry()}>Retry</button><button onClick={()=>void draft.reload()}>Reload</button>
  <button disabled={!draft.canSubmit} onClick={()=>void draft.submit()}>Submit</button><button onClick={()=>void draft.openNext()}>Next</button>
 </main>
}
Object.assign(window,{draftFixtureChunks:()=>({
 count:splitDraftItems(Array.from({length:101},(_,i)=>({delivery:i,contents:{}}))).map(c=>c.length),
 bytes:splitDraftItems(Array.from({length:5},()=>({delivery:"ñ".repeat(60000),contents:{}}))).map(c=>c.length),
}),draftFixtureCalls:()=>clone(calls),draftFixtureFault:(value:typeof fault)=>{fault=value}});
createRoot(document.getElementById("root")!).render(<StrictMode><Screen/></StrictMode>);
