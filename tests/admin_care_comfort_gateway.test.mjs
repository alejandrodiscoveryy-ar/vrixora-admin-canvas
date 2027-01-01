import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import ts from "typescript";

// Execute the exact care operation body from the authorized Admin gateway
// with synthetic dependencies. No Deno server, map service or database access.
const gateway=readFileSync(new URL("../supabase/functions/marketplace-map-admin-gateway/index.ts",import.meta.url),"utf8");
const start=gateway.indexOf('if (operation === "care_scheduled_route_verify_v1")');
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
   const responses={vrixora_delegated_transport_call_v1:options.ticket??null,admin_marketplace_scheduled_route_points:options.points??null,admin_assert_marketplace_care_publish_access:!options.denied,admin_marketplace_care_attested_confirmation_ready:!options.notReady,admin_get_marketplace_comfort_settings:options.settings??settings,list_marketplace_published_modalities_v2:options.catalog??catalog};
   assert.ok(Object.hasOwn(responses,name));return {data:responses[name]};
  }};
 const serviceClient={rpc:async(name,args)=>{calls.push({name,args});if(["service_record_marketplace_scheduled_route","service_record_vrixora_delegated_scheduled_route_v1"].includes(name))return {data:"fixture-scheduled-proof"};assert.equal(name,"preview_marketplace_customer_quote_v3");return {data:options.quoted??quoted};},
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

test("delegated Care proof uses exact authenticated ticket, binds stored route and fails closed before provider",async()=>{
 const req="00000000-0000-4000-8000-000000000001",ref="Owner fixture approval";
 const body={...input,target_vehicle_category_code:"tricycle",target_passenger_count:2,delegated_request_id:req,delegated_authorization_reference:ref};
 const h=harness({ticket:{proof_ticket:req},quoted:{...quoted,pricing_vehicle_category_code:"tricycle",pricing_breakdown:{vehicle_category_code:"tricycle"},recommended_price:2400}});
 await h.execute("care_route_verify_v2",body);
 const ticket=h.calls[0];assert.equal(ticket.name,"vrixora_delegated_transport_call_v1");
 assert.deepEqual(ticket.args,{p_project:"fixture-project",p_action:"care-proof-ticket",p_request:req,p_args:{target_origin_point:body.target_origin_point,target_destination_point:body.target_destination_point,target_vehicle_category_code:"tricycle",target_passenger_count:2},p_authorization_ref:ref});
 assert.equal(h.stored[0].delegated_request_id,req);assert.equal(h.stored[0].actor_user_id,"fixture-actor");
 const denied=harness();await assert.rejects(denied.execute("care_route_verify_v2",body),/DELEGATED_CARE_TICKET_DENIED/);assert.equal(denied.stored.length,0);assert.equal(denied.calls.some(x=>x.name==="synthetic-map"),false);
 const invalid=harness();await assert.rejects(invalid.execute("care_route_verify_v2",{...body,delegated_authorization_reference:""}),/DELEGATED_ROUTE_ARGUMENTS_INVALID/);
 const comfort=harness();await assert.rejects(comfort.execute("care_route_verify_v2",{...body,target_vehicle_category_code:"comfort"}),/DELEGATED_CARE_MODALITY_UNAVAILABLE/);
});
test("delegated scheduled proof uses immutable server points, not caller geometry; cached proof and denied route do not call map",async()=>{
 const req="00000000-0000-4000-8000-000000000001",reservationId="00000000-0000-4000-8000-000000000002",ref="Owner fixture approval";
 const points={origin_lat:23.1,origin_lng:-82.4,destination_lat:23.12,destination_lng:-82.43,verified_route_id:null};
 const body={reservation_id:reservationId,delegated_request_id:req,delegated_authorization_reference:ref,origin_lat:0,destination_lng:0};
 const h=harness({ticket:points});
 assert.deepEqual(await h.execute("care_scheduled_route_verify_v1",body),{data:{verified_route_id:"fixture-scheduled-proof"}});
 assert.deepEqual(h.calls[0],{name:"vrixora_delegated_transport_call_v1",args:{p_project:"fixture-project",p_action:"reservation-proof-points",p_request:req,p_args:{p_reservation_id:reservationId},p_authorization_ref:ref}});
 const proof=h.calls.find(x=>x.name==="service_record_vrixora_delegated_scheduled_route_v1");assert.deepEqual(proof.args,{p_project_id:"fixture-project",p_reservation_id:reservationId,p_actor:"fixture-actor",p_request_id:req,p_origin_lat:23.1,p_origin_lng:-82.4,p_destination_lat:23.12,p_destination_lng:-82.43,p_distance_m:3200,p_duration_seconds:600});
 const cached=harness({ticket:{...points,verified_route_id:"already-stored"}});assert.deepEqual(await cached.execute("care_scheduled_route_verify_v1",body),{data:{verified_route_id:"already-stored"}});assert.equal(cached.calls.length,1);
 const denied=harness();await assert.rejects(denied.execute("care_scheduled_route_verify_v1",body),/SCHEDULED_ROUTE_NOT_FOUND/);assert.equal(denied.calls.length,1);
});

test("ordinary scheduled route keeps existing service RPC without delegated fields",async()=>{
 const reservationId="00000000-0000-4000-8000-000000000002";
 const h=harness({points:{origin_lat:23.1,origin_lng:-82.4,destination_lat:23.12,destination_lng:-82.43,verified_route_id:null}});
 await h.execute("care_scheduled_route_verify_v1",{reservation_id:reservationId});
 const proof=h.calls.find(x=>x.name==="service_record_marketplace_scheduled_route");
 assert.equal(proof.args.p_actor,"fixture-actor");assert.equal(Object.hasOwn(proof.args,"p_request_id"),false);
});
