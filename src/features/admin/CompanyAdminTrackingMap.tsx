import {useCallback} from "react";
import {useSupabaseAuth} from "@/lib/supabase-auth";
import {useProjectPermissions} from "@/hooks/useProjects";
import {getSupabaseClient} from "@/lib/supabase";
import {CompanyTrackingMap} from "@/features/empresas-candidate/CompanyTrackingMap";
import {havanaTrackingDay,parseTrackingSnapshot,parseTrackingPosition,type TrackingRoute} from "@/features/empresas-candidate/company-tracking-model";
// Only mount with confirmed admin session. Backend verifies project permission again.
export function CompanyAdminTrackingMap({projectId,companyId,userId}:{projectId:string;companyId:string|null;userId:string}){
 const load=useCallback(async()=>{
  const client=getSupabaseClient(),{data,error}=await client.auth.getUser();
  if(error||data.user?.id!==userId||!data.user.email_confirmed_at||data.user.is_anonymous)throw Error("AUTH");
  const result=await client.rpc("admin_tuktuk_company_tracking_v1",{p_project:projectId,p_company:companyId,p_day:havanaTrackingDay()}).abortSignal(AbortSignal.timeout(15000));
  if(result.error)throw Error("TRACKING");
  const check=await client.auth.getUser();if(check.error||check.data.user?.id!==userId)throw Error("AUTH");
  return parseTrackingSnapshot(result.data,companyId);
 },[projectId,companyId,userId]);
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
 return <CompanyTrackingMap key={projectId+":"+companyId+":"+userId} load={load} loadPosition={loadPosition}/>;
}

export function AuthorizedCompanyAdminTrackingMap({projectId,companyId}:{projectId:string;companyId:string|null}){
 const {user}=useSupabaseAuth(),{data:permissions=[]}=useProjectPermissions(projectId);
 if(!user||!permissions.includes("members.manage")||import.meta.env.VITE_EMPRESAS_TRACKING_V1_ENABLED==="false")return null;
 return <CompanyAdminTrackingMap key={user.id+":"+projectId+":"+companyId} projectId={projectId} companyId={companyId} userId={user.id}/>;
}
