import {intakePayload,intakeContentsPayload,type IntakeContents,type IntakeContent} from "./company-intake-model";
import {invitationId,validDelivery,type Delivery} from "./portal-model";
import type {ServerDraftSnapshot} from "./company-intake-server-draft";
export type IntakeDraftValue={deliveries:Delivery[];contents:IntakeContents;preferredVehicles:number|null};
const obj=(v:unknown):Record<string,unknown>=>{if(!v||typeof v!=="object"||Array.isArray(v))throw Error("DRAFT_SNAPSHOT");return v as Record<string,unknown>};
const keys=(v:Record<string,unknown>,fields:string[])=>Object.keys(v).length===fields.length&&fields.every(k=>Object.prototype.hasOwnProperty.call(v,k));
const txt=(v:unknown,max:number):v is string=>typeof v==="string"&&v.trim().length>0&&v.length<=max&&!/[\u0000-\u001f\u007f]/.test(v);
const nullable=(v:unknown,max:number):v is string|null=>v===null||txt(v,max);
const scaled=(v:unknown,scale:number,max:number):number|null=>{if(v===null)return null;if(typeof v!=="number"||!Number.isSafeInteger(v)||v<1||v>max)throw Error("DRAFT_MEASURE");return v/scale};
export function parseIntakeDraftSnapshot(raw:unknown,companyId:string):ServerDraftSnapshot<IntakeDraftValue>{
 const d=obj(raw);if(!keys(d,["draft_id","company_id","revision","state","preferred_vehicles","deliveries","contents","submitted_intake_id"])||d.company_id!==companyId||!invitationId(d.draft_id)||typeof d.revision!=="number"||!Number.isSafeInteger(d.revision)||d.revision<0||!["open","submitted"].includes(String(d.state))||!(d.preferred_vehicles===null||Number.isInteger(d.preferred_vehicles)&&Number(d.preferred_vehicles)>=1&&Number(d.preferred_vehicles)<=3)||!Array.isArray(d.deliveries)||!Array.isArray(d.contents)||d.deliveries.length!==d.contents.length||d.deliveries.length>500)throw Error("DRAFT_SCOPE");
 if(d.state==="open"?d.submitted_intake_id!==null:!invitationId(d.submitted_intake_id)||d.deliveries.length!==0||d.contents.length!==0)throw Error("DRAFT_STATE");
 const deliveries:Delivery[]=d.deliveries.map(raw=>{const p=obj(raw);if(!keys(p,["parcel_key","recipient_name","phone","alternate_phone","address","reference","weight_g","length_mm","width_mm","height_mm","window_from","window_until"])||!txt(p.parcel_key,80)||!txt(p.recipient_name,120)||!txt(p.phone,24)||!nullable(p.alternate_phone,24)||!txt(p.address,300)||!txt(p.reference,300)||!(p.window_from===null||typeof p.window_from==="string")||!(p.window_until===null||typeof p.window_until==="string"))throw Error("DRAFT_DELIVERY");const item:Delivery={key:p.parcel_key,recipientName:p.recipient_name,phone:p.phone,alternatePhone:(p.alternate_phone as string|null)??"",address:p.address,reference:p.reference,kg:scaled(p.weight_g,1000,300000),length:scaled(p.length_mm,10,3000),width:scaled(p.width_mm,10,3000),height:scaled(p.height_mm,10,3000),from:(p.window_from as string|null)??"",until:(p.window_until as string|null)??""};if(!validDelivery(item))throw Error("DRAFT_DELIVERY");return item});
 const seen=new Set(deliveries.map(p=>p.key));if(seen.size!==deliveries.length)throw Error("DRAFT_KEYS");
 const contents:IntakeContents=Object.create(null);
 for(const raw of d.contents){const p=obj(raw);if(!keys(p,["parcel_key","order_ref","package_count","products","observations","supplier"])||typeof p.parcel_key!=="string"||!seen.delete(p.parcel_key)||!nullable(p.order_ref,100)||!nullable(p.supplier,120)||!nullable(p.observations,500)||!(p.package_count===null||typeof p.package_count==="number"&&Number.isSafeInteger(p.package_count)&&p.package_count>=1&&p.package_count<=500)||!Array.isArray(p.products)||p.products.length>100)throw Error("DRAFT_CONTENTS");
  const products=p.products.map(raw=>{const v=obj(raw);if(!keys(v,["name","quantity","unit"])||!txt(v.name,240)||!(v.quantity===null||typeof v.quantity==="string"&&/^\d{1,7}(?:\.\d{1,3})?$/.test(v.quantity)&&Number(v.quantity)>0)||!nullable(v.unit,40))throw Error("DRAFT_PRODUCTS");return {name:v.name,quantity:v.quantity as string|null,unit:v.unit}});
  const item:IntakeContent={orderRef:p.order_ref,packageCount:p.package_count as number|null,products,observations:p.observations,supplier:p.supplier};contents[p.parcel_key]=item;
 }
 if(seen.size)throw Error("DRAFT_KEYS");const preferredVehicles=d.preferred_vehicles as number|null;if(deliveries.length){intakePayload(deliveries);intakeContentsPayload(deliveries,contents,preferredVehicles)}
 return {draftId:String(d.draft_id),companyId,revision:d.revision,state:d.state as "open"|"submitted",value:{deliveries,contents,preferredVehicles},submittedIntakeId:d.submitted_intake_id as string|null};
}
export function draftUpsertPayload(delivery:Delivery,content:IntakeContent,preferredVehicles:number|null){
 return {delivery:intakePayload([delivery])[0],contents:intakeContentsPayload([delivery],{[delivery.key]:content},preferredVehicles)[0]};
}
