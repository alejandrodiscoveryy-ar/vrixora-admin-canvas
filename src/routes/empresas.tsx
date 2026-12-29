import { createFileRoute } from "@tanstack/react-router";
import { useState, useEffect } from "react";
import empresasWordmark from "@/features/admin/empresas-pilot/wordmark.svg";
import { createStagingPortalAPI, createAccessPilotAPI, type PortalAPI } from "@/features/empresas-candidate/portal-api";
import { CompanyPortal } from "@/features/empresas-candidate/CompanyPortal";
export const Route = createFileRoute("/empresas")({
  head:()=>({meta:[{title:"TukTuk Empresas"},{name:"robots",content:"noindex,nofollow"}]}),
  component:CandidateAccess
});
function CandidateAccess(){
  const [initialized,setInitialized]=useState(false);
  const [api,setApi]=useState<PortalAPI|null>(null);
  useEffect(()=>{setApi(createAccessPilotAPI()??createStagingPortalAPI());setInitialized(true)},[]);
  if(!api)return <main className="min-h-screen bg-neutral-950 p-6 text-neutral-100"><img src={empresasWordmark} alt="TukTuk Empresas" className="w-36"/><h1 className="mt-6 text-xl font-semibold">{initialized?"Acceso empresarial aún no habilitado":"Comprobando disponibilidad…"}</h1><p>El portal no está conectado a la operación real.</p></main>;
  return <CompanyPortal api={api} logoUrl={empresasWordmark}/>;
}
