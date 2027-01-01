import {invitationId,validDelivery,validPhone,type Delivery,type Company} from "./portal-model";
export type IntakeState="cancelled"|"pending_load_review"|"measurements_reviewed"|"route_draft_ready"|"plan_confirmed"|"quote_ready"|"quote_accepted"|"revision_ready"|"revision_accepted"|"assigned"|"in_service"|"completed";
export type IntakeSummary={id:string;company_id:string;created_at:string;deliveries:number;state:IntakeState;draft_id?:string|null;order_id?:string|null;plan_id?:string|null;quote_id?:string|null;quote_cup_cents?:number|null;revision_id?:string|null;revision_cup_cents?:number|null;route_count?:number|null;delivered_count?:number};
export type CompanyReceipt={receipt_id:string;parcel_id:string;recipient_name:string;delivered_at:string};
import {groupDeliveryOrders,type ProductLine} from "./own-fleet-order-lines";
export type IntakeContent={orderRef:string|null;packageCount:number|null;products:ProductLine[];observations:string|null;supplier:string|null};
export type IntakeContents=Record<string,IntakeContent>;
export const emptyIntakeContent=():IntakeContent=>({orderRef:null,packageCount:null,products:[],observations:null,supplier:null});
export function intakeContentsPayload(deliveries:Delivery[],contents:IntakeContents,preferredVehicles:number|null){
 if(preferredVehicles!==null&&(!Number.isInteger(preferredVehicles)||preferredVehicles<1||preferredVehicles>3))throw Error("VEHICLES");
 if(Object.keys(contents).some(k=>!deliveries.some(d=>d.key===k)))throw Error("CONTENTS");
 const refs=new Set<string>();
 return deliveries.map(d=>{
  const x=contents[d.key]??emptyIntakeContent();
  if(x.observations!==null&&(!x.observations.trim()||x.observations.length>500||/[\u0000-\u001f\u007f]/.test(x.observations)||/^\s*[=@]/.test(x.observations)))throw Error("OBSERVATIONS");
  if(x.supplier!==null&&(!x.supplier.trim()||x.supplier.length>120||/[\u0000-\u001f\u007f]/.test(x.supplier)||/^\s*[=@]/.test(x.supplier)))throw Error("SUPPLIER");
  const referenceKey=JSON.stringify([x.supplier?.trim()??null,x.orderRef?.trim()??null]);
  if(x.products.length>100||x.orderRef!==null&&refs.has(referenceKey))throw Error("CONTENTS");
  if(x.orderRef!==null)refs.add(referenceKey);
  groupDeliveryOrders((x.products.length?x.products:[null]).map((product,i)=>({sourceRow:i+1,orderRef:x.orderRef,recipient:d.recipientName,phone:d.phone,address:d.address,reference:d.reference,packageCount:x.packageCount,product})));
  return {parcel_key:d.key,order_ref:x.orderRef?.trim()??null,supplier:x.supplier?.trim()??null,package_count:x.packageCount,observations:x.observations?.trim()??null,products:x.products.map(p=>({name:p.name.trim(),quantity:p.quantity,unit:p.unit?.trim()??null}))};
 });
}
export type IntakeAPI={list(company:Company):Promise<IntakeSummary[]>;submit(company:Company,deliveries:Delivery[],key:string):Promise<IntakeSummary>;submitContents?(company:Company,deliveries:Delivery[],key:string,contents:IntakeContents,preferredVehicles:number|null):Promise<IntakeSummary>;prepareQuote?(company:Company,intake:IntakeSummary):Promise<void>;acceptPrice?(company:Company,intake:IntakeSummary):Promise<void>;listReceipts?(company:Company,intake:IntakeSummary):Promise<CompanyReceipt[]>;receiptMedia?(company:Company,intake:IntakeSummary,receipt:string,kind:'signature'|'photo'):Promise<Blob>};
export function parseCompanyReceipts(value:unknown):CompanyReceipt[]{if(!Array.isArray(value)||value.length>500)throw Error('RECEIPTS');return value.map(x=>{if(!x||typeof x!=='object'||!invitationId(x.receipt_id)||!invitationId(x.parcel_id)||typeof x.recipient_name!=='string'||x.recipient_name.length<1||x.recipient_name.length>120||typeof x.delivered_at!=='string'||!Number.isFinite(Date.parse(x.delivered_at))||x.signature!==true||x.photo!==true)throw Error('RECEIPTS');return {receipt_id:String(x.receipt_id),parcel_id:String(x.parcel_id),recipient_name:x.recipient_name,delivered_at:x.delivered_at}})}
export function parseIntake(value:unknown,company:Company):IntakeSummary{
 if(!value||typeof value!=="object"||Array.isArray(value))throw Error("INTAKE");
 const r=value as Record<string,unknown>;
 if(!invitationId(r.id)||r.company_id!==company.id||typeof r.created_at!=="string"||!Number.isFinite(Date.parse(r.created_at))||typeof r.deliveries!=="number"||!Number.isSafeInteger(r.deliveries)||r.deliveries<1||r.deliveries>500||!["pending_load_review","measurements_reviewed","route_draft_ready","plan_confirmed","quote_ready","quote_accepted","revision_ready","revision_accepted","assigned","in_service","completed","cancelled"].includes(String(r.state)))throw Error("INTAKE");
 const row:IntakeSummary={id:String(r.id),company_id:company.id,created_at:r.created_at,deliveries:r.deliveries,state:r.state as IntakeState};
 if(r.draft_id!==undefined){
   for(const k of ["draft_id","order_id","plan_id","quote_id","revision_id"] as const){if(r[k]!==null&&!invitationId(r[k]))throw Error("INTAKE");row[k]=r[k] as string|null}
   for(const k of ["quote_cup_cents","revision_cup_cents","route_count"] as const){if(r[k]!==null&&(typeof r[k]!=="number"||!Number.isSafeInteger(r[k])||Number(r[k])<=0))throw Error("INTAKE");row[k]=r[k] as number|null}
   if(typeof r.delivered_count!=="number"||!Number.isSafeInteger(r.delivered_count)||r.delivered_count<0||r.delivered_count>row.deliveries)throw Error("INTAKE");
   row.delivered_count=r.delivered_count;
   if(row.state==="route_draft_ready"&&(!row.draft_id||!row.route_count))throw Error("INTAKE");
   if(["plan_confirmed","quote_ready","quote_accepted","revision_ready","revision_accepted","assigned","in_service","completed","cancelled"].includes(row.state)&&(!row.order_id||!row.plan_id))throw Error("INTAKE");
   if(row.state==="cancelled"&&row.delivered_count!==0)throw Error("INTAKE");
   if(row.state==="quote_ready"&&(!row.quote_id||!row.quote_cup_cents))throw Error("INTAKE");
   if(row.state==="revision_ready"&&(!row.revision_id||!row.revision_cup_cents))throw Error("INTAKE");
 }else if(row.state!=="pending_load_review"&&row.state!=="measurements_reviewed")throw Error("INTAKE");
 return row;
}
export function intakePayload(deliveries:Delivery[]){
 if(!deliveries.length||deliveries.length>500||deliveries.some(d=>!validDelivery(d))||new Set(deliveries.map(d=>d.key)).size!==deliveries.length)throw Error("INTAKE");
 const measure=(v:number|null,scale:number)=>v===null?null:Math.round(v*scale);
 return deliveries.map(d=>({parcel_key:d.key,recipient_name:d.recipientName.trim(),phone:validPhone(d.phone),alternate_phone:d.alternatePhone.trim()?validPhone(d.alternatePhone):null,address:d.address.trim(),reference:d.reference.trim(),weight_g:measure(d.kg,1000),length_mm:measure(d.length,10),width_mm:measure(d.width,10),height_mm:measure(d.height,10),window_from:d.from||null,window_until:d.until||null}));
}
