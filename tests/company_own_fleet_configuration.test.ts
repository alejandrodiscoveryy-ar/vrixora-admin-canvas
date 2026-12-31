import {describe,it,expect} from "bun:test";
import {createOwnFleetConfigAPI,ownerConfigurationEnabled} from "../src/features/admin/CompanyOwnFleetConfiguration";
import {FLEET_PROJECT} from "../src/features/empresas-candidate/own-fleet-api";
import {TUKTUK_PRODUCTION_REF} from "../src/features/empresas-candidate/portal-model";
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

it("owner configuration release is confined to exact production project/ref/origin and kill switch",()=>{
 const url="https://"+TUKTUK_PRODUCTION_REF+".supabase.co",origin="https://admin.vrixora.com";
 expect(ownerConfigurationEnabled(undefined,url,undefined,origin,FLEET_PROJECT)).toBe(true);
 expect(ownerConfigurationEnabled("true",url,TUKTUK_PRODUCTION_REF,origin,FLEET_PROJECT)).toBe(true);
 for(const [flag,u,r,o,p] of [["false",url,undefined,origin,FLEET_PROJECT],["unexpected",url,undefined,origin,FLEET_PROJECT],["true","https://wrong.supabase.co",undefined,origin,FLEET_PROJECT],["true",url,"wrong",origin,FLEET_PROJECT],["true",url,undefined,"https://wrong.test",FLEET_PROJECT],["true",url,undefined,origin,id(88)]] as const) expect(ownerConfigurationEnabled(flag,u,r,o,p)).toBe(false);
});
