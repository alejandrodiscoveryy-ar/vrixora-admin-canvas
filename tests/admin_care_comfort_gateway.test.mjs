import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import ts from "typescript";

// Execute the exact care operation body from the authorized Admin gateway
// with synthetic dependencies. No Deno server, map service or database access.
const gateway=readFileSync(new URL("../supabase/functions/marketplace-map-admin-gateway/index.ts",import.meta.url),"utf8");
const start=gateway.indexOf('if (operation === "care_route_verify_v1"');
const end=gateway.indexOf('if (operation === "test_lab_create_v3")',start);
assert.ok(start>=0&&end>start);
const gateStart=gateway.indexOf("const delegatedRequestId =");
const gateEnd=gateway.indexOf("const projectId =",gateStart);
assert.ok(gateStart>=0&&gateEnd>gateStart);
const source=ts.transpileModule(`async function operationBody(operation,body,userClient,serviceClient,projectId,resolveOperationalRoutingCredential,fetch,reply){${gateway.slice(gateStart,gateEnd)}${gateway.slice(start,end)}}`,{compilerOptions:{target:ts.ScriptTarget.ES2022}}).outputText;
const run=new Function(source+"\nreturn operationBody;")();
const settings={enabled:true,ready:true,runtime_certified:true,tariff_active:true,eligible_count:2};
const catalog=[{service_code:"passenger",vehicle_category_code:"comfort"}];
const quoted={currency:"CUP",pricing_vehicle_category_code:"comfort",pricing_breakdown:{vehicle_category_code:"comfort"},recommended_price:3100};
const input={target_service_code:"passenger",target_vehicle_category_code:"comfort",target_passenger_count:3,target_origin_point:{lat:23.1,lon:-82.4},target_destination_point:{lat:23.12,lon:-82.43}};
function harness(options={}){
 const calls=[],stored=[];
 const userClient={auth:{getUser:async()=>({data:{user:options.anon?null:{id:"fixture-actor"}}})},
  rpc:async(name,args)=>{
   calls.push({name,args});
   const responses={admin_assert_marketplace_care_publish_access:!options.denied,admin_marketplace_care_attested_confirmation_ready:!options.notReady,admin_get_marketplace_comfort_settings:options.settings??settings,list_marketplace_published_modalities_v2:options.catalog??catalog};
   assert.ok(Object.hasOwn(responses,name));return {data:responses[name]};
  }};
 const serviceClient={rpc:async(name,args)=>{calls.push({name,args});assert.equal(name,"preview_marketplace_customer_quote_v3");return {data:options.quoted??quoted};},
  from:(name)=>{assert.equal(name,"marketplace_admin_care_verified_routes");return {insert:(row)=>{stored.push(row);return {select:()=>({single:async()=>({data:{id:"fixture-proof"}})})};}};}};
 const fetch=async()=>{calls.push({name:"synthetic-map"});return {ok:true,json:async()=>({routes:[{distance:3200,duration:600}]})};};
 return {calls,stored,execute:(operation="care_route_verify_v2",body=input)=>run(operation,body,userClient,serviceClient,"fixture-project",async()=>"fixture-map-token",fetch,x=>x)};
}
test("exact Admin gateway proof: authenticated authorized operator, immediate passenger v2, independent CUP Confort price and actual count",async()=>{
 const h=harness();
 const out=await h.execute();
 assert.deepEqual(out.data,{verified_route_id:"fixture-proof",distance_km:3.2,duration_seconds:600,recommended_price:3100,passenger_count:3,care_immediate_v2:true,vehicle_category_code:"comfort",currency:"CUP"});
 assert.equal(h.stored.length,1);
 assert.deepEqual(h.stored[0],{project_id:"fixture-project",actor_user_id:"fixture-actor",service_code:"passenger",vehicle_category_code:"comfort",origin_point:input.target_origin_point,destination_point:input.target_destination_point,distance_km:3.2,duration_seconds:600,recommended_price:3100,cargo_weight_kg:null,care_immediate_v2:true,passenger_count:3});
 const preview=h.calls.find(c=>c.name==="preview_marketplace_customer_quote_v3");
 assert.equal(preview.args.target_vehicle_category_code,"comfort");
 assert.equal(preview.args.target_scheduled_for,null);
 assert.equal(preview.args.target_passenger_count,3);
});
test("unauthenticated, unauthorized, stale gate, legacy, cargo and wrong pricing paths fail before any Confort proof",async()=>{
 const cases=[
  [{anon:true},"care_route_verify_v2",input,"CARE_AUTH_REQUIRED"],
  [{denied:true},"care_route_verify_v2",input,"CARE_PERMISSION_DENIED"],
  [{notReady:true},"care_route_verify_v2",input,"CARE_IMMEDIATE_V2_DISABLED"],
  [{settings:{...settings,runtime_certified:false}},"care_route_verify_v2",input,"CARE_COMFORT_UNAVAILABLE"],
  [{catalog:[{service_code:"passenger",vehicle_category_code:"light_car"}]},"care_route_verify_v2",input,"CARE_COMFORT_UNAVAILABLE"],
  [{},"care_route_verify_v1",input,"CARE_SERVICE_INVALID"],
  [{},"care_route_verify_v2",{...input,target_service_code:"cargo"},"CARE_SERVICE_INVALID"],
  [{},"care_route_verify_v2",{...input,target_passenger_count:"3"},"CARE_PASSENGER_COUNT_INVALID"],
  [{quoted:{...quoted,pricing_vehicle_category_code:"light_car"}},"care_route_verify_v2",input,"CARE_COMFORT_PRICE_MISMATCH"],
  [{quoted:{...quoted,pricing_breakdown:{vehicle_category_code:"light_car"}}},"care_route_verify_v2",input,"CARE_COMFORT_PRICE_MISMATCH"],
  [{quoted:{...quoted,currency:"USD"}},"care_route_verify_v2",input,"CARE_COMFORT_PRICE_MISMATCH"],
  [{quoted:{...quoted,recommended_price:0}},"care_route_verify_v2",input,"CARE_PRICE_UNAVAILABLE"],
 ];
 for(const [opts,op,body,code] of cases){const h=harness(opts);await assert.rejects(h.execute(op,body),new RegExp(code));assert.equal(h.stored.length,0,code);}
});
test("legacy Auto retains its normal flow even with Confort disabled",async()=>{
 const h=harness({settings:{...settings,enabled:false},catalog:[],quoted:{...quoted,pricing_vehicle_category_code:"light_car",pricing_breakdown:{vehicle_category_code:"light_car"},recommended_price:2400}});
 const out=await h.execute("care_route_verify_v2",{...input,target_vehicle_category_code:"light_car",target_passenger_count:2});
 assert.equal(h.stored[0].vehicle_category_code,"light_car");
 assert.equal(out.data.recommended_price,2400);
 assert.equal(h.calls.some(c=>c.name==="list_marketplace_published_modalities_v2"),false);
});
