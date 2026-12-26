import React from "react";
const actor=new URLSearchParams(location.search).get("role")==="support"
 ? "00000000-0000-4000-8000-000000000004" : "00000000-0000-4000-8000-000000000003";
const call=async(path:string,payload:object)=> {
 const response=await fetch("/__fixture/"+path,{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify({actor,...payload})});
 return response.json();
};
export function useSupabaseAuth(){return {user:{id:actor},loading:false};}
export function getSupabaseClient(){return {
 rpc:(name:string,args:object)=>call("rpc",{name,args}),
 auth:{getSession:async()=>({data:{session:{user:{id:actor}}}})},
 functions:{invoke:(_name:string,{body}:{body:object})=>call("gateway",{body})},
};}
export async function getMarketplaceOperationalMap(){return {summary:{workingDrivers:1,driversWithFreshLocation:1,activeJobs:0}};}
export default function OfflineBoundary(){return <span data-testid="fixture-external-boundary"/>;}
