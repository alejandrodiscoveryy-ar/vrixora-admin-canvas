const calls: {name:string;args:Record<string,unknown>}[]=[];
(window as unknown as {assignmentFixture:unknown}).assignmentFixture={calls};
const params=new URLSearchParams(location.search);
export function getSupabaseClient(){return {rpc:async(name:string,args:Record<string,unknown>)=>{
 calls.push({name,args});
 if(name==="admin_marketplace_direct_assignment_ready_v1")return {data:params.get("gate")!=="off",error:null};
 if(name==="admin_list_marketplace_direct_assignment_drivers_v1")return {data:[{driver_id:"driver-fixture",vehicle_id:"vehicle-fixture",display_name:"Conductor prueba",vehicle_label:"Triciclo"}],error:null};
 if(name==="admin_assign_marketplace_job_attested_v1")return {data:{job_id:"job-fixture",status:"accepted",driver_user_id:"driver-fixture",vehicle_id:"vehicle-fixture",final_price:4089},error:null};
 throw new Error("Unexpected fixture RPC "+name);
}};}
