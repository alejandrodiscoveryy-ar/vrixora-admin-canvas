import {describe,test,expect} from "bun:test";
import {createFleetDataAPI,createFleetAdminAPI,fleetEnabled,FLEET_PROJECT,FLEET_AUTH_KEY} from "../src/features/empresas-candidate/own-fleet-api";
import {COMPANY_ACCESS_AUTH_STORAGE_KEY,TUKTUK_PRODUCTION_REF} from "../src/features/empresas-candidate/portal-model";
const a="00000000-0000-0000-0000-000000000301",b="00000000-0000-0000-0000-000000000302",u="00000000-0000-0000-0000-000000000202",batch="00000000-0000-0000-0000-000000000601";
const c={org_id:a,project_id:FLEET_PROJECT,name:"Ficticia A",role:"manager" as const,service:"own_fleet" as const};
const actor={id:u,email:"test@example.test"};
describe("separate fleet candidate API",()=>{
 test("closed by default and exact origin, ref, URL; separate auth key",()=>{
  const url="https://"+TUKTUK_PRODUCTION_REF+".supabase.co",origin="https://admin.vrixora.com";
  expect(fleetEnabled(undefined,url,TUKTUK_PRODUCTION_REF,origin)).toBe(false);
  expect(fleetEnabled("false",url,TUKTUK_PRODUCTION_REF,origin)).toBe(false);
  expect(fleetEnabled("true",url,"other",origin)).toBe(false);
  expect(fleetEnabled("true",url,TUKTUK_PRODUCTION_REF,origin+".evil")).toBe(false);
  expect(fleetEnabled("true",url+"/path",TUKTUK_PRODUCTION_REF,origin)).toBe(false);
  expect(fleetEnabled("true",url,TUKTUK_PRODUCTION_REF,origin)).toBe(true);
  expect(String(FLEET_AUTH_KEY)).not.toBe(String(COMPANY_ACCESS_AUTH_STORAGE_KEY));
 });
 test("server-discovered scope, response whitelist, revoke and wrong tenant fail closed",async()=>{
  let live=true;const calls:string[]=[];
  const api=createFleetDataAPI({rpc(name,args){calls.push(name);expect(args.p_project).toBe(FLEET_PROJECT);return Promise.resolve({error:null,data:name.includes("contexts")?[{...c,commission:15}]:name.includes("context")?live&&args.p_org===a?c:null:name.includes("list_batches")?[{id:batch,created_at:"2026-12-30T00:00:00Z",deliveries:2,unknown_load:1,latest_draft_id:null,commission:15}]:null})}},async()=>actor);
  expect(await api.contexts()).toEqual([c]);
  expect(await api.batches(c)).toEqual([{id:batch,created_at:"2026-12-30T00:00:00Z",deliveries:2,unknown_load:1,latest_draft_id:null}]);
  const prior=calls.filter(x=>x.includes("list_batches")).length;
  await expect(api.batches({...c,org_id:b})).rejects.toThrow();
  await expect(api.batches({...c,role:"driver"})).rejects.toThrow();
  live=false;await expect(api.batches(c)).rejects.toThrow();
  expect(calls.filter(x=>x.includes("list_batches")).length).toBe(prior);
 });
 test("post-read auth recheck prevents stale different session data",async()=>{
  let current=actor;const api=createFleetDataAPI({rpc(name){if(name.includes("list_batches")){current={...actor,id:b};return Promise.resolve({data:[],error:null})}return Promise.resolve({data:c,error:null})}},async()=>current);
  await expect(api.batches(c)).rejects.toThrow();
 });
 test("write payload strict; same key on caller retry; no transport RPC",async()=>{
  const calls:{name:string,args:Record<string,unknown>}[]=[];
  const api=createFleetDataAPI({rpc(name,args){calls.push({name,args});return Promise.resolve({data:name.includes("context")?c:batch,error:null})}},async()=>actor);
  const delivery={key:"one",recipientName:"Ficticia",address:"Calle A",reference:"Portal",phone:"50000000",alternatePhone:"",kg:null,length:null,width:null,height:null,from:"",until:""};
  await api.submit(c,[delivery],batch);await api.submit(c,[delivery],batch);
  const writes=calls.filter(x=>x.name.includes("submit_batch"));expect(writes).toHaveLength(2);expect(writes[0]).toEqual(writes[1]);expect(writes[0].args.p_deliveries).toEqual([{parcel_key:"one",recipient_name:"Ficticia",phone:"50000000",alternate_phone:null,address:"Calle A",reference:"Portal",weight_g:null,length_mm:null,width_mm:null,height_mm:null,window_from:null,window_until:null}]);
  await expect(api.save(c,batch,null,batch,"origen",null,[{category:"triciclo",vehicle_id:null,parcel_keys:["one","one"]}])).rejects.toThrow();
  await expect(api.save(c,batch,null,batch,"origen",null,[{category:"triciclo",vehicle_id:a,parcel_keys:["one"]},{category:"triciclo",vehicle_id:a,parcel_keys:["two"]}])).rejects.toThrow();
  expect(calls.every(x=>x.name.startsWith("tuktuk_fleet_"))).toBe(true);
 });
 test("admin checks before and after, readback whitelist and explicit preparation",async()=>{
  let allowed=true,checks=0;let calls=0;
  const api=createFleetAdminAPI({rpc(name,args){calls++;expect(args.p_project).toBe(FLEET_PROJECT);return Promise.resolve({data:name.includes("admin_orgs")?[{org_id:a,transport_company_id:null,name:"Ficticia",active:true,own_fleet_enabled:false,staff_active:0,vehicles_active:0,commission:15}]:a,error:null})}},async()=>{checks++;if(!allowed)throw Error("AUTH")});
  expect(await api.orgs()).toEqual([{org_id:a,transport_company_id:null,name:"Ficticia",active:true,own_fleet_enabled:false,staff_active:0,vehicles_active:0}]);
  expect(checks).toBe(2);
  await api.prepareOrg(null,"Ficticia",batch);expect(calls).toBe(2);
  allowed=false;await expect(api.prepareVehicle(a,"A1","triciclo",null,null,null,null)).rejects.toThrow();expect(calls).toBe(2);
 });
});
test("location evidence uses scoped review/draft and server-only response, not capacity approval",async()=>{
 const rev="00000000-0000-0000-0000-000000000701",review="00000000-0000-0000-0000-000000000901",proof="00000000-0000-0000-0000-000000000999";let state="location_pending",called=0;
 const api=createFleetDataAPI({rpc(name,args){const op=name.replace("tuktuk_fleet_","").replace("_v1","");if(op==="context")return Promise.resolve({data:c,error:null});
  expect(args.p_org).toBe(a);if(op==="review_locations"){expect(args.p_draft).toBe(rev);state="network_pending";return Promise.resolve({data:review,error:null})}
  if(op==="evidence_status")return Promise.resolve({data:{draft_id:rev,review_id:state==="location_pending"?null:review,proof_id:state==="network_checked_only"?proof:null,state,commission:15},error:null});
  throw Error("unexpected")
 }},async()=>actor,async(org,r)=>{expect(org).toBe(a);expect(r).toBe(review);called++;state="network_checked_only";return {proof_id:proof,state}});
 const p={lat:23.12,lon:-82.4,source:"operator_point" as const};await expect(api.reviewLocations(c,rev,batch,{pickup:p,parcels:{one:p},service_minutes:5})).resolves.toBe(review);
 await expect(api.verifyNetwork!(c,rev,b)).rejects.toThrow();expect(called).toBe(0);
 expect(await api.verifyNetwork!(c,rev,review)).toEqual({draft_id:rev,review_id:review,proof_id:proof,state:"network_checked_only"});expect(called).toBe(1);
 await api.verifyNetwork!(c,rev,review);expect(called).toBe(1);
 await expect(api.reviewLocations(c,rev,batch,{pickup:{...p,lat:90},parcels:{one:p},service_minutes:5})).rejects.toThrow();
});
test("capacity review requires explicit attestation, scoped source digest and exact integer measures",async()=>{
 const rev="00000000-0000-0000-0000-000000000701",proof="00000000-0000-0000-0000-000000000999",review="00000000-0000-0000-0000-000000000a03",m={weight_g:1000,length_mm:200,width_mm:200,height_mm:200};let calls=0;
 const api=createFleetDataAPI({rpc(name,args){if(name.includes("context"))return Promise.resolve({data:c,error:null});if(name.includes("review_load")){calls++;expect(args.p_source_digest).toBe("a".repeat(64));expect(args.p_attested).toBe(true);return Promise.resolve({data:review,error:null})}if(name.includes("load_input"))return Promise.resolve({data:{draft_id:rev,proof_id:proof,source_digest:"a".repeat(64),load_review_id:null,recorded_parcels:null,recorded_vehicles:null,state:"measurements_pending",routes:[{ordinal:1,category:"triciclo",vehicle_id:a,vehicle_active:true,vehicle:{weight_g:null,length_mm:null,width_mm:null,height_mm:null},parcels:[{parcel_key:"one",...m}]}],phone:"hidden"},error:null});throw Error("unexpected")}},async()=>actor);
 const source=await api.loadInput(c,rev);expect(source.state).toBe("measurements_pending");expect((source as any).phone).toBeUndefined();
 await expect(api.reviewLoad(c,rev,batch,source.source_digest,{one:m},{[a]:m},false)).rejects.toThrow();
 await expect(api.reviewLoad(c,rev,batch,source.source_digest,{one:{...m,weight_g:1.2}},{[a]:m},true)).rejects.toThrow();
 expect(calls).toBe(0);expect(await api.reviewLoad(c,rev,batch,source.source_digest,{one:m},{[a]:m},true)).toBe(review);expect(calls).toBe(1);
});
test("own fleet order contents go through one atomic v2 call with exact scoped readback",async()=>{
 const delivery={key:"one",recipientName:"Ficticia",address:"Calle A",reference:"Portal",phone:"50000000",alternatePhone:"",kg:null,length:null,width:null,height:null,from:"",until:""};
 const contents={one:{orderRef:"F1",packageCount:null,products:[{name:"A",quantity:"2",unit:"unidad"},{name:"B",quantity:null,unit:null}],sourceRows:[2,3]}};
 let actual:unknown=null,corrupt=false,writes=0;
 const api=createFleetDataAPI({rpc(name,args){
  if(name.includes("context"))return Promise.resolve({data:c,error:null});
  if(name==="tuktuk_fleet_submit_order_batch_v2"){
   writes++;expect(args.p_org).toBe(a);expect(args.p_deliveries).toHaveLength(1);actual=args.p_contents;return Promise.resolve({data:batch,error:null});
  }
  if(name==="tuktuk_fleet_order_contents_read_v2")return Promise.resolve({data:corrupt?[]:actual,error:null});
  throw Error("unexpected "+name)
 }},async()=>actor);
 expect(await api.submitOrders(c,[delivery],contents,batch)).toBe(batch);
 expect(await api.orderContents(c,batch)).toEqual([{parcel_key:"one",order_ref:"F1",package_count:null,products:contents.one.products}]);
 await expect(api.submitOrders(c,[delivery],{},batch)).rejects.toThrow();expect(writes).toBe(1);
 corrupt=true;await expect(api.submitOrders(c,[delivery],contents,batch)).rejects.toThrow("ORDER_VERIFY");
});
test("journey segmentation partitions one saved path per vehicle and verifies exact ordered readback",async()=>{
 const rev="00000000-0000-0000-0000-000000000701",vehicle="00000000-0000-0000-0000-000000000501";
 const parcels=Array.from({length:15},(_,i)=>"F"+(i+1));
 const draft={id:rev,batch_id:batch,revision:1,pickup:"Ficticio",depart_local:null,state:"draft_unverified" as const,routes:[{ordinal:1,category:"triciclo" as const,vehicle_id:vehicle,parcel_keys:parcels}]};
 const plan=[{route_ordinal:1,segment_counts:[4,4,4,3]}];
 let snapshot:any=null,writes=0;
 const api=createFleetDataAPI({rpc(name,args){
  if(name.includes("context"))return Promise.resolve({data:c,error:null});
  if(name==="tuktuk_fleet_prepare_journey_segments_v1"){
   writes++;expect(args.p_plan).toEqual(plan);
   let offset=0;snapshot={id:rev,draft_id:rev,state:"segmented_draft_only",journeys:[{route_ordinal:1,vehicle_id:vehicle,segments:plan[0].segment_counts.map((size,j)=>{const seg={ordinal:j+1,offset,parcel_keys:parcels.slice(offset,offset+size)};offset+=size;return seg})}]};return Promise.resolve({data:rev,error:null});
  }
  if(name==="tuktuk_fleet_journey_segments_read_v1")return Promise.resolve({data:snapshot,error:null});
  throw Error("unexpected")
 }},async()=>actor);
 await expect(api.prepareJourneySegments(c,draft,batch,[{route_ordinal:1,segment_counts:[4,4]}])).rejects.toThrow();expect(writes).toBe(0);
 const saved=await api.prepareJourneySegments(c,draft,batch,plan);
 expect(saved.journeys[0].segments.map(x=>x.parcel_keys.length)).toEqual([4,4,4,3]);
 expect(saved.journeys[0].segments.flatMap(x=>x.parcel_keys)).toEqual(parcels);
});
test("forty-order staged network checks eight segments sequentially then finalizes exact review",async()=>{
 const rev="00000000-0000-0000-0000-000000000701",review="00000000-0000-0000-0000-000000000901",proof="00000000-0000-0000-0000-000000000999",jid="00000000-0000-0000-0000-000000000902";
 const routes=[a,b].map((vehicle_id,i)=>({ordinal:i+1,category:"triciclo" as const,vehicle_id,parcel_keys:Array.from({length:20},(_,j)=>"F"+(i*20+j+1))}));
 const draft={id:rev,batch_id:batch,revision:1,pickup:"Ficticio",depart_local:"2026-12-30T08:00",state:"draft_unverified" as const,routes};
 const snapshot={id:jid,draft_id:rev,state:"segmented_draft_only",journeys:routes.map(r=>({route_ordinal:r.ordinal,vehicle_id:r.vehicle_id,segments:Array.from({length:4},(_,i)=>({ordinal:i+1,offset:i*5,parcel_keys:r.parcel_keys.slice(i*5,i*5+5)}))}))};
 let complete=false;const calls:Record<string,unknown>[]=[],progress:number[][]=[];
 const api=createFleetDataAPI({rpc(name,args){
  if(name.includes("context"))return Promise.resolve({data:c,error:null});
  if(name.includes("evidence_status"))return Promise.resolve({data:{draft_id:rev,review_id:review,proof_id:complete?proof:null,state:complete?"network_checked_only":"network_pending"},error:null});
  if(name.includes("journey_segments_read"))return Promise.resolve({data:snapshot,error:null});
  throw Error("unexpected "+name)
 }},async()=>actor,undefined,async body=>{
  calls.push(body);expect(body.project).toBe(FLEET_PROJECT);expect(body.org).toBe(a);expect(body.journey).toBe(jid);expect(body.review).toBe(review);
  if(body.operation==="segment")return {state:"segment_checked_only",route:body.route,segment:body.segment};
  expect(calls.filter(x=>x.operation==="segment")).toHaveLength(8);complete=true;return {state:"network_checked_only",proof_id:proof};
 });
 const result=await api.verifySegmentedNetwork!(c,draft,review,(done,total)=>progress.push([done,total]));
 expect(result.proof_id).toBe(proof);expect(calls).toHaveLength(9);expect(progress.at(-1)).toEqual([8,8]);expect(calls[4].route).toBe(2);expect(calls[4].segment).toBe(1);
 await api.verifySegmentedNetwork!(c,draft,review);expect(calls).toHaveLength(9);
});

test("physical lookup normalizes exact registration and confirms readback; no speculative native link",async()=>{
 const vehicle="00000000-0000-0000-0000-000000000501",identity="00000000-0000-0000-0000-000000000999";
 let state="native_match",writes=0;const api=createFleetAdminAPI({rpc(name,args){
  expect(args.p_org).toBe(a);expect(args.p_vehicle).toBe(vehicle);expect(args.p_registration).toBe("P12345");
  if(name.includes("physical_lookup"))return Promise.resolve({data:{vehicle_id:vehicle,registration_key:"P12345",native_vehicle_id:state==="native_match"||state==="recorded_current"?"native-a":null,identity_id:state==="recorded_current"?identity:null,state},error:null});
  if(name.includes("prepare_physical_identity")){writes++;expect(args.p_native_id).toBe("native-a");expect(args.p_attested).toBe(true);state="recorded_current";return Promise.resolve({data:identity,error:null})}
  throw Error("unexpected");
 }},async()=>{});
 const match=await api.physicalLookup(a,vehicle,"p-12345");
 await expect(api.preparePhysicalIdentity(a,vehicle,batch,match,false)).rejects.toThrow();expect(writes).toBe(0);
 state="ambiguous";await expect(api.preparePhysicalIdentity(a,vehicle,batch,match,true)).rejects.toThrow();expect(writes).toBe(0);
 state="native_match";expect((await api.preparePhysicalIdentity(a,vehicle,batch,match,true)).identity_id).toBe(identity);expect(writes).toBe(1);
 await expect(api.physicalLookup(a,vehicle,"???")).rejects.toThrow();
});
test("preselection requires distinct current own drivers and reads exact immutable selection",async()=>{
 const rev="00000000-0000-0000-0000-000000000701",v1="00000000-0000-0000-0000-000000000501",v2="00000000-0000-0000-0000-000000000502",d1="00000000-0000-0000-0000-000000000204",d2="00000000-0000-0000-0000-000000000206";
 const draft={id:rev,batch_id:batch,revision:1,pickup:"Ficticio",depart_local:"2026-12-31T08:00",state:"draft_unverified" as const,routes:[v1,v2].map((vehicle_id,i)=>({ordinal:i+1,category:"triciclo" as const,vehicle_id,parcel_keys:["F"+i]}))};
 const routes=draft.routes.map((r,i)=>({route_ordinal:r.ordinal,vehicle_id:r.vehicle_id,vehicle_code:"V"+i,identity_id:r.vehicle_id,physical_ready:true}));
 let snapshot:any={draft_id:rev,journey_id:rev,journey_digest:"a".repeat(64),load_review_id:rev,proof_id:rev,departure:draft.depart_local,routes,drivers:[d1,d2].map((driver_id,i)=>({driver_id,label:"fixture"+i+"@example.test",activated_at:"2026-12-30T12:00:00Z"})),state:"preselection_ready",source_digest:"b".repeat(64),preselection_id:null,selection:null};
 let writes=0,live=true;
 const api=createFleetDataAPI({rpc(name,args){if(name.includes("context"))return Promise.resolve({data:live&&args.p_org===a?c:null,error:null});
  if(name.includes("preselection_input"))return Promise.resolve({data:snapshot,error:null});
  if(name.includes("prepare_preselection")){writes++;expect(args.p_confirmed).toBe(true);expect(args.p_source).toBe(snapshot.source_digest);snapshot={...snapshot,state:"preselected_only",preselection_id:batch,selection:(args.p_assignments as {route_ordinal:number;driver_id:string}[]).map((x,i)=>({...x,vehicle_id:routes[i].vehicle_id,identity_id:routes[i].identity_id}))};return Promise.resolve({data:batch,error:null})}
  throw Error("unexpected");
 }},async()=>actor);
 const original=await api.preselectionInput(c,draft);
 const selected=[{route_ordinal:1,driver_id:d1},{route_ordinal:2,driver_id:d2}];
 await expect(api.preparePreselection(c,draft,batch,original,selected,false)).rejects.toThrow();
 await expect(api.preparePreselection(c,draft,batch,original,[selected[0],{...selected[1],driver_id:d1}],true)).rejects.toThrow();expect(writes).toBe(0);
 snapshot={...snapshot,source_digest:"c".repeat(64)};await expect(api.preparePreselection(c,draft,batch,original,selected,true)).rejects.toThrow();expect(writes).toBe(0);
 const current=await api.preselectionInput(c,draft);const actual=await api.preparePreselection(c,draft,batch,current,selected,true);expect(actual.state).toBe("preselected_only");expect(actual.selection?.map(x=>x.driver_id)).toEqual([d1,d2]);expect(writes).toBe(1);
 live=false;await expect(api.preselectionInput(c,draft)).rejects.toThrow();
});
