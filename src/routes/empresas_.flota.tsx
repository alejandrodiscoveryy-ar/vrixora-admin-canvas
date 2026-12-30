import {createFileRoute} from "@tanstack/react-router";
import {useEffect,useState} from "react";
import empresasWordmark from "@/features/admin/empresas-pilot/wordmark.svg";
import {createFleetPortalAPI,type FleetPortalAPI} from "@/features/empresas-candidate/own-fleet-api";
import {OwnFleetPortal} from "@/features/empresas-candidate/OwnFleetPortal";
export const Route=createFileRoute("/empresas_/flota")({
 head:()=>({meta:[{title:"TukTuk Empresas · Flota propia"},{name:"robots",content:"noindex,nofollow"}]}),
 component:OwnFleetAccess
});
function OwnFleetAccess(){
 const [initialized,setInitialized]=useState(false),[api,setApi]=useState<FleetPortalAPI|null>(null);
 useEffect(()=>{setApi(createFleetPortalAPI());setInitialized(true)},[]);
 if(!api)return <main className="min-h-screen bg-neutral-950 p-6 text-neutral-100"><img src={empresasWordmark} alt="TukTuk Empresas" className="w-36"/><h1 className="mt-6 text-xl font-semibold">{initialized?"Acceso a flota propia aún no habilitado":"Comprobando disponibilidad…"}</h1><p>El portal no está conectado a la operación real.</p></main>;
 return <OwnFleetPortal api={api} logoUrl={empresasWordmark}/>;
}
