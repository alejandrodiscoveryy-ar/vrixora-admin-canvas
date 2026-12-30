import {useQuery} from "@tanstack/react-query";
import {useProjectPermissions} from "@/hooks/useProjects";
import {useSupabaseAuth} from "@/lib/supabase-auth";
import {getSupabaseClient} from "@/lib/supabase";
import {TUKTUK_PRODUCTION_REF} from "@/features/empresas-candidate/portal-model";
import {CompanyFleetPlanningExample} from "./CompanyFleetPlanningExample";

export default function CompanyFleetPlanningOwner({projectId}:{projectId:string}){
 if(typeof window==="undefined"||window.location.origin!=="https://admin.vrixora.com"||
 import.meta.env.VITE_SUPABASE_URL!=="https://"+TUKTUK_PRODUCTION_REF+".supabase.co"||
 projectId!=="dfb41cea-a812-46f2-b511-7a60bd3d78af")return null;
 return <OwnerOnly key={projectId} projectId={projectId}/>;
}
function OwnerOnly({projectId}:{projectId:string}){
 const {user}=useSupabaseAuth(),{data:permissions=[]}=useProjectPermissions(projectId);
 const authorized=Boolean(user?.id&&permissions.includes("settings.manage")&&permissions.includes("marketplace.manage"));
 const identity=useQuery({
  queryKey:["company-fleet-owner-identity",projectId,user?.id],
  enabled:authorized,
  queryFn:async()=>{
   const client=getSupabaseClient();
   const {data:auth,error:authError}=await client.auth.getUser();
   if(authError||auth.user?.id!==user?.id||!auth.user?.email_confirmed_at||auth.user.is_anonymous)throw Error("AUTH");
   const {data,error}=await client.from("projects").select("slug, owner_id").eq("id",projectId).single();
   if(error)throw error;
   return data;
  },
 });
 if(!user||!authorized||identity.isError||identity.data?.slug!=="tuktuk-control"||identity.data?.owner_id!==user?.id)return null;
 return <CompanyFleetPlanningExample key={user.id}/>;
}
