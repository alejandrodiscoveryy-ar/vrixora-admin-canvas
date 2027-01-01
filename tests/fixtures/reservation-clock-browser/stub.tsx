import React from "react";

const actor = "00000000-0000-4000-8000-000000000010";
const customer = "00000000-0000-4000-8000-000000000022";
const driver = "00000000-0000-4000-8000-000000000030";
const base = Date.parse("2027-01-01T14:25:20Z");
const start = performance.now();
let failClock = new URLSearchParams(location.search).get("clock") === "fail";
const calls: Array<{name:string;args:object}> = [];
(window as Window & {clockFixtureCalls?: typeof calls}).clockFixtureCalls = calls;

function fixtureRpc(name:string,args:Record<string, unknown>) {
  let signal: AbortSignal | undefined;
  return {
    abortSignal(value:AbortSignal){signal=value;return this;},
    async then(resolve:(value:unknown)=>unknown,reject:(error:unknown)=>unknown) {
      try {
        if (signal?.aborted) throw new Error("aborted");
        calls.push({name,args});
        let data: unknown;
        switch (name) {
          case "marketplace_server_time_v1":
            if (failClock) {
              failClock = false;
              return resolve({error:{message:"fixture clock disconnected"}});
            }
            data = new Date(base + performance.now() - start).toISOString(); break;
          case "admin_marketplace_scheduled_assignments_ready":
          case "admin_marketplace_open_scheduled_ready":
          case "admin_marketplace_care_manual_price_ready":
            data = true; break;
          case "admin_lookup_marketplace_care_customer":
            data={found:true,phone:args.target_phone,customer:{id:customer,display_name:"Cliente fixture",whatsapp_phone:"+5350000002"}}; break;
          case "admin_list_marketplace_scheduled_drivers":
            data=[{id:driver,display_name:"Conductor fixture"}]; break;
          case "admin_list_marketplace_scheduled_assignments":
          case "admin_list_marketplace_open_scheduled_offers":
            data=[];break;
          case "admin_create_marketplace_scheduled_assignment":
            data={id:"00000000-0000-4000-8000-000000000071",status:"pending"};break;
          default: throw Error("Unexpected fixture RPC "+name);
        }
        return resolve({data});
      } catch(error) { return reject(error); }
    },
  };
}
const points={origin:{lat:23.1,lon:-82.4,label:"Origen prueba"},destination:{lat:23.12,lon:-82.42,label:"Destino prueba"}};
export function getSupabaseClient(){return {
  rpc:fixtureRpc,
  auth:{getSession:async()=>({data:{session:{user:{id:actor}}}})},
  functions:{invoke:async (_name:string,{body}:{body:Record<string, unknown>})=>{
    if(body.operation==="geocode")return {data:{data:[String(body.query).includes("Origen")?points.origin:points.destination]}};
    if(body.operation==="care_open_scheduled_route_verify_v1"){
      calls.push({name:"fixture_route_verify",args:body});
      return {data:{data:{route_proof_id:"00000000-0000-4000-8000-000000000072",expires_at:"2027-01-01T14:35:00Z",distance_km:5,duration_seconds:900,official_price:1500}}};
    }
    throw Error("Unexpected fixture gateway "+body.operation);
  }},
};}
export function useSupabaseAuth(){return {user:{id:actor},loading:false};}
export async function getMarketplaceOperationalMap(){return {summary:{workingDrivers:0,driversWithFreshLocation:0,activeJobs:0}};}
export function useDispatchReferenceReady(){return false;}
export function MarketplaceDispatchReference(){return null;}
export function MarketplaceServiceShareButton(){return null;}
export default function OfflineBoundary(){return <span data-testid="fixture-external-boundary"/>;}
