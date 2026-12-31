import {CompanyIntakePanel} from "./CompanyIntakePanel";
import {useProjectPermissions} from "@/hooks/useProjects";
import {useSupabaseAuth} from "@/lib/supabase-auth";
import {getSupabaseClient} from "@/lib/supabase";
import {TUKTUK_PRODUCTION_REF} from "@/features/empresas-candidate/portal-model";
export default function CompanyIntakeInbox({projectId,initiallyOpen=false,mode="inbox"}:{projectId:string;initiallyOpen?:boolean;mode?:"inbox"|"distribution"}){
 if(typeof window==="undefined"||window.location.origin!=="https://admin.vrixora.com"||import.meta.env.VITE_SUPABASE_URL!=="https://"+TUKTUK_PRODUCTION_REF+".supabase.co"||projectId!=="dfb41cea-a812-46f2-b511-7a60bd3d78af")return null;
 return <Authorized projectId={projectId} key={projectId+":"+mode} initiallyOpen={initiallyOpen} mode={mode}/>;
}
function Authorized({projectId,initiallyOpen,mode}:{projectId:string;initiallyOpen:boolean;mode:"inbox"|"distribution"}){
 const {user}=useSupabaseAuth(),{data:permissions=[]}=useProjectPermissions(projectId);
 if(!user||!permissions.includes("members.manage"))return null;
 async function rpc(name:string,args:Record<string,unknown>){
  const client=getSupabaseClient(),{data,error}=await client.auth.getUser();
  if(error||data.user?.id!==user?.id||!data.user?.email_confirmed_at||data.user?.is_anonymous)throw Error("AUTH");
  const r=await client.rpc(name,args);if(r.error)throw Error("RPC");return r.data as unknown;
 }
 return <CompanyIntakePanel key={user.id+":"+projectId} projectId={projectId} canReview={permissions.includes("marketplace.manage")} rpc={rpc} initiallyOpen={initiallyOpen} mode={mode}/>;
}
