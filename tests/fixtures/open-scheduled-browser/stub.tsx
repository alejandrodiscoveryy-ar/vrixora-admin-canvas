import React from "react";
const actor=new URLSearchParams(location.search).get("role")==="support"
 ? "00000000-0000-4000-8000-000000000011" : "00000000-0000-4000-8000-000000000010";
const call=async(path:string,payload:object)=> (await fetch("/__fixture/"+path,{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify({actor,...payload})})).json();
export function useSupabaseAuth(){return {user:{id:actor},loading:false};}
export function getSupabaseClient(){return {rpc:(name:string,args:object)=>call("rpc",{name,args}),
 auth:{getSession:async()=>({data:{session:{user:{id:actor}}}})},functions:{invoke:(_name:string,{body}:{body:object})=>call("gateway",{body})}};}
export async function getMarketplaceOperationalMap(){return {summary:{workingDrivers:2,driversWithFreshLocation:2,activeJobs:0}};}
export default function OfflineBoundary(){return <span data-testid="fixture-external-boundary"/>;}
