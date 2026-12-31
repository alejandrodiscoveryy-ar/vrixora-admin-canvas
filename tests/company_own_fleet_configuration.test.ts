import {describe,it,expect} from "bun:test";
import {createOwnFleetConfigAPI} from "../src/features/admin/CompanyOwnFleetConfiguration";
const id=(n:number)=>"00000000-0000-4000-8000-"+String(n).padStart(12,"0");
const c=id(1),p=id(2),o=id(3),key=id(4),event=id(5);
const initial={company_id:c,org_id:o,entitlement:{state:"disabled",revision:0},staff:[],vehicles:[],audit:[]};
const intent={kind:"entitlement" as const,entity:o,before:"disabled" as const,after:"enabled" as const,revision:0,label:"Fixture",key};
describe("own fleet owner config API",()=>{
 it("rejects a foreign linked company response",async()=>{
  const api=createOwnFleetConfigAPI({rpc:async()=>({data:{...initial,company_id:id(100)},error:null})},async()=>{},p,c);
  await expect(api.read()).rejects.toThrow("CONFIG_SCOPE");
 });
 it("requires explicit confirmation and checks revision/readback, exact selected company",async()=>{
  const calls:{name:string,args:Record<string,unknown>}[]=[];let changed=false,auth=0;
  const api=createOwnFleetConfigAPI({rpc:async(name,args)=>{calls.push({name,args});if(name.endsWith("change_v1")){changed=true;return {data:{event_id:event,state:"enabled",revision:1},error:null}};return {data:changed?{...initial,entitlement:{state:"enabled",revision:1},audit:[{id:event,kind:"entitlement",entity_id:o,revision:1,previous_state:"disabled",next_state:"enabled",reason:"fixture confirmed",actor:id(99),happened_at:new Date().toISOString()}]}:initial,error:null}}},async()=>{auth++},p,c);
  await expect(api.change(o,intent,"fixture confirmed",false)).rejects.toThrow("CONFIG_CONFIRM");expect(calls.length).toBe(0);
  const x=await api.change(o,intent,"fixture confirmed",true);expect(x.entitlement?.state).toBe("enabled");expect(auth).toBe(4);
  expect(calls[0].args).toMatchObject({p_project:p,p_company:c,p_org:o,p_entity:o,p_expected:0,p_key:key,p_confirmed:true});
 });
 it("stops on auth change or an unverified mutation readback",async()=>{
  let n=0;const rpc={rpc:async()=>({data:initial,error:null})};
  await expect(createOwnFleetConfigAPI(rpc,async()=>{if(++n===2)throw Error("AUTH")},p,c).read()).rejects.toThrow("AUTH");
  const api=createOwnFleetConfigAPI({rpc:async(name)=>({data:name.endsWith("change_v1")?{event_id:event,state:"enabled",revision:1}:initial,error:null})},async()=>{},p,c);
  await expect(api.change(o,intent,"fixture confirmed",true)).rejects.toThrow("CONFIG_VERIFY");
 });
});
