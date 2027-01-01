export const PROJECT_ID: 'dfb41cea-a812-46f2-b511-7a60bd3d78af';
export class OpsError extends Error { code:string; uncertain:boolean; requestKey?:string }
export type UUID = string;
export type Vehicle = 'motorcycle'|'bicitaxi'|'tricycle'|'light_car'|'comfort';
export type Reference = `TUK-${string}`;
export type GeoPoint = {lat:number;lon:number;label:string};
export type PassengerRoute = {origin:GeoPoint;destination:GeoPoint;vehicle:Vehicle;passenger_count:number;points_reviewed:true};
export type PriceFacts = {customer_id:UUID;request_key:UUID;route:PassengerRoute;platform_price:number;agreed_price:number;notes:string|null} & ({price_mode:'platform';manual_reason?:never}|{price_mode:'manual';manual_reason:string});
export type Authorization = {approved_by:string;source_reference:string;intent_sha256:string};
export type DelegatedSession = {actorId:UUID;projectId:typeof PROJECT_ID;accessToken:string;publishableKey:string};
export type QuoteSummary = {id:UUID;request_key:UUID;customer_id:UUID;status:'quoted'|'sent'|'accepted'|'published'|'superseded';from:string;to:string;vehicle:Vehicle;passenger_count:number;price_mode:'platform'|'manual';platform_price:number|null;agreed_price:number;origin_point:Omit<GeoPoint,'label'>;destination_point:Omit<GeoPoint,'label'>;manual_reason:string|null;notes:string|null;expires_at:string;care_immediate_v2:boolean};
export type JobSummary = {job_id:UUID;status:string;final_price:number;currency:string;expires_at:string|null;driver_user_id:UUID|null;scheduled_for:string|null;passenger_count:number|null;origin:string|null;destination:string|null;commission_reserved:number|null;commission_status:string|null};
export type EntityKind = 'quote'|'open_offer'|'assignment'|'job'|'request';
export type ReferenceResult = {reference:Reference;entity_kind:EntityKind;entity_id:UUID;job_id:UUID|null};
export type Customer = {id:UUID;display_name:string;whatsapp_phone:string};
export interface OperationInputs {
  'identify': Record<string,never>;
  'lookup-customer': {phone:string};
  'register-customer': {phone:string;display_name:string};
  'geocode': {query:string};
  'route-quote': {route:PassengerRoute};
  'prepare-quote': {facts:PriceFacts};
  'correct-quote': {facts:PriceFacts;old_quote_id:UUID;reason:string};
  'quote-status': {quote_id:UUID};
  'recover-quote': {facts:PriceFacts};
  'mark-sent': {quote_id:UUID;facts:PriceFacts;delivery_evidence:string};
  'confirm-quote': {quote_id:UUID;facts:PriceFacts;confirmation_channel:'phone'|'whatsapp'|'in_person';confirmation_evidence:string;confirmed_facts:true};
  'publish-quote': {quote_id:UUID;facts:PriceFacts};
  'job-status': {job_id:UUID};
  'reference-status': {reference:Reference};
  'ensure-reference': {entity_kind:EntityKind;entity_id:UUID};
  'reservation-status': {reservation_id:UUID};
  'reservation-drivers': {vehicle:Exclude<Vehicle,'comfort'>};
  'overview':Record<string,never>;
  'radar':{job_id:UUID};
  'company-profile':{company_id:UUID};
}
export interface OperationResults {
  'identify':{actor_id:UUID;project_id:typeof PROJECT_ID};
  'lookup-customer':{found:false;phone:string}|{found:true;created:boolean;customer:Customer};
  'register-customer':{found:false;phone:string}|{found:true;created:boolean;customer:Customer};
  'geocode':{candidates:GeoPoint[];selection_required:true};
  'route-quote':{distance_km:number;duration_seconds:number;platform_price:number;currency:'CUP';route:PassengerRoute};
  'prepare-quote':QuoteSummary;
  'correct-quote':QuoteSummary;
  'quote-status':QuoteSummary;
  'recover-quote':QuoteSummary;
  'mark-sent':QuoteSummary;
  'confirm-quote':QuoteSummary;
  'publish-quote':JobSummary&{repeated:boolean};
  'job-status':JobSummary;
  'reference-status':ReferenceResult|null;
  'ensure-reference':Reference|null;
  'reservation-status':{id:UUID;status:string;driver_user_id:UUID;market_job_id:UUID|null;price_cup:number;pickup_at:string;route_verified?:boolean;customer_confirmed?:boolean};
  'reservation-drivers':Array<{driver_user_id:UUID;display_name:string;vehicle_code:Exclude<Vehicle,'comfort'>}>;
  'overview':unknown;
  'radar':unknown;
  'company-profile':unknown;
}
export type Operation = keyof OperationInputs;
export type WriteOperation = 'register-customer'|'prepare-quote'|'correct-quote'|'mark-sent'|'confirm-quote'|'publish-quote'|'ensure-reference';
export type ReadOperation = Exclude<Operation,WriteOperation>;
export interface OpsClient {
  execute<K extends WriteOperation>(operation:K,input:OperationInputs[K],authorization:Authorization):Promise<OperationResults[K]>;
  execute<K extends ReadOperation>(operation:K,input:OperationInputs[K]):Promise<OperationResults[K]>;
}
export function createOpsClient(config:DelegatedSession,fetchImpl?:typeof fetch):OpsClient;
export function intentDigest<K extends WriteOperation>(actorId:UUID,operation:K,input:OperationInputs[K]):string;
