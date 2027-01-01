import {useCallback,useState} from "react";
import {Button} from "@/components/ui/button";
import {Input} from "@/components/ui/input";
import {useSupabaseAuth} from "@/lib/supabase-auth";
import {useProjectPermissions} from "@/hooks/useProjects";
import {getSupabaseClient} from "@/lib/supabase";
import {CompanyTrackingMap} from "@/features/empresas-candidate/CompanyTrackingMap";
import {havanaTrackingDay,parseTrackingSnapshot,parseTrackingPosition,type TrackingRoute} from "@/features/empresas-candidate/company-tracking-model";
// Only mount with confirmed admin session. Backend verifies project permission again.
export type CompanyMapSelection={day:string;history:boolean;execution?:string};
export function CompanyAdminTrackingMap({projectId,companyId,userId,selection}:{projectId:string;companyId:string|null;userId:string;selection?:CompanyMapSelection}){
 const [history,setHistory]=useState(!!companyId&&!!selection?.history),[day,setDay]=useState(selection?.day??havanaTrackingDay());
 const selectedDay=history?day:havanaTrackingDay();
 const load=useCallback(async()=>{
  const client=getSupabaseClient(),{data,error}=await client.auth.getUser();
  if(error||data.user?.id!==userId||!data.user.email_confirmed_at||data.user.is_anonymous)throw Error("AUTH");
  const result=await client.rpc(history?"admin_tuktuk_company_tracking_history_v1":"admin_tuktuk_company_tracking_v1",{p_project:projectId,p_company:companyId,p_day:history?selectedDay:havanaTrackingDay()}).abortSignal(AbortSignal.timeout(15000));
  if(result.error)throw Error("TRACKING");
  const check=await client.auth.getUser();if(check.error||check.data.user?.id!==userId)throw Error("AUTH");
  return parseTrackingSnapshot(result.data,companyId,Date.now(),history?selectedDay:undefined);
 },[projectId,companyId,userId,history,selectedDay]);
 const loadPosition=useCallback(async(route:TrackingRoute)=>{
   if(companyId!==null&&route.company_id!==companyId||route.state!=="in_service")throw Error("TRACKING_SCOPE");
   const client=getSupabaseClient(),{data:before}=await client.auth.getSession();
   if(before.session?.user.id!==userId)throw Error("AUTH");
   const result=await client.rpc("admin_tuktuk_company_tracking_position_v1",{p_project:projectId,p_company:companyId,p_execution:route.id,p_day:havanaTrackingDay()}).abortSignal(AbortSignal.timeout(6500));
   const {data:after}=await client.auth.getSession();
   if(result.error||after.session?.user.id!==userId)throw Error("TRACKING");
   return parseTrackingPosition(result.data,route.company_id,route.id);
 },[projectId,companyId,userId]);
 if(import.meta.env.VITE_EMPRESAS_TRACKING_V1_ENABLED==="false")return null;
 return <div className="space-y-2">{companyId&&<div className="flex flex-wrap items-center gap-2"><Button size="sm" variant={!history?"default":"outline"} onClick={()=>setHistory(false)}>En curso hoy</Button><Button size="sm" variant={history?"default":"outline"} onClick={()=>setHistory(true)}>Historial</Button>{history&&<label className="flex items-center gap-2 text-sm">Fecha<Input type="date" aria-label="Fecha del recorrido" value={day} max={havanaTrackingDay()} onChange={e=>{if(e.target.value&&e.target.value<=havanaTrackingDay())setDay(e.target.value)}} className="max-w-40"/></label>}</div>}<CompanyTrackingMap key={projectId+":"+companyId+":"+userId+":"+history+":"+selectedDay} load={load} loadPosition={history?undefined:loadPosition} historyDay={history?selectedDay:undefined} initialSelected={selection?.day===selectedDay?selection.execution:undefined}/></div>;
}

export function AuthorizedCompanyAdminTrackingMap({projectId,companyId,selection}:{projectId:string;companyId:string|null;selection?:CompanyMapSelection}){
 const {user}=useSupabaseAuth(),{data:permissions=[]}=useProjectPermissions(projectId);
 if(!user||!permissions.includes("members.manage")||import.meta.env.VITE_EMPRESAS_TRACKING_V1_ENABLED==="false")return null;
 return <CompanyAdminTrackingMap key={user.id+":"+projectId+":"+companyId} projectId={projectId} companyId={companyId} userId={user.id} selection={selection}/>;
}
