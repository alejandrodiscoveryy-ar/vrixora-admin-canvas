import React from "react";
const params = new URLSearchParams(location.search);
const project = "00000000-0000-4000-8000-000000000001";
const actor = "00000000-0000-4000-8000-000000000003";
const customer = {id:"00000000-0000-4000-8000-000000000002", display_name:"Cliente fixture", whatsapp_phone:"+5350000000"};
const origin = {lat:23.1, lon:-82.4, label:"Origen fixture"};
const destination = {lat:23.11, lon:-82.42, label:"Destino fixture"};
const proof = "00000000-0000-4000-8000-000000000010";
const quoteId = "00000000-0000-4000-8000-000000000011";
const jobId = "00000000-0000-4000-8000-000000000012";
const state = {
  enabled: params.get("gate") !== "off",
  wrongPrice: params.get("price") === "wrong",
  wrongProof: params.get("proof") === "wrong",
  quotes: [] as Record<string, any>[],
  jobs: [] as Record<string, any>[],
  calls: [] as Array<{name:string; args:any}>,
};
Object.assign(window, {careComfortFixture: state});
let currentVerified: Record<string,any> | null = null;
const ok = (data: unknown) => ({data,error:null});
const fail = (message: string) => ({data:null,error:{message}});
function routePrice(category: string) {
  return category === "comfort" ? 3100 : 2000; // Fixture amounts only.
}
async function rpc(name:string, args:Record<string,any>) {
  state.calls.push({ name,args });
  switch(name) {
    case "admin_marketplace_care_attested_confirmation_ready":
    case "admin_marketplace_care_manual_price_ready":
    case "admin_marketplace_scheduled_assignments_ready":
    case "admin_marketplace_open_scheduled_ready":
      return ok(true);
    case "admin_get_marketplace_comfort_settings":
      return ok({enabled:state.enabled,ready:state.enabled,runtime_certified:state.enabled,tariff_active:state.enabled,eligible_count:state.enabled ? 1 : 0});
    case "list_marketplace_published_modalities_v2":
      return ok([{service_code:"passenger",vehicle_category_code:"light_car"}, ...(state.enabled ? [{service_code:"passenger",vehicle_category_code:"comfort"}] : [])]);
    case "admin_lookup_marketplace_care_customer":
      return ok({found:true,phone:args.target_phone,customer:{...customer,whatsapp_phone:args.target_phone}});
    case "admin_list_marketplace_whatsapp_quotes":
      return ok(state.quotes.filter(q => q.status !== "published").map(q => ({...q})));
    case "admin_prepare_marketplace_whatsapp_quote": {
      if(!currentVerified || args.target_verified_route_id!==proof) return fail("PROOF_NOT_VERIFIED");
      if(currentVerified.vehicle_category_code==="comfort" && !state.enabled) return fail("CARE_COMFORT_UNAVAILABLE");
      const q = {
        id:quoteId,request_key:args.target_request_key,customer_id:customer.id,
        customer_name:customer.display_name,whatsapp_phone:customer.whatsapp_phone,
        service_code:"passenger",vehicle_category_code:currentVerified.vehicle_category_code,
        passenger_count:currentVerified.passenger_count,care_immediate_v2:true,cargo_weight_kg:null,
        origin_point:{lat:origin.lat,lon:origin.lon},destination_point:{lat:destination.lat,lon:destination.lon},
        origin_text:args.target_origin_text,destination_text:args.target_destination_text,expected_price:args.target_expected_price,
        price_mode:"platform",notes:args.target_notes,status:"quoted",quote_expires_at:new Date(Date.now()+3600000).toISOString(),
      };
      state.quotes.push(q); return ok({...q});
    }
    case "admin_confirm_marketplace_care_quote_attested": {
      const q = state.quotes.find(q=>q.id===args.target_quote_id);
      if(!q || !args.target_confirmed_facts || !args.target_confirmation_evidence) return fail("ACCEPTANCE_REQUIRED");
      if(q.vehicle_category_code==="comfort" && !state.enabled) return fail("CARE_COMFORT_UNAVAILABLE");
      q.status="accepted"; q.confirmation_channel=args.target_confirmation_channel; q.confirmation_evidence=args.target_confirmation_evidence;
      return ok({...q});
    }
    case "admin_publish_marketplace_whatsapp_accepted_job": {
      const q=state.quotes.find(q=>q.id===args.target_quote_id);
      if(!q || q.status!=="accepted" || args.target_verified_route_id!==proof
          || !currentVerified || currentVerified.vehicle_category_code!==q.vehicle_category_code
          || (q.vehicle_category_code==="comfort" && !state.enabled)) return fail("CARE_COMFORT_UNAVAILABLE");
      q.status="published";
      state.jobs.push({job_id:jobId,category:q.vehicle_category_code,passengers:q.passenger_count,final_price:q.expected_price,status:"published"});
      return ok({job_id:jobId,customer_id:customer.id,status:"published",final_price:q.expected_price,expires_at:new Date(Date.now()+60000).toISOString(),repeated:false});
    }
    default: return fail("Unexpected fixture RPC: "+name);
  }
}
async function gateway(body:Record<string,any>) {
  state.calls.push({name:body.operation,args:body});
  if(body.operation==="geocode") return ok({data:[String(body.query).toLowerCase().includes("origen") ? origin : destination]});
  if(body.operation==="reverse_geocode") return ok({data:{label:body.point.lat===origin.lat?origin.label:destination.label}});
  if(body.operation==="route_quote") {
    const requested = body.pricing.vehicle_category_code;
    if(requested==="comfort" && (!state.enabled || body.comfort_client_capable!==true)) return fail("CARE_COMFORT_UNAVAILABLE");
    const label = requested==="comfort" && state.wrongPrice ? "light_car" : requested;
    return ok({data:{distance_km:3.8,duration_seconds:660,route_points:[origin,destination],prices:{
      passenger_by_category:{[requested]:{recommended_price:routePrice(requested),currency:"CUP",pricing_vehicle_category_code:label,pricing_breakdown:{vehicle_category_code:label}}},
    }}});
  }
  if(body.operation==="care_route_verify_v2") {
    const category=body.target_vehicle_category_code;
    if(category==="comfort" && !state.enabled) return fail("CARE_COMFORT_UNAVAILABLE");
    const label = category==="comfort" && state.wrongProof ? "light_car" : category;
    currentVerified={verified_route_id:proof,vehicle_category_code:category,currency:"CUP",passenger_count:body.target_passenger_count,care_immediate_v2:true,
      distance_km:3.8,duration_seconds:660,recommended_price:routePrice(category)};
    return ok({data:{...currentVerified,vehicle_category_code:label}});
  }
  return fail("Unexpected fixture gateway: "+body.operation);
}
export function useSupabaseAuth(){return {user:{id:actor},loading:false};}
export function getSupabaseClient(){return {
  rpc,
  auth:{getSession:async()=>ok({session:{user:{id:actor}}})},
  functions:{invoke:async (_name:string,{body}:{body:Record<string,any>})=>gateway(body)},
};}
export async function getMarketplaceOperationalMap(){return {summary:{workingDrivers:1,driversWithFreshLocation:1,activeJobs:0}};}
export default function OfflineBoundary(){return <span data-testid="fixture-external-boundary" />;}
