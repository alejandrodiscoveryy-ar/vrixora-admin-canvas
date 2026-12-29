import { useProjectPermissions } from "@/hooks/useProjects";
import { getSupabaseClient } from "@/lib/supabase";
import { useSupabaseAuth } from "@/lib/supabase-auth";
import { TUKTUK_PRODUCTION_REF } from "@/features/empresas-candidate/portal-model";
import { CompanyContactPanel } from "./CompanyContactPanel";
export default function CompanyContactAdmin({projectId}:{projectId:string}){
 if(typeof window==="undefined"||window.location.origin!=="https://admin.vrixora.com"||
 import.meta.env.VITE_SUPABASE_URL!=="https://"+TUKTUK_PRODUCTION_REF+".supabase.co"||projectId!=="dfb41cea-a812-46f2-b511-7a60bd3d78af")return null;
 return <Authorized key={projectId} projectId={projectId}/>;
}
function Authorized({projectId}:{projectId:string}){
 const {user}=useSupabaseAuth(),{data:permissions=[]}=useProjectPermissions(projectId);
 if(!user||!permissions.includes("members.manage"))return null;
 async function rpc(name:string,args:Record<string,unknown>){
  const client=getSupabaseClient(),{data,error}=await client.auth.getUser();
  if(error||data.user?.id!==user?.id||!data.user?.email_confirmed_at||data.user?.is_anonymous)throw Error("AUTH");
  const result=await client.rpc(name,args);if(result.error)throw Error("RPC");
  return result.data as unknown;
 }
 return <CompanyContactPanel key={user.id+":"+projectId} projectId={projectId} rpc={rpc}/>;
}
