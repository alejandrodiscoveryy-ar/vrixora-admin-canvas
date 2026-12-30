import {invitationId,validDelivery,validPhone,type Delivery,type Company} from "./portal-model";
export type IntakeSummary={id:string;company_id:string;created_at:string;deliveries:number;state:"pending_load_review"|"measurements_reviewed"};
export type IntakeAPI={list(company:Company):Promise<IntakeSummary[]>;submit(company:Company,deliveries:Delivery[],key:string):Promise<IntakeSummary>};
export function parseIntake(value:unknown,company:Company):IntakeSummary{
 if(!value||typeof value!=="object"||Array.isArray(value))throw Error("INTAKE");
 const r=value as Record<string,unknown>;
 if(!invitationId(r.id)||r.company_id!==company.id||typeof r.created_at!=="string"||!Number.isFinite(Date.parse(r.created_at))||typeof r.deliveries!=="number"||!Number.isSafeInteger(r.deliveries)||r.deliveries<1||r.deliveries>500||(r.state!=="pending_load_review"&&r.state!=="measurements_reviewed"))throw Error("INTAKE");
 return {id:String(r.id),company_id:company.id,created_at:r.created_at,deliveries:r.deliveries,state:r.state};
}
export function intakePayload(deliveries:Delivery[]){
 if(!deliveries.length||deliveries.length>500||deliveries.some(d=>!validDelivery(d))||new Set(deliveries.map(d=>d.key)).size!==deliveries.length)throw Error("INTAKE");
 const measure=(v:number|null,scale:number)=>v===null?null:Math.round(v*scale);
 return deliveries.map(d=>({parcel_key:d.key,recipient_name:d.recipientName.trim(),phone:validPhone(d.phone),alternate_phone:d.alternatePhone.trim()?validPhone(d.alternatePhone):null,address:d.address.trim(),reference:d.reference.trim(),weight_g:measure(d.kg,1000),length_mm:measure(d.length,10),width_mm:measure(d.width,10),height_mm:measure(d.height,10),window_from:d.from||null,window_until:d.until||null}));
}
