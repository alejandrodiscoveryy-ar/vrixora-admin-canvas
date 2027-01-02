import {getSupabaseClient} from "@/lib/supabase";
import type {CompanyApprovedMapConfig} from "./company-approved-basemap-model";
import {parseCompanyApprovedMapConfig} from "./company-approved-map-config-model";
const CACHE_MS=15*60_000;
let last:{value:CompanyApprovedMapConfig;time:number}|null=null,pending:Promise<CompanyApprovedMapConfig>|null=null;
// Public, already authorized capability. Never call administrative or route endpoints.
export async function loadCompanyApprovedMapConfig():Promise<CompanyApprovedMapConfig>{
 if(last&&Date.now()-last.time>=0&&Date.now()-last.time<CACHE_MS)return last.value;
 if(pending)return pending;
 pending=(async()=>{const {data,error}=await getSupabaseClient().rpc("get_public_marketplace_map_capabilities_by_slug",{target_project_slug:"tuktuk-control"}).abortSignal(AbortSignal.timeout(8000));if(error)throw Error("MAP_VISUAL_UNAVAILABLE");const value=parseCompanyApprovedMapConfig(data);last={value,time:Date.now()};return value})();
 try{return await pending}finally{pending=null}
}
