import {createClient} from "@supabase/supabase-js";
import {z} from "zod";
import {TUKTUK_PRODUCTION_REF,invitationId,type Actor,type Delivery} from "./portal-model";
import {intakePayload} from "./company-intake-model";
import type {OrderContents} from "./own-fleet-order-import";

export const FLEET_PROJECT="dfb41cea-a812-46f2-b511-7a60bd3d78af";
export const FLEET_AUTH_KEY="vrixora-empresa-own-fleet-auth-v1";
export const FLEET_CATEGORIES=["moto","bicitaxi","triciclo","auto","furgoneta","camion","otro"] as const;
export const FLEET_ROLES=["manager","dispatcher","driver"] as const;
const uuid=z.string().refine(x=>!!invitationId(x));
const count=z.number().int().nonnegative();
const category=z.enum(FLEET_CATEGORIES);
const role=z.enum(FLEET_ROLES);
const name=z.string().min(1).max(120);
const measure=z.number().int().positive().nullable();
const context=z.object({org_id:uuid,project_id:uuid,name,role,service:z.literal("own_fleet")});
const vehicle=z.object({id:uuid,vehicle_code:z.string().min(1).max(40),category,max_weight_g:measure,cargo_length_mm:measure,cargo_width_mm:measure,cargo_height_mm:measure});
const batch=z.object({id:uuid,created_at:z.string().refine(x=>Number.isFinite(Date.parse(x))),deliveries:count.min(1).max(500),unknown_load:count.max(500),latest_draft_id:uuid.nullable()}).refine(x=>x.unknown_load<=x.deliveries);
const parcel=z.object({parcel_key:z.string().min(1).max(80),recipient_name:z.string().min(1).max(120),address:z.string().min(1).max(300),phone:z.string().regex(/^\+?[0-9]{8,15}$/),alternate_phone:z.string().regex(/^\+?[0-9]{8,15}$/).nullable(),reference:z.string().min(1).max(300),weight_g:measure,length_mm:measure,width_mm:measure,height_mm:measure,window_from:z.string().nullable(),window_until:z.string().nullable()});
const productLine=z.object({name:z.string().min(1).max(240),quantity:z.string().regex(/^\d{1,7}(?:\.\d{1,3})?$/).refine(x=>Number(x)>0).nullable(),unit:z.string().min(1).max(40).nullable()}).strict();
const orderContent=z.object({parcel_key:z.string().min(1).max(80),order_ref:z.string().min(1).max(100).nullable(),package_count:z.number().int().min(1).max(500).nullable(),products:z.array(productLine).max(100)}).strict();
export type FleetOrderContent=z.infer<typeof orderContent>;
const route=z.object({category,vehicle_id:uuid.nullable(),parcel_keys:z.array(z.string().min(1).max(80)).min(1).max(500)});
const draft=z.object({id:uuid,batch_id:uuid,revision:count.min(1),pickup:z.string().min(1).max(300),depart_local:z.string().nullable(),state:z.literal("draft_unverified"),routes:z.array(route.extend({ordinal:count.min(1)})).min(1).max(50)});
const journeySegment=z.object({ordinal:z.number().int().min(1).max(50),offset:z.number().int().nonnegative().max(500),parcel_keys:z.array(z.string().min(1).max(80)).min(1).max(500)}).strict();
const journey=z.object({route_ordinal:z.number().int().min(1).max(50),vehicle_id:uuid,segments:z.array(journeySegment).min(1).max(50)}).strict();
const journeySnapshot=z.object({id:uuid,draft_id:uuid,state:z.literal("segmented_draft_only"),journeys:z.array(journey).min(1).max(50)}).strict();
export type FleetJourneySnapshot=z.infer<typeof journeySnapshot>;
export type FleetJourneyPlan={route_ordinal:number;segment_counts:number[]};
const org=z.object({org_id:uuid,transport_company_id:uuid.nullable(),name,active:z.boolean(),own_fleet_enabled:z.boolean(),staff_active:count,vehicles_active:count});
const adminDetail=z.object({org_id:uuid,staff_prepared:count,vehicles:z.array(vehicle.extend({status:z.enum(["prepared","active","retired"])})).max(200)});
const reviewedPoint=z.object({lat:z.number().min(22.87).max(23.23),lon:z.number().min(-82.60).max(-82.10),source:z.enum(["mapped_address","mapped_block","operator_point"])}).strict();
const locationReview=z.object({pickup:reviewedPoint,parcels:z.record(reviewedPoint),service_minutes:z.number().int().min(0).max(120)}).strict().refine(r=>Object.keys(r.parcels).length>=1&&Object.keys(r.parcels).length<=50);
const evidenceStatus=z.object({draft_id:uuid,review_id:uuid.nullable(),proof_id:uuid.nullable(),state:z.enum(["location_pending","network_pending","network_checked_only"])}).refine(r=>r.state==="location_pending"?r.review_id===null&&r.proof_id===null:r.state==="network_pending"?r.review_id!==null&&r.proof_id===null:r.review_id!==null&&r.proof_id!==null);
const nullableMeasures=z.object({weight_g:z.number().int().min(1).max(100000000).nullable(),length_mm:z.number().int().min(1).max(30000).nullable(),width_mm:z.number().int().min(1).max(30000).nullable(),height_mm:z.number().int().min(1).max(30000).nullable()});
const fullMeasures=z.object({weight_g:z.number().int().min(1).max(100000000),length_mm:z.number().int().min(1).max(30000),width_mm:z.number().int().min(1).max(30000),height_mm:z.number().int().min(1).max(30000)}).strict();
const loadInput=z.object({draft_id:uuid,proof_id:uuid.nullable(),source_digest:z.string().regex(/^[a-f0-9]{64}$/),load_review_id:uuid.nullable(),recorded_parcels:z.record(fullMeasures).nullable(),recorded_vehicles:z.record(fullMeasures).nullable(),state:z.enum(["network_pending","vehicle_pending","measurements_pending","load_reviewed_only"]),routes:z.array(z.object({ordinal:z.number().int().min(1).max(50),category,vehicle_id:uuid.nullable(),vehicle_active:z.boolean(),vehicle:nullableMeasures.nullable(),parcels:z.array(nullableMeasures.extend({parcel_key:z.string().min(1).max(80)})).min(1).max(500)})).min(1).max(50)}).refine(r=>r.state==="load_reviewed_only"?!!(r.proof_id&&r.load_review_id&&r.recorded_parcels&&r.recorded_vehicles):r.load_review_id===null&&r.recorded_parcels===null&&r.recorded_vehicles===null);

const registrationKey=z.string().regex(/^[A-Z0-9]{3,16}$/);
export function normalizeFleetRegistration(value:string){if(value.length<3||value.length>32||!/^[A-Za-z0-9 -]+$/.test(value))return null;const r=value.replace(/[ -]/g,"").toUpperCase();return registrationKey.safeParse(r).success?r:null}
const nativeId=z.string().min(1).max(200).refine(x=>x===x.trim());
const physicalLookup=z.object({vehicle_id:uuid,registration_key:registrationKey,native_vehicle_id:nativeId.nullable(),identity_id:uuid.nullable(),state:z.enum(["independent_candidate","native_match","ambiguous","conflict","recorded_current","recorded_stale"])}).strict().refine(r=>(r.state==="recorded_current"||r.state==="recorded_stale")===!!r.identity_id&&((r.state==="native_match")?!!r.native_vehicle_id:r.state==="recorded_current"||r.native_vehicle_id===null));
const digest=z.string().regex(/^[a-f0-9]{64}$/);
const preselectionRoute=z.object({route_ordinal:count.min(1).max(50),vehicle_id:uuid.nullable(),vehicle_code:z.string().min(1).max(40).nullable(),identity_id:uuid.nullable(),physical_ready:z.boolean()}).strict();
const preselectionDriver=z.object({driver_id:uuid,label:z.string().email().max(254),activated_at:z.string().refine(x=>Number.isFinite(Date.parse(x)))}).strict();
const preselectionAssignment=z.object({route_ordinal:count.min(1).max(50),driver_id:uuid}).strict();
const preselectionSelected=preselectionAssignment.extend({vehicle_id:uuid,identity_id:uuid}).strict();
const preselectionInput=z.object({draft_id:uuid,journey_id:uuid.nullable(),journey_digest:digest.nullable(),load_review_id:uuid.nullable(),proof_id:uuid.nullable(),departure:z.string().nullable(),routes:z.array(preselectionRoute).min(1).max(50),drivers:z.array(preselectionDriver).max(2000),state:z.enum(["departure_pending","journey_pending","load_pending","segment_evidence_pending","physical_identity_pending","drivers_pending","preselection_ready","preselected_only"]),source_digest:digest,preselection_id:uuid.nullable(),selection:z.array(preselectionSelected).min(1).max(50).nullable()}).strict();
export type FleetPhysicalLookup=z.infer<typeof physicalLookup>;
export type FleetPreselectionInput=z.infer<typeof preselectionInput>;
export type FleetPreselectionAssignment=z.infer<typeof preselectionAssignment>;
function validPreselection(x:FleetPreselectionInput,d:FleetDraft){
 const ready=x.state==="preselection_ready"||x.state==="preselected_only";const drivers=new Set(x.drivers.map(v=>v.driver_id));
 if(x.draft_id!==d.id||x.routes.length!==d.routes.length||new Set(x.routes.flatMap(r=>r.vehicle_id?[r.vehicle_id]:[])).size!==x.routes.filter(r=>r.vehicle_id!==null).length||drivers.size!==x.drivers.length||x.routes.some((r,i)=>r.route_ordinal!==i+1||r.route_ordinal!==d.routes[i].ordinal||r.vehicle_id!==d.routes[i].vehicle_id||r.physical_ready&&(!r.vehicle_id||!r.identity_id||!r.vehicle_code)))throw Error("FLEET_SCOPE");
 if(ready&&(!x.departure||!d.depart_local||x.departure.slice(0,16)!==d.depart_local.slice(0,16)||!x.journey_id||!x.journey_digest||!x.load_review_id||!x.proof_id||x.routes.some(r=>!r.physical_ready)||drivers.size<x.routes.length))throw Error("FLEET_SCOPE");
 if(x.state==="preselected_only"){
  if(!x.preselection_id||!x.selection||x.selection.length!==x.routes.length||new Set(x.selection.map(v=>v.driver_id)).size!==x.selection.length||x.selection.some((v,i)=>v.route_ordinal!==i+1||v.vehicle_id!==x.routes[i].vehicle_id||v.identity_id!==x.routes[i].identity_id||!drivers.has(v.driver_id)))throw Error("FLEET_SCOPE");
 }else if(x.preselection_id||x.selection)throw Error("FLEET_SCOPE");
 return x;
}

export type FleetLoadInput=z.infer<typeof loadInput>;
export type FleetFullMeasures=z.infer<typeof fullMeasures>;
export type FleetNullableMeasures=z.infer<typeof nullableMeasures>;
export type FleetLocationReview=z.infer<typeof locationReview>;
export type FleetEvidenceStatus=z.infer<typeof evidenceStatus>;
export type FleetContext=z.infer<typeof context>;
export type FleetCategory=z.infer<typeof category>;
export type FleetRoute=z.infer<typeof route>;
export type FleetBatch=z.infer<typeof batch>;
export type FleetParcel=z.infer<typeof parcel>;
export type FleetDraft=z.infer<typeof draft>;
export type FleetVehicle=z.infer<typeof vehicle>;
export type FleetOrg=z.infer<typeof org>;
export type FleetAdminDetail=z.infer<typeof adminDetail>;
type RPC={rpc(name:string,args:Record<string,unknown>):PromiseLike<{data:unknown;error:unknown}>};
const rpc=async<T>(client:RPC,method:string,args:Record<string,unknown>,schema:z.ZodType<T>,version:"v1"|"v2"="v1"):Promise<T>=>{
 const {data,error}=await client.rpc("tuktuk_fleet_"+method+"_"+version,{p_project:FLEET_PROJECT,...args});if(error)throw Error("FLEET_RPC");return schema.parse(data);
};
export function fleetEnabled(flag:string|undefined,url:string|undefined,ref:string|undefined,origin:string):boolean {
 return flag==="true"&&url==="https://"+TUKTUK_PRODUCTION_REF+".supabase.co"&&ref===TUKTUK_PRODUCTION_REF&&origin==="https://admin.vrixora.com";
}
export function createFleetAdminAPI(client:RPC,authorize:()=>Promise<void>){
 const call=async<T>(method:string,args:Record<string,unknown>,schema:z.ZodType<T>)=>{await authorize();const result=await rpc(client,method,args,schema);await authorize();return result};
 const lookup=async(id:string,v:string,registration:string)=>{const reg=normalizeFleetRegistration(registration);if(!reg)throw Error("REGISTRATION");const r=await call("physical_lookup",{p_org:uuid.parse(id),p_vehicle:uuid.parse(v),p_registration:reg},physicalLookup);if(r.vehicle_id!==v||r.registration_key!==reg)throw Error("FLEET_SCOPE");return r};
 return {
  physicalLookup:lookup,
  async preparePhysicalIdentity(id:string,v:string,key:string,expected:FleetPhysicalLookup,attested:boolean){if(!attested||expected.vehicle_id!==v||!["native_match","independent_candidate"].includes(expected.state))throw Error("REGISTRATION");const before=await lookup(id,v,expected.registration_key);if(JSON.stringify(before)!==JSON.stringify(expected))throw Error("FLEET_STALE");const saved=await call("prepare_physical_identity",{p_org:uuid.parse(id),p_vehicle:uuid.parse(v),p_key:uuid.parse(key),p_registration:expected.registration_key,p_native_id:expected.native_vehicle_id,p_attested:true},uuid);const after=await lookup(id,v,expected.registration_key);if(after.state!=="recorded_current"||after.identity_id!==saved||after.native_vehicle_id!==expected.native_vehicle_id)throw Error("FLEET_VERIFY");return after},
  orgs:()=>call("admin_orgs",{p_limit:100},z.array(org).max(100)),
  transportChoices:()=>call("transport_choices",{},z.array(z.object({id:uuid,name})).max(200)),
  detail:async(id:string)=>{const r=await call("admin_detail",{p_org:uuid.parse(id)},adminDetail);if(r.org_id!==id)throw Error("FLEET_SCOPE");return r},
  prepareOrg:(transport:string|null,ownName:string|null,key:string)=>call("prepare_org",{p_transport_company:transport===null?null:uuid.parse(transport),p_own_name:ownName,p_key:uuid.parse(key)},uuid),
  prepareStaff:(id:string,email:string,staffRole:typeof FLEET_ROLES[number])=>call("prepare_staff",{p_org:uuid.parse(id),p_email:z.string().email().max(254).parse(email.trim()),p_role:role.parse(staffRole)},uuid),
  prepareVehicle:(id:string,code:string,kind:FleetCategory,weight:number|null,length:number|null,width:number|null,height:number|null)=>call("prepare_vehicle",{p_org:uuid.parse(id),p_code:z.string().trim().min(1).max(40).parse(code),p_category:category.parse(kind),p_weight_g:measure.parse(weight),p_length_mm:measure.parse(length),p_width_mm:measure.parse(width),p_height_mm:measure.parse(height)},uuid)
 };
}
export type FleetAdminAPI=ReturnType<typeof createFleetAdminAPI>;
export function createFleetDataAPI(client:RPC,currentActor:()=>Promise<Actor|null>,invokeNetwork?:(org:string,review:string)=>Promise<unknown>,invokeSegmentNetwork?:(body:Record<string,unknown>)=>Promise<unknown>){
 async function contexts(){const actor=await currentActor();if(!actor)throw Error("AUTH");const data=await rpc(client,"contexts",{},z.array(context).max(100));if((await currentActor())?.id!==actor.id||data.some(c=>c.project_id!==FLEET_PROJECT)||new Set(data.map(c=>c.org_id)).size!==data.length)throw Error("FLEET_SCOPE");return data}
 async function authorize(c:FleetContext,expected:string){
  const a=await currentActor();if(a?.id!==expected||c.project_id!==FLEET_PROJECT||c.service!=="own_fleet"||!["manager","dispatcher"].includes(c.role))throw Error("FLEET_SCOPE");
  const fresh=await rpc(client,"context",{p_org:uuid.parse(c.org_id)},context.nullable());
  if(!fresh||fresh.org_id!==c.org_id||fresh.project_id!==c.project_id||fresh.role!==c.role||(await currentActor())?.id!==expected)throw Error("FLEET_SCOPE");
 }
 const call=async<T>(c:FleetContext,method:string,args:Record<string,unknown>,schema:z.ZodType<T>,version:"v1"|"v2"="v1")=>{const actor=await currentActor();if(!actor)throw Error("AUTH");await authorize(c,actor.id);const r=await rpc(client,method,{p_org:c.org_id,...args},schema,version);await authorize(c,actor.id);return r};
 async function evidence(c:FleetContext,id:string){const r=await call(c,"evidence_status",{p_draft:uuid.parse(id)},evidenceStatus);if(r.draft_id!==id)throw Error("FLEET_SCOPE");return r}
 async function selectionInput(c:FleetContext,d:FleetDraft){return validPreselection(await call(c,"preselection_input",{p_draft:uuid.parse(d.id)},preselectionInput),d)}
 return {
  preselectionInput:selectionInput,
  async preparePreselection(c:FleetContext,d:FleetDraft,key:string,expected:FleetPreselectionInput,assignments:FleetPreselectionAssignment[],confirmed:boolean){
   const actor=await currentActor();if(!actor||!confirmed)throw Error("FLEET_SELECTION");const before=await selectionInput(c,d);await authorize(c,actor.id);if(!["preselection_ready","preselected_only"].includes(before.state)||before.source_digest!==expected.source_digest||JSON.stringify(before)!==JSON.stringify(expected))throw Error("FLEET_STALE");const rs=z.array(preselectionAssignment).min(1).max(50).parse(assignments);if(rs.length!==before.routes.length||new Set(rs.map(r=>r.driver_id)).size!==rs.length||rs.some((r,i)=>r.route_ordinal!==i+1||!before.drivers.some(x=>x.driver_id===r.driver_id)))throw Error("FLEET_SELECTION");
   const id=await call(c,"prepare_preselection",{p_draft:uuid.parse(d.id),p_key:uuid.parse(key),p_source:before.source_digest,p_assignments:rs,p_confirmed:true},uuid);await authorize(c,actor.id);const after=await selectionInput(c,d);await authorize(c,actor.id);if(after.state!=="preselected_only"||after.preselection_id!==id||after.source_digest!==before.source_digest||after.selection?.some((r,i)=>r.driver_id!==rs[i].driver_id))throw Error("FLEET_VERIFY");return after;
  },
  contexts,
  evidence,
  loadInput:async(c:FleetContext,id:string)=>{const r=await call(c,"load_input",{p_draft:uuid.parse(id)},loadInput);if(r.draft_id!==id)throw Error("FLEET_SCOPE");return r},
  reviewLoad:async(c:FleetContext,id:string,key:string,digest:string,parcels:Record<string,FleetFullMeasures>,vehicles:Record<string,FleetFullMeasures>,attested:boolean)=>{
   if(!attested||Object.keys(parcels).length<1||Object.keys(parcels).length>50||Object.keys(vehicles).length<1||Object.keys(vehicles).length>15)throw Error("FLEET_LOAD");
   return call(c,"review_load",{p_draft:uuid.parse(id),p_key:uuid.parse(key),p_source_digest:z.string().regex(/^[a-f0-9]{64}$/).parse(digest),p_parcels:z.record(fullMeasures).parse(parcels),p_vehicles:z.record(fullMeasures).parse(vehicles),p_attested:true},uuid,Object.keys(parcels).length>15?"v2":"v1");
  },
  reviewLocations:async(c:FleetContext,draftId:string,key:string,points:FleetLocationReview)=>call(c,"review_locations",{p_draft:uuid.parse(draftId),p_key:uuid.parse(key),p_points:locationReview.parse(points)},uuid,Object.keys(points.parcels).length>15?"v2":"v1"),
  ...(invokeNetwork?{async verifyNetwork(c:FleetContext,draftId:string,reviewId:string){
    const actor=await currentActor();if(!actor)throw Error("AUTH");await authorize(c,actor.id);
    const before=await evidence(c,draftId);if(before.review_id!==reviewId)throw Error("FLEET_SCOPE");if(before.state==="network_checked_only")return before;
    const result=z.object({proof_id:uuid,state:z.literal("network_checked_only")}).parse(await invokeNetwork(c.org_id,uuid.parse(reviewId)));
    await authorize(c,actor.id);const after=await evidence(c,draftId);if(after.review_id!==reviewId||after.proof_id!==result.proof_id||after.state!=="network_checked_only")throw Error("FLEET_SCOPE");await authorize(c,actor.id);return after
  }}:{}),
  ...(invokeSegmentNetwork?{async verifySegmentedNetwork(c:FleetContext,d:FleetDraft,reviewId:string,progress?:(done:number,total:number)=>void){
   const actor=await currentActor();if(!actor)throw Error("AUTH");await authorize(c,actor.id);
   const before=await evidence(c,d.id);if(before.review_id!==reviewId)throw Error("FLEET_SCOPE");if(before.state==="network_checked_only")return before;
   const snapshot=await call(c,"journey_segments_read",{p_draft:uuid.parse(d.id)},journeySnapshot.nullable());
   if(!snapshot||snapshot.draft_id!==d.id||snapshot.journeys.length!==d.routes.length||snapshot.journeys.some((j,i)=>j.route_ordinal!==d.routes[i].ordinal||j.vehicle_id!==d.routes[i].vehicle_id||JSON.stringify(j.segments.flatMap(s=>s.parcel_keys))!==JSON.stringify(d.routes[i].parcel_keys)))throw Error("JOURNEY_SCOPE");
   const tasks=snapshot.journeys.flatMap(j=>j.segments.map(s=>({route:j.route_ordinal,segment:s.ordinal,count:s.parcel_keys.length})));
   if(!tasks.length||tasks.length>50||tasks.some(t=>t.count>8))throw Error("JOURNEY_SEGMENT_LIMIT");
   let done=0;progress?.(done,tasks.length);
   for(const t of tasks){
    await authorize(c,actor.id);
    const response=z.object({state:z.literal("segment_checked_only"),route:z.number().int(),segment:z.number().int()}).strict().parse(await invokeSegmentNetwork({project:FLEET_PROJECT,org:c.org_id,review:uuid.parse(reviewId),journey:snapshot.id,operation:"segment",route:t.route,segment:t.segment}));
    if(response.route!==t.route||response.segment!==t.segment)throw Error("JOURNEY_VERIFY");await authorize(c,actor.id);progress?.(++done,tasks.length);
   }
   const result=z.object({proof_id:uuid,state:z.literal("network_checked_only")}).strict().parse(await invokeSegmentNetwork({project:FLEET_PROJECT,org:c.org_id,review:reviewId,journey:snapshot.id,operation:"finalize"}));
   await authorize(c,actor.id);const after=await evidence(c,d.id);if(after.review_id!==reviewId||after.proof_id!==result.proof_id||after.state!=="network_checked_only")throw Error("JOURNEY_VERIFY");
   return after;
  }}:{}),
  roster:(c:FleetContext)=>call(c,"roster",{p_limit:200},z.array(vehicle).max(200)),
  batches:(c:FleetContext)=>call(c,"list_batches",{p_limit:50},z.array(batch).max(50)),
  details:(c:FleetContext,id:string)=>call(c,"batch_details",{p_batch:uuid.parse(id)},z.array(parcel).min(1).max(500)),
  latest:async(c:FleetContext,id:string)=>{const r=await call(c,"latest_draft",{p_batch:uuid.parse(id)},draft.nullable());if(r&&r.batch_id!==id)throw Error("FLEET_SCOPE");return r},
  submit:(c:FleetContext,items:Delivery[],key:string)=>call(c,"submit_batch",{p_key:uuid.parse(key),p_deliveries:intakePayload(items)},uuid),
  orderContents:(c:FleetContext,id:string)=>call(c,"order_contents_read",{p_batch:uuid.parse(id)},z.array(orderContent).max(500),"v2"),
  async submitOrders(c:FleetContext,items:Delivery[],contents:Record<string,OrderContents>,key:string){
   if(!items.length||items.length>500||new Set(items.map(x=>x.key)).size!==items.length||Object.keys(contents).length!==items.length||items.some(x=>!Object.hasOwn(contents,x.key)))throw Error("ORDER_SCOPE");
   const expected=z.array(orderContent).min(1).max(500).parse(items.map(item=>{const x=contents[item.key];return {parcel_key:item.key,order_ref:x.orderRef,package_count:x.packageCount,products:x.products}}));
   const orderRefs=expected.flatMap(x=>x.order_ref===null?[]:[x.order_ref]);if(new Set(orderRefs).size!==orderRefs.length)throw Error("ORDER_DUPLICATE");
   const id=await call(c,"submit_order_batch",{p_key:uuid.parse(key),p_deliveries:intakePayload(items),p_contents:expected},uuid,"v2");
   const actual=await call(c,"order_contents_read",{p_batch:id},z.array(orderContent).max(500),"v2");
   const canonical=(rows:FleetOrderContent[])=>JSON.stringify([...rows].sort((a,b)=>a.parcel_key.localeCompare(b.parcel_key)));
   if(canonical(expected)!==canonical(actual))throw Error("ORDER_VERIFY");
   return id;
  },
  journeySegments:async(c:FleetContext,draftId:string)=>{const x=await call(c,"journey_segments_read",{p_draft:uuid.parse(draftId)},journeySnapshot.nullable());if(x&&x.draft_id!==draftId)throw Error("JOURNEY_SCOPE");return x},
  async prepareJourneySegments(c:FleetContext,d:FleetDraft,key:string,plan:FleetJourneyPlan[]){
   const parsed=z.array(z.object({route_ordinal:z.number().int().min(1).max(50),segment_counts:z.array(z.number().int().min(1).max(500)).min(1).max(50)}).strict()).min(1).max(50).parse(plan);
   if(parsed.length!==d.routes.length||parsed.reduce((n,p)=>n+p.segment_counts.length,0)>50)throw Error("JOURNEY_SCOPE");
   const expected=parsed.map((p,i)=>{const r=d.routes[i];if(!r.vehicle_id||r.ordinal!==p.route_ordinal||p.route_ordinal!==i+1||p.segment_counts.reduce((n,x)=>n+x,0)!==r.parcel_keys.length)throw Error("JOURNEY_SCOPE");let offset=0;
    return {route_ordinal:r.ordinal,vehicle_id:r.vehicle_id,segments:p.segment_counts.map((size,j)=>{const segment={ordinal:j+1,offset,parcel_keys:r.parcel_keys.slice(offset,offset+size)};offset+=size;return segment})};});
   const id=await call(c,"prepare_journey_segments",{p_draft:uuid.parse(d.id),p_key:uuid.parse(key),p_plan:parsed},uuid);
   const actual=await call(c,"journey_segments_read",{p_draft:d.id},journeySnapshot.nullable());
   if(!actual||actual.id!==id||actual.draft_id!==d.id||JSON.stringify(actual.journeys)!==JSON.stringify(expected))throw Error("JOURNEY_VERIFY");
   return actual;
  },
  save:async(c:FleetContext,batchId:string,parent:string|null,key:string,pickup:string,depart:string|null,routes:FleetRoute[])=>{
   const rs=z.array(route).min(1).max(50).parse(routes);const keys=rs.flatMap(r=>r.parcel_keys);if(new Set(keys).size!==keys.length)throw Error("DUPLICATE");
   const vehicles=rs.flatMap(r=>r.vehicle_id?[r.vehicle_id]:[]);if(new Set(vehicles).size!==vehicles.length)throw Error("DUPLICATE");
   return call(c,"save_draft",{p_batch:uuid.parse(batchId),p_expected:parent===null?null:uuid.parse(parent),p_key:uuid.parse(key),p_pickup:z.string().trim().min(1).max(300).parse(pickup),p_depart_local:depart===null?null:z.string().regex(/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$/).parse(depart),p_routes:rs},uuid);
  }
 };
}
export type FleetDataAPI=ReturnType<typeof createFleetDataAPI>;
export function createFleetPortalAPI(){
 const env=import.meta.env;
 if(env.VITE_EMPRESAS_ACCESS_ONLY_FAMILIARIZATION_ENABLED==="true"||typeof window==="undefined"||!fleetEnabled(env.VITE_EMPRESAS_OWN_FLEET_PORTAL_ENABLED,env.VITE_SUPABASE_URL,env.VITE_EMPRESAS_OWN_FLEET_PROJECT_REF,window.location.origin)||!env.VITE_SUPABASE_PUBLISHABLE_KEY)return null;
 const client=createClient(env.VITE_SUPABASE_URL,env.VITE_SUPABASE_PUBLISHABLE_KEY,{auth:{storageKey:FLEET_AUTH_KEY,flowType:"pkce",persistSession:true,autoRefreshToken:true,detectSessionInUrl:true}});
 async function currentActor():Promise<Actor|null>{const {data:cached}=await client.auth.getSession();if(!cached.session)return null;const {data,error}=await client.auth.getUser();if(error)throw Error("AUTH");const u=data.user;if(!u?.email||!u.email_confirmed_at||u.is_anonymous||!invitationId(u.id))return null;return {id:u.id,email:u.email}}
 return {...createFleetDataAPI(client,currentActor,async(org,review)=>{const {data,error}=await client.functions.invoke("company-own-fleet-network",{body:{project:FLEET_PROJECT,org,review}});if(error)throw Error("FLEET_NETWORK");return data},async body=>{const {data,error}=await client.functions.invoke("company-own-fleet-network",{body});if(error)throw Error("FLEET_NETWORK");return data}),currentActor,subscribe(fn:()=>void){let timer:ReturnType<typeof setTimeout>|undefined;let identity:string|null|undefined;const {data}=client.auth.onAuthStateChange((event,session)=>{const next=session?.user.id??null;if(identity===next&&event!=="USER_UPDATED")return;identity=next;clearTimeout(timer);timer=setTimeout(fn,0)});return ()=>{clearTimeout(timer);data.subscription.unsubscribe()}},
  async signIn(){const {error}=await client.auth.signInWithOAuth({provider:"google",options:{redirectTo:window.location.origin+"/empresas/flota",queryParams:{prompt:"select_account"}}});if(error)throw Error("AUTH")},
  async signOut(){const {error}=await client.auth.signOut({scope:"local"});if(error)throw Error("AUTH")}
 };
}
export type FleetPortalAPI=NonNullable<ReturnType<typeof createFleetPortalAPI>>;
