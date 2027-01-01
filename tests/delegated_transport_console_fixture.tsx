import React from 'react';
import {createRoot} from 'react-dom/client';
import type {SupabaseClient} from '@supabase/supabase-js';
import {TransportWorkflow} from '../src/features/delegated-operator-candidate/TransportWorkflow';
import {createBrowserWorkflow,TRANSPORT_GRANTS} from '../src/features/delegated-operator-candidate/browser-workflow-api';
const actor='00000000-0000-4000-8000-000000000001',customer='00000000-0000-4000-8000-000000000002',quoteId='00000000-0000-4000-8000-000000000003',jobId='00000000-0000-4000-8000-000000000004',proofId='00000000-0000-4000-8000-000000000005',reservationId='00000000-0000-4000-8000-000000000006',driver='00000000-0000-4000-8000-000000000007',project='dfb41cea-a812-46f2-b511-7a60bd3d78af';
const origin={lat:23.11,lon:-82.36,label:'Origen fixture'},destination={lat:23.12,lon:-82.37,label:'Destino fixture'};
const calls:Record<string,unknown>[]=[];(window as any).transportCalls=calls;
let q:any=null,reservation:any=null,jobStatus='published',assignment:any=null;
const fixture={
 auth:{async getUser(){return {data:{user:{id:actor}},error:null};}},
 async rpc(endpoint:string,b:any){
  const a=b.p_action,args=b.p_args??{};calls.push({endpoint,action:a,args,reference:b.p_authorization_ref});let data:any;
  if(endpoint==='marketplace_server_time_v1')data='2027-01-01T12:00:00Z';
  else switch(a){
   case 'care-ready':case 'care-manual-ready':case 'reservation-ready':case 'direct-ready':data=true;break;
   case 'customer-lookup':data={found:true,phone:args.target_phone,customer:{id:customer,display_name:'Cliente fixture',whatsapp_phone:args.target_phone}};break;
   case 'care-prepare':q={id:quoteId,status:'quoted',customer_id:customer,request_key:args.target_request_key,expected_price:1975,platform_price:1975,price_mode:'platform',origin_text:args.target_origin_text,destination_text:args.target_destination_text,origin_point:{lat:origin.lat,lon:origin.lon},destination_point:{lat:destination.lat,lon:destination.lon},vehicle_category_code:'tricycle',service_code:'passenger',passenger_count:2,care_immediate_v2:true,notes:args.target_notes,quote_expires_at:'2027-01-01T16:00:00Z'};data=q;break;
   case 'care-list':data=q?[q]:[];break;
   case 'care-mark-sent':q.status='sent';data=q;break;
   case 'care-confirm':q.status='accepted';data=q;break;
   case 'care-publish':data={job_id:jobId,customer_id:customer,status:'published',final_price:1975};break;
   case 'care-job-detail':data={job:{job_id:jobId,status:jobStatus,final_price:1975,currency:'CUP'},service_request:{customer_id:customer,origin_text:origin.label,destination_text:destination.label,passenger_count:2},assignment};break;
   case 'reservation-drivers':data=[{id:driver,display_name:'Conductor fixture'}];break;
   case 'reservation-create':reservation={id:reservationId,project_id:project,status:'pending',customer_id:customer,driver_id:driver,vehicle_code:args.p_vehicle_code,pickup_at:args.p_pickup_at,pickup_local:'2027-01-02 12:00',price_cup:args.p_price_cup,origin_text:args.p_origin_text,destination_text:args.p_destination_text,origin_lat:args.p_origin_lat,origin_lng:args.p_origin_lng,destination_lat:args.p_destination_lat,destination_lng:args.p_destination_lng,duration_minutes:args.p_duration_minutes,notes:args.p_notes,route_verified:false,customer_confirmed:false,market_job_id:null};data={id:reservationId,status:'pending'};break;
   case 'reservation-list':data=reservation?[reservation]:[];break;
   case 'reservation-confirm':reservation.customer_confirmed=true;data={reservation_id:reservationId,channel:args.p_channel};break;
   case 'direct-drivers':data=[{driver_id:driver,vehicle_id:'veh-fixture',display_name:'Conductor fixture',vehicle_label:'Triciclo fixture'}];break;
   case 'direct-assign':jobStatus='accepted';assignment={driver_user_id:driver,vehicle_id:'veh-fixture'};data={job_id:jobId,status:jobStatus,driver_user_id:driver,vehicle_id:'veh-fixture',final_price:1975};break;
   default:throw Error('Unexpected '+a);
  }
  return {data:structuredClone(data),error:null};
 },
 functions:{async invoke(endpoint:string,{body}:any){calls.push({endpoint,operation:body.operation,args:body,reference:body.delegated_authorization_reference});let value:any;if(body.operation==='geocode')value=[body.query==='Origen'?origin:destination];else if(body.operation==='route_quote')value={distance_km:5.9,duration_seconds:1200,prices:{passenger_by_category:{tricycle:{recommended_price:1975}}}};else if(body.operation==='care_route_verify_v2')value={verified_route_id:proofId,distance_km:5.9,duration_seconds:1200,recommended_price:1975,passenger_count:2,care_immediate_v2:true};else if(body.operation==='care_scheduled_route_verify_v1'){reservation.route_verified=true;value={verified_route_id:proofId};}else throw Error('Unknown map');return {data:{data:value},error:null};}},
};
createRoot(document.getElementById('root')!).render(<main className="operator-console"><TransportWorkflow call={createBrowserWorkflow(fixture as unknown as SupabaseClient,actor)} allowed={Object.keys(TRANSPORT_GRANTS)}/></main>);
