import { parsePilotCompanies, type Actor, type Company } from "./portal-model";

// Only an authenticated server discovery can establish a scope. No browser
// persistence, URL tenant, actor parameter sent to SQL, or client table reads.
export function createPortalTenantScope(deps:{
 currentActor:()=>Promise<Actor|null>;
 loadDiscovery:()=>Promise<unknown>;
 loadContext:(company:string)=>Promise<unknown>;
 fixedCompany:string|null;
}){
 let generation=0;
 let confirmed:{actor:string;companies:Company[]}|null=null;
 function invalidate(){generation++;confirmed=null}
 async function companies(actor:Actor):Promise<Company[]>{
  const g=++generation;confirmed=null;
  if((await deps.currentActor())?.id!==actor.id)throw Error("AUTH_CHANGED");
  const list=parsePilotCompanies(await deps.loadDiscovery());
  if((deps.fixedCompany&&list.some(c=>c.id!==deps.fixedCompany))||(await deps.currentActor())?.id!==actor.id||g!==generation)throw Error("AUTH_CHANGED");
  confirmed={actor:actor.id,companies:list.map(c=>({...c}))};
  return list;
 }
 function inScope(company:Company,actor:string){return !!confirmed&&confirmed.actor===actor&&confirmed.companies.some(c=>c.id===company.id&&c.project_id===company.project_id)}
 async function requireAccess(company:Company,expectedActor?:string){
  const g=generation,actor=await deps.currentActor();
  if(!actor||(expectedActor&&actor.id!==expectedActor)||!inScope(company,actor.id))throw Error("PILOT_ACCESS_UNAVAILABLE");
  const raw=await deps.loadContext(company.id),list=parsePilotCompanies(raw===null?[]:[raw]);
  if(list.length!==1||list[0].id!==company.id||list[0].project_id!==company.project_id||(await deps.currentActor())?.id!==actor.id||!inScope(company,actor.id)||g!==generation)throw Error("PILOT_ACCESS_UNAVAILABLE");
  return actor.id;
 }
 return {companies,requireAccess,inScope,invalidate,epoch:()=>generation};
}
