import {useCallback} from "react";
import {getSupabaseClient} from "@/lib/supabase";
import {CompanyTrackingMap} from "@/features/empresas-candidate/CompanyTrackingMap";
import {havanaTrackingDay,parseTrackingSnapshot} from "@/features/empresas-candidate/company-tracking-model";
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
 if(import.meta.env.VITE_EMPRESAS_TRACKING_V1_ENABLED!=="true")return null;
 return <CompanyTrackingMap key={projectId+":"+companyId+":"+userId} load={load}/>;
}
